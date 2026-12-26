import fs from 'fs';
import {
  initializeTestEnvironment, assertFails, assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, updateDoc, getDoc, collection, getDocs, deleteDoc, writeBatch, serverTimestamp,
  runTransaction, increment, deleteField, arrayUnion, arrayRemove, query, where,
  orderBy, collectionGroup,
} from 'firebase/firestore';

const RULES = new URL('../../firestore.rules', import.meta.url).pathname;
// `emulators:exec` says where it started the database, so two people can test on
// one computer, each on a port of their own.
const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080').split(':');
const env = await initializeTestEnvironment({
  projectId: 'rules-test',
  firestore: { rules: fs.readFileSync(RULES, 'utf8'), host, port: Number(port) },
});

// Re-seeded before EVERY test, so one test's write can never change another's
// outcome (an earlier version of this suite gave false passes that way).
async function seed() {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    // ABC123 is companyA's permanent code. The rules accept a code only while
    // it is live — the company's current permanent code or an unexpired
    // invite — not merely because joinCodeIndex still maps it.
    await setDoc(doc(db,'companies/companyA'),{companyName:'A',adminUid:'ownerA',permanentJoinCode:'ABC123'});
    await setDoc(doc(db,'companies/companyB'),{companyName:'B',adminUid:'ownerB'});
    await setDoc(doc(db,'companies/companyC'),{companyName:'C',adminUid:'founder'});
    await setDoc(doc(db,'joinCodeIndex/ABC123'),{companyId:'companyA',companyName:'A'});
    await setDoc(doc(db,'users/ownerA'),{uid:'ownerA',email:'o@a.com',role:'admin',roleId:'owner',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'users/staffA'),{uid:'staffA',email:'s@a.com',role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    // A staff user who has ALSO forged a membership for companyB — the exact
    // takeover attempt the rules must stop.
    await setDoc(doc(db,'users/mallory'),{uid:'mallory',email:'m@a.com',role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'},{companyId:'companyB'}]});
    await setDoc(doc(db,'companies/companyA/invites/i1'),{code:'INV001',companyId:'companyA',companyName:'A'});
    await setDoc(doc(db,'companies/companyA/products/p1'),{name:'Widget',quantity:5});
    await setDoc(doc(db,'companies/companyB/products/p9'),{name:'Secret',quantity:9});
    await setDoc(doc(db,'companies/companyA/notifications/n1'),{title:'Low stock',isRead:false});
    // staffA has a migrated member doc for companyA only.
    await setDoc(doc(db,'companies/companyA/members/staffA'),{uid:'staffA',role:'staff'});
    // A super admin, and a suspended workspace with a member and some data.
    await setDoc(doc(db,'superAdmins/root'),{note:'founder'});
    await setDoc(doc(db,'companies/companyS'),{companyName:'Suspended',adminUid:'ownerS',status:'suspended'});
    await setDoc(doc(db,'users/staffS'),{uid:'staffS',email:'s@s.com',role:'admin',roleId:'admin',companyId:'companyS',permissions:{},companyMemberships:[{companyId:'companyS'}]});
    await setDoc(doc(db,'companies/companyS/products/p1'),{name:'Frozen',quantity:1});
    await setDoc(doc(db,'users/ownerB'),{uid:'ownerB',email:'o@b.com',role:'admin',roleId:'admin',companyId:'companyB',permissions:{},companyMemberships:[{companyId:'companyB'}]});
    await setDoc(doc(db,'metadata/app'),{firstUserCreated:true});
    // Most of this file is about a platform that takes everybody, and on which the
    // plans count. What holds before anybody has said so is under BY INVITATION and
    // FREE FOR EVERYONE.
    await setDoc(doc(db,'publicConfig/platform'),{signups:{byInvitation:false},freeForAll:false});

    // --- The ten newer modules ---------------------------------------------
    // 'viewer' holds every canView* key for the new collections and none of
    // the write keys, so read and write can be told apart. 'plain' holds
    // nothing, which is what a default staff role looks like before an admin
    // grants anything.
    await setDoc(doc(db,'companies/companyA/roles/viewer'),{name:'Viewer',permissions:{
      canViewBoms:true, canViewSerials:true, canViewTransferOrders:true,
      canViewRequisitions:true, canViewRecurringInvoices:true,
      canViewPriceLists:true, canViewLandedCosts:true,
      // Second wave.
      canViewQuotations:true, canViewShipments:true, canViewExpenses:true,
      canViewRegisterSessions:true, canViewCommissions:true,
      canViewBudgets:true, canViewServiceJobs:true, canViewJobWork:true,
    }});
    await setDoc(doc(db,'companies/companyA/roles/builder'),{name:'Builder',permissions:{
      canViewBoms:true, canBuildAssemblies:true,
    }});
    // Roles that hold exactly one of the "act on it" keys, so the carve-outs
    // that let an action write back to its own document can be tested apart
    // from the permission that authors documents.
    await setDoc(doc(db,'companies/companyA/roles/converter'),{name:'Converter',permissions:{
      canViewQuotations:true, canConvertQuotations:true,
    }});
    await setDoc(doc(db,'companies/companyA/roles/closer'),{name:'Closer',permissions:{
      canViewServiceJobs:true, canCloseServiceJobs:true,
    }});
    await setDoc(doc(db,'companies/companyA/roles/receiver'),{name:'Receiver',permissions:{
      canViewJobWork:true, canReceiveJobWork:true,
    }});
    await setDoc(doc(db,'companies/companyA/roles/creditor'),{name:'Credit controller',permissions:{
      canViewCustomers:true, canViewCreditControl:true, canManageCreditLimits:true,
    }});
    await setDoc(doc(db,'users/creditorA'),{uid:'creditorA',email:'cr@a.com',role:'staff',roleId:'creditor',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'companies/companyA/customers/cust1'),{name:'Acme',phone:'999',creditLimit:0});
    await setDoc(doc(db,'users/converterA'),{uid:'converterA',email:'c@a.com',role:'staff',roleId:'converter',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'users/closerA'),{uid:'closerA',email:'cl@a.com',role:'staff',roleId:'closer',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'users/receiverA'),{uid:'receiverA',email:'r@a.com',role:'staff',roleId:'receiver',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'users/viewerA'),{uid:'viewerA',email:'v@a.com',role:'staff',roleId:'viewer',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'users/builderA'),{uid:'builderA',email:'b@a.com',role:'staff',roleId:'builder',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'users/plainA'),{uid:'plainA',email:'p@a.com',role:'staff',roleId:'plain',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    for (const c of ['boms','serials','transferOrders','requisitions','recurringInvoices','priceLists','landedCosts',
                     'quotations','shipments','expenses','registerSessions','commissionPlans','budgets','serviceJobs','jobWorkOrders']) {
      await setDoc(doc(db,`companies/companyA/${c}/d1`),{name:'seed'});
      await setDoc(doc(db,`companies/companyB/${c}/d9`),{name:'other tenant'});
    }
  });
}

let pass=0, fail=0;
async function check(name, fn) {
  await seed();
  try { await fn(); console.log(`  PASS  ${name}`); pass++; }
  catch (e) { console.log(`  FAIL  ${name}\n        ${String(e.message).split('\n')[0]}`); fail++; }
}
const as = (uid, claims) => env.authenticatedContext(uid, claims).firestore();
// The door through which somebody from the platform works inside one company, as
// they open it for themselves in the app.
const doorTo = (companyId, { hours = 8, ...more } = {}) => ({
  companyId, companyName:'The shop', openedAt:serverTimestamp(), until:new Date(Date.now()+hours*3600*1000), ...more,
});
const openDoor = (uid, companyId, more) => setDoc(doc(as(uid),`platformDoors/${uid}`), doorTo(companyId, more));

console.log('\n--- ESCALATION MUST FAIL ---');
await check('staff cannot make themselves admin', () =>
  assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{role:'admin'})));
await check('staff cannot make themselves owner', () =>
  assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{role:'owner',roleId:'owner'})));
await check('staff cannot grant themselves permissions', () =>
  assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{permissions:{canManageUsers:true}})));
await check('forged membership does not allow switching workspace', () =>
  assertFails(updateDoc(doc(as('mallory'),'users/mallory'),{companyId:'companyB'})));
await check('cannot switch to a workspace with no member doc', () =>
  assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{companyId:'companyB'})));
await check('new signup cannot self-create as admin elsewhere', () =>
  assertFails(setDoc(doc(as('x'),'users/x'),{uid:'x',role:'admin',roleId:'owner',companyId:'companyA',permissions:{}})));
await check('new signup cannot self-create with permission overrides', () =>
  assertFails(setDoc(doc(as('x'),'users/x'),{uid:'x',role:'staff',companyId:'companyA',permissions:{canManageUsers:true}})));
await check('outsider cannot read another companys products', () =>
  assertFails(getDoc(doc(as('x'),'companies/companyA/products/p1'))));
await check('staff cannot read a different companys products', () =>
  assertFails(getDoc(doc(as('staffA'),'companies/companyB/products/p9'))));
await check('outsider cannot list another companys invites', () =>
  assertFails(getDocs(collection(as('x'),'companies/companyA/invites'))));
await check('staff cannot forge an audit log as another user', () =>
  assertFails(setDoc(doc(as('staffA'),'companies/companyA/auditLogs/a1'),{userId:'ownerA',action:'stock_in'})));
await check('member doc rejects a bogus join code', () =>
  assertFails(setDoc(doc(as('x'),'companies/companyA/members/x'),{uid:'x',role:'staff',joinCode:'NOPE'})));
await check('member doc cannot self-claim admin', () =>
  assertFails(setDoc(doc(as('x'),'companies/companyA/members/x'),{uid:'x',role:'admin',joinCode:'ABC123'})));
await check('join code for A cannot mint a member doc in B', () =>
  assertFails(setDoc(doc(as('x'),'companies/companyB/members/x'),{uid:'x',role:'staff',joinCode:'ABC123'})));
// roleId is the other half of the takeover the `role` guard closed: permissions
// resolve through companies/{cid}/roles/{roleId}, and the seeded admin/owner
// role docs carry every permission. Leaving role:'staff' used to satisfy the
// rule while roleId did the escalating.
await check('staff cannot point their own roleId at the admin role', () =>
  assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{roleId:'admin'})));
await check('staff cannot point their own roleId at the owner role', () =>
  assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{roleId:'owner'})));
await check('staff cannot claim a roleId their member doc does not grant', async () => {
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyA/members/staffA'),{uid:'staffA',role:'staff',roleId:'staff'}));
  return assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{roleId:'manager'}));
});
await check('member doc cannot self-claim a privileged roleId', () =>
  assertFails(setDoc(doc(as('x'),'companies/companyA/members/x'),{uid:'x',role:'staff',roleId:'admin',joinCode:'ABC123'})));
// Self-delete is allowed, and create used to place no constraint on companyId —
// so delete-then-recreate was a complete cross-tenant read of any workspace
// whose id you could name.
await check('deleting your own user doc does not let you re-create it in another workspace', async () => {
  await deleteDoc(doc(as('staffA'),'users/staffA'));
  return assertFails(setDoc(doc(as('staffA'),'users/staffA'),{uid:'staffA',email:'s@a.com',role:'manager',roleId:'manager',companyId:'companyB',permissions:{},companyMemberships:[]}));
});
await check('new signup cannot self-create into a workspace it cannot prove', () =>
  assertFails(setDoc(doc(as('x'),'users/x'),{uid:'x',email:'x@a.com',role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]})));
await check('cannot publish a join code for a workspace you do not belong to', () =>
  assertFails(setDoc(doc(as('staffA'),'joinCodeIndex/NEWCD2'),{companyId:'companyB',companyName:'B'})));

console.log('\n--- LEGITIMATE FLOWS MUST WORK ---');
await check('workspace creator self-creates their admin user doc', () =>
  assertSucceeds(setDoc(doc(as('founder'),'users/founder'),{uid:'founder',email:'f@c.com',role:'admin',roleId:'owner',companyId:'companyC',permissions:{},companyMemberships:[{companyId:'companyC'}]})));
// A self-create must still prove the workspace. Registration proves it by
// having created the company; a joiner proves it with the member doc the join
// code minted. Pointing at a workspace you can prove neither way is the
// cross-tenant hole covered above.
await check('normal signup self-creates as staff once a member doc proves it', async () => {
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyA/members/newbie'),{uid:'newbie',role:'staff',roleId:'staff'}));
  return assertSucceeds(setDoc(doc(as('newbie'),'users/newbie'),{uid:'newbie',email:'n@a.com',role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]}));
});
await check('a signup with no workspace yet self-creates', () =>
  assertSucceeds(setDoc(doc(as('newbie'),'users/newbie'),{uid:'newbie',email:'n@a.com',role:'staff',roleId:'',companyId:'',permissions:{},companyMemberships:[]})));
await check('staff can take a roleId their member doc actually grants', async () => {
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyA/members/staffA'),{uid:'staffA',role:'staff',roleId:'manager'}));
  return assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),{roleId:'manager'}));
});
await check('leaving every workspace resets to an unprivileged role', () =>
  assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),{companyId:'',companyName:'',role:'staff',roleId:'staff',companyMemberships:[]})));
await check('a company admin who did not create it can publish a join code', () =>
  assertSucceeds(setDoc(doc(as('staffS'),'joinCodeIndex/NEWCD1'),{companyId:'companyS',companyName:'Suspended'})));
// The legacy RBAC backfill self-writes roleId, which the escalation guard now
// constrains. It is denied for a user whose member doc says otherwise — and
// that is correct, since roleId is what resolves permissions — so the client
// treats the migration as best-effort and must not take sign-in down with it.
// Pinned here so the denial stays a deliberate outcome rather than a surprise.
await check('the legacy roleId backfill is denied when the member doc disagrees', async () => {
  // A non-admin legacy account: role 'manager' backfills roleId 'manager',
  // but the workspace only ever granted them 'staff'. (An account whose role
  // is already 'admin' is covered by the admin branch of `allow update`
  // instead — it holds every permission through `role` regardless, so letting
  // it write its own roleId grants nothing it did not already have.)
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'users/legacy'),{uid:'legacy',email:'l@a.com',role:'manager',roleId:'',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'companies/companyA/members/legacy'),{uid:'legacy',role:'staff',roleId:'staff'});
  });
  return assertFails(updateDoc(doc(as('legacy'),'users/legacy'),{roleId:'manager'}));
});
await check('the legacy roleId backfill succeeds when the member doc agrees', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'users/legacy2'),{uid:'legacy2',email:'l2@a.com',role:'staff',roleId:'',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'companies/companyA/members/legacy2'),{uid:'legacy2',role:'staff',roleId:'staff'});
  });
  return assertSucceeds(updateDoc(doc(as('legacy2'),'users/legacy2'),{roleId:'staff'}));
});
await check('admin provisions a teammate with any role', () =>
  assertSucceeds(setDoc(doc(as('ownerA'),'users/newAdmin'),{uid:'newAdmin',email:'na@a.com',role:'admin',roleId:'admin',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]})));
await check('admin promotes an existing staff member', () =>
  assertSucceeds(updateDoc(doc(as('ownerA'),'users/staffA'),{role:'manager',roleId:'manager'})));
await check('user edits their own profile name', () =>
  assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),{name:'Renamed'})));
await check('user stays on their current workspace', () =>
  assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),{companyId:'companyA',name:'X'})));
await check('user switches into a workspace they hold a member doc for', async () => {
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyB/members/staffA'),{uid:'staffA',role:'staff'}));
  return assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),{companyId:'companyB'}));
});
await check('workspace creator switches in as admin', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'users/founder'),{uid:'founder',email:'f@c.com',role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'},{companyId:'companyC'}]});
    await setDoc(doc(db,'companies/companyC/members/founder'),{uid:'founder',role:'admin'});
  });
  return assertSucceeds(updateDoc(doc(as('founder'),'users/founder'),{companyId:'companyC',role:'admin',roleId:'owner'}));
});
await check('member doc created with a valid join code', () =>
  assertSucceeds(setDoc(doc(as('joiner'),'companies/companyA/members/joiner'),{uid:'joiner',role:'staff',joinCode:'ABC123'})));
await check('staff writes an audit log attributed to themselves', () =>
  assertSucceeds(setDoc(doc(as('staffA'),'companies/companyA/auditLogs/a2'),{userId:'staffA',action:'stock_in'})));
await check('member marks a company notification read', () =>
  assertSucceeds(updateDoc(doc(as('staffA'),'companies/companyA/notifications/n1'),{isRead:true})));
await check('admin lists their own companys invites', () =>
  assertSucceeds(getDocs(collection(as('ownerA'),'companies/companyA/invites'))));
await check('staff reads their own companys products', () =>
  assertSucceeds(getDoc(doc(as('staffA'),'companies/companyA/products/p1'))));

console.log('\n--- SUPER ADMIN BOUNDARY ---');
await check('a normal user cannot read another companys doc', () =>
  assertFails(getDoc(doc(as('staffA'),'companies/companyB'))));
await check('a normal user cannot list companies', () =>
  assertFails(getDocs(collection(as('staffA'),'companies'))));
await check('a user cannot make themselves a super admin', () =>
  assertFails(setDoc(doc(as('staffA'),'superAdmins/staffA'),{note:'me'})));
await check('a super admin cannot be granted by another super admin either', () =>
  assertFails(setDoc(doc(as('root'),'superAdmins/staffA'),{note:'promote'})));
await check('a user cannot enumerate super admins', () =>
  assertFails(getDocs(collection(as('staffA'),'superAdmins'))));
await check('a user can check whether they are a super admin', () =>
  assertSucceeds(getDoc(doc(as('staffA'),'superAdmins/staffA'))));
await check('super admin lists every company', () =>
  assertSucceeds(getDocs(collection(as('root'),'companies'))));
await check('super admin reads inside any company', () =>
  assertSucceeds(getDoc(doc(as('root'),'companies/companyB/products/p9'))));
// Looking inside a company is read-only, and the server says so, not the screen.
// Changing something there takes a door to that company, which one opens for
// oneself and which closes by itself. A company is erased by the server, so
// deleting takes the door as well. More about doors further down.
await check('without a door a super admin writes nothing inside a company', async () => {
  await assertFails(setDoc(doc(as('root'),'companies/companyB/products/pNew'),{name:'X',quantity:1}));
  return assertFails(updateDoc(doc(as('root'),'companies/companyB/products/p9'),{quantity:1}));
});
await check('nor deletes anything there', () =>
  assertFails(deleteDoc(doc(as('root'),'companies/companyB/products/p9'))));
await check('through a door to it they do both', async () => {
  await assertSucceeds(openDoor('root','companyB'));
  await assertSucceeds(setDoc(doc(as('root'),'companies/companyB/products/pNew'),{name:'X',quantity:1}));
  await assertSucceeds(updateDoc(doc(as('root'),'companies/companyB/products/p9'),{quantity:1}));
  return assertSucceeds(deleteDoc(doc(as('root'),'companies/companyB/products/p9')));
});
await check('super admin changes a companys plan', () =>
  assertSucceeds(updateDoc(doc(as('root'),'companies/companyA'),{plan:{planId:'free',status:'active'}})));
await check('super admin suspends a company', () =>
  assertSucceeds(updateDoc(doc(as('root'),'companies/companyA'),{status:'suspended'})));

console.log('\n--- SUSPENSION ---');
await check('a suspended companys member cannot write', () =>
  assertFails(setDoc(doc(as('staffS'),'companies/companyS/products/p2'),{name:'New',quantity:1})));
await check('a suspended companys member cannot update either', () =>
  assertFails(updateDoc(doc(as('staffS'),'companies/companyS/products/p1'),{quantity:99})));
await check('a suspended companys member can still READ their own data', () =>
  assertSucceeds(getDoc(doc(as('staffS'),'companies/companyS/products/p1'))));
await check('super admin can still write to a suspended company (to lift it)', () =>
  assertSucceeds(updateDoc(doc(as('root'),'companies/companyS'),{status:'active'})));
await check('an active companys member is unaffected', () =>
  assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/products/pOk'),{name:'Ok',quantity:1})));

console.log('\n--- COMPANY DOC SELF-SERVICE ---');
// A company admin could previously write any field on their own company doc.
// That made suspension decorative against the very person it targets, and
// would have handed out free plan upgrades the moment paid tiers existed.
await check('a suspended company admin cannot lift their own suspension', () =>
  assertFails(updateDoc(doc(as('staffS'),'companies/companyS'),{status:'active'})));
await check('a company admin cannot set their own plan', () =>
  assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{plan:{planId:'enterprise',status:'active'}})));
await check('a company admin cannot reassign ownership', () =>
  assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{adminUid:'mallory'})));
await check('a company admin cannot edit another companys doc', () =>
  assertFails(updateDoc(doc(as('ownerA'),'companies/companyB'),{companyName:'Pwned'})));
await check('a company admin cannot promote a user in another company', () =>
  assertFails(updateDoc(doc(as('ownerA'),'users/ownerB'),{role:'staff'})));
await check('a company admin cannot write app-wide metadata', () =>
  assertFails(updateDoc(doc(as('ownerA'),'metadata/app'),{firstUserCreated:false})));

console.log('\n--- COMPANY CREATION ---');
await check('cannot create a company owned by someone else', () =>
  assertFails(setDoc(doc(as('mallory'),'companies/cX1'),{companyName:'X',adminUid:'victim'})));
await check('cannot create a company on a paid plan', () =>
  assertFails(setDoc(doc(as('mallory'),'companies/cX2'),{companyName:'X',adminUid:'mallory',plan:{planId:'enterprise'}})));
await check('cannot create a company already suspended', () =>
  assertFails(setDoc(doc(as('mallory'),'companies/cX3'),{companyName:'X',adminUid:'mallory',status:'suspended'})));
await check('cannot create a company already deleted', () =>
  assertFails(setDoc(doc(as('mallory'),'companies/cX4'),{companyName:'X',adminUid:'mallory',status:'deleted'})));
await check('signing up creates a workspace you own', () =>
  assertSucceeds(setDoc(doc(as('newbie'),'companies/cNew'),{companyName:'New',adminUid:'newbie',createdAt:new Date()})));
await check('the id of a shop that was here before is not given away again', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyGone/roles/owner'),{name:'Owner',permissions:{},isSystem:true});
    await setDoc(doc(db,'companies/companyGone/invoices/i1'),{status:'paid',customerName:'Asha'});
  });
  await assertFails(setDoc(doc(as('mallory'),'companies/companyGone'),{companyName:'X',adminUid:'mallory'}));
  // A new one gets its roles after it is made.
  const db = as('newbie');
  await assertSucceeds(setDoc(doc(db,'companies/cFresh'),{companyName:'New',adminUid:'newbie'}));
  return assertSucceeds(setDoc(doc(db,'companies/cFresh/roles/owner'),{name:'Owner',permissions:{},isSystem:true}));
});
await check('a company admin can still rename their own company', () =>
  assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{companyName:'Renamed'})));
await check('a company admin can still edit their own settings', () =>
  assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{settings:{pricingEnabled:false}})));
await check('a half-finished signup can delete its own empty company', async () => {
  // If the user doc write fails, belongsToCompany() is false because the doc
  // is what it reads. Without a creator branch the company is undeletable and
  // the account is stranded: unusable, and the email cannot be reused.
  const db = as('halfUser'), shop = doc(db,'companies/companyOrphan');
  await assertSucceeds(setDoc(shop,{companyName:'Half',adminUid:'halfUser'}));
  // Its role `owner` is written first. It stays when the company goes.
  await assertFails(deleteDoc(shop));
  await assertSucceeds(setDoc(doc(db,'companies/companyOrphan/roles/owner'),{name:'Owner',permissions:{},isSystem:true}));
  await assertSucceeds(deleteDoc(shop));
  return assertFails(setDoc(shop,{companyName:'Half',adminUid:'halfUser'}));
});
await check('you cannot delete a company you did not create', async () => {
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyOther'),{companyName:'Other',adminUid:'someoneElse'}));
  return assertFails(deleteDoc(doc(as('mallory'),'companies/companyOther')));
});
await check('a super admin can still change plan and status', async () => {
  await assertSucceeds(updateDoc(doc(as('root'),'companies/companyA'),{plan:{planId:'free',status:'active'}}));
  return assertSucceeds(updateDoc(doc(as('root'),'companies/companyA'),{status:'suspended'}));
});

console.log('\n--- NEW MODULE COLLECTIONS ---');
const NEW_COLLECTIONS = [
  ['boms', 'canViewBoms'],
  ['serials', 'canViewSerials'],
  ['transferOrders', 'canViewTransferOrders'],
  ['requisitions', 'canViewRequisitions'],
  ['recurringInvoices', 'canViewRecurringInvoices'],
  ['priceLists', 'canViewPriceLists'],
  ['landedCosts', 'canViewLandedCosts'],
  // The second wave: quotations carry prices, shifts carry cash counts,
  // expenses and budgets carry the workspace's finances, and service jobs
  // carry customer contact details. Every one of them is worth a cross-tenant
  // read test of its own.
  ['quotations', 'canViewQuotations'],
  ['shipments', 'canViewShipments'],
  ['expenses', 'canViewExpenses'],
  ['registerSessions', 'canViewRegisterSessions'],
  ['commissionPlans', 'canViewCommissions'],
  ['budgets', 'canViewBudgets'],
  ['serviceJobs', 'canViewServiceJobs'],
  ['jobWorkOrders', 'canViewJobWork'],
];

for (const [name] of NEW_COLLECTIONS) {
  // Cross-tenant reads are the failure that matters most: these collections
  // carry costs, prices and customer assignments.
  await check(`outsider cannot read ${name}`, () =>
    assertFails(getDoc(doc(as('x'),`companies/companyA/${name}/d1`))));
  await check(`a member cannot read another tenants ${name}`, () =>
    assertFails(getDoc(doc(as('staffA'),`companies/companyB/${name}/d9`))));
  await check(`a granted viewer can read ${name}`, () =>
    assertSucceeds(getDoc(doc(as('viewerA'),`companies/companyA/${name}/d1`))));
  await check(`a member without the view permission cannot read ${name}`, () =>
    assertFails(getDoc(doc(as('plainA'),`companies/companyA/${name}/d1`))));
  // The view grant must not be a write grant: that is the whole point of
  // splitting them.
  await check(`a viewer cannot write ${name}`, () =>
    assertFails(setDoc(doc(as('viewerA'),`companies/companyA/${name}/new1`),{name:'x'})));
  await check(`an admin can write ${name}`, () =>
    assertSucceeds(setDoc(doc(as('ownerA'),`companies/companyA/${name}/new2`),{name:'x'})));
}

await check('build permission may update a BOM but not create one', async () => {
  // Building writes totalBuilt/lastBuiltAt back onto the recipe in the same
  // transaction that moves the stock, so it needs update — and only update.
  await assertSucceeds(updateDoc(doc(as('builderA'),'companies/companyA/boms/d1'),{totalBuilt:5}));
  return assertFails(setDoc(doc(as('builderA'),'companies/companyA/boms/new3'),{name:'x'}));
});

await check('convert permission may update a quotation but not create one', async () => {
  // Converting stamps the quote with its new sales order id in the same
  // transaction that writes the order, so it needs update — and only update.
  await assertSucceeds(updateDoc(doc(as('converterA'),'companies/companyA/quotations/d1'),{convertedSalesOrderId:'so1'}));
  return assertFails(setDoc(doc(as('converterA'),'companies/companyA/quotations/new4'),{name:'x'}));
});

await check('close permission may update a service job but not create one', async () => {
  await assertSucceeds(updateDoc(doc(as('closerA'),'companies/companyA/serviceJobs/d1'),{status:'closed'}));
  return assertFails(setDoc(doc(as('closerA'),'companies/companyA/serviceJobs/new5'),{name:'x'}));
});

await check('receive permission may update a job work order but not create one', async () => {
  await assertSucceeds(updateDoc(doc(as('receiverA'),'companies/companyA/jobWorkOrders/d1'),{receivedQuantity:5}));
  return assertFails(setDoc(doc(as('receiverA'),'companies/companyA/jobWorkOrders/new6'),{name:'x'}));
});

await check('a viewer cannot delete a cashed-up shift', async () => {
  // A drawer count is the record of what was there. Deleting one is how a
  // discrepancy disappears, so it is admin-only.
  await assertFails(deleteDoc(doc(as('viewerA'),'companies/companyA/registerSessions/d1')));
  return assertSucceeds(deleteDoc(doc(as('ownerA'),'companies/companyA/registerSessions/d1')));
});

await check('a viewer cannot delete a service job or a job work order', async () => {
  await assertFails(deleteDoc(doc(as('viewerA'),'companies/companyA/serviceJobs/d1')));
  return assertFails(deleteDoc(doc(as('viewerA'),'companies/companyA/jobWorkOrders/d1')));
});

await check('the register lock document is governed by the same rule', async () => {
  // The one-open-shift-per-register lock lives in registerSessions, so it must
  // not be writable by somebody who cannot open a shift.
  await assertFails(setDoc(doc(as('viewerA'),'companies/companyA/registerSessions/lock_main'),{openSessionId:'x'}));
  return assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/registerSessions/lock_main'),{openSessionId:'x'}));
});

// Whoever stands at the counter, and nothing else: the ready role Staff has this
// key and neither of the two for shifts and expenses.
async function seedAtCounter() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/counter'),{name:'Counter',permissions:{canUseFastPos:true}});
    for (const uid of ['counterA','counterB']) {
      await setDoc(doc(db,`users/${uid}`),{uid,email:`${uid}@a.com`,role:'staff',roleId:'counter',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    }
  });
}
const tea = (by, more={}) => ({
  reference:'', category:'other', customCategory:'Tea', vendorId:'', vendorName:'',
  amount:50, taxAmount:0, total:50, status:'paid', paymentMethod:'cash',
  expenseDate:new Date(), paidAt:new Date(), notes:'', isRecurring:false, fromDrawer:true,
  createdBy:by, createdByName:'Ravi', createdAt:new Date(), updatedAt:new Date(), ...more,
});
const cash = (by, more={}) => ({
  docType:'cash', kind:'bank', amount:-1500, cashAt:new Date(), by, byName:'Ravi', ...more,
});

await check('at the counter a small shop expense may be written, with the own name', async () => {
  await seedAtCounter();
  const at = (id, uid='counterA') => doc(as(uid),`companies/companyA/expenses/${id}`);
  await assertSucceeds(setDoc(at('tea1'), tea('counterA')));
  await assertSucceeds(setDoc(at('tea2'), tea('counterA',{amount:2000,total:2000})));
  await assertFails(setDoc(at('e1'), tea('counterB')));
  await assertFails(setDoc(at('e2'), tea('counterA',{amount:2000.5,total:2000.5})));
  await assertFails(setDoc(at('e3'), tea('counterA',{amount:-50,total:-50})));
  await assertFails(setDoc(at('e4'), tea('counterA',{total:90000})));
  await assertFails(setDoc(at('e5'), tea('counterA',{taxAmount:500,total:550})));
  await assertFails(setDoc(at('e6'), tea('counterA',{paymentMethod:'bank'})));
  await assertFails(setDoc(at('e7'), tea('counterA',{fromDrawer:false})));
  await assertFails(setDoc(at('e8'), tea('counterA',{status:'unpaid'})));
  await assertFails(setDoc(at('e9'), tea('counterA',{approved:true})));
  // Neither read nor changed, and not by somebody without the counter.
  await assertFails(getDoc(at('tea1')));
  await assertFails(updateDoc(at('tea1'),{amount:10,total:10}));
  return assertFails(setDoc(at('e10','plainA'), tea('plainA')));
});

await check('who sees the drawer reads what was paid out of it, and no other expense', async () => {
  await seedAtCounter();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    for (const [role, rights] of [['drawer',{canManageRegisterSessions:true}],['shifts',{canViewRegisterSessions:true}]]) {
      await setDoc(doc(db,`companies/companyA/roles/${role}`),{name:role,permissions:rights});
      await setDoc(doc(db,`users/${role}A`),{uid:`${role}A`,email:`${role}@a.com`,role:'staff',roleId:role,companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    }
    await setDoc(doc(db,'companies/companyA/expenses/tea'),tea('counterB'));
    await setDoc(doc(db,'companies/companyA/expenses/pocket'),tea('ownerA',{fromDrawer:false}));
    const {fromDrawer, ...unsaid} = tea('ownerA',{customCategory:'Rent',amount:9000,total:9000});
    await setDoc(doc(db,'companies/companyA/expenses/rent'),unsaid);
  });
  for (const uid of ['drawerA','shiftsA']) {
    const all = collection(as(uid),'companies/companyA/expenses');
    await assertSucceeds(getDoc(doc(all,'tea')));
    await assertFails(getDoc(doc(all,'pocket')));
    await assertFails(getDoc(doc(all,'rent')));
    const paid = await assertSucceeds(getDocs(query(all,where('fromDrawer','==',true),
      where('paidAt','>=',new Date(Date.now()-864e5)),orderBy('paidAt','desc'))));
    if (paid.size !== 1) throw new Error(`${uid} sees ${paid.size}`);
    await assertFails(getDocs(query(all,where('paidAt','>=',new Date(0)))));
    await assertFails(getDocs(all));
    await assertFails(updateDoc(doc(all,'tea'),{amount:10}));
  }
  // At the counter alone nobody reads any.
  return assertFails(getDoc(doc(as('counterA'),'companies/companyA/expenses/tea')));
});

await check('at the counter a small note about cash may be written, with the own name', async () => {
  await seedAtCounter();
  const at = (id, uid='counterA') => doc(as(uid),`companies/companyA/registerSessions/${id}`);
  await assertSucceeds(setDoc(at('cash_1'), cash('counterA')));
  await assertSucceeds(setDoc(at('cash_2'), cash('counterA',{kind:'change',amount:500,note:'small notes'})));
  await assertSucceeds(setDoc(at('cash_3'), cash('counterA',{kind:'supplier',supplierId:'v1',supplierName:'Gupta'})));
  await assertFails(setDoc(at('cash_4'), cash('counterB')));
  await assertFails(setDoc(at('cash_5'), cash('counterA',{amount:-2001})));
  await assertFails(setDoc(at('cash_6'), cash('counterA',{amount:300})));
  await assertFails(setDoc(at('cash_7'), cash('counterA',{kind:'change',amount:-300})));
  await assertFails(setDoc(at('cash_8'), cash('counterA',{kind:'gift'})));
  await assertFails(setDoc(at('cash_9'), cash('counterA',{openedAt:new Date()})));
  // No shift, no lock and no closed day under the name of a note.
  await assertFails(setDoc(at('d2'), cash('counterA')));
  await assertFails(setDoc(at('lock_main'), cash('counterA')));
  await assertFails(setDoc(at('day_2026-12-25'), {docType:'day',day:'2026-12-25',counted:5}));
  await assertFails(getDoc(at('cash_1')));
  await assertFails(updateDoc(at('cash_1'),{amount:-10}));
  return assertFails(setDoc(at('cash_10','plainA'), cash('plainA')));
});

await check('at the counter the own note can be taken back on the same day', async () => {
  await seedAtCounter();
  const day = 24*3600*1000;
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    const old = new Date(Date.now()-2*day);
    await setDoc(doc(db,'companies/companyA/registerSessions/cash_own'),cash('counterA'));
    await setDoc(doc(db,'companies/companyA/registerSessions/cash_other'),cash('counterB'));
    await setDoc(doc(db,'companies/companyA/registerSessions/cash_old'),cash('counterA',{cashAt:old}));
    await setDoc(doc(db,'companies/companyA/expenses/own'),tea('counterA'));
    await setDoc(doc(db,'companies/companyA/expenses/other'),tea('counterB'));
    await setDoc(doc(db,'companies/companyA/expenses/old'),tea('counterA',{createdAt:old}));
    await setDoc(doc(db,'companies/companyA/expenses/rent'),tea('counterA',{fromDrawer:false}));
  });
  const gone = (path) => deleteDoc(doc(as('counterA'),`companies/companyA/${path}`));
  await assertSucceeds(gone('registerSessions/cash_own'));
  await assertFails(gone('registerSessions/cash_other'));
  await assertFails(gone('registerSessions/cash_old'));
  await assertFails(gone('registerSessions/d1'));
  await assertSucceeds(gone('expenses/own'));
  await assertFails(gone('expenses/other'));
  await assertFails(gone('expenses/old'));
  return assertFails(gone('expenses/rent'));
});

await check('what is written at the counter is not of a later day', async () => {
  await seedAtCounter();
  const c = 'companies/companyA', hours = (n) => new Date(Date.now()+n*3600*1000);
  const write = (path, data) => setDoc(doc(as('counterA'),`${c}/${path}`),data);
  await assertFails(write('registerSessions/cash_1',cash('counterA',{cashAt:hours(25)})));
  await assertFails(write('expenses/t1',tea('counterA',{createdAt:hours(25)})));
  await assertFails(write('expenses/t2',tea('counterA',{paidAt:hours(25)})));
  await assertFails(write('expenses/t3',tea('counterA',{paidAt:'today'})));
  // The clock of a phone is ahead, and one from yesterday comes in now.
  for (const n of [2,-20]) {
    await assertSucceeds(write(`registerSessions/cash_h${n}`,cash('counterA',{cashAt:hours(n)})));
    await assertSucceeds(write(`expenses/h${n}`,tea('counterA',{createdAt:hours(n),paidAt:hours(n)})));
  }
});

await check('who counts the drawer signs what they write, and leaves old papers as they are', async () => {
  await seedPerson('till',{canUseFastPos:true,canViewRegisterSessions:true,canManageRegisterSessions:true});
  const ago = (n) => new Date(Date.now()-n*24*3600*1000);
  const at = (id) => doc(as('till'),`companies/companyA/registerSessions/${id}`);
  const closed = (by, when, more = {}) => ({docType:'day',day:'2026-12-20',closedAt:when,closedBy:by,counted:4500,shouldBe:5000,sold:9000,...more});
  await assertSucceeds(setDoc(at('cash_1'),cash('till',{kind:'home',amount:-9000})));
  await assertFails(setDoc(at('cash_2'),cash('ownerA',{kind:'home',amount:-9000})));
  await assertSucceeds(setDoc(at('day_2026-12-25'),closed('till',new Date())));
  await assertFails(setDoc(at('day_2026-12-26'),closed('ownerA',new Date())));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const put = (id, data) => setDoc(doc(ctx.firestore(),`companies/companyA/registerSessions/${id}`),data);
    await put('cash_owner',cash('ownerA',{amount:-500}));
    await put('day_new',closed('ownerA',ago(1)));
    await put('day_old',closed('ownerA',ago(5)));
  });
  await assertFails(updateDoc(at('cash_owner'),{amount:-50000}));
  await assertFails(setDoc(at('cash_owner'),cash('till')));
  // Counted once more the morning after.
  await assertFails(updateDoc(at('day_new'),{counted:5000,closedAt:new Date()}));
  await assertSucceeds(updateDoc(at('day_new'),{counted:5000,closedAt:new Date(),closedBy:'till'}));
  await assertFails(updateDoc(at('day_old'),{counted:5000}));
  await assertFails(updateDoc(at('day_old'),{counted:5000,closedAt:new Date(),closedBy:'till'}));
  await assertSucceeds(setDoc(at('day_old'),{docType:'day',day:'2026-12-20',note:'Rain'},{merge:true}));
  // A line about a day nobody closed, and a shift.
  await assertSucceeds(setDoc(at('day_none'),{docType:'day',day:'2026-12-19',note:'Fair'},{merge:true}));
  await assertSucceeds(setDoc(at('shift1'),{registerName:'Main',status:'open',openedBy:'till',openedAt:new Date()}));
  return assertSucceeds(updateDoc(at('shift1'),{status:'closed',closedAt:new Date()}));
});
await check('a credit controller may set limits but not rewrite a customer', async () => {
  // The permission is scoped to the credit fields at the server, not just in
  // the UI: otherwise granting credit control would quietly grant the right to
  // change an address or a phone number.
  await assertSucceeds(updateDoc(doc(as('creditorA'),'companies/companyA/customers/cust1'),
    {creditLimit:50000, paymentTermDays:30, payDay:5, creditHold:false, updatedAt:new Date()}));
  return assertFails(updateDoc(doc(as('creditorA'),'companies/companyA/customers/cust1'),
    {phone:'000', creditLimit:50000}));
});

await check('credit control does not confer customer deletion', () =>
  assertFails(deleteDoc(doc(as('creditorA'),'companies/companyA/customers/cust1'))));

await check('a suspended workspace refuses writes to the new collections', () =>
  assertFails(setDoc(doc(as('staffS'),'companies/companyS/priceLists/x'),{name:'x'})));

await check('a suspended workspace refuses writes to the second wave too', () =>
  assertFails(setDoc(doc(as('staffS'),'companies/companyS/expenses/x'),{amount:1})));

await check('a super admin can read the new collections', async () => {
  await assertSucceeds(getDoc(doc(as('root'),'companies/companyA/landedCosts/d1')));
  return assertSucceeds(getDoc(doc(as('root'),'companies/companyA/registerSessions/d1')));
});

await check('a super admin writes the new collections only through a door', async () => {
  const lists = ['priceLists','budgets'].map((c) => doc(as('root'),`companies/companyA/${c}/x`));
  for (const list of lists) await assertFails(setDoc(list,{name:'x'}));
  await assertSucceeds(openDoor('root','companyA'));
  for (const list of lists) await assertSucceeds(setDoc(list,{name:'x'}));
});

console.log('\n--- MEMBER REMOVAL ---');
// Extra fixtures for removal. ownerA created companyA (adminUid), adminA2 is a
// second admin, and userMgrA holds canManageUsers through a custom role. roamer
// belongs to A but is currently active in B.
const HOUR = 3600 * 1000;
async function seedRemoval() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/members/ownerA'),{uid:'ownerA',role:'admin',roleId:'owner'});
    await setDoc(doc(db,'users/adminA2'),{uid:'adminA2',email:'a2@a.com',role:'admin',roleId:'admin',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA',role:'admin',roleId:'admin'}]});
    await setDoc(doc(db,'companies/companyA/members/adminA2'),{uid:'adminA2',role:'admin',roleId:'admin'});
    await setDoc(doc(db,'companies/companyA/roles/userManager'),{name:'User manager',permissions:{canManageUsers:true}});
    await setDoc(doc(db,'users/userMgrA'),{uid:'userMgrA',email:'um@a.com',role:'staff',roleId:'userManager',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'companies/companyA/members/userMgrA'),{uid:'userMgrA',role:'staff',roleId:'userManager'});
    await setDoc(doc(db,'users/roamer'),{uid:'roamer',email:'r@b.com',role:'staff',roleId:'staff',companyId:'companyB',permissions:{},companyMemberships:[{companyId:'companyA'},{companyId:'companyB'}]});
    await setDoc(doc(db,'companies/companyA/members/roamer'),{uid:'roamer',role:'staff',roleId:'staff'});
    await setDoc(doc(db,'companies/companyB/members/roamer'),{uid:'roamer',role:'staff',roleId:'staff'});
    // An invite issued an hour ago that has not expired yet, one that expired
    // yesterday, and a retired permanent code whose index entry was never
    // cleaned up.
    await setDoc(doc(db,'companies/companyA/invites/PRE001'),{code:'PRE001',companyId:'companyA',createdAt:new Date(Date.now()-HOUR),expiresAt:new Date(Date.now()+24*HOUR)});
    await setDoc(doc(db,'joinCodeIndex/PRE001'),{companyId:'companyA',companyName:'A'});
    await setDoc(doc(db,'companies/companyA/invites/EXP001'),{code:'EXP001',companyId:'companyA',createdAt:new Date(Date.now()-8*24*HOUR),expiresAt:new Date(Date.now()-24*HOUR)});
    await setDoc(doc(db,'joinCodeIndex/EXP001'),{companyId:'companyA',companyName:'A'});
    await setDoc(doc(db,'joinCodeIndex/OLDPRM'),{companyId:'companyA',companyName:'A'});
    await setDoc(doc(db,'users/drifter'),{uid:'drifter',email:'d@x.com',role:'staff',roleId:'',companyId:'',companyName:'',permissions:{},companyMemberships:[]});
  });
}
// What AuthService.removeMember commits: the member doc goes, a removal record
// stamped with server time appears, and — when the account is active here —
// the user doc is detached rather than deleted.
function removeFromA(remover, uid, { detach = true } = {}) {
  const db = as(remover);
  const batch = writeBatch(db);
  batch.delete(doc(db,`companies/companyA/members/${uid}`));
  batch.set(doc(db,`companies/companyA/removedMembers/${uid}`),{uid,name:'',email:'',removedBy:remover,removedAt:serverTimestamp()});
  if (detach) {
    batch.update(doc(db,`users/${uid}`),{companyId:'',companyName:'',role:'staff',roleId:'',permissions:{},companyMemberships:[]});
  }
  return batch.commit();
}
const rejoinA = (uid, code) =>
  setDoc(doc(as(uid),`companies/companyA/members/${uid}`),{uid,role:'staff',roleId:'staff',joinCode:code});

await check('an admin removes a member in one batch, detaching rather than deleting', async () => {
  await seedRemoval();
  return assertSucceeds(removeFromA('ownerA','staffA'));
});
await check('a removed member cannot read the workspace any more', async () => {
  await seedRemoval();
  await removeFromA('ownerA','staffA');
  return assertFails(getDoc(doc(as('staffA'),'companies/companyA/products/p1')));
});
await check('a removed member keeps their account, detached from every workspace', async () => {
  await seedRemoval();
  await env.withSecurityRulesDisabled(async (ctx) =>
    updateDoc(doc(ctx.firestore(),'users/staffA'),{permissions:{canStockIn:true}}));
  await removeFromA('ownerA','staffA');
  const snap = await assertSucceeds(getDoc(doc(as('staffA'),'users/staffA')));
  if (!snap.exists() || snap.data().companyId !== '') throw new Error('expected a detached user doc');
  // update() replaces a map value, so the overrides this workspace granted go.
  if (Object.keys(snap.data().permissions).length !== 0) throw new Error('expected no permission overrides');
});
await check('a removed member cannot rejoin with the permanent code', async () => {
  await seedRemoval();
  await removeFromA('ownerA','staffA');
  return assertFails(rejoinA('staffA','ABC123'));
});
await check('a removed member cannot rejoin with an invite issued before the removal', async () => {
  await seedRemoval();
  await removeFromA('ownerA','staffA');
  return assertFails(rejoinA('staffA','PRE001'));
});
await check('an invite issued after the removal lets them back in', async () => {
  await seedRemoval();
  await removeFromA('ownerA','staffA');
  await assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/invites/NEW001'),
    {code:'NEW001',companyId:'companyA',companyName:'A',createdAt:serverTimestamp(),expiresAt:new Date(Date.now()+7*24*HOUR)}));
  await assertSucceeds(rejoinA('staffA','NEW001'));
  return assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),
    {companyId:'companyA',companyName:'A',role:'staff',roleId:'staff',companyMemberships:[{companyId:'companyA'}]}));
});
await check('an expired invite cannot mint a member doc', async () => {
  await seedRemoval();
  return assertFails(rejoinA('x','EXP001'));
});
await check('a retired code that is still indexed cannot mint a member doc', async () => {
  await seedRemoval();
  return assertFails(rejoinA('x','OLDPRM'));
});
await check('an unexpired invite still admits a newcomer', async () => {
  await seedRemoval();
  return assertSucceeds(rejoinA('x','PRE001'));
});
await check('a join code must look like a code', async () => {
  await seedRemoval();
  return assertFails(rejoinA('x','ABC123/../../x'));
});
await check('a removal record must carry the server clock', async () => {
  await seedRemoval();
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/removedMembers/staffA'),
    {uid:'staffA',removedAt:new Date(0)}));
});
await check('a member cannot write removal records', async () => {
  await seedRemoval();
  return assertFails(setDoc(doc(as('viewerA'),'companies/companyA/removedMembers/plainA'),
    {uid:'plainA',removedAt:serverTimestamp()}));
});
await check('nobody can file a removal record against themselves', async () => {
  await seedRemoval();
  return assertFails(setDoc(doc(as('adminA2'),'companies/companyA/removedMembers/adminA2'),
    {uid:'adminA2',removedAt:serverTimestamp()}));
});
await check('a removed member can read their own removal record', async () => {
  await seedRemoval();
  await removeFromA('ownerA','staffA');
  return assertSucceeds(getDoc(doc(as('staffA'),'companies/companyA/removedMembers/staffA')));
});
await check('a removed member cannot read anyone elses removal record', async () => {
  await seedRemoval();
  await removeFromA('ownerA','staffA');
  await removeFromA('ownerA','viewerA');
  return assertFails(getDoc(doc(as('staffA'),'companies/companyA/removedMembers/viewerA')));
});
await check('a canManageUsers holder can remove a member', async () => {
  await seedRemoval();
  return assertSucceeds(removeFromA('userMgrA','staffA'));
});
await check('a member active in another workspace can be removed from this one', async () => {
  await seedRemoval();
  return assertSucceeds(removeFromA('ownerA','roamer',{detach:false}));
});
await check('removing them does not let this workspace touch their account', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('ownerA'),'users/roamer'),{companyId:''}));
});
await check('once removed, they cannot switch back into the workspace', async () => {
  await seedRemoval();
  await removeFromA('ownerA','roamer',{detach:false});
  return assertFails(updateDoc(doc(as('roamer'),'users/roamer'),{companyId:'companyA',companyName:'A'}));
});
await check('a removed account can tidy the stale membership from its own doc', async () => {
  await seedRemoval();
  await removeFromA('ownerA','roamer',{detach:false});
  return assertSucceeds(updateDoc(doc(as('roamer'),'users/roamer'),{companyMemberships:[{companyId:'companyB'}]}));
});
await check('an admin can still remove another, non-owner admin', async () => {
  await seedRemoval();
  return assertSucceeds(removeFromA('ownerA','adminA2'));
});

console.log('\n--- PEOPLE: PROMISES THE APP MAKES ---');
// A role of one's own that holds exactly [rights], and somebody who has it.
async function seedPerson(uid, rights) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,`companies/companyA/roles/only_${uid}`),{name:'Only',permissions:rights});
    await setDoc(doc(db,`companies/companyA/members/${uid}`),{uid,role:'staff',roleId:`only_${uid}`});
    await setDoc(doc(db,`users/${uid}`),{uid,email:`${uid}@a.com`,role:'staff',roleId:`only_${uid}`,companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
  });
}
const setUser = (uid, data) => env.withSecurityRulesDisabled(async (ctx) =>
  updateDoc(doc(ctx.firestore(),`users/${uid}`), data));
// The role on one's own record is the one the shop gave, when it is changed and
// when the record is made.
const remakeMyself = async (uid, roleId, role = 'staff') => {
  await assertSucceeds(deleteDoc(doc(as(uid),`users/${uid}`)));
  return setDoc(doc(as(uid),`users/${uid}`),{uid,email:`${uid}@a.com`,role,roleId,companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
};
await check('a helper cannot come back as owner by making their own record again', async () => {
  await seedPerson('sunita',{canViewProducts:true});
  await assertFails(remakeMyself('sunita','owner'));
  await assertFails(setDoc(doc(as('sunita'),'users/sunita'),{uid:'sunita',role:'staff',roleId:'manager',companyId:'companyA',permissions:{},companyMemberships:[]}));
  return assertFails(updateDoc(doc(as('sunita'),'companies/companyA'),{companyName:'Mine now'}));
});
await check('an own record says truly whose it is', async () => {
  await seedPerson('sunita',{canViewProducts:true});
  await deleteDoc(doc(as('sunita'),'users/sunita'));
  const made = (uid) => setDoc(doc(as('sunita'),'users/sunita'),{uid,email:'s@a.com',role:'staff',roleId:'only_sunita',companyId:'companyA',permissions:{},companyMemberships:[]});
  await assertFails(made('staffA'));
  return assertSucceeds(made('sunita'));
});
await check('with the role the shop gave them they can', async () => {
  await seedPerson('sunita',{canViewProducts:true});
  return assertSucceeds(remakeMyself('sunita','only_sunita'));
});

await check('whoever makes bills reads the prices the bill is made with', async () => {
  await seedPerson('biller',{canCreateInvoices:true});
  await seedPerson('quoter',{canManageQuotations:true});
  await assertSucceeds(getDocs(collection(as('biller'),'companies/companyA/priceLists')));
  await assertSucceeds(getDocs(collection(as('quoter'),'companies/companyA/priceLists')));
  return assertFails(updateDoc(doc(as('biller'),'companies/companyA/priceLists/d1'),{name:'cheap'}));
});
await check('whoever makes bills sees what is kept aside', async () => {
  await seedPerson('biller',{canCreateInvoices:true});
  await seedPerson('looker',{canViewProducts:true});
  await assertSucceeds(getDocs(collection(as('biller'),'companies/companyA/stockHolds')));
  return assertFails(getDocs(collection(as('looker'),'companies/companyA/stockHolds')));
});

const line = (uid, type) => ({type,quantity:2,productId:'p1',userId:uid});
await check('taking in an order needs no second right, and is no way to take stock out', async () => {
  await seedPerson('receiver',{canViewPurchaseOrders:true, canReceivePurchaseOrders:true});
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/purchaseOrders/po1'),{status:'sent',items:[]}));
  const db = as('receiver'), batch = writeBatch(db);
  batch.update(doc(db,'companies/companyA/products/p1'),{quantity:7,locationQuantities:{Main:7}});
  batch.update(doc(db,'companies/companyA/purchaseOrders/po1'),{status:'received'});
  batch.set(doc(db,'companies/companyA/transactions/t1'),line('receiver','stock_in'));
  await assertSucceeds(batch.commit());
  await assertFails(setDoc(doc(db,'companies/companyA/transactions/t2'),line('receiver','stock_out')));
  await assertFails(setDoc(doc(db,'companies/companyA/transactions/t3'),line('receiver','adjustment')));
  // Only what a delivery brought goes out again.
  return assertSucceeds(setDoc(doc(db,'companies/companyA/transactions/t4'),{...line('receiver','adjustment'),deliveryId:'goods_1'}));
});
await check('finishing a return needs no second right for the stock', async () => {
  await seedPerson('returner',{canViewReturns:true, canProcessReturns:true});
  const db = as('returner');
  for (const type of ['stock_in','stock_out','damage']) {
    await assertSucceeds(setDoc(doc(db,`companies/companyA/transactions/${type}`),line('returner',type)));
  }
  return assertFails(setDoc(doc(db,'companies/companyA/transactions/t2'),line('returner','transfer')));
});
for (const right of ['canDispatchTransferOrders','canReceiveTransferOrders']) {
  await check(`${right} moves the stock of a transfer, and nothing else`, async () => {
    await seedPerson('mover',{canViewTransferOrders:true, [right]:true});
    const db = as('mover'), batch = writeBatch(db);
    batch.update(doc(db,'companies/companyA/products/p1'),{locationQuantities:{Main:3,'In transit':2}});
    batch.update(doc(db,'companies/companyA/transferOrders/d1'),{status:'dispatched'});
    batch.set(doc(db,'companies/companyA/transactions/t1'),line('mover','transfer'));
    await assertSucceeds(batch.commit());
    return assertFails(setDoc(doc(db,'companies/companyA/transactions/t2'),line('mover','stock_in')));
  });
}

await check('each right that may move stock is enough alone, also the last in the list', async () => {
  const rights = ['canEditProducts','canStockIn','canStockOut','canDamage','canTransfer','canAdjustStock','canHoldStock',
    'canReleaseStock','canBulkStockIn','canBulkEdit','canImport','canConfirmSalesOrders','canDispatchSalesOrders',
    'canCancelSalesOrders','canReceivePurchaseOrders','canProcessReturns','canDispatchTransferOrders','canReceiveTransferOrders'];
  for (const right of rights) {
    await seedPerson('one',{canViewProducts:true, [right]:true});
    await assertSucceeds(updateDoc(doc(as('one'),'companies/companyA/products/p1'),{quantity:6}));
  }
  await seedPerson('one',{canViewProducts:true, canStockIn:false, canUseFastPos:true});
  return assertFails(updateDoc(doc(as('one'),'companies/companyA/products/p1'),{quantity:6}));
});
await check('what was set for one person decides over their role, either way', async () => {
  await seedPerson('one',{canStockIn:true});
  const set = (permissions, permissionsCompanyId = 'companyA') => setUser('one',{permissions,permissionsCompanyId});
  const move = () => updateDoc(doc(as('one'),'companies/companyA/products/p1'),{quantity:6});
  await set({canStockIn:false}); await assertFails(move());
  await set({canStockIn:false, canTransfer:true}); await assertSucceeds(move());
  await set({canExport:true}); await assertSucceeds(move());
  // Set by another shop: it says nothing here.
  await set({canStockIn:false},'companyB'); await assertSucceeds(move());
  await seedPerson('one',{canExport:true});
  await set({canStockIn:true},'companyB');
  return assertFails(move());
});

// Removing somebody also changes the shop's code, in the same step. The code is
// on the shop's own record, which every member may read.
function removeAndChangeCode(remover, uid, { code = 'NEWCD9', invite = '' } = {}) {
  const db = as(remover), batch = writeBatch(db);
  batch.delete(doc(db,`companies/companyA/members/${uid}`));
  batch.set(doc(db,`companies/companyA/removedMembers/${uid}`),{uid,removedBy:remover,removedAt:serverTimestamp()});
  batch.update(doc(db,`users/${uid}`),{companyId:'',companyName:'',role:'staff',roleId:'',permissions:{},companyMemberships:[]});
  batch.set(doc(db,`joinCodeIndex/${code}`),{companyId:'companyA',companyName:'A'});
  batch.update(doc(db,'companies/companyA'),{permanentJoinCode:code});
  batch.delete(doc(db,'joinCodeIndex/ABC123'));
  if (invite) {
    batch.delete(doc(db,`companies/companyA/invites/${invite}`));
    batch.delete(doc(db,`joinCodeIndex/${invite}`));
  }
  return batch.commit();
}
await check('removing somebody changes the code, and the old one lets nobody in', async () => {
  await seedRemoval();
  await assertSucceeds(removeAndChangeCode('ownerA','staffA',{invite:'PRE001'}));
  // The same person with another email, who still knows the old codes.
  await assertFails(rejoinA('x','ABC123'));
  await assertFails(rejoinA('x','PRE001'));
  return assertSucceeds(rejoinA('x','NEWCD9'));
});
await check('whoever may add people may change the code, and nothing else of the shop', async () => {
  await seedRemoval();
  await assertSucceeds(removeAndChangeCode('userMgrA','staffA'));
  return assertFails(updateDoc(doc(as('userMgrA'),'companies/companyA'),{permanentJoinCode:'NEWCD8',companyName:'Mine'}));
});
await check('a helper cannot change the code or take it out of the index', async () => {
  await assertFails(updateDoc(doc(as('staffA'),'companies/companyA'),{permanentJoinCode:'NEWCD8'}));
  return assertFails(deleteDoc(doc(as('staffA'),'joinCodeIndex/ABC123')));
});
await check('somebody who came in with a code can tell the shop so', async () => {
  await seedRemoval();
  await assertSucceeds(rejoinA('drifter','ABC123'));
  await assertSucceeds(updateDoc(doc(as('drifter'),'users/drifter'),
    {companyId:'companyA',companyName:'A',role:'staff',roleId:'staff',companyMemberships:[{companyId:'companyA',companyName:'A',role:'staff',roleId:'staff'}]}));
  return assertSucceeds(setDoc(doc(as('drifter'),'companies/companyA/notifications/joined_drifter'),{type:'memberJoined',title:'Drifter joined'}));
});

await check('whoever may add people sets what one person may do, never for themselves', async () => {
  await seedPerson('chief',{canManageUsers:true});
  await env.withSecurityRulesDisabled(async c =>
    setDoc(doc(c.firestore(),'companies/companyA/roles/p_chief'),{name:'Me',permissions:{canStockIn:true},isSystem:false}));
  const roles = 'companies/companyA/roles';
  const at = (id) => doc(as('chief'),`${roles}/${id}`);
  await assertSucceeds(setDoc(at('p_meena'),{name:'Meena',permissions:{canStockIn:true},isSystem:false}));
  await assertSucceeds(updateDoc(at('p_meena'),{'permissions.canStockOut':true}));
  await assertSucceeds(deleteDoc(at('p_meena')));
  await assertFails(updateDoc(at('p_chief'),{'permissions.canStockOut':true}));
  await assertFails(deleteDoc(at('p_chief')));
  await assertFails(setDoc(at('p_chief'),{name:'Me',permissions:{canStockOut:true},isSystem:false}));
  // A job belongs to many. That is for people who may change the jobs.
  await assertFails(updateDoc(at('only_chief'),{'permissions.canStockOut':true}));
  await assertFails(setDoc(at('job_counter'),{name:'Counter',permissions:{},isSystem:false}));
  // And somebody who may do neither sets nothing.
  await seedPerson('sunita',{canStockIn:true});
  return assertFails(setDoc(doc(as('sunita'),`${roles}/p_meena`),{name:'Meena',permissions:{},isSystem:false}));
});

const makeInvite = (code, role, roleId) => setDoc(doc(as('ownerA'),`companies/companyA/invites/${code}`),
  {code,companyId:'companyA',role,roleId,createdAt:serverTimestamp(),expiresAt:new Date(Date.now()+7*24*HOUR)});
// Coming in, and writing one's name on the invite, are one step.
const comeIn = (uid, code, role, roleId, {signs = uid} = {}) => {
  const db = as(uid), step = writeBatch(db);
  step.set(doc(db,`companies/companyA/members/${uid}`),{uid,role,roleId,joinCode:code});
  if (signs) step.update(doc(db,`companies/companyA/invites/${code}`),{usedBy:signs,usedAt:serverTimestamp()});
  return step.commit();
};
await check('an invite lets somebody in as what it says, and as nothing else', async () => {
  await seedRemoval();
  await assertSucceeds(makeInvite('ACCNT2','staff','job_accountant'));
  await assertFails(comeIn('x','ACCNT2','staff','job_counter'));
  await assertFails(comeIn('x','ACCNT2','manager','manager'));
  await assertFails(comeIn('x','ACCNT2','admin','admin'));
  await assertSucceeds(comeIn('x','ACCNT2','staff','job_accountant'));
  // One that names an admin lets nobody in as one.
  await assertSucceeds(makeInvite('CHIEF2','admin','admin'));
  await assertFails(comeIn('y','CHIEF2','admin','admin'));
  await assertFails(comeIn('y','CHIEF2','staff','admin'));
  // The shop's own code names nothing, so it is Staff.
  await assertFails(comeIn('z','ABC123','staff','job_accountant',{signs:''}));
  return assertSucceeds(comeIn('z','ABC123','staff','staff',{signs:''}));
});
await check('an invite that names a job is for that job, whatever app it is used in', async () => {
  await seedRemoval();
  await assertSucceeds(makeInvite('LOOKS2','viewer','viewer'));
  await assertFails(comeIn('x','LOOKS2','staff','staff',{signs:''}));
  await assertFails(comeIn('x','LOOKS2','staff','staff'));
  await assertSucceeds(comeIn('x','LOOKS2','viewer','viewer'));
  // From before jobs: it names none.
  await assertSucceeds(comeIn('y','PRE001','staff','staff',{signs:''}));
  return assertSucceeds(comeIn('z','ABC123','staff','staff',{signs:''}));
});
await check('an invite is for one person, and nobody else spoils it', async () => {
  await seedRemoval();
  await assertSucceeds(makeInvite('ACCNT2','staff','job_accountant'));
  // Not without one's name on it, nor with that of somebody else.
  await assertFails(comeIn('x','ACCNT2','staff','job_accountant',{signs:''}));
  await assertFails(comeIn('x','ACCNT2','staff','job_accountant',{signs:'other'}));
  // Whoever only has the code cannot use it up, nor change what it says.
  const on = (uid) => doc(as(uid),'companies/companyA/invites/ACCNT2');
  await assertFails(updateDoc(on('x'),{usedBy:'x',usedAt:serverTimestamp()}));
  await assertFails(updateDoc(on('x'),{roleId:'manager'}));
  await assertSucceeds(comeIn('x','ACCNT2','staff','job_accountant'));
  // It went from hand to hand.
  await assertFails(comeIn('y','ACCNT2','staff','job_accountant'));
  await assertFails(comeIn('y','ACCNT2','staff','staff',{signs:''}));
  await assertFails(updateDoc(on('x'),{usedBy:'y'}));
  // An app from before signs nothing. It comes in as Staff, as it always did.
  await assertSucceeds(makeInvite('OLDAPP','staff','staff'));
  return assertSucceeds(comeIn('y','OLDAPP','staff','staff',{signs:''}));
});
await check('what one person may do outlasts leaving: the shops code does not change it', async () => {
  await seedRemoval();
  const c = 'companies/companyA', db = as('sunita');
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(),`${c}/roles/p_sunita`),{name:'Sunita',permissions:{canViewProducts:true},personUid:'sunita'});
    await setDoc(doc(ctx.firestore(),`${c}/members/sunita`),{uid:'sunita',role:'staff',roleId:'p_sunita'});
    // Meena was given a key.
    await setDoc(doc(ctx.firestore(),`${c}/keys/meena`),{number:'KX7M2QPA',digits:'471902'});
  });
  await assertSucceeds(deleteDoc(doc(db,`${c}/members/sunita`)));
  await assertFails(comeIn('sunita','ABC123','staff','staff',{signs:''}));
  await assertFails(comeIn('meena','ABC123','staff','staff',{signs:''}));
  // The owner takes them back with an invite.
  await assertSucceeds(makeInvite('AGAIN2','staff','staff'));
  return assertSucceeds(comeIn('sunita','AGAIN2','staff','staff'));
});
await check('what an invite says is not for a helper to write', async () => {
  await seedRemoval();
  return assertFails(setDoc(doc(as('staffA'),'companies/companyA/invites/MYOWN2'),
    {code:'MYOWN2',companyId:'companyA',role:'manager',roleId:'manager',createdAt:serverTimestamp()}));
});

console.log('\n--- KEYS ---');
// KeyService.give in one batch: the account's own record, the member doc, a role
// only for them, the digits, and the tag with the names.
const NUMBER = 'KX7M2QPA';
function giveKey(owner, uid, { digits = '471902', number = NUMBER, role = 'staff', roleId = `p_${uid}`, companyId = 'companyA' } = {}) {
  const db = as(owner), batch = writeBatch(db), c = `companies/${companyId}`;
  if (roleId.startsWith('p_')) batch.set(doc(db,`${c}/roles/${roleId}`),{name:'Sunita',permissions:{canUseFastPos:true},isSystem:false,companyId,personUid:uid});
  batch.set(doc(db,`users/${uid}`),{uid,name:'Sunita',email:`${number.toLowerCase()}@key.test`,role,roleId,companyId,permissions:{},companyMemberships:[{companyId,role,roleId}]});
  batch.set(doc(db,`${c}/members/${uid}`),{uid,role,roleId,name:'Sunita'});
  batch.set(doc(db,`${c}/keys/${uid}`),{number,digits,name:'Sunita',givenBy:owner,givenAt:serverTimestamp()});
  batch.set(doc(db,`keyTags/${number}`),{companyId,shop:'A',name:'Sunita'});
  batch.set(doc(db,`${c}/auditLogs/key_${uid}`),{action:'key_added',userId:owner});
  return batch.commit();
}
await check('the owner gives a key in one step, and it opens the shop', async () => {
  await assertSucceeds(giveKey('ownerA','sunita'));
  await assertSucceeds(getDoc(doc(as('sunita'),'users/sunita')));
  await assertSucceeds(getDocs(collection(as('sunita'),'companies/companyA/products')));
  return assertFails(updateDoc(doc(as('sunita'),'companies/companyA/products/p1'),{sellingPrice:1}));
});
await check('whoever has the number reads the tag before signing in, nobody lists them', async () => {
  await giveKey('ownerA','sunita');
  const nobody = env.unauthenticatedContext().firestore();
  const tag = await assertSucceeds(getDoc(doc(nobody,`keyTags/${NUMBER}`)));
  if (tag.data().name !== 'Sunita') throw new Error('no name on the tag');
  if ('digits' in tag.data()) throw new Error('the digits hang on the key');
  await assertFails(getDocs(collection(nobody,'keyTags')));
  await assertFails(getDocs(collection(as('staffA'),'keyTags')));
  return assertFails(getDoc(doc(nobody,'companies/companyA/keys/sunita')));
});
await check('only the owner and a second owner read the digits', async () => {
  await seedRemoval();
  await giveKey('ownerA','sunita');
  await assertSucceeds(getDoc(doc(as('ownerA'),'companies/companyA/keys/sunita')));
  await assertSucceeds(getDoc(doc(as('adminA2'),'companies/companyA/keys/sunita')));
  for (const other of ['staffA','userMgrA','sunita','ownerB']) {
    await assertFails(getDoc(doc(as(other),'companies/companyA/keys/sunita')));
  }
});
await check('new digits are for the owner to make', async () => {
  await seedRemoval();
  await giveKey('ownerA','sunita');
  await assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/keys/sunita'),{digits:'208331',changedAt:serverTimestamp()}));
  await assertFails(updateDoc(doc(as('sunita'),'companies/companyA/keys/sunita'),{digits:'111111'}));
  return assertFails(updateDoc(doc(as('userMgrA'),'companies/companyA/keys/sunita'),{digits:'111111'}));
});
await check('a helper gives nobody a key, and no shop gives keys to another', async () => {
  await assertFails(giveKey('staffA','friend'));
  await assertFails(giveKey('ownerA','friend',{companyId:'companyB'}));
  return assertFails(setDoc(doc(as('ownerA'),'keyTags/KX7M2QPB'),{companyId:'companyB',shop:'B',name:'x'}));
});
await check('whoever may add people gives keys, but none for an admin', async () => {
  await seedRemoval();
  await assertSucceeds(giveKey('userMgrA','sunita',{roleId:'staff'}));
  return assertFails(giveKey('userMgrA','chief',{number:'KX7M2QPC',role:'admin',roleId:'admin'}));
});
await check('a tag holds two names and nothing else', async () => {
  await giveKey('ownerA','sunita');
  await assertFails(setDoc(doc(as('ownerA'),'keyTags/KX7M2QPB'),{companyId:'companyA',shop:'A',name:'x',digits:'471902'}));
  await assertFails(setDoc(doc(as('ownerA'),'keyTags/short'),{companyId:'companyA',shop:'A',name:'x'}));
  await assertSucceeds(updateDoc(doc(as('ownerA'),`keyTags/${NUMBER}`),{shop:'A and Sons'}));
  return assertFails(updateDoc(doc(as('staffA'),`keyTags/${NUMBER}`),{shop:'Mine'}));
});
await check('a key that is taken back opens nothing, and leaves nothing behind', async () => {
  await seedRemoval();
  await giveKey('ownerA','sunita');
  const db = as('ownerA'), batch = writeBatch(db);
  batch.delete(doc(db,'companies/companyA/members/sunita'));
  batch.set(doc(db,'companies/companyA/removedMembers/sunita'),{uid:'sunita',removedAt:serverTimestamp()});
  batch.delete(doc(db,'companies/companyA/keys/sunita'));
  batch.delete(doc(db,`keyTags/${NUMBER}`));
  batch.delete(doc(db,'users/sunita'));
  await assertSucceeds(batch.commit());
  await assertSucceeds(deleteDoc(doc(db,'companies/companyA/roles/p_sunita')));
  return assertFails(getDocs(collection(as('sunita'),'companies/companyA/products')));
});
await check('a helper with a key cannot give themself more', async () => {
  await giveKey('ownerA','sunita');
  await assertFails(updateDoc(doc(as('sunita'),'companies/companyA/roles/p_sunita'),{'permissions.canViewReports':true}));
  await assertFails(updateDoc(doc(as('sunita'),'users/sunita'),{roleId:'manager'}));
  return assertFails(updateDoc(doc(as('sunita'),'companies/companyA/members/sunita'),{roleId:'manager'}));
});

console.log('\n--- THE OWNER CANNOT BE REMOVED ---');
// The owner's user doc says role 'admin' like any other admin's, so the
// protection is keyed on the company's adminUid.
await check('another admin cannot remove the owner', async () => {
  await seedRemoval();
  return assertFails(removeFromA('adminA2','ownerA'));
});
await check('another admin cannot delete the owners member doc', async () => {
  await seedRemoval();
  return assertFails(deleteDoc(doc(as('adminA2'),'companies/companyA/members/ownerA')));
});
await check('another admin cannot detach the owner', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('adminA2'),'users/ownerA'),{companyId:'',companyName:'',companyMemberships:[]}));
});
await check('another admin cannot demote the owner', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('adminA2'),'users/ownerA'),{role:'staff',roleId:'staff'}));
});
await check('another admin cannot delete the owners user doc', async () => {
  await seedRemoval();
  return assertFails(deleteDoc(doc(as('adminA2'),'users/ownerA')));
});
await check('a canManageUsers holder cannot remove the owner', async () => {
  await seedRemoval();
  return assertFails(deleteDoc(doc(as('userMgrA'),'companies/companyA/members/ownerA')));
});
await check('no removal record can name the owner', async () => {
  await seedRemoval();
  return assertFails(setDoc(doc(as('adminA2'),'companies/companyA/removedMembers/ownerA'),
    {uid:'ownerA',removedAt:serverTimestamp()}));
});
await check('the owner still edits their own user doc', async () => {
  await seedRemoval();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'users/ownerA'),{name:'Me'}));
});
await check('the owner can still delete their own account', async () => {
  await seedRemoval();
  return assertSucceeds(deleteDoc(doc(as('ownerA'),'users/ownerA')));
});

console.log('\n--- ADMIN WRITES STAY IN THE WORKSPACE ---');
// The admin branch of `allow update` used to accept any content, and it
// matches an admin's own doc too. Every signup administers a workspace, so
// this was a takeover of any tenant whose id you could name.
await check('an admin cannot point their own doc at a workspace they do not belong to', async () => {
  await seedRemoval();
  await assertFails(updateDoc(doc(as('ownerA'),'users/ownerA'),{companyId:'companyB',companyName:'B'}));
  return assertFails(getDoc(doc(as('ownerA'),'companies/companyB/products/p9')));
});
await check('an admin cannot move a member into a workspace the member does not belong to', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('ownerA'),'users/staffA'),{companyId:'companyB',role:'admin'}));
});
await check('an admin still switches into a workspace they hold a member doc for', async () => {
  await seedRemoval();
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyB/members/ownerA'),{uid:'ownerA',role:'staff',roleId:'staff'}));
  return assertSucceeds(updateDoc(doc(as('ownerA'),'users/ownerA'),{companyId:'companyB',companyName:'B',role:'staff',roleId:'staff'}));
});
await check('whoever comes into a workspace comes as what it made them', async () => {
  const on = (by, uid) => doc(as(by),`users/${uid}`);
  const atB = { companyId:'companyB', companyName:'B' };
  const seedB = (uid, member) => env.withSecurityRulesDisabled((ctx) =>
    setDoc(doc(ctx.firestore(),`companies/companyB/members/${uid}`),{uid,...member}));
  // What one is at home stays there, also when it is not written again.
  await seedB('ownerA',{role:'viewer',roleId:'viewer'});
  await assertFails(updateDoc(on('ownerA','ownerA'),atB));
  await assertFails(updateDoc(on('ownerA','ownerA'),{...atB,role:'staff'}));
  await assertFails(updateDoc(on('ownerA','ownerA'),{...atB,role:'staff',roleId:'staff'}));
  await assertSucceeds(updateDoc(on('ownerA','ownerA'),{...atB,role:'viewer',roleId:'viewer'}));
  // Nor does an admin of one workspace say what somebody is in another.
  await seed();
  await seedB('staffA',{role:'staff',roleId:'staff'});
  await assertFails(updateDoc(on('ownerA','staffA'),{...atB,role:'admin',roleId:'admin'}));
  await assertFails(updateDoc(on('ownerA','staffA'),{...atB,role:'staff',roleId:'manager'}));
  await assertSucceeds(updateDoc(on('ownerA','staffA'),{...atB,role:'staff',roleId:'staff'}));
  // An admin there is one after coming back, too.
  await seed();
  await seedB('staffA',{role:'admin',roleId:'admin'});
  return assertSucceeds(updateDoc(on('staffA','staffA'),{...atB,role:'admin',roleId:'admin'}));
});
await check('creating another workspace works once its member doc exists', async () => {
  await seedRemoval();
  const db = as('staffA');
  await assertSucceeds(setDoc(doc(db,'companies/cExtra'),{companyName:'Extra',adminUid:'staffA',createdAt:new Date()}));
  await assertSucceeds(setDoc(doc(db,'companies/cExtra/members/staffA'),{uid:'staffA',role:'admin',roleId:'owner'}));
  return assertSucceeds(updateDoc(doc(db,'users/staffA'),
    {companyId:'cExtra',companyName:'Extra',role:'admin',roleId:'owner',companyMemberships:[{companyId:'companyA'},{companyId:'cExtra'}]}));
});
await check('a workspace-less account joins with a live code', async () => {
  await seedRemoval();
  await assertSucceeds(rejoinA('drifter','ABC123'));
  return assertSucceeds(updateDoc(doc(as('drifter'),'users/drifter'),
    {companyId:'companyA',companyName:'A',role:'staff',roleId:'staff',companyMemberships:[{companyId:'companyA',companyName:'A',role:'staff',roleId:'staff'}]}));
});

console.log('\n--- JOINING BY CODE ---');
// AuthService.joinCompany no longer reads the company doc (a newcomer may not),
// and relies on these instead.
await check('a newcomer cannot read the company doc', async () => {
  await seedRemoval();
  return assertFails(getDoc(doc(as('x'),'companies/companyA')));
});
await check('the shops own record is for whoever is in the shop', async () => {
  await seedRemoval();
  const shop = (uid) => getDoc(doc(as(uid),'companies/companyA'));
  // roamer has B open and is in A as well: the page with all shops shows both.
  await assertSucceeds(shop('roamer'));
  await assertSucceeds(shop('viewerA'));
  // What stands on ones own list of shops does not count.
  await setUser('ownerB',{companyMemberships:[{companyId:'companyB'},{companyId:'companyA'}]});
  await assertFails(shop('ownerB'));
  await assertSucceeds(setDoc(doc(as('x'),'users/x'),{uid:'x',email:'x@a.com',role:'staff',roleId:'',companyId:'',permissions:{},companyMemberships:[{companyId:'companyA'}]}));
  await assertFails(shop('x'));
  // The owner reads it with another shop open, also without a member doc.
  await setUser('ownerA',{companyId:'companyC'});
  await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(),'companies/companyA/members/ownerA')));
  return assertSucceeds(shop('ownerA'));
});
await check('a newcomer can look a code up in the index', async () => {
  await seedRemoval();
  return assertSucceeds(getDoc(doc(as('x'),'joinCodeIndex/PRE001')));
});
await check('a newcomer can read an invite by its code, to explain an expiry', async () => {
  await seedRemoval();
  return assertSucceeds(getDoc(doc(as('x'),'companies/companyA/invites/EXP001')));
});
await check('a newcomer can check for a member doc of their own before joining', async () => {
  await seedRemoval();
  return assertSucceeds(getDoc(doc(as('x'),'companies/companyA/members/x')));
});

console.log('\n--- LEAVING ---');
await check('a member can delete their own member doc to leave', async () => {
  await seedRemoval();
  return assertSucceeds(deleteDoc(doc(as('roamer'),'companies/companyA/members/roamer')));
});
await check('after leaving, they cannot switch back in', async () => {
  await seedRemoval();
  await deleteDoc(doc(as('roamer'),'companies/companyA/members/roamer'));
  return assertFails(updateDoc(doc(as('roamer'),'users/roamer'),{companyId:'companyA',companyName:'A'}));
});
await check('an owner who drops their member doc can re-create it as creator', async () => {
  await seedRemoval();
  await assertSucceeds(deleteDoc(doc(as('ownerA'),'companies/companyA/members/ownerA')));
  return assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/members/ownerA'),{uid:'ownerA',role:'admin',roleId:'owner'}));
});
await check('a member cannot delete another members doc', async () => {
  await seedRemoval();
  return assertFails(deleteDoc(doc(as('staffA'),'companies/companyA/members/roamer')));
});

console.log('\n--- ROLE CHANGES LIVE ON THE MEMBER DOC ---');
// AuthService.updateUserRoleAssignment writes the member doc first; switching
// back in takes the role from it.
await check('an admin changes a members role on their member doc', async () => {
  await seedRemoval();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/members/roamer'),{role:'admin',roleId:'admin'}));
});
await check('a member cannot change their own member doc role', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('staffA'),'companies/companyA/members/staffA'),{role:'admin',roleId:'admin'}));
});
await check('a promoted admin can switch back in as admin', async () => {
  await seedRemoval();
  await updateDoc(doc(as('ownerA'),'companies/companyA/members/roamer'),{role:'admin',roleId:'admin'});
  return assertSucceeds(updateDoc(doc(as('roamer'),'users/roamer'),{companyId:'companyA',companyName:'A',role:'admin',roleId:'admin'}));
});
await check('a member cannot switch in with a role the member doc does not record', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('roamer'),'users/roamer'),{companyId:'companyA',companyName:'A',role:'admin',roleId:'admin'}));
});
await check('a demoted admin cannot restore the old role on switching back', async () => {
  await seedRemoval();
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyA/members/roamer'),{uid:'roamer',role:'admin',roleId:'admin'}));
  await updateDoc(doc(as('ownerA'),'companies/companyA/members/roamer'),{role:'staff',roleId:'staff'});
  return assertFails(updateDoc(doc(as('roamer'),'users/roamer'),{companyId:'companyA',companyName:'A',role:'admin',roleId:'admin'}));
});

console.log('\n--- PER-USER OVERRIDES BELONG TO ONE WORKSPACE ---');
// Creating an invite needs canManageUsers, so it shows whether an override
// counted. roamer is a member of A and B and active in B.
const inviteIn = (uid, companyId) =>
  setDoc(doc(as(uid),`companies/${companyId}/invites/T${uid.slice(0,4).toUpperCase()}`),
    {code:'X',companyId,createdAt:serverTimestamp()});
await check('an override scoped to the workspace applies there', async () => {
  await seedRemoval();
  await setUser('staffA',{permissions:{canManageUsers:true},permissionsCompanyId:'companyA'});
  return assertSucceeds(inviteIn('staffA','companyA'));
});
await check('an override scoped to another workspace does not apply', async () => {
  await seedRemoval();
  await setUser('roamer',{permissions:{canManageUsers:true},permissionsCompanyId:'companyA'});
  return assertFails(inviteIn('roamer','companyB'));
});
await check('an unscoped override does not apply for an account in two workspaces', async () => {
  await seedRemoval();
  await setUser('roamer',{permissions:{canManageUsers:true}});
  return assertFails(inviteIn('roamer','companyB'));
});
await check('an unscoped override still applies for an account in one workspace', async () => {
  await seedRemoval();
  await setUser('staffA',{permissions:{canManageUsers:true}});
  return assertSucceeds(inviteIn('staffA','companyA'));
});
await check('an override switched off revokes what the role grants', async () => {
  await seedRemoval();
  await setUser('viewerA',{permissions:{canViewBoms:false},permissionsCompanyId:'companyA'});
  return assertFails(getDoc(doc(as('viewerA'),'companies/companyA/boms/d1')));
});
await check('the role still decides permissions without an override', async () => {
  await seedRemoval();
  return assertSucceeds(getDoc(doc(as('viewerA'),'companies/companyA/boms/d1')));
});
await check('an admin writes overrides scoped to their workspace', async () => {
  await seedRemoval();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'users/staffA'),
    {permissions:{canManageUsers:true},permissionsCompanyId:'companyA'}));
});
await check('an admin cannot scope overrides to another workspace', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('ownerA'),'users/staffA'),
    {permissions:{canManageUsers:true},permissionsCompanyId:'companyB'}));
});
await check('an admin cannot write unscoped overrides', async () => {
  await seedRemoval();
  return assertFails(updateDoc(doc(as('ownerA'),'users/staffA'),{permissions:{canManageUsers:true}}));
});
await check('a record made for somebody says which workspace their overrides are from', async () => {
  await seedRemoval();
  const made = (more) => setDoc(doc(as('ownerA'),'users/newbie'),{uid:'newbie',email:'n@a.com',role:'staff',roleId:'staff',companyId:'companyA',permissions:{canStockIn:true},companyMemberships:[{companyId:'companyA'}],...more});
  await assertFails(made({}));
  await assertFails(made({permissionsCompanyId:'companyB'}));
  await assertFails(made({companyId:'',permissionsCompanyId:''}));
  await assertSucceeds(made({permissionsCompanyId:'companyA'}));
  await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(),'users/newbie')));
  return assertSucceeds(made({permissions:{}}));
});
await check('an account cannot move its overrides to another workspace', async () => {
  await seedRemoval();
  await setUser('staffA',{permissions:{canManageUsers:true},permissionsCompanyId:'companyA'});
  return assertFails(updateDoc(doc(as('staffA'),'users/staffA'),{permissionsCompanyId:'companyB'}));
});
await check('an account may pin unscoped overrides to the workspace it is in', async () => {
  await seedRemoval();
  await setUser('staffA',{permissions:{canManageUsers:true}});
  return assertSucceeds(updateDoc(doc(as('staffA'),'users/staffA'),{permissionsCompanyId:'companyA'}));
});

console.log('\n--- DETACHED USERS & SUSPENDED WORKSPACE ---');
await check('a workspace-less user cannot read another workspace-less user', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'users/detached1'),{uid:'detached1',email:'d1@x.com',role:'staff',companyId:'',permissions:{}});
    await setDoc(doc(db,'users/detached2'),{uid:'detached2',email:'d2@x.com',role:'staff',companyId:'',permissions:{}});
  });
  return assertFails(getDoc(doc(as('detached1'),'users/detached2')));
});
for (const col of ['categories','batches','stockTakes','billingSequences','notifications','warehouseZones','invites','roles','feedback']) {
  await check(`suspended workspace rejects creating ${col}`, () =>
    assertFails(setDoc(doc(as('staffS'),`companies/companyS/${col}/new1`),{name:'blocked'})));
}

console.log('\n--- INVITE GET IS NOT A COMPANY-ID ORACLE ---');
await check('an outsider cannot read an invite by guessing companyId and inviteId', async () => {
  await seedRemoval();
  return assertFails(getDoc(doc(as('x'),'companies/companyA/invites/i1')));
});
await check('an outsider cannot read an indexed invite under the wrong company', async () => {
  await seedRemoval();
  return assertFails(getDoc(doc(as('x'),'companies/companyB/invites/PRE001')));
});
await check('a member can still read an invite in their own workspace', async () => {
  await seedRemoval();
  return assertSucceeds(getDoc(doc(as('staffA'),'companies/companyA/invites/i1')));
});
await check('a newcomer can read a missing invite doc for a permanent join code', async () => {
  await seedRemoval();
  // joinCompany always gets invites/{code} after the index lookup, including
  // when the code is the permanent one and no invite document exists.
  return assertSucceeds(getDoc(doc(as('x'),'companies/companyA/invites/ABC123')));
});

console.log('\n--- LEDGER SNAPSHOTS AND INVOICE DELETES ---');
async function seedLedger() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/biller'),{name:'Biller',permissions:{
      canViewInvoices:true, canCreateInvoices:true, canEditInvoices:true,
      canRecordPayments:true, canDeleteInvoices:true,
    }});
    await setDoc(doc(db,'users/billerA'),{uid:'billerA',email:'bill@a.com',role:'staff',roleId:'biller',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    await setDoc(doc(db,'companies/companyA/transactions/tSale'),{
      productId:'p1', productName:'Widget', type:'stock_out', quantity:2,
      location:'Main', reason:'INV-0001', userId:'staffA', userName:'Staff',
      date:new Date(), unitCostAtSale:12.5,
    });
    await setDoc(doc(db,'companies/companyA/invoices/draft1'),{
      invoiceType:'sales', invoiceNumber:'INV-DRAFT', status:'draft',
      customerId:'cust1', items:[{productId:'p1', quantity:1, unitPrice:100, unitCostAtSale:12.5}],
      subtotal:100, totalTax:18, grandTotal:118, cgstTotal:9, sgstTotal:9, igstTotal:0,
      amountPaid:0, amountDue:118, createdBy:'ownerA',
    });
    await setDoc(doc(db,'companies/companyA/invoices/sent1'),{
      invoiceType:'sales', invoiceNumber:'INV-0001', status:'sent',
      customerId:'cust1', items:[{productId:'p1', quantity:1, unitPrice:100, unitCostAtSale:12.5}],
      subtotal:100, totalTax:18, grandTotal:118, cgstTotal:9, sgstTotal:9, igstTotal:0,
      amountPaid:0, amountDue:118, createdBy:'ownerA', payments:[],
    });
    await setDoc(doc(db,'companies/companyA/billingSequences/default'),{
      nextInvoiceNumber:5, nextPurchaseNumber:3, nextCreditNoteNumber:1,
    });
  });
}

await check('an admin may correct a transaction location', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/transactions/tSale'),{location:'Back'}));
});
await check('an admin cannot rewrite unitCostAtSale on a ledger row', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/transactions/tSale'),{unitCostAtSale:1}));
});
await check('an admin cannot rewrite quantity on a ledger row', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/transactions/tSale'),{quantity:99}));
});
await check('ledger rows cannot be deleted', async () => {
  await seedLedger();
  return assertFails(deleteDoc(doc(as('ownerA'),'companies/companyA/transactions/tSale')));
});
await check('a draft invoice may still change amounts', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/draft1'),{grandTotal:120, amountDue:120}));
});
await check('marking a draft sent is allowed', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/draft1'),{status:'sent'}));
});
await check('an issued invoice cannot change grandTotal', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{grandTotal:1}));
});
await check('an issued invoice cannot rewrite unitCostAtSale on a line', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{
    items:[{productId:'p1', quantity:1, unitPrice:100, unitCostAtSale:1}],
  }));
});
await check('an issued invoice cannot change GST totals', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{cgstTotal:0, sgstTotal:0, totalTax:0}));
});
await check('recording a payment on an issued invoice is allowed', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('billerA'),'companies/companyA/invoices/sent1'),{
    payments:[{id:'pmt1', amount:118, method:'cash'}],
    amountPaid:118, amountDue:0, status:'paid',
  }));
});
await check('cancelling an issued invoice is allowed', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{status:'cancelled'}));
});
await check('a draft invoice may be deleted', async () => {
  await seedLedger();
  return assertSucceeds(deleteDoc(doc(as('ownerA'),'companies/companyA/invoices/draft1')));
});
await check('an issued invoice cannot be deleted', async () => {
  await seedLedger();
  return assertFails(deleteDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1')));
});
await check('a biller cannot delete an issued invoice either', async () => {
  await seedLedger();
  return assertFails(deleteDoc(doc(as('billerA'),'companies/companyA/invoices/sent1')));
});

console.log('\n--- BILLING SEQUENCE MONOTONICITY ---');
await check('creating the sequence document is allowed', async () => {
  await seedLedger();
  return assertSucceeds(setDoc(doc(as('billerA'),'companies/companyA/billingSequences/fresh'),{
    nextInvoiceNumber:1, nextPurchaseNumber:1,
  }));
});
await check('allocating the next invoice number advances by one', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('billerA'),'companies/companyA/billingSequences/default'),{
    nextInvoiceNumber:6, nextPurchaseNumber:3,
  }));
});
await check('allocating a credit note number from a missing counter starts at 2', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('billerA'),'companies/companyA/billingSequences/default'),{
    nextCreditNoteNumber:2,
  }));
});
await check('rewriting the same sequence numbers is allowed', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/billingSequences/default'),{
    nextInvoiceNumber:5, nextPurchaseNumber:3,
  }));
});
await check('a sequence cannot roll backward', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/billingSequences/default'),{
    nextInvoiceNumber:4,
  }));
});
await check('an invoice creator cannot skip the sequence forward', async () => {
  await seedLedger();
  return assertFails(updateDoc(doc(as('billerA'),'companies/companyA/billingSequences/default'),{
    nextInvoiceNumber:20,
  }));
});
await check('a settings admin may start a series at a migrated number', async () => {
  await seedLedger();
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/billingSequences/default'),{
    nextInvoiceNumber:100, nextPurchaseNumber:3,
  }));
});
await check('billing sequences cannot be deleted', async () => {
  await seedLedger();
  return assertFails(deleteDoc(doc(as('ownerA'),'companies/companyA/billingSequences/default')));
});

console.log('\n--- PLAN LIMITS ---');
async function seedPlanCompany(fields) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA'),{
      companyName:'A', adminUid:'ownerA', permanentJoinCode:'ABC123', ...fields,
    });
  });
}

await check('legacy company without counts can still create a product', () =>
  assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/products/pLegacy'),{name:'Legacy',quantity:1})));
await check('legacy company without counts can still create an invoice', () =>
  assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/invoices/iLegacy'),{invoiceNumber:'INV-L'})));
await check('legacy company without counts can still create a sales order', () =>
  assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/salesOrders/soLegacy'),{customerName:'Acme'})));
await check('legacy company without counts can still create a purchase order', () =>
  assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/purchaseOrders/poLegacy'),{vendorName:'Acme'})));

await check('starter at the product cap cannot create another product', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:250}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/products/pCap'),{name:'Over',quantity:1}));
});
await check('starter under the product cap can create a product', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:249}});
  const db = as('ownerA');
  const batch = writeBatch(db);
  batch.set(doc(db,'companies/companyA/products/pOk2'),{name:'Ok',quantity:1});
  batch.update(doc(db,'companies/companyA'),{counts:{products:250}});
  return assertSucceeds(batch.commit());
});
await check('a counted create that does not bump the counter is denied', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/products/pSkip'),{name:'Skip',quantity:1}));
});
await check('starter at the invoice cap cannot create another invoice', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{invoices:100}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/invoices/iCap'),{invoiceNumber:'INV-X'}));
});
await check('starter at the sales order cap cannot create another sales order', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{salesOrders:100}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/salesOrders/soCap'),{customerName:'Acme'}));
});
await check('starter at the purchase order cap cannot create another purchase order', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{purchaseOrders:100}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/purchaseOrders/poCap'),{vendorName:'Acme'}));
});
await check('a missing plan stays uncapped even with a high counter', async () => {
  await seedPlanCompany({counts:{products:9999}});
  const db = as('ownerA');
  const batch = writeBatch(db);
  batch.set(doc(db,'companies/companyA/products/pMax'),{name:'Max',quantity:1});
  batch.update(doc(db,'companies/companyA'),{counts:{products:10000}});
  return assertSucceeds(batch.commit());
});
await check('a per-company override is what the create is measured against', async () => {
  await seedPlanCompany({
    plan:{planId:'starter',status:'active',limitOverrides:{products:400}},
    counts:{products:250},
  });
  const db = as('ownerA');
  const batch = writeBatch(db);
  batch.set(doc(db,'companies/companyA/products/pHeadroom'),{name:'Room',quantity:1});
  batch.update(doc(db,'companies/companyA'),{counts:{products:251}});
  return assertSucceeds(batch.commit());
});
await check('a published catalog cap is enforced when the plan doc exists', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(),'plans/starter'),{label:'Starter',limits:{products:2}});
  });
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:2}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/products/pCat'),{name:'Cat',quantity:1}));
});
await check('a member may initialise a missing product counter', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}});
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:1}}));
});
await check('a member may increment a usage counter by one', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:11}}));
});
await check('a company admin cannot reset a usage counter to zero', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:0}}));
});
await check('a company admin cannot drop the counts map to bypass a cap', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:250}});
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{}}));
});
await check('a company admin still cannot change plan while touching counts', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{
    plan:{planId:'max',status:'active'}, counts:{products:11},
  }));
});

console.log('\n--- SECURITY AUDIT REGRESSIONS ---');
await check('a viewer cannot initialize or bump counts', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}});
  await assertFails(updateDoc(doc(as('viewerA'),'companies/companyA'),{counts:{products:1}}));
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  return assertFails(updateDoc(doc(as('viewerA'),'companies/companyA'),{counts:{products:11}}));
});
await check('a member cannot seed an absent product counter to a huge number', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}});
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:999999999}}));
});
await check('a member cannot bump a usage counter by more than one in a single write', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:12}}));
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:500}}));
});
await check('a member without delete permission cannot decrement counts', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/adder'),{name:'Adder',permissions:{canAddProducts:true}});
    await setDoc(doc(db,'users/adderA'),{uid:'adderA',email:'add@a.com',role:'staff',roleId:'adder',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
  });
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  await assertSucceeds(updateDoc(doc(as('adderA'),'companies/companyA'),{counts:{products:11}}));
  return assertFails(updateDoc(doc(as('adderA'),'companies/companyA'),{counts:{products:10}}));
});
await check('cannot decrement a usage counter by more than one', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:10}});
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:8}}));
});
await check('starter at the users cap blocks joining and admin member creation', async () => {
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{users:3}});
  await assertFails(setDoc(doc(as('joiner'),'companies/companyA/members/joiner'),{uid:'joiner',role:'staff',roleId:'staff',joinCode:'ABC123'}));
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/members/newStaff'),{uid:'newStaff',role:'staff',roleId:'staff'}));
});
await check('canManageUsers cannot escalate self or others to admin or owner', async () => {
  await seedRemoval();
  await assertFails(updateDoc(doc(as('userMgrA'),'users/userMgrA'),{role:'admin'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'users/userMgrA'),{roleId:'owner'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'users/userMgrA'),{permissions:{canManageRoles:true},permissionsCompanyId:'companyA'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'companies/companyA/members/userMgrA'),{role:'manager',roleId:'manager'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'users/staffA'),{role:'admin'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'users/staffA'),{role:'Admin'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'users/staffA'),{roleId:'owner'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'companies/companyA/members/staffA'),{role:'owner'}));
  await assertFails(updateDoc(doc(as('userMgrA'),'companies/companyA/members/staffA'),{roleId:'ADMIN'}));
  await assertFails(setDoc(doc(as('userMgrA'),'users/newAdm'),{uid:'newAdm',email:'na@a.com',role:'admin',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]}));
  await assertFails(setDoc(doc(as('userMgrA'),'companies/companyA/members/newAdm'),{uid:'newAdm',role:'staff',roleId:'admin'}));
  await assertSucceeds(updateDoc(doc(as('userMgrA'),'companies/companyA/members/staffA'),{role:'manager',roleId:'manager'}));
  return assertSucceeds(updateDoc(doc(as('userMgrA'),'users/staffA'),{role:'manager',roleId:'manager'}));
});
await check('issued invoice cannot revert to draft or change party name', async () => {
  await seedLedger();
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{status:'draft'}));
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{customerName:'Other'}));
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{vendorName:'Other'}));
});
await check('issued invoice compliance fields are write-once', async () => {
  await seedLedger();
  await assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{
    irn:'IRN-1', ackNumber:'ACK-1', signedQrCode:'QR-1',
  }));
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{signedQrCode:'QR-TAMPER'}));
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{signedQrCode:''}));
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{irn:'IRN-2'}));
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/invoices/sent1'),{ackNumber:'ACK-2'}));
});
await check('canRecordPayments-only user may record payment but not edit notes or compliance fields', async () => {
  await seedLedger();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/cashier'),{name:'Cashier',permissions:{canViewInvoices:true, canRecordPayments:true}});
    await setDoc(doc(db,'users/cashierA'),{uid:'cashierA',email:'cash@a.com',role:'staff',roleId:'cashier',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
  });
  await assertSucceeds(updateDoc(doc(as('cashierA'),'companies/companyA/invoices/sent1'),{
    payments:[{id:'p1', amount:50, method:'cash'}], amountPaid:50, amountDue:68, status:'partiallyPaid',
  }));
  await assertFails(updateDoc(doc(as('cashierA'),'companies/companyA/invoices/sent1'),{notes:'tampered'}));
  return assertFails(updateDoc(doc(as('cashierA'),'companies/companyA/invoices/sent1'),{signedQrCode:'QR-FAKE'}));
});
async function seedCreator() {
  await seedLedger();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/creator'),{name:'Creator',permissions:{canViewInvoices:true, canCreateInvoices:true}});
    await setDoc(doc(db,'users/creatorA'),{uid:'creatorA',email:'create@a.com',role:'staff',roleId:'creator',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    // As the app puts it down now: without a number.
    await setDoc(doc(db,'companies/companyA/invoices/draft2'),{
      invoiceType:'sales', invoiceNumber:'', status:'draft', customerId:'cust1',
      items:[{productId:'p1', quantity:1, unitPrice:100}], grandTotal:100,
      amountPaid:0, amountDue:0, createdBy:'ownerA', createdAt:new Date(2026,11,25),
    });
  });
}
const paper = (uid, id) => doc(as(uid),`companies/companyA/invoices/${id}`);
await check('whoever makes bills may go on with an unfinished one, and nothing turns back into one', async () => {
  await seedCreator();
  await assertSucceeds(updateDoc(paper('creatorA','draft2'),{grandTotal:250, items:[{productId:'p1', quantity:2}]}));
  // An app from before: its draft has a number, and only the state changes.
  await assertSucceeds(updateDoc(paper('creatorA','draft1'),{
    status:'sent', stockDeducted:true, updatedAt:new Date(),
  }));
  await assertFails(updateDoc(paper('creatorA','draft1'),{grandTotal:1}));
  await assertFails(updateDoc(paper('creatorA','sent1'),{status:'draft'}));
  await assertFails(updateDoc(paper('creatorA','sent1'),{grandTotal:1}));
  return assertFails(updateDoc(paper('creatorA','sent1'),{status:'cancelled'}));
});
await check('an unfinished bill keeps who began it, its kind and its number', async () => {
  await seedCreator();
  await assertFails(updateDoc(paper('creatorA','draft2'),{createdBy:'creatorA'}));
  await assertFails(updateDoc(paper('creatorA','draft2'),{createdAt:new Date()}));
  await assertFails(updateDoc(paper('creatorA','draft2'),{invoiceType:'purchase'}));
  await assertFails(updateDoc(paper('creatorA','draft2'),{status:'cancelled', invoiceNumber:'INV-0009'}));
  await assertFails(updateDoc(paper('creatorA','draft1'),{invoiceNumber:'INV-0001'}));
  return assertFails(deleteDoc(paper('creatorA','draft2')));
});
await check('nothing becomes a bill without a number, whoever tries', async () => {
  await seedCreator();
  await assertFails(updateDoc(paper('creatorA','draft2'),{status:'sent'}));
  await assertFails(updateDoc(paper('billerA','draft2'),{status:'sent'}));
  await assertFails(updateDoc(paper('ownerA','draft2'),{status:'sent'}));
  return assertSucceeds(updateDoc(paper('creatorA','draft2'),{status:'sent', invoiceNumber:'INV-0005', amountDue:100}));
});
await check('a number is a word with something in it', async () => {
  await seedCreator();
  for (const invoiceNumber of [null, 0, false, []]) {
    await assertFails(updateDoc(paper('ownerA','draft2'),{status:'sent', invoiceNumber}));
  }
});
await check('an unfinished bill without a number can still be called off', async () => {
  await seedCreator();
  await assertFails(updateDoc(paper('creatorA','draft2'),{status:'cancelled'}));
  return assertSucceeds(updateDoc(paper('billerA','draft2'),{status:'cancelled'}));
});
await check('money that stands on an unfinished bill stays on it', async () => {
  await seedCreator();
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'companies/companyA/invoices/draft2'),{
    amountPaid:60, payments:[{id:'p1', amount:60, method:'cash'}],
  }));
  await assertFails(updateDoc(paper('creatorA','draft2'),{amountPaid:0, payments:[]}));
  await assertFails(updateDoc(paper('creatorA','draft2'),{amountPaid:0, payments:[], status:'sent', invoiceNumber:'INV-0005'}));
  return assertSucceeds(updateDoc(paper('creatorA','draft2'),{grandTotal:250}));
});
await check('who only takes payments does not go on with an unfinished bill', async () => {
  await seedCreator();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/cashier'),{name:'Cashier',permissions:{canViewInvoices:true, canRecordPayments:true}});
    await setDoc(doc(db,'users/cashierA'),{uid:'cashierA',email:'cash@a.com',role:'staff',roleId:'cashier',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
  });
  return assertFails(updateDoc(paper('cashierA','draft2'),{grandTotal:1}));
});
await check('billingSequences rejects poisoned create and float or extra-key update', async () => {
  await seedLedger();
  await assertFails(setDoc(doc(as('billerA'),'companies/companyA/billingSequences/badNeg'),{nextInvoiceNumber:-1}));
  await assertFails(setDoc(doc(as('billerA'),'companies/companyA/billingSequences/badZero'),{nextInvoiceNumber:0}));
  await assertFails(setDoc(doc(as('billerA'),'companies/companyA/billingSequences/badFloat'),{nextInvoiceNumber:1.5}));
  await assertFails(setDoc(doc(as('billerA'),'companies/companyA/billingSequences/badExtra'),{nextInvoiceNumber:1, junk:true}));
  await assertFails(setDoc(doc(as('billerA'),'companies/companyA/billingSequences/bad$id'),{nextInvoiceNumber:1}));
  await assertFails(updateDoc(doc(as('billerA'),'companies/companyA/billingSequences/default'),{nextInvoiceNumber:5.5}));
  await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/billingSequences/default'),{nextInvoiceNumber:5.5}));
  return assertFails(updateDoc(doc(as('billerA'),'companies/companyA/billingSequences/default'),{nextInvoiceNumber:6, junk:true}));
});
await check('suspended workspace rejects creating auditLogs and priceHistory', async () => {
  await assertFails(setDoc(doc(as('staffS'),'companies/companyS/auditLogs/a1'),{userId:'staffS',action:'x'}));
  return assertFails(setDoc(doc(as('staffS'),'companies/companyS/priceHistory/h1'),{changedBy:'staffS',oldPrice:1,newPrice:2}));
});

// --- Parcels between two places --------------------------------------------
// ParcelService sends, opens and calls back a parcel in one transaction each,
// so every document in it must be allowed for the person who stands beside it.
async function seedParcel(permissions, { lines = 1, status = 'dispatched' } = {}) {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore(), c = 'companies/companyA';
    await setDoc(doc(db,`${c}/roles/staff`),{name:'Staff',permissions});
    await setDoc(doc(db,`${c}/transferOrders/parcel`),{status,fromLocation:'Godown',toLocation:'Shop'});
    for (let i = 0; i < lines; i++) {
      await setDoc(doc(db,`${c}/products/line${i}`),{name:`P${i}`,quantity:5,locationQuantities:{Godown:2,'In transit':3}});
    }
  });
}
function parcelStep(uid, id, status, { lines = 1 } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const parcel = await txn.get(doc(db,`${c}/transferOrders/${id}`));
    const refs = Array.from({ length: lines }, (_, i) => doc(db,`${c}/products/line${i}`));
    await Promise.all(refs.map((r) => txn.get(r)));
    if (parcel.exists()) txn.update(parcel.ref,{status}); else txn.set(parcel.ref,{status});
    refs.forEach((r, i) => {
      txn.update(r,{quantity:5,locationQuantities:{Godown:2,Shop:3},updatedAt:new Date()});
      txn.set(doc(db,`${c}/transactions/${id}_${status}_${i}`),{type:'transfer',quantity:3,userId:uid});
    });
    txn.set(doc(db,`${c}/auditLogs/${id}_${status}`),{action:'transfer_receive',userId:uid});
  });
}
await check('default Staff sends a parcel, sees it, and opens it', async () => {
  await seedParcel({ canStockIn:true, canStockOut:true, canTransfer:true });
  await assertSucceeds(parcelStep('staffA','new1','dispatched'));
  await assertSucceeds(getDoc(doc(as('staffA'),'companies/companyA/transferOrders/new1')));
  return assertSucceeds(parcelStep('staffA','new1','received'));
});
await check('a helper who may only receive opens a parcel, and cannot make one', async () => {
  // The button was there, and the server refused it: moving the goods needs the
  // products and the history too.
  await seedParcel({ canReceiveTransferOrders:true });
  await assertSucceeds(getDoc(doc(as('staffA'),'companies/companyA/transferOrders/parcel')));
  await assertSucceeds(parcelStep('staffA','parcel','received'));
  return assertFails(parcelStep('staffA','new2','dispatched'));
});
await check('a helper who may only dispatch sends what is packed', async () => {
  await seedParcel({ canViewTransferOrders:true, canDispatchTransferOrders:true }, { status:'draft' });
  await assertSucceeds(parcelStep('staffA','parcel','dispatched'));
  return assertFails(parcelStep('staffA','new3','dispatched'));
});
await check('without a right to move goods nobody touches a parcel', async () => {
  await seedParcel({ canViewProducts:true, canViewTransferOrders:true });
  await assertFails(parcelStep('staffA','parcel','received'));
  await assertFails(parcelStep('staffA','new4','dispatched'));
  return assertFails(deleteDoc(doc(as('staffA'),'companies/companyA/transferOrders/parcel')));
});
await check('a parcel says who packed it, who sent it and where', async () => {
  await seedParcel({ canTransfer:true }, { status:'draft' });
  const parcel = (uid) => doc(as(uid),'companies/companyA/transferOrders/parcel');
  const sent = {status:'dispatched',dispatchedBy:'staffA',dispatchedByName:'S',toLocation:'Shop 2',lines:[{productId:'line0',quantity:3,dispatchedQuantity:3}]};
  await assertFails(updateDoc(parcel('staffA'),{...sent,createdBy:'staffA'}));
  await assertSucceeds(updateDoc(parcel('staffA'),sent));
  for (const other of [{dispatchedBy:'ownerA'},{dispatchedByName:'O'},{toLocation:'Shop'},{fromLocation:'Shop'}]) {
    await assertFails(updateDoc(parcel('staffA'),other));
  }
  for (const no of [{openings:'x'},{lines:5}]) {
    await assertFails(updateDoc(parcel('staffA'),no));
    await assertFails(setDoc(doc(as('staffA'),'companies/companyA/transferOrders/new9'),{status:'draft',...no}));
  }
  const came = {status:'received',receivedBy:'staffA',openings:[{id:'o1',by:'staffA',came:{0:3}}]};
  await assertSucceeds(updateDoc(parcel('staffA'),came));
  // It was not opened after all.
  await assertSucceeds(updateDoc(parcel('staffA'),{status:'dispatched',receivedBy:'',openings:[]}));
  // The place has a new name.
  await seedPerson('chief',{canTransfer:true,canManageCompanySettings:true});
  return assertSucceeds(updateDoc(parcel('chief'),{toLocation:'Big shop',updatedAt:new Date()}));
});
await check('the biggest parcel stays inside the rules limits', async () => {
  // The role whose right comes last in the rules, so most of them are read.
  await seedParcel({ canReceiveTransferOrders:true }, { lines: 200 });
  return assertSucceeds(parcelStep('staffA','parcel','received',{ lines: 200 }));
});

// --- Fast POS: the single-step counter sale -------------------------------
// CounterSaleService writes a whole sale in one transaction, so every document
// in it must be allowed for the person at the till. These mirror its writes.
const STAFF_ROLE = {
  canViewDashboard:true, canViewProducts:true, canStockIn:true, canStockOut:true,
  canDamage:true, canTransfer:true, canHoldStock:true, canViewPurchaseOrders:true,
  canViewSalesOrders:true, canViewStockHolds:true, canViewReturns:true,
  canViewCustomers:true, canViewVendors:true, canViewExpiryAlerts:true,
  canViewInvoices:true, canCreateInvoices:true, canRecordPayments:true,
  canUseFastPos:true, canExport:true,
};
async function seedCounter(lines = 1) {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA'),{counts:{invoices:6}},{merge:true});
    await setDoc(doc(db,'companies/companyA/roles/staff'),{name:'Staff',permissions:STAFF_ROLE});
    await setDoc(doc(db,'companies/companyA/billingSequences/default'),{nextInvoiceNumber:7,nextPurchaseNumber:1});
    for (let i = 0; i < lines; i++) {
      await setDoc(doc(db,`companies/companyA/products/line${i}`),{name:`P${i}`,quantity:5,locationQuantities:{Main:5}});
    }
  });
}
function counterSale(uid, saleId, { lines = 1, order = false } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const marker = await txn.get(doc(db,`${c}/auditLogs/sale_${saleId}`));
    if (marker.exists()) return 'already saved';
    const seq = await txn.get(doc(db,`${c}/billingSequences/default`));
    const next = seq.data().nextInvoiceNumber;
    const refs = Array.from({ length: lines }, (_, i) => doc(db,`${c}/products/line${i}`));
    await Promise.all(refs.map((r) => txn.get(r)));
    txn.set(seq.ref,{nextInvoiceNumber:next+1,nextPurchaseNumber:1,updatedAt:serverTimestamp()},{merge:true});
    txn.set(doc(db,`${c}/invoices/${saleId}`),{status:'paid',invoiceNumber:`INV-${next}`,grandTotal:100,createdBy:uid});
    if (order) txn.set(doc(db,`${c}/salesOrders/${saleId}`),{status:'dispatched'});
    refs.forEach((r, i) => {
      txn.update(r,{quantity:4,locationQuantities:{Main:4},updatedAt:new Date()});
      txn.set(doc(db,`${c}/transactions/${saleId}_${i}`),{type:'stock_out',quantity:1,userId:uid});
    });
    txn.update(doc(db,c), order ? {'counts.invoices':increment(1),'counts.salesOrders':increment(1)} : {'counts.invoices':increment(1)});
    txn.set(marker.ref,{action:'counter_sale',userId:uid});
    return 'saved';
  });
}
await check('default Staff completes a counter sale in one transaction', async () => {
  await seedCounter();
  return assertSucceeds(counterSale('staffA','s1'));
});
// CounterSaleService.post with a draft: the same step as a sale, on a bill that
// is there and was counted already.
function finishDraft(uid, id, { lines = 1 } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const marker = await txn.get(doc(db,`${c}/auditLogs/sale_${id}`));
    const bill = await txn.get(doc(db,`${c}/invoices/${id}`));
    if (marker.exists() || bill.data().status !== 'draft') return 'already saved';
    const seq = await txn.get(doc(db,`${c}/billingSequences/default`));
    const next = seq.data().nextInvoiceNumber;
    const refs = Array.from({ length: lines }, (_, i) => doc(db,`${c}/products/line${i}`));
    await Promise.all(refs.map((r) => txn.get(r)));
    txn.set(seq.ref,{nextInvoiceNumber:next+1,nextPurchaseNumber:1,updatedAt:serverTimestamp()},{merge:true});
    txn.set(bill.ref,{...bill.data(),status:'partiallyPaid',invoiceNumber:`INV-${next}`,grandTotal:300,amountPaid:100,amountDue:200,
      payments:[{id:'pay-1',amount:100,method:'cash'}],stockDeducted:true,updatedAt:new Date()});
    refs.forEach((r, i) => {
      txn.update(r,{quantity:4,locationQuantities:{Main:4},updatedAt:new Date()});
      txn.set(doc(db,`${c}/transactions/${id}_${i}`),{type:'stock_out',quantity:1,userId:uid});
    });
    txn.set(marker.ref,{action:'bill_made',userId:uid});
    return 'saved';
  });
}
await check('default Staff finishes a bill the owner began, in one transaction and once', async () => {
  await seedCounter(60);
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/invoices/begun'),{
    invoiceType:'sales', invoiceNumber:'', status:'draft', grandTotal:100, createdBy:'ownerA', createdAt:new Date(2026,11,25),
  }));
  await assertSucceeds(finishDraft('staffA','begun',{ lines: 60 }));
  if (await finishDraft('staffA','begun',{ lines: 60 }) !== 'already saved') throw new Error('finished twice');
});
await check('default Staff cannot attach a sales order to it', async () => {
  await seedCounter();
  return assertFails(counterSale('staffA','s1',{order:true}));
});
await check('the owner can attach a sales order to it', async () => {
  await seedCounter();
  return assertSucceeds(counterSale('ownerA','s1',{order:true}));
});
await check('a 100-line counter sale stays inside the rules limits', async () => {
  await seedCounter(100);
  return assertSucceeds(counterSale('staffA','s1',{lines:100}));
});
await check('the sale record cannot be rewritten, so a bill posts once', async () => {
  await seedCounter();
  await assertSucceeds(counterSale('staffA','s1'));
  if (await counterSale('staffA','s1') !== 'already saved') throw new Error('posted twice');
  return assertFails(setDoc(doc(as('staffA'),'companies/companyA/auditLogs/sale_s1'),{action:'counter_sale',userId:'staffA'}));
});
await check('a role that cannot take stock out cannot sell', async () => {
  await seedCounter();
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/roles/staff'),{name:'Staff',permissions:{canUseFastPos:true,canCreateInvoices:true}}));
  return assertFails(counterSale('staffA','s1'));
});

// The refund side: a credit note, the balance of the bill it is for, the stock
// going back and the drawer's money, again in one transaction.
function counterRefund(uid, refundId, { order = false } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const marker = await txn.get(doc(db,`${c}/auditLogs/refund_${refundId}`));
    if (marker.exists()) return 'already saved';
    await txn.get(doc(db,`${c}/invoices/s1`));
    const seq = await txn.get(doc(db,`${c}/billingSequences/default`));
    await txn.get(doc(db,`${c}/products/line0`));
    txn.update(seq.ref,{nextCreditNoteNumber:(seq.data().nextCreditNoteNumber ?? 1)+1,updatedAt:serverTimestamp()});
    txn.set(doc(db,`${c}/invoices/${refundId}`),{invoiceType:'creditNote',status:'sent',invoiceNumber:'CN-0001',grandTotal:100,linkedSalesOrderId:'s1',createdBy:uid});
    txn.update(doc(db,`${c}/invoices/s1`),{creditedAmount:100,amountDue:0,status:'paid',linkedCreditNoteId:refundId,updatedAt:new Date()});
    txn.set(doc(db,`${c}/transactions/${refundId}_0`),{type:'stock_in',quantity:1,userId:uid});
    txn.update(doc(db,`${c}/products/line0`),{quantity:5,locationQuantities:{Main:5},updatedAt:new Date()});
    if (order) txn.update(doc(db,`${c}/salesOrders/s1`),{items:[]});
    txn.update(doc(db,c),{'counts.invoices':increment(1)});
    txn.set(marker.ref,{action:'counter_refund',userId:uid});
    return 'saved';
  });
}
await check('the owner refunds a paid bill, order included', async () => {
  await seedCounter();
  await assertSucceeds(counterSale('ownerA','s1',{order:true}));
  return assertSucceeds(counterRefund('ownerA','r1',{order:true}));
});
await check('a cashier allowed to process returns can refund a paid bill', async () => {
  await seedCounter();
  await assertSucceeds(counterSale('staffA','s1'));
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/roles/staff'),{name:'Staff',permissions:{...STAFF_ROLE,canProcessReturns:true}}));
  return assertSucceeds(counterRefund('staffA','r1'));
});

console.log('\n--- THE LISTS PRODUCTS ARE WRITTEN DOWN WITH ---');
// Somebody who may add products chooses the maker and the size from two lists
// in the shop's document, and may add a name to them. Nothing else in there.
async function seedNames(settings = {companies:['Tata','Parle'],sizes:['S'],locations:['Shop'],mainPlace:'Shop'}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/writer'),{name:'Writer',permissions:{canAddProducts:true}});
    await updateDoc(doc(db,'companies/companyA'),{settings});
    await updateDoc(doc(db,'users/staffA'),{roleId:'writer'});
  });
}
const names = (uid, fields) => updateDoc(doc(as(uid),'companies/companyA'), fields);
await check('who may add products adds a maker and a size', async () => {
  await seedNames();
  await assertSucceeds(names('staffA',{'settings.companies':arrayUnion('Amul')}));
  return assertSucceeds(names('staffA',{'settings.companies':arrayUnion('Dabur','ITC'),'settings.sizes':arrayUnion('M')}));
});
await check('also in a shop that has no such list yet', async () => {
  await seedNames({pricingEnabled:true});
  return assertSucceeds(names('staffA',{'settings.companies':arrayUnion('Amul')}));
});
await check('but takes none off the list, and renames none', async () => {
  await seedNames();
  await assertFails(names('staffA',{'settings.companies':arrayRemove('Tata')}));
  await assertFails(names('staffA',{'settings.companies':['Parle','TATA']}));
  return assertFails(names('staffA',{'settings.companies':[]}));
});
await check('and adds no place and touches no other setting', async () => {
  await seedNames();
  await assertFails(names('staffA',{'settings.locations':arrayUnion('Godown')}));
  await assertFails(names('staffA',{'settings.mainPlace':'Godown'}));
  await assertFails(names('staffA',{'settings.companies':arrayUnion('Amul'),'settings.pricingEnabled':false}));
  await assertFails(names('staffA',{'settings.companies':arrayUnion('Amul'),companyName:'Mine'}));
  return assertFails(names('staffA',{settings:{companies:['Tata','Parle','Amul']}}));
});
await check('a list is a list, and does not grow without end', async () => {
  await seedNames();
  await assertFails(names('staffA',{'settings.companies':'Tata'}));
  return assertFails(names('staffA',{'settings.companies':arrayUnion(...Array.from({length:501},(_,i)=>`x${i}`))}));
});
await check('somebody without products adds nothing', async () => {
  await seedNames();
  return assertFails(names('plainA',{'settings.companies':arrayUnion('Amul')}));
});
await check('nor does somebody of another shop', async () => {
  await seedNames();
  return assertFails(names('ownerB',{'settings.companies':arrayUnion('Amul')}));
});

console.log('\n--- ONE RIGHT IS ENOUGH, WHEREVER IT STANDS ---');
// A request may use 1,000 expressions. In a row of sixteen hasPermission() calls
// whoever held only one of the later rights was refused.
const STOCK_RIGHTS = ['canStockIn','canStockOut','canDamage','canTransfer','canAdjustStock','canBulkStockIn','canHoldStock','canReleaseStock','canConfirmSalesOrders','canDispatchSalesOrders','canCancelSalesOrders','canImport'];
const PRODUCT_RIGHTS = [...STOCK_RIGHTS,'canEditProducts','canBulkEdit','canReceivePurchaseOrders','canProcessReturns'];
async function only(right, off=[]) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/one'),{name:'One',permissions:{...Object.fromEntries([...PRODUCT_RIGHTS,'canViewProducts'].map(r=>[r,false])),...(right&&{[right]:true})}});
    await setDoc(doc(db,'users/oneA'),{uid:'oneA',email:'1@a.com',role:'staff',roleId:'one',companyId:'companyA',permissions:Object.fromEntries(off.map(r=>[r,false])),companyMemberships:[{companyId:'companyA'}]});
  });
}
const touchProduct = () => updateDoc(doc(as('oneA'),'companies/companyA/products/p1'),{quantity:4});
const noteChange = () => setDoc(doc(as('oneA'),'companies/companyA/transactions/t1'),{userId:'oneA',type:'stock_in'});
for (const right of PRODUCT_RIGHTS) {
  await check(`${right} alone may change a product`, async () => { await only(right); return assertSucceeds(touchProduct()); });
}
for (const right of STOCK_RIGHTS) {
  await check(`${right} alone may write a stock change`, async () => { await only(right); return assertSucceeds(noteChange()); });
}
await check('none of these rights may do neither', async () => {
  await only(null);
  await assertFails(touchProduct());
  return assertFails(noteChange());
});
await check('a right the role has and the person lost does not count', async () => {
  await only('canStockIn',['canStockIn']);
  await assertFails(touchProduct());
  return assertFails(noteChange());
});
await check('a right only the person has counts', async () => {
  await only(null);
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'users/oneA'),{permissions:{canProcessReturns:true}}));
  return assertSucceeds(touchProduct());
});

console.log('\n--- LISTS THAT ARE BROUGHT ---');
// 'bringerA' may bring lists and nothing else. 'managerA' has what the app gives
// a manager that touches this.
async function seedLists({counts={products:0}, plan}={}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/bringer'),{name:'Bringer',permissions:{canViewProducts:true,canImport:true}});
    await setDoc(doc(db,'companies/companyA/roles/manager'),{name:'Manager',permissions:{
      canViewProducts:true,canImport:true,canAddProducts:true,canEditProducts:true,canManageCategories:true,canStockIn:true}});
    for (const [uid,roleId] of [['bringerA','bringer'],['managerA','manager']]) {
      await setDoc(doc(db,`users/${uid}`),{uid,email:`${uid}@a.com`,role:'staff',roleId,companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    }
    await setDoc(doc(db,'companies/companyA'),{companyName:'A',adminUid:'ownerA',...(counts&&{counts}),...(plan&&{plan})});
    await setDoc(doc(db,'companies/companyA/products/known'),{name:'Known',quantity:5,sellingPrice:36,createdAt:new Date(1),updatedAt:new Date(1)});
  });
}
const listPath = 'companies/companyA/imports/l1';
async function begin(uid, parts=1) {
  const db = as(uid);
  const batch = writeBatch(db);
  for (let i=0;i<parts;i++) batch.set(doc(db,`${listPath}/parts/${i}`),{by:uid,count:120,lines:'[]'});
  batch.set(doc(db,listPath),{title:'Stock.xlsx',by:uid,at:new Date(),count:120*parts,parts,done:0,doneCount:0,back:0,stayed:0,mark:'m'});
  return batch.commit();
}
// The whole of one part, as the app writes it.
function bring(uid, {part=0, made=120, says=made, jump=made, step=true, withKnown=true}={}) {
  const db = as(uid); const c='companies/companyA'; const now=new Date();
  return runTransaction(db, async (txn) => {
    await txn.get(doc(db,`${listPath}/parts/${part}`));
    if (withKnown) await txn.get(doc(db,`${c}/products/known`));
    for (let i=0;i<made;i++) {
      txn.set(doc(db,`${c}/products/n${part}_${i}`),{name:`New ${i}`,quantity:2,locationQuantities:{Shop:2},costPrice:3,listId:'l1',createdAt:now,updatedAt:now});
      txn.set(doc(collection(db,`${c}/transactions`)),{type:'stock_in',productId:`n${part}_${i}`,quantity:2,userId:uid});
    }
    if (withKnown) {
      txn.update(doc(db,`${c}/products/known`),{quantity:7,sellingPrice:38,updatedAt:now});
      txn.set(doc(collection(db,`${c}/priceHistory`)),{productId:'known',field:'sellingPrice',changedBy:uid});
    }
    if (jump) txn.set(doc(db,c),{counts:{products:increment(jump)},...(step&&{listStep:{list:'l1',part:`${part}`}})},{merge:true});
    txn.update(doc(db,`${listPath}/parts/${part}`),{done:now,was:'{}',made:says,changed:1,same:0,gone:0});
    txn.update(doc(db,listPath),{done:increment(1),doneCount:increment(120)});
  });
}
function takeBack(uid, {part=0, ids=[], by=ids.length, step=true}={}) {
  const db = as(uid); const c='companies/companyA'; const now=new Date();
  return runTransaction(db, async (txn) => {
    await txn.get(doc(db,`${listPath}/parts/${part}`));
    for (const id of ids) {
      txn.delete(doc(db,`${c}/products/${id}`));
      txn.set(doc(collection(db,`${c}/transactions`)),{type:'adjustment',productId:id,quantity:2,quantityDelta:-2,userId:uid});
    }
    if (by) txn.set(doc(db,c),{counts:{products:increment(-by)},...(step&&{listStep:{list:'l1',part:`${part}`}})},{merge:true});
    txn.update(doc(db,`${listPath}/parts/${part}`),{back:now});
    txn.update(doc(db,listPath),{back:increment(1),backAt:now,backBy:uid,backByName:'x',stayed:increment(0)});
  });
}
await check('a full part of a list goes in and out again, as a manager', async () => {
  await seedLists();
  await assertSucceeds(begin('managerA',2));
  await assertSucceeds(bring('managerA',{part:0}));
  await assertSucceeds(bring('managerA',{part:1,withKnown:false}));
  await assertSucceeds(takeBack('managerA',{part:1,ids:Array.from({length:120},(_,i)=>`n1_${i}`)}));
  return assertSucceeds(takeBack('managerA',{part:0,ids:Array.from({length:117},(_,i)=>`n0_${i}`)}));
});
await check('nothing in a full shop makes the rules too long to work out', async () => {
  // Every counter, a published plan, rights switched on for the person and a
  // role that names every right: the most there is to look at.
  await seedLists({plan:{planId:'growth',status:'active',limitOverrides:{users:5}},
    counts:{users:3,products:7,invoices:900,salesOrders:12,purchaseOrders:4}});
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'plans/growth'),{label:'Growth',limits:{products:5000,invoices:1000}});
    const all = Object.fromEntries(Array.from({length:150},(_,i)=>[`canDo${i}`,false]));
    await setDoc(doc(db,'companies/companyA/roles/bringer'),{name:'Bringer',permissions:{...all,canAddProducts:false,canDeleteProducts:false,canImport:false}});
    await updateDoc(doc(db,'users/bringerA'),{permissions:{...all,canImport:true},permissionsCompanyId:'companyA'});
  });
  await assertSucceeds(begin('bringerA',2));
  await assertSucceeds(bring('bringerA',{part:0}));
  await assertSucceeds(bring('bringerA',{part:1,made:1}));
  await assertSucceeds(takeBack('bringerA',{part:1,ids:['n1_0']}));
  return assertSucceeds(takeBack('bringerA',{part:0,ids:Array.from({length:120},(_,i)=>`n0_${i}`)}));
});
await check('the right to bring lists is enough for it', async () => {
  await seedLists();
  await assertSucceeds(begin('bringerA'));
  await assertSucceeds(bring('bringerA',{made:3}));
  return assertSucceeds(takeBack('bringerA',{ids:['n0_0','n0_1','n0_2']}));
});
await check('a shop without a counter yet can bring its first list', async () => {
  await seedLists({counts:null});
  await assertSucceeds(begin('managerA'));
  return assertSucceeds(bring('managerA',{made:40}));
});
await check('the right to bring lists adds no product without one', async () => {
  await seedLists();
  const db = as('bringerA'); const batch = writeBatch(db);
  batch.set(doc(db,'companies/companyA/products/x'),{name:'X',quantity:1});
  batch.set(doc(db,'companies/companyA'),{counts:{products:increment(1)}},{merge:true});
  return assertFails(batch.commit());
});
await check('people without the right neither read, bring nor take back a list', async () => {
  await seedLists();
  await assertSucceeds(begin('managerA'));
  await assertFails(getDoc(doc(as('staffA'),listPath)));
  await assertFails(getDocs(collection(as('staffA'),'companies/companyA/imports')));
  await assertFails(getDoc(doc(as('staffA'),`${listPath}/parts/0`)));
  await assertFails(getDoc(doc(as('ownerB'),`${listPath}/parts/0`)));
  await assertFails(bring('staffA',{made:1}));
  await assertSucceeds(bring('managerA',{made:1}));
  return assertFails(takeBack('staffA',{ids:['n0_0']}));
});
await check('the counter jumps only with a part, by what it made, and once', async () => {
  await seedLists();
  await assertSucceeds(begin('ownerA',2));
  await assertFails(bring('ownerA',{made:5,step:false}));
  await assertFails(bring('ownerA',{made:5,says:3}));
  await assertFails(bring('ownerA',{made:5,jump:50}));
  await assertFails(bring('ownerA',{made:5,jump:0}));
  await assertSucceeds(bring('ownerA',{made:5}));
  await assertFails(bring('ownerA',{made:5}));
  // Naming a part that is done already, without a list being brought.
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),{counts:{products:10},listStep:{list:'l1',part:'0'}}));
});
await check('a list cannot pass the cap of the plan', async () => {
  await seedLists({plan:{planId:'starter',status:'active'},counts:{products:200}});
  await assertSucceeds(begin('managerA',2));
  await assertFails(bring('managerA',{made:51}));
  return assertSucceeds(bring('managerA',{made:50}));
});
await check('taking back removes only what nobody has touched, and counts no more', async () => {
  await seedLists();
  await assertSucceeds(begin('bringerA'));
  await assertSucceeds(bring('bringerA',{made:4}));
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'companies/companyA/products/n0_0'),{quantity:1,updatedAt:new Date(9e12)}));
  await assertFails(takeBack('bringerA',{ids:['n0_0']}));
  await assertFails(takeBack('bringerA',{ids:['known']}));
  await assertFails(takeBack('bringerA',{ids:['n0_1'],by:5}));
  await assertSucceeds(takeBack('bringerA',{ids:['n0_1','n0_2','n0_3']}));
  return assertFails(takeBack('bringerA',{ids:[],by:1}));
});
await check('what a list did is never rewritten', async () => {
  await seedLists();
  await assertSucceeds(begin('managerA'));
  const db = as('managerA');
  await assertFails(updateDoc(doc(db,`${listPath}/parts/0`),{lines:'[1]'}));
  await assertSucceeds(bring('managerA',{made:1}));
  await assertFails(updateDoc(doc(db,`${listPath}/parts/0`),{was:'{"x":1}'}));
  await assertFails(updateDoc(doc(db,`${listPath}/parts/0`),{made:9}));
  await assertFails(updateDoc(doc(db,listPath),{title:'Other'}));
  await assertFails(updateDoc(doc(db,listPath),{by:'ownerA'}));
  await assertFails(deleteDoc(doc(db,listPath)));
  await assertFails(deleteDoc(doc(db,`${listPath}/parts/0`)));
  await assertFails(setDoc(doc(db,'companies/companyA/imports/l2'),{title:'x',by:'ownerA',done:0,back:0}));
  // Only the owner, when the whole shop goes.
  await assertFails(deleteDoc(doc(as('staffA'),`${listPath}/parts/0`)));
  await assertSucceeds(deleteDoc(doc(as('ownerA'),`${listPath}/parts/0`)));
  await assertSucceeds(deleteDoc(doc(as('ownerA'),listPath)));
  return assertFails(setDoc(doc(db,`${listPath}/parts/7`),{by:'managerA',lines:'[]',done:new Date()}));
});

await check('the prices of a supplier: written, kept with what they call things, and put back', async () => {
  await seedLists();
  const c='companies/companyA'; const db = as('bringerA'); const now = new Date();
  await assertSucceeds(runTransaction(db, async (txn) => {
    await txn.get(doc(db,`${c}/products/known`));
    txn.update(doc(db,`${c}/products/known`),{costPrice:22,vendorPrices:{v1:22},vendorPriceDays:{v1:now},updatedAt:now});
    txn.set(doc(collection(db,`${c}/priceHistory`)),{productId:'known',field:'costPrice',changedBy:'bringerA'});
    txn.set(doc(db,`${c}/auditLogs/values_change_1_0`),{userId:'bringerA',of:'change_1',values:{}});
    txn.set(doc(db,`${c}/auditLogs/change_1`),{userId:'bringerA',change:'change_1',changes:{kind:'costs',count:1}});
  }));
  const batch = writeBatch(db);
  batch.set(doc(db,`${c}/imports/r1`),{about:'rates',title:'Gupta Traders',by:'bringerA',at:now,count:1,parts:0,done:0,doneCount:0,back:0,stayed:0,mark:'m',supplierId:'v1',changes:['change_1']});
  batch.set(doc(db,`${c}/imports/r1/parts/names`),{by:'bringerA',names:'{}'});
  await assertSucceeds(batch.commit());
  await assertSucceeds(getDocs(query(collection(db,`${c}/imports`),where('supplierId','==','v1'))));
  await assertFails(getDoc(doc(as('staffA'),`${c}/imports/r1/parts/names`)));
  await assertFails(updateDoc(doc(db,`${c}/imports/r1/parts/names`),{names:'{"a":["x"]}'}));
  await assertFails(updateDoc(doc(db,`${c}/imports/r1`),{changes:[]}));
  return assertSucceeds(updateDoc(doc(db,`${c}/imports/r1`),{back:1,backAt:now,backBy:'bringerA',backByName:'x',stayed:0}));
});

// Sixty people with their old khata in one transaction, as PeopleSaver writes it.
function bringPeople(uid, {n=60, supplier=false, part=0}={}) {
  const db = as(uid); const c='companies/companyA'; const now=new Date();
  const [side,col,p] = supplier ? ['supplier','vendors','s'] : ['customer','customers','p'];
  return runTransaction(db, async (txn) => {
    await txn.get(doc(db,`${listPath}/parts/${part}`));
    for (let i=0;i<n;i++) await txn.get(doc(db,`${c}/khata/${p}${i}`));
    for (let i=0;i<n;i++) {
      txn.set(doc(db,`${c}/${col}/${p}${i}`),{name:`P ${i}`,phone:'',isActive:true,createdAt:now,updatedAt:now,listId:'l1'});
      txn.set(doc(db,`${c}/khata/${p}${i}`),{partyId:`${p}${i}`,side,partyName:`P ${i}`,old:450,oldLeft:450,kept:0,oldNote:'x',updatedAt:now,updatedBy:uid});
      txn.set(doc(collection(db,`${c}/auditLogs`)),{action:'old_balance_set',userId:uid});
    }
    txn.update(doc(db,`${listPath}/parts/${part}`),{done:now,was:'{}',made:n,changed:0,same:0,gone:0});
    txn.update(doc(db,listPath),{done:increment(1),doneCount:increment(n)});
  });
}
await check('a full part of people with their old khata, in and out, as a manager', async () => {
  await seedLists();
  // With every right there is, so that a long role does not make it too much.
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/roles/manager'),{name:'Manager',permissions:{
    ...Object.fromEntries(Array.from({length:150},(_,i)=>[`canDo${i}`,true])),
    canImport:true,canViewInvoices:true,canAddCustomers:true,canEditCustomers:true,canAddVendors:true,canEditVendors:true}}));
  await assertSucceeds(begin('managerA',2));
  await assertSucceeds(bringPeople('managerA'));
  const c='companies/companyA'; const db = as('managerA'); const now=new Date();
  // Hidden where the right to delete is missing.
  await assertSucceeds(runTransaction(db, async (txn) => {
    await txn.get(doc(db,`${listPath}/parts/0`));
    for (let i=0;i<60;i++) await txn.get(doc(db,`${c}/khata/p${i}`));
    for (let i=0;i<60;i++) {
      txn.update(doc(db,`${c}/khata/p${i}`),{old:0,oldLeft:0,kept:0,updatedAt:now});
      txn.set(doc(collection(db,`${c}/auditLogs`)),{action:'old_balance_set',userId:'managerA'});
      txn.update(doc(db,`${c}/customers/p${i}`),{isActive:false,updatedAt:now});
    }
    txn.update(doc(db,`${listPath}/parts/0`),{back:now});
    txn.update(doc(db,listPath),{back:increment(1),backAt:now,backBy:'managerA',backByName:'x',stayed:increment(0)});
  }));
  return assertSucceeds(bringPeople('managerA',{supplier:true,part:1}));
});
await check('the right to bring lists writes nobody into the khata', async () => {
  await seedLists();
  await assertSucceeds(begin('bringerA'));
  return assertFails(bringPeople('bringerA',{n:1}));
});

// --- Goods came in: one transaction for a whole delivery --------------------
// These mirror the writes of GoodsInService, for the helper who opens the door.
async function seedDelivery(lines = 2, permissions = STAFF_ROLE) {
  await seedCounter(lines);
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/staff'),{name:'Staff',permissions});
    await setDoc(doc(db,'companies/companyA/purchaseOrders/o1'),{
      vendorId:'v1',vendorName:'Sharma',status:'sent',notes:'',totalAmount:100,
      items:[{productId:'line0',quantity:10,receivedQuantity:0}],
    });
  });
}
const goodsOrder = (uid, id, more = {}) => ({
  items:[{productId:'line0',quantity:8,receivedQuantity:8,askedQuantity:10}],
  status:'received', totalAmount:80, receivedDate:new Date(), updatedAt:new Date(),
  lastGoodsIn:{id,by:'Raju',userId:uid,at:new Date()}, ...more,
});
function delivery(uid, id, { lines = 2, order = false, bill = false } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const mark = await txn.get(doc(db,`${c}/auditLogs/${id}_lines_0`));
    if (mark.exists()) return 'already saved';
    if (order) await txn.get(doc(db,`${c}/purchaseOrders/o1`));
    const refs = Array.from({ length: lines }, (_, i) => doc(db,`${c}/products/line${i}`));
    await Promise.all(refs.map((r) => txn.get(r)));
    const seq = bill ? await txn.get(doc(db,`${c}/billingSequences/default`)) : null;
    refs.forEach((r, i) => {
      txn.update(r,{quantity:29,locationQuantities:{Main:29},costPrice:12.5,lastVendorId:'v1',
        vendorPrices:{v1:12.5},vendorPriceDays:{v1:new Date()},updatedAt:new Date()});
      txn.set(doc(db,`${c}/transactions/${id}_${i}`),{type:'stock_in',quantity:24,userId:uid,vendorId:'v1',deliveryId:id});
      txn.set(doc(db,`${c}/priceHistory/${id}_${i}`),{field:'costPrice',changedBy:uid,oldValue:12,newValue:12.5});
    });
    if (bill) {
      txn.update(seq.ref,{nextInvoiceNumber:7,nextPurchaseNumber:seq.data().nextPurchaseNumber+1,updatedAt:serverTimestamp()});
      txn.set(doc(db,`${c}/invoices/${id}`),{invoiceType:'purchase',status:'sent',grandTotal:4180,createdBy:uid});
      txn.update(doc(db,c),{'counts.invoices':increment(1)});
    }
    if (order) txn.update(doc(db,`${c}/purchaseOrders/o1`),goodsOrder(uid,id,bill ? {invoiceId:id} : {}));
    txn.set(mark.ref,{userId:uid,of:id,lines:[]});
    txn.set(doc(db,`${c}/auditLogs/${id}`),{action:'goods_came_in',userId:uid,goods:id,timestamp:new Date()});
    return 'saved';
  });
}
function takeGoodsBack(uid, id, { lines = 2 } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const refs = Array.from({ length: lines }, (_, i) => doc(db,`${c}/products/line${i}`));
    await Promise.all(refs.map((r) => txn.get(r)));
    await txn.get(doc(db,`${c}/invoices/${id}`));
    refs.forEach((r, i) => {
      txn.update(r,{quantity:5,locationQuantities:{Main:5},costPrice:12,updatedAt:new Date()});
      txn.set(doc(db,`${c}/transactions/${id}_back_${i}`),{type:'adjustment',quantity:24,quantityDelta:-24,userId:uid,deliveryId:id});
    });
    txn.update(doc(db,`${c}/invoices/${id}`),{status:'cancelled',amountDue:0,updatedAt:new Date()});
    txn.update(doc(db,`${c}/purchaseOrders/o1`),goodsOrder(uid,id,{status:'sent',invoiceId:'',items:[{productId:'line0',quantity:10}],receivedDate:deleteField()}));
    txn.set(doc(db,`${c}/auditLogs/${id}_back_0`),{action:'goods_taken_back',userId:uid,goodsBack:id,timestamp:new Date()});
  });
}

await check('the default Staff role takes in a whole delivery with its order', async () => {
  await seedDelivery();
  return assertSucceeds(delivery('staffA','goods_1',{order:true}));
});
await check('and with the bill, since Staff may make bills', async () => {
  await seedDelivery();
  return assertSucceeds(delivery('staffA','goods_1',{order:true,bill:true}));
});
await check('and takes it back', async () => {
  await seedDelivery();
  await assertSucceeds(delivery('staffA','goods_1',{order:true,bill:true}));
  return assertSucceeds(takeGoodsBack('staffA','goods_1'));
});
await check('a delivery of 100 things stays inside the rules limits', async () => {
  await seedDelivery(100);
  return assertSucceeds(delivery('staffA','goods_1',{lines:100,order:true,bill:true}));
});
await check('its record cannot be rewritten, so it goes in once', async () => {
  await seedDelivery();
  await assertSucceeds(delivery('staffA','goods_1'));
  if (await delivery('staffA','goods_1') !== 'already saved') throw new Error('went in twice');
  return assertFails(setDoc(doc(as('staffA'),'companies/companyA/auditLogs/goods_1'),{action:'goods_came_in',userId:'staffA'}));
});
await check('somebody who may only receive orders can take goods in', async () => {
  await seedDelivery(2,{canReceivePurchaseOrders:true});
  return assertSucceeds(delivery('staffA','goods_1',{order:true}));
});
await check('somebody who may only bulk stock in can, too', async () => {
  await seedDelivery(2,{canBulkStockIn:true});
  return assertSucceeds(delivery('staffA','goods_1',{order:true}));
});
// Asked for one by one, the ninth right of a list met the limit of 1,000
// expressions, and whoever had only that one was refused.
const MOVES_STOCK = ['canEditProducts','canStockIn','canStockOut','canDamage','canTransfer','canAdjustStock','canHoldStock','canReleaseStock','canBulkStockIn','canBulkEdit','canImport','canConfirmSalesOrders','canDispatchSalesOrders','canCancelSalesOrders','canReceivePurchaseOrders','canProcessReturns'];
const WRITES_HISTORY = ['canStockIn','canStockOut','canDamage','canTransfer','canAdjustStock','canBulkStockIn','canHoldStock','canReleaseStock','canConfirmSalesOrders','canDispatchSalesOrders','canCancelSalesOrders','canReceivePurchaseOrders'];
await check('each right to change a product is enough by itself', async () => {
  for (const right of MOVES_STOCK) {
    await seedDelivery(1,{[right]:true});
    await assertSucceeds(updateDoc(doc(as('staffA'),'companies/companyA/products/line0'),{quantity:9}));
  }
});
await check('each right to write the history is enough by itself', async () => {
  for (const right of WRITES_HISTORY) {
    await seedDelivery(1,{[right]:true});
    await assertSucceeds(setDoc(doc(as('staffA'),'companies/companyA/transactions/t9'),{type:'stock_in',quantity:9,userId:'staffA'}));
  }
});
await check('all of them switched off is none of them', async () => {
  await seedDelivery(1,Object.fromEntries([...MOVES_STOCK,'canViewProducts'].map((r) => [r,r === 'canViewProducts'])));
  await assertFails(updateDoc(doc(as('staffA'),'companies/companyA/products/line0'),{quantity:9}));
  return assertFails(setDoc(doc(as('staffA'),'companies/companyA/transactions/t9'),{type:'stock_in',userId:'staffA'}));
});
await check('a word that is not true gives no right', async () => {
  await seedDelivery(1,{canStockIn:'true',canBulkStockIn:1});
  return assertFails(updateDoc(doc(as('staffA'),'companies/companyA/products/line0'),{quantity:9}));
});
await check('a right taken from one person stays taken, one given counts', async () => {
  const product = () => doc(as('staffA'),'companies/companyA/products/line0');
  const person = (permissions, more = {}) => env.withSecurityRulesDisabled((ctx) =>
    updateDoc(doc(ctx.firestore(),'users/staffA'),{permissions,...more}));
  await seedDelivery(1,{canStockIn:true});
  await person({canStockIn:false});
  await assertFails(updateDoc(product(),{quantity:9}));
  await person({canStockIn:false,canImport:true});
  await assertSucceeds(updateDoc(product(),{quantity:9}));
  // Given in another shop: here the role decides.
  await person({canStockIn:false,canImport:true},{permissionsCompanyId:'companyB'});
  await assertSucceeds(updateDoc(product(),{quantity:9}));
  await seedDelivery(1,{canViewProducts:true});
  await person({canImport:true},{permissionsCompanyId:'companyB'});
  return assertFails(updateDoc(product(),{quantity:9}));
});
await check('a person whose role is gone can do nothing', async () => {
  await seedDelivery(1);
  await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(),'companies/companyA/roles/staff')));
  return assertFails(updateDoc(doc(as('staffA'),'companies/companyA/products/line0'),{quantity:9}));
});
await check('without any of those rights nobody can', async () => {
  await seedDelivery(2,{canViewPurchaseOrders:true,canViewProducts:true});
  return assertFails(delivery('staffA','goods_1',{order:true}));
});
await check('a helper changes an order only together with a delivery', async () => {
  await seedDelivery();
  const order = doc(as('staffA'),'companies/companyA/purchaseOrders/o1');
  await assertFails(updateDoc(order,{status:'received'}));
  await assertFails(updateDoc(order,goodsOrder('staffA','goods_none')));
  await assertSucceeds(delivery('staffA','goods_1'));
  await assertFails(updateDoc(order,goodsOrder('ownerA','goods_1')));
  return assertSucceeds(updateDoc(order,goodsOrder('staffA','goods_1')));
});
await check('and only what the goods change', async () => {
  await seedDelivery();
  await assertSucceeds(delivery('staffA','goods_1'));
  const order = doc(as('staffA'),'companies/companyA/purchaseOrders/o1');
  await assertFails(updateDoc(order,goodsOrder('staffA','goods_1',{vendorId:'v2'})));
  await assertFails(updateDoc(order,goodsOrder('staffA','goods_1',{notes:'x'})));
  await assertFails(updateDoc(order,goodsOrder('staffA','goods_1',{status:'cancelled'})));
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'companies/companyA/purchaseOrders/o1'),{status:'cancelled'}));
  return assertFails(updateDoc(order,goodsOrder('staffA','goods_1')));
});
await check('nobody moves a row of the history to another delivery', async () => {
  await seedDelivery();
  await assertSucceeds(delivery('ownerA','goods_1'));
  return assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/transactions/goods_1_0'),{deliveryId:'goods_2'}));
});

// --- The khata: money for a person, not for one bill -------------------------
// KhataService writes the slip, every bill it pays and what is left of the old
// balance in one transaction. These mirror its writes.
async function seedKhata({ bills = 3, khata = { side:'customer', old:900, oldLeft:900, kept:0 } } = {}) {
  await seed();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore(), c = 'companies/companyA';
    await setDoc(doc(db,`${c}/roles/staff`),{name:'Staff',permissions:STAFF_ROLE});
    await setDoc(doc(db,`${c}/roles/manager`),{name:'Manager',permissions:{...STAFF_ROLE,canEditInvoices:true,canEditCustomers:true}});
    await setDoc(doc(db,`${c}/roles/fixer`),{name:'Fixer',permissions:{...STAFF_ROLE,canEditInvoices:true}});
    await setDoc(doc(db,`${c}/roles/blind`),{name:'No bills',permissions:{canViewCustomers:true,canUseFastPos:true}});
    for (const who of ['manager','fixer','blind']) {
      await setDoc(doc(db,`users/${who}A`),{uid:`${who}A`,email:`${who}@a.com`,role:'staff',roleId:who,companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
    }
    for (let i = 0; i < bills; i++) {
      await setDoc(doc(db,`${c}/invoices/b${i}`),{invoiceType:'sales',status:'sent',customerId:'sharma',grandTotal:100,amountPaid:0,amountDue:100,creditedAmount:0,payments:[]});
    }
    if (khata) await setDoc(doc(db,`${c}/khata/sharma`),{partyId:'sharma',partyName:'Sharma',keptFor:{},...khata});
  });
}
function takeMoney(uid, slip, { bills = 3, letGo = 0, sentBy = uid, khata = { oldLeft:0, kept:0 }, named = true, withSlip = true } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    if ((await txn.get(doc(db,`${c}/receipts/${slip}`))).exists()) return 'already saved';
    await txn.get(doc(db,`${c}/khata/sharma`));
    const refs = Array.from({ length: bills }, (_, i) => doc(db,`${c}/invoices/b${i}`));
    const read = await Promise.all(refs.map((r) => txn.get(r)));
    read.forEach((b, i) => {
      const last = i === read.length - 1 ? letGo : 0;
      txn.update(b.ref,{
        payments:[...b.data().payments,{id:`kh.${slip}.${i}`,amount:100-last,method:'cash'}],
        amountPaid:100-last, amountDue:0, status:'paid',
        ...(last ? {letGoAmount:last,creditedAmount:last} : {}),
        updatedAt:new Date(),
      });
    });
    if (khata) txn.set(doc(db,`${c}/khata/sharma`),{partyId:'sharma',side:'customer',partyName:'Sharma',keptFor:{},...khata,...(named ? {lastReceipt:slip} : {}),updatedAt:new Date(),updatedBy:uid},{merge:true});
    if (withSlip) txn.set(doc(db,`${c}/receipts/${slip}`),{partyId:'sharma',side:'customer',kind:'taken',amount:1200-letGo,ways:[{method:'cash',amount:1200-letGo}],letGo,kept:0,state:'ok',takenBy:'somebody',sentBy,date:new Date()});
    txn.set(doc(db,`${c}/auditLogs/${slip}`),{action:'money_taken',userId:uid});
    return 'saved';
  });
}
const inCash = (amount) => amount > 0 ? [{method:'cash',amount}] : [];
const slipOf = (uid, id) => doc(as(uid),`companies/companyA/receipts/${id}`);
const khataOf = (uid, id = 'sharma') => doc(as(uid),`companies/companyA/khata/${id}`);
const billOf = (uid, id) => doc(as(uid),`companies/companyA/invoices/${id}`);

await check('default Staff takes money for an old balance and three bills', async () => {
  await seedKhata();
  await assertSucceeds(takeMoney('staffA','r1'));
  if (await takeMoney('staffA','r1') !== 'already saved') throw new Error('counted twice');
});
await check('a slip that pays 60 bills stays inside the rules limits', async () => {
  await seedKhata({ bills:60 });
  return assertSucceeds(takeMoney('staffA','r1',{ bills:60 }));
});
await check('money for somebody without a khata yet', async () => {
  await seedKhata({ khata:null });
  await assertSucceeds(takeMoney('staffA','r1',{ khata:null }));
  await assertSucceeds(takeMoney('staffA','r2',{ bills:0, khata:{ oldLeft:0, kept:250 } }));
});
await check('a slip says truly who wrote it, and is not below nought', async () => {
  await seedKhata();
  await assertFails(takeMoney('staffA','r1',{ sentBy:'ownerA' }));
  await assertFails(setDoc(slipOf('staffA','r2'),{partyId:'sharma',amount:-5,state:'ok',sentBy:'staffA'}));
  return assertFails(setDoc(slipOf('staffA','r3'),{partyId:'sharma',amount:5,state:'takenBack',sentBy:'staffA'}));
});
await check('a helper lets 10 rupees go, and no more', async () => {
  await seedKhata();
  await assertSucceeds(takeMoney('staffA','r1',{ letGo:10 }));
  await seedKhata();
  await assertFails(takeMoney('staffA','r2',{ letGo:11 }));
  await assertSucceeds(takeMoney('managerA','r3',{ letGo:50 }));
});
await check('an old debt does not shrink without a slip', async () => {
  await seedKhata();
  await assertFails(updateDoc(khataOf('staffA'),{oldLeft:0}));
  await assertFails(updateDoc(khataOf('staffA'),{oldLeft:0,lastReceipt:'made-up'}));
  await assertFails(updateDoc(khataOf('staffA'),{kept:500}));
  await assertFails(takeMoney('staffA','r1',{ named:false }));
  await assertFails(takeMoney('staffA','r1',{ withSlip:false }));
  // A slip that is there already does not cover a second change.
  await assertSucceeds(takeMoney('staffA','r1',{ khata:{ oldLeft:500, kept:0 } }));
  return assertFails(updateDoc(khataOf('staffA'),{oldLeft:0,lastReceipt:'r1'}));
});
await check('a khata changes by no more than its own slip says', async () => {
  const c = 'companies/companyA';
  const take = (slip, khata, party = 'sharma') => {
    const db = as('staffA'), step = writeBatch(db);
    step.set(doc(db,`${c}/receipts/r9`),{partyId:'sharma',side:'customer',kind:'taken',amount:300,ways:inCash(slip.amount ?? 300),letGo:0,state:'ok',sentBy:'staffA',date:new Date(),...slip});
    step.set(doc(db,`${c}/khata/${party}`),{partyId:party,side:'customer',lastReceipt:'r9',...khata},{merge:true});
    return step.commit();
  };
  await seedKhata();
  await assertFails(take({},{oldLeft:500}));
  await assertFails(take({},{oldLeft:600,kept:100}));
  await assertFails(take({amount:0},{kept:50}));
  await assertFails(take({partyId:'gupta'},{oldLeft:600}));
  await assertFails(take({kind:'givenBack'},{kept:300}));
  await assertFails(take({},{kept:300},'gupta'));
  await assertSucceeds(take({letGo:10},{oldLeft:590}));
  // What was kept before pays along: 200 of theirs and 300 now.
  await seedKhata({ khata:{ side:'customer', old:900, oldLeft:500, kept:200 } });
  await assertSucceeds(take({},{oldLeft:0,kept:0}));
  // All of it with kept money: no money moves.
  await seedKhata({ khata:{ side:'customer', old:900, oldLeft:200, kept:200 } });
  return assertSucceeds(take({kind:'used',amount:0},{oldLeft:0,kept:0}));
});
// Goods of a paid bill came back: CounterSaleService.refund with the money kept
// for the next bill, a broken piece, and the return it was asked for with.
async function seedGoodsBack({ rights = {}, khata = null, letGo = 0 } = {}) {
  await seedKhata({ bills:0, khata });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore(), c = 'companies/companyA';
    await setDoc(doc(db,c),{counts:{invoices:6}},{merge:true});
    await setDoc(doc(db,`${c}/roles/staff`),{name:'Staff',permissions:{...STAFF_ROLE,canProcessReturns:true,...rights}});
    await setDoc(doc(db,`${c}/billingSequences/default`),{nextInvoiceNumber:7,nextPurchaseNumber:1});
    await setDoc(doc(db,`${c}/products/line0`),{name:'P0',quantity:5,locationQuantities:{Main:5}});
    await setDoc(doc(db,`${c}/invoices/paid1`),{invoiceType:'sales',status:'paid',invoiceNumber:'INV-0006',customerId:'sharma',grandTotal:600,
      amountPaid:600-letGo,amountDue:0,letGoAmount:letGo,creditedAmount:letGo,stockDeducted:true,payments:[{id:'p',amount:600-letGo,method:'cash'}]});
    await setDoc(doc(db,`${c}/returns/ask1`),{type:'customerReturn',status:'approved',customerId:'sharma',items:[{productId:'line0',quantity:2}]});
  });
}
function goodsBack(uid, id, { keep = 240, noteMoney = 240, before = 0, lastNote = id, writeNote = true, customer = 'sharma', letGoBack = 0, letGo = 0, broken = false, asked = false, note = {} } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const marker = await txn.get(doc(db,`${c}/auditLogs/refund_${id}`));
    if (marker.exists()) return 'already saved';
    await txn.get(doc(db,`${c}/invoices/paid1`));
    const seq = await txn.get(doc(db,`${c}/billingSequences/default`));
    if (keep) await txn.get(doc(db,`${c}/khata/sharma`));
    if (asked) await txn.get(doc(db,`${c}/returns/ask1`));
    await txn.get(doc(db,`${c}/products/line0`));
    txn.update(seq.ref,{nextCreditNoteNumber:(seq.data().nextCreditNoteNumber ?? 1)+1,updatedAt:serverTimestamp()});
    if (writeNote) txn.set(doc(db,`${c}/invoices/${id}`),{invoiceType:'creditNote',status:'sent',invoiceNumber:'CN-0001',customerId:customer,grandTotal:240,
      amountPaid:noteMoney,payments:[{id:`refund-${id}`,amount:noteMoney,method:keep ? 'advance' : 'cash'}],linkedSalesOrderId:'paid1',stockDeducted:true,createdBy:uid,...note});
    if (keep) txn.set(doc(db,`${c}/khata/sharma`),{partyId:'sharma',side:'customer',partyName:'Sharma',kept:before+keep,...(lastNote ? {lastNote} : {}),updatedAt:new Date(),updatedBy:uid},{merge:true});
    txn.update(doc(db,`${c}/invoices/paid1`),{creditedAmount:letGo+240-letGoBack,...(letGoBack ? {letGoAmount:letGo-letGoBack} : {}),amountDue:0,status:'paid',linkedCreditNoteId:id,updatedAt:new Date()});
    txn.set(doc(db,`${c}/transactions/${id}_0`),{type:'stock_in',quantity:2,userId:uid});
    if (broken) txn.set(doc(db,`${c}/transactions/${id}_1`),{type:'damage',quantity:1,userId:uid});
    txn.update(doc(db,`${c}/products/line0`),{quantity:6,locationQuantities:{Main:6},updatedAt:new Date()});
    if (asked) txn.update(doc(db,`${c}/returns/ask1`),{status:'processed',refundAmount:240,stockAppliedLines:[0],updatedAt:new Date()});
    txn.update(doc(db,c),{'counts.invoices':increment(1)});
    txn.set(marker.ref,{action:'counter_refund',userId:uid});
    return 'saved';
  });
}
await check('a helper takes goods back and keeps the money for the next bill, once', async () => {
  await seedGoodsBack();
  await assertSucceeds(goodsBack('staffA','n1',{ broken:true, asked:true }));
  if (await goodsBack('staffA','n1') !== 'already saved') throw new Error('taken back twice');
  // On top of what is kept already.
  return assertSucceeds(goodsBack('staffA','n2',{ before:240, keep:240 }));
});
await check('or gives the money back, and the khata is not touched', async () => {
  await seedGoodsBack();
  return assertSucceeds(goodsBack('staffA','n1',{ keep:0 }));
});
await check('no more is kept than the credit note says', async () => {
  await seedGoodsBack();
  await assertFails(goodsBack('staffA','n1',{ keep:241 }));
  await assertFails(goodsBack('staffA','n1',{ keep:240, noteMoney:0 }));
  await assertFails(goodsBack('staffA','n1',{ lastNote:'' }));
  await assertFails(goodsBack('staffA','n1',{ lastNote:'other' }));
  await assertFails(goodsBack('staffA','n1',{ writeNote:false }));
  // For somebody else.
  return assertFails(goodsBack('staffA','n1',{ customer:'gupta' }));
});
await check('and the note stands, is their own, and gave no money back', async () => {
  await seedGoodsBack();
  // It is a finished one.
  await assertFails(goodsBack('staffA','n1',{ note:{status:'draft'} }));
  await assertFails(goodsBack('staffA','n1',{ note:{status:'cancelled'} }));
  await assertFails(goodsBack('staffA','n1',{ note:{createdBy:'ownerA'} }));
  await assertFails(goodsBack('staffA','n1',{ note:{payments:[{id:'x',amount:240,method:'cash'}]} }));
  await assertFails(goodsBack('staffA','n1',{ note:{payments:[]} }));
  await assertSucceeds(goodsBack('staffA','n1'));
  // Nor is it called off by who only takes money.
  await assertFails(updateDoc(billOf('staffA','n1'),{status:'cancelled'}));
  return assertFails(updateDoc(billOf('staffA','paid1'),{status:'cancelled'}));
});
await check('a credit note covers its money once, and a bill never does', async () => {
  await seedGoodsBack();
  await assertSucceeds(goodsBack('staffA','n1'));
  await assertFails(updateDoc(khataOf('staffA'),{kept:480,lastNote:'n1'}));
  await assertFails(updateDoc(khataOf('staffA'),{kept:480,lastNote:'paid1'}));
  await assertFails(updateDoc(khataOf('staffA'),{kept:480,lastNote:'made-up'}));
  return assertFails(updateDoc(khataOf('staffA'),{kept:480}));
});
await check('what was let go comes back only with goods', async () => {
  await seedGoodsBack({ letGo:20 });
  await assertFails(updateDoc(billOf('staffA','paid1'),{letGoAmount:0,creditedAmount:0,amountDue:20}));
  await assertFails(updateDoc(billOf('staffA','paid1'),{letGoAmount:0,creditedAmount:20}));
  await assertFails(updateDoc(billOf('staffA','paid1'),{letGoAmount:-5000,linkedCreditNoteId:'made-up'}));
  return assertSucceeds(goodsBack('staffA','n1',{ letGo:20, letGoBack:20, noteMoney:220, keep:220 }));
});
await check('who may finish returns but takes no money does not take a bill back', async () => {
  await seedGoodsBack({ rights:{ canRecordPayments:false } });
  await assertFails(goodsBack('staffA','n1'));
  await assertFails(goodsBack('staffA','n1',{ keep:0 }));
  await seedGoodsBack({ rights:{ canCreateInvoices:false } });
  return assertFails(goodsBack('staffA','n1',{ keep:0 }));
});
// The pile that waits for a supplier's van, and what the van took: GiveBackService.
const returnOf = (uid, id) => doc(as(uid),`companies/companyA/returns/${id}`);
const soap = (quantity = 1) => ({productId:'soap',productName:'Soap',quantity,condition:'broken',lineId:'g:goods_1:soap:broken'});
const pileDoc = (by, items, more = {}) => ({type:'vendorReturn',pile:true,status:'pending',vendorId:'gupta',vendorName:'Gupta',items,
  stockAppliedLines:items.map((_,i)=>i),refundAmount:0,createdBy:by,createdByName:'x',createdAt:new Date(),updatedAt:new Date(),...more});
const visitDoc = (by, more = {}) => pileDoc(by,[soap()],{status:'approved',takenAt:new Date(),takenByName:'x',...more});
async function seedPile({ rights = {}, khata = null } = {}) {
  await seedKhata({ bills:0, khata });
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore(), c = 'companies/companyA';
    await setDoc(doc(db,c),{counts:{invoices:6}},{merge:true});
    await setDoc(doc(db,`${c}/roles/staff`),{name:'Staff',permissions:{...STAFF_ROLE,...rights}});
    await setDoc(doc(db,`${c}/billingSequences/default`),{nextInvoiceNumber:7,nextPurchaseNumber:2});
    await setDoc(doc(db,`${c}/invoices/b1`),{invoiceType:'purchase',status:'sent',invoiceNumber:'BILL-0001',vendorId:'gupta',grandTotal:300,
      amountPaid:0,amountDue:300,creditedAmount:0,payments:[],createdBy:'ownerA'});
    await setDoc(doc(db,`${c}/returns/old1`),{type:'vendorReturn',status:'pending',vendorId:'gupta',refundAmount:0,items:[soap()],createdBy:'ownerA'});
  });
}
// They took a soap and gave 500 for it: 300 comes off the open bill, 200 stays with them.
function theyGave(uid, { id = 'took_1', kept = 200, noteMoney = kept, note = {}, khata = {}, visit = {}, off = 300 } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const seq = await txn.get(doc(db,`${c}/billingSequences/default`));
    await txn.get(doc(db,`${c}/invoices/b1`));
    txn.update(seq.ref,{nextDebitNoteNumber:(seq.data().nextDebitNoteNumber ?? 1)+1,updatedAt:serverTimestamp()});
    txn.set(doc(db,`${c}/invoices/${id}`),{invoiceType:'debitNote',status:'sent',invoiceNumber:'DN-0001',vendorId:'gupta',customerId:'',grandTotal:500,
      amountPaid:noteMoney,payments:noteMoney ? [{id:`back-${id}`,amount:noteMoney,method:'advance'}] : [],linkedSalesOrderId:'b1',createdBy:uid,...note});
    txn.update(doc(db,c),{'counts.invoices':increment(1)});
    if (off) txn.update(doc(db,`${c}/invoices/b1`),{creditedAmount:off,amountDue:300-off,status:'paid',linkedCreditNoteId:id,updatedAt:new Date()});
    if (kept) txn.set(doc(db,`${c}/khata/gupta`),{partyId:'gupta',side:'supplier',partyName:'Gupta',kept,lastNote:id,updatedAt:new Date(),updatedBy:uid,...khata},{merge:true});
    txn.set(doc(db,`${c}/returns/${id}`),visitDoc(uid,{status:'processed',gave:'less',refundAmount:500,...visit}));
  });
}
const MONEY_RIGHTS = { canProcessReturns:true };
await check('a helper lays broken goods on the pile of a supplier, adds to it and takes some off', async () => {
  await seedPile();
  await assertSucceeds(setDoc(returnOf('staffA','pile_gupta'),pileDoc('staffA',[soap()])));
  await assertSucceeds(updateDoc(returnOf('staffA','pile_gupta'),{items:[soap(),{...soap(2),lineId:'s:1'}],stockAppliedLines:[0,1],updatedAt:new Date()}));
  return assertSucceeds(setDoc(returnOf('staffA','pile_gupta'),pileDoc('staffA',[])));
});
await check('and never writes money on it', async () => {
  await seedPile();
  await assertFails(setDoc(returnOf('staffA','pile_gupta'),pileDoc('staffA',[soap()],{refundAmount:30})));
  await assertFails(setDoc(returnOf('staffA','took_1'),visitDoc('staffA',{status:'processed',gave:'less',refundAmount:30})));
  await assertFails(setDoc(returnOf('staffA','took_1'),visitDoc('staffA',{status:'processed',gave:'money'})));
  await assertFails(setDoc(returnOf('staffA','took_1'),visitDoc('staffA',{status:'processed',gave:'nothing'})));
  await assertFails(setDoc(returnOf('staffA','took_1'),visitDoc('staffA',{status:'processed'})));
  await assertSucceeds(setDoc(returnOf('staffA','took_1'),visitDoc('staffA')));
  return assertFails(updateDoc(returnOf('staffA','took_1'),{status:'processed',gave:'less',refundAmount:30}));
});
await check('a helper writes what the van took and which new ones it brought, and takes that back', async () => {
  await seedPile();
  await assertSucceeds(setDoc(returnOf('staffA','took_1'),visitDoc('staffA',{status:'processed',gave:'goods',place:'Main'})));
  await assertSucceeds(updateDoc(returnOf('staffA','took_1'),{status:'rejected',refundAmount:0,updatedAt:new Date()}));
  await assertSucceeds(setDoc(returnOf('staffA','took_2'),visitDoc('staffA')));
  return assertSucceeds(updateDoc(returnOf('staffA','took_2'),{status:'processed',gave:'goods',place:'Main'}));
});
await check('the pile stays that of its supplier, and of who began it', async () => {
  await seedPile();
  await assertSucceeds(setDoc(returnOf('managerA','pile_gupta'),pileDoc('managerA',[soap()])));
  await assertFails(updateDoc(returnOf('staffA','pile_gupta'),{vendorId:'verma'}));
  await assertFails(updateDoc(returnOf('staffA','pile_gupta'),{createdBy:'staffA'}));
  await assertFails(updateDoc(returnOf('staffA','pile_gupta'),{pile:false}));
  return assertFails(updateDoc(returnOf('staffA','pile_gupta'),{type:'customerReturn'}));
});
await check('who lays goods down says so truly, and what the van took stays as it was written', async () => {
  await seedPile();
  await assertFails(setDoc(returnOf('staffA','pile_gupta'),pileDoc('managerA',[soap()])));
  await assertFails(setDoc(returnOf('staffA','pile_gupta'),pileDoc('staffA',[soap()],{items:'soap'})));
  await assertFails(setDoc(returnOf('staffA','pile_gupta'),pileDoc('staffA',[soap()],{stockAppliedLines:0})));
  await assertSucceeds(setDoc(returnOf('managerA','took_1'),visitDoc('managerA',{status:'processed',gave:'goods',place:'Main'})));
  await assertFails(updateDoc(returnOf('staffA','took_1'),{items:[],updatedAt:new Date()}));
  await assertFails(updateDoc(returnOf('staffA','took_1'),{status:'rejected',items:[]}));
  await assertSucceeds(updateDoc(returnOf('staffA','took_1'),{status:'rejected',refundAmount:0,updatedAt:new Date()}));
  return assertFails(updateDoc(returnOf('staffA','took_1'),{status:'pending'}));
});
await check('other returns still need the rights for returns', async () => {
  await seedPile();
  await assertFails(updateDoc(returnOf('staffA','old1'),{items:[]}));
  await assertFails(updateDoc(returnOf('staffA','old1'),{pile:true}));
  await assertFails(setDoc(returnOf('staffA','new1'),{type:'vendorReturn',status:'pending',vendorId:'gupta',refundAmount:0,items:[soap()],createdBy:'staffA'}));
  await assertFails(setDoc(returnOf('staffA','new2'),pileDoc('staffA',[soap()],{type:'customerReturn'})));
  // Who finishes returns writes visits, and still makes no return of a customer.
  await seedPile({ rights:MONEY_RIGHTS });
  return assertFails(setDoc(returnOf('staffA','new3'),{type:'customerReturn',status:'pending',items:[],createdBy:'staffA'}));
});
await check('who moves no goods does not touch the pile', async () => {
  await seedPile({ rights:{ canStockIn:false, canStockOut:false, canDamage:false, canTransfer:false, canAdjustStock:false, canBulkStockIn:false, canReceivePurchaseOrders:false, canProcessReturns:false } });
  await assertFails(setDoc(returnOf('staffA','pile_gupta'),pileDoc('staffA',[soap()])));
  await assertFails(setDoc(returnOf('staffA','took_1'),visitDoc('staffA')));
  return assertFails(setDoc(returnOf('staffB','pile_gupta'),pileDoc('staffB',[soap()])));
});
await check('what they gave needs the right to finish returns, and a note', async () => {
  await seedPile();
  await assertFails(theyGave('staffA'));
  await seedPile({ rights:MONEY_RIGHTS });
  await assertSucceeds(theyGave('staffA'));
  await seedPile({ rights:MONEY_RIGHTS });
  // All of it off the bill: nothing stays with them.
  return assertSucceeds(theyGave('staffA',{ kept:0 }));
});
await check('no more stays with a supplier than the note says, and it is their note', async () => {
  await seedPile({ rights:MONEY_RIGHTS });
  await assertFails(theyGave('staffA',{ kept:201, noteMoney:200 }));
  await assertFails(theyGave('staffA',{ note:{vendorId:'verma'} }));
  await assertFails(theyGave('staffA',{ note:{status:'draft'} }));
  await assertFails(theyGave('staffA',{ note:{createdBy:'ownerA'} }));
  await assertFails(theyGave('staffA',{ note:{payments:[{id:'x',amount:200,method:'cash'}]} }));
  await assertFails(theyGave('staffA',{ khata:{lastNote:'other'} }));
  // A note to a supplier keeps no money for a customer.
  await assertFails(theyGave('staffA',{ khata:{side:'customer'} }));
  return assertFails(theyGave('staffA',{ note:{invoiceType:'purchase'} }));
});
await check('what they gave is taken back only by somebody who may change bills', async () => {
  // GiveBackService.undo: the note is called off, the bill is open again, and the goods are on the pile.
  const takenBack = (uid) => {
    const db = as(uid), c = 'companies/companyA', at = new Date();
    return runTransaction(db, async (txn) => {
      await txn.get(doc(db,`${c}/invoices/b1`));
      txn.update(doc(db,`${c}/invoices/took_1`),{status:'cancelled',updatedAt:at});
      txn.update(doc(db,`${c}/invoices/b1`),{creditedAmount:0,amountDue:300,status:'sent',updatedAt:at});
      txn.update(doc(db,`${c}/khata/gupta`),{kept:0,updatedAt:at,updatedBy:uid});
      txn.set(doc(db,`${c}/returns/pile_gupta`),pileDoc(uid,[soap()]));
      txn.update(doc(db,`${c}/returns/took_1`),{status:'rejected',refundAmount:0,updatedAt:at});
    });
  };
  await seedPile({ rights:MONEY_RIGHTS });
  await assertSucceeds(theyGave('staffA'));
  await assertFails(takenBack('staffA'));
  await seedPile({ rights:{...MONEY_RIGHTS, canEditInvoices:true} });
  await assertSucceeds(theyGave('staffA'));
  return assertSucceeds(takenBack('staffA'));
});
await check('a helper neither writes the old balance nor makes it bigger', async () => {
  await seedKhata();
  await assertFails(updateDoc(khataOf('staffA'),{old:0,oldLeft:0}));
  await assertFails(updateDoc(khataOf('staffA'),{oldLeft:2000}));
  await assertFails(setDoc(khataOf('staffA','new'),{partyId:'new',side:'customer',old:500,oldLeft:500}));
  await assertSucceeds(updateDoc(khataOf('managerA'),{old:1000,oldLeft:1000}));
  return assertSucceeds(setDoc(khataOf('managerA','new'),{partyId:'new',side:'customer',old:500,oldLeft:500}));
});
await check('nothing in a khata goes below nought', async () => {
  await seedKhata();
  await assertFails(updateDoc(khataOf('ownerA'),{oldLeft:-1}));
  return assertFails(updateDoc(khataOf('ownerA'),{kept:-1}));
});
await check('kept money is used up on a bill without a slip', async () => {
  await seedKhata({ khata:{ side:'customer', old:0, oldLeft:0, kept:300 } });
  await assertSucceeds(updateDoc(khataOf('staffA'),{kept:50,updatedBy:'staffA'}));
  return assertFails(updateDoc(khataOf('staffA'),{kept:300}));
});
await check('a helper may note when somebody was asked and what they said', async () => {
  await seedKhata();
  await assertSucceeds(setDoc(khataOf('staffA'),{askedAt:new Date(),askedBy:'staffA',promisedOn:new Date(),language:'hinglish'},{merge:true}));
  return assertSucceeds(setDoc(khataOf('staffA','other'),{partyId:'other',side:'customer',partyName:'Asha',askedAt:new Date()},{merge:true}));
});
await check('a slip is struck through by those who may change bills, once', async () => {
  await seedKhata();
  await assertSucceeds(takeMoney('staffA','r1'));
  const struck = (uid) => ({state:'takenBack',stateAt:new Date(),stateBy:uid,stateByName:'x',why:'wrong amount'});
  await assertFails(updateDoc(slipOf('staffA','r1'),struck('staffA')));
  await assertFails(updateDoc(slipOf('managerA','r1'),struck('ownerA')));
  await assertFails(updateDoc(slipOf('managerA','r1'),{...struck('managerA'),amount:1}));
  await assertSucceeds(updateDoc(slipOf('managerA','r1'),struck('managerA')));
  await assertFails(updateDoc(slipOf('managerA','r1'),{state:'ok',stateBy:'managerA'}));
  await assertFails(deleteDoc(slipOf('ownerA','r1')));
  return assertFails(deleteDoc(khataOf('ownerA')));
});
await check('who may change bills may open an old balance again, but not write one', async () => {
  await seedKhata();
  await assertSucceeds(takeMoney('staffA','r1'));
  await assertSucceeds(updateDoc(khataOf('fixerA'),{oldLeft:900}));
  return assertFails(updateDoc(khataOf('fixerA'),{old:5000}));
});
// DatabaseService.issueCreditNote: the note and the bill it is for, in one step.
function creditBill(uid, id, { credited = 100, note = {}, withNote = true } = {}) {
  const db = as(uid), c = 'companies/companyA', step = writeBatch(db);
  if (withNote) step.set(doc(db,`${c}/invoices/${id}`),{invoiceType:'creditNote',status:'sent',invoiceNumber:'CN-0001',customerId:'sharma',linkedSalesOrderId:'b0',grandTotal:100,amountPaid:0,payments:[],createdBy:uid,...note});
  step.update(doc(db,`${c}/invoices/b0`),{creditedAmount:credited,amountDue:100-credited,status:'sent',linkedCreditNoteId:id,updatedAt:new Date()});
  return step.commit();
}
await check('money on a credit or debit note is signed, and a credit note is for a bill', async () => {
  await seedKhata();
  const c = 'companies/companyA', cashBack = [{id:'r1',amount:100,method:'cash',date:new Date()}];
  const note = (more) => ({invoiceType:'creditNote',status:'sent',invoiceNumber:'CN-0001',grandTotal:100,amountPaid:100,payments:cashBack,createdBy:'staffA',...more});
  const paper = (id) => billOf('staffA',id);
  await assertFails(setDoc(paper('n1'),note({})));
  await assertFails(setDoc(paper('n1'),note({linkedSalesOrderId:'b0'})));
  await assertFails(creditBill('staffA','n1',{note:note({createdBy:'ownerA'})}));
  await assertSucceeds(creditBill('staffA','n1',{note:note({})}));
  await assertFails(setDoc(paper('d1'),note({invoiceType:'debitNote',createdBy:'ownerA'})));
  await assertSucceeds(setDoc(paper('d1'),note({invoiceType:'debitNote'})));
  // None is put on one that is there, and an unfinished one has none.
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(),`${c}/invoices/n2`),note({amountPaid:0,payments:[],createdBy:'ownerA'}));
    await setDoc(doc(ctx.firestore(),`${c}/invoices/n3`),note({status:'draft',amountPaid:0,payments:[],createdBy:'ownerA'}));
  });
  await assertFails(updateDoc(paper('n2'),{payments:cashBack,amountPaid:100}));
  await assertFails(updateDoc(paper('n3'),{status:'sent',payments:cashBack,amountPaid:100,notes:'x'}));
  await assertSucceeds(updateDoc(paper('n3'),{status:'sent',notes:'x'}));
  // A copy of one is unfinished, and has no money on it.
  return assertSucceeds(setDoc(paper('n4'),note({status:'draft',amountPaid:0,payments:[],createdBy:'ownerA'})));
});
await check('a helper cannot take a payment out of a bill or credit it by hand', async () => {
  await seedKhata();
  await assertSucceeds(takeMoney('staffA','r1'));
  await assertFails(updateDoc(billOf('staffA','b0'),{payments:[],amountPaid:0,amountDue:100,status:'sent'}));
  await assertFails(updateDoc(billOf('staffA','b0'),{amountPaid:0,amountDue:100,status:'sent'}));
  await seedKhata();
  await assertFails(updateDoc(billOf('staffA','b0'),{creditedAmount:100,amountDue:0,status:'paid'}));
  await assertFails(updateDoc(billOf('staffA','b0'),{letGoAmount:100,creditedAmount:100,amountDue:0,status:'paid'}));
  // With a credit note it is a refund, and that stays possible.
  return assertSucceeds(creditBill('staffA','cn1'));
});
await check('a bill is credited by a note of its own, and by no more than is on it', async () => {
  await seedKhata();
  await assertFails(creditBill('staffA','cn1',{withNote:false}));
  await assertFails(creditBill('staffA','cn1',{note:{grandTotal:40}}));
  await assertFails(creditBill('staffA','cn1',{note:{linkedSalesOrderId:'b1'}}));
  await assertFails(creditBill('staffA','cn1',{note:{invoiceType:'sales'}}));
  await assertFails(creditBill('staffA','cn1',{note:{status:'draft'}}));
  await assertFails(creditBill('staffA','cn1',{note:{createdBy:'ownerA'}}));
  await assertFails(creditBill('staffA','cn1',{note:{invoiceNumber:''}}));
  await assertFails(creditBill('staffA','cn1',{credited:-50}));
  await assertSucceeds(creditBill('staffA','cn1',{credited:60,note:{grandTotal:60}}));
  // It counts once.
  await assertFails(updateDoc(billOf('staffA','b0'),{creditedAmount:100,linkedCreditNoteId:'cn1'}));
  return assertFails(updateDoc(billOf('staffA','b1'),{creditedAmount:60,linkedCreditNoteId:'cn1'}));
});
// A bill of 5,000 that is paid as [money] says.
const seedPaid = (id, money = {}) => env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),`companies/companyA/invoices/${id}`),
  {invoiceType:'sales',status:'partiallyPaid',invoiceNumber:'INV-0009',customerId:'sharma',grandTotal:5000,amountPaid:0,amountDue:5000,creditedAmount:0,payments:[],...money}));
const paidIn = (id, amount, method = 'cash', more = {}) => ({id,amount,method,date:new Date(2026,11,24,18),referenceNumber:'',...more});
await check('what was paid on a bill stays as it was written, and new payments say how much more', async () => {
  await seedKhata();
  const first = paidIn('p1',1000.5), b = billOf('staffA','big');
  const pay = (payments, amountPaid) => updateDoc(b,{payments,amountPaid,amountDue:5000-amountPaid,updatedAt:new Date()});
  await seedPaid('big',{payments:[first],amountPaid:1000.5,amountDue:3999.5});
  await assertFails(pay([first],2000));
  await assertFails(pay([first,paidIn('p2',1)],2000));
  await assertFails(pay([first,paidIn('p2',5000),paidIn('p3',-5000)],1000.5));
  await assertFails(pay([],1000.5));
  for (const other of [{amount:0},{method:'upi'},{date:new Date(2026,10,1)},{id:'p9'}]) {
    await assertFails(pay([{...first,...other}],1000.5));
    await assertFails(pay([{...first,...other},paidIn('p2',500)],1500.5));
  }
  await assertSucceeds(pay([first,paidIn('p2',599.5,'upi')],1600));
  // It was UPI after all: whoever counts the drawer says so.
  await seedPerson('till',{canViewInvoices:true,canRecordPayments:true,canManageRegisterSessions:true});
  await seedPaid('big',{payments:[first],amountPaid:1000.5,amountDue:3999.5});
  await assertFails(updateDoc(b,{payments:[{...first,method:'upi'}],updatedAt:new Date()}));
  return assertSucceeds(updateDoc(billOf('till','big'),{payments:[{...first,method:'upi'}],updatedAt:new Date()}));
});
await check('a payment that names a slip stands on one of this step', async () => {
  await seedKhata();
  const c = 'companies/companyA';
  const pay = (lines, { slip = { amount:400 }, id = 'r5' } = {}) => {
    const db = as('staffA'), step = writeBatch(db);
    if (slip) step.set(doc(db,`${c}/receipts/${id}`),{partyId:'sharma',side:'customer',kind:'taken',ways:inCash(slip.amount),letGo:0,state:'ok',sentBy:'staffA',date:new Date(),...slip});
    const sum = lines.reduce((all, line) => all+line.amount, 0);
    step.update(doc(db,`${c}/invoices/big`),{payments:lines,amountPaid:sum,amountDue:5000-sum,updatedAt:new Date()});
    return step.commit();
  };
  await seedPaid('big');
  await assertFails(pay([paidIn('kh.r5.0',400)],{slip:null}));
  await assertFails(pay([paidIn('kh.r5.0',401)]));
  await assertFails(pay([paidIn('kh.r5.0',300),paidIn('kh.r5.1',300,'upi')]));
  await assertFails(pay([paidIn('kh.r5.0',100),paidIn('kh.other.0',100)]));
  await assertFails(pay([paidIn('p1',100),paidIn('p2',100)]));
  // Two ways in one step.
  await assertSucceeds(pay([paidIn('kh.r5.0',300.25),paidIn('kh.r5.1',99.75,'upi')]));
  // The slip is there now, and covers nothing more.
  await seedPaid('big');
  await assertFails(pay([paidIn('kh.r5.0',100)],{slip:null}));
  const made = (payments) => setDoc(billOf('staffA','new'),{invoiceType:'sales',status:'paid',invoiceNumber:'INV-0010',grandTotal:300,amountPaid:300,createdBy:'staffA',payments});
  await assertFails(made([paidIn('kh.r5.9',300)]));
  await assertFails(made([paidIn('pay-1',200),paidIn('kh.r5.9',100)]));
  return assertSucceeds(made([paidIn('pay-1',200),paidIn('pay-2',100,'upi')]));
});
await check('kept money on a bill comes out of the khata in the same step', async () => {
  const c = 'companies/companyA';
  // 500 are kept for Sharma. [lines] go on the bill, and [left] stays in the khata.
  const use = async (lines, left, { slip = {}, made = false } = {}) => {
    await seedKhata({ khata:{ side:'customer', old:0, oldLeft:0, kept:500 } });
    await seedPaid('big');
    const db = as('staffA'), step = writeBatch(db), at = new Date();
    const sum = lines.reduce((all, line) => all+line.amount, 0);
    if (slip) step.set(doc(db,`${c}/receipts/r6`),{partyId:'sharma',side:'customer',kind:'used',amount:0,ways:inCash(slip.amount ?? 0),letGo:0,kept:0,state:'ok',sentBy:'staffA',date:at,...slip});
    if (left !== null) step.update(doc(db,`${c}/khata/sharma`),{kept:left,lastReceipt:'r6',lastBill:'new',updatedAt:at,updatedBy:'staffA'});
    if (made) step.set(doc(db,`${c}/invoices/new`),{invoiceType:'sales',status:'paid',invoiceNumber:'INV-0010',customerId:'sharma',grandTotal:sum,amountPaid:sum,createdBy:'staffA',payments:lines,updatedAt:at});
    else step.update(doc(db,`${c}/invoices/big`),{payments:lines,amountPaid:sum,amountDue:5000-sum,updatedAt:at});
    return step.commit();
  };
  const kept = (sum) => paidIn('kh.r6.0',sum,'advance');
  await assertFails(use([kept(500)],null));
  await assertFails(use([kept(500)],100));
  await assertFails(use([paidIn('p1',500,'advance')],0,{slip:null}));
  await assertSucceeds(use([kept(500)],0));
  // 700 were given on top: 400 for the bill, and 300 are kept again.
  await assertSucceeds(use([kept(500),paidIn('kh.r6.1',400)],300,{slip:{kind:'taken',amount:700,kept:300}}));
  await assertFails(use([kept(500)],500,{slip:{kind:'taken',amount:1,kept:500}}));
  // With a new bill it needs no slip.
  await assertFails(use([paidIn('pay-1',100),paidIn('new-kept',400,'advance')],500,{slip:null,made:true}));
  await assertSucceeds(use([paidIn('pay-1',100),paidIn('new-kept',400,'advance')],100,{slip:null,made:true}));
  // Everybody at the table pays a part.
  const parts = Array.from({ length:9 }, (_, i) => paidIn(`pay-${i}`,50,i % 2 ? 'upi' : 'cash'));
  await assertFails(use([...parts,paidIn('kh.r6.9',50)],500,{slip:null,made:true}));
  return assertSucceeds(use([...parts,paidIn('new-kept',50,'advance')],450,{slip:null,made:true}));
});
await check('a slip says in which ways the money came, and for whom', async () => {
  await seedKhata();
  const c = 'companies/companyA';
  const slip = (more) => ({partyId:'sharma',side:'customer',kind:'taken',amount:300,ways:inCash(300),letGo:0,state:'ok',sentBy:'staffA',date:new Date(),...more});
  await assertFails(setDoc(slipOf('staffA','r7'),slip({ways:[]})));
  await assertFails(setDoc(slipOf('staffA','r7'),slip({ways:inCash(200)})));
  await assertFails(setDoc(slipOf('staffA','r7'),slip({ways:[{method:'advance',amount:300}]})));
  await assertFails(setDoc(slipOf('staffA','r7'),slip({ways:[...inCash(500),{method:'upi',amount:-200}]})));
  await assertFails(setDoc(slipOf('staffA','r7'),slip({kind:'used'})));
  await assertSucceeds(setDoc(slipOf('staffA','r7'),slip({ways:[...inCash(200.5),{method:'upi',amount:99.5}]})));
  // It is of the person the bill is for, and of the same side.
  const pay = (more) => {
    const db = as('staffA'), step = writeBatch(db);
    step.set(doc(db,`${c}/receipts/r8`),slip(more));
    step.update(doc(db,`${c}/invoices/big`),{payments:[paidIn('kh.r8.0',300)],amountPaid:300,amountDue:4700,updatedAt:new Date()});
    return step.commit();
  };
  await seedPaid('big');
  await assertFails(pay({side:'supplier'}));
  await assertFails(pay({partyId:'gupta'}));
  await assertSucceeds(pay({}));
  await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(),`${c}/receipts/r8`)));
  await seedPaid('big',{invoiceType:'purchase',customerId:'',vendorId:'gupta'});
  await assertFails(pay({}));
  return assertSucceeds(pay({side:'supplier',partyId:'gupta'}));
});
await check('ten rupees of one bill, in however many steps', async () => {
  await seedKhata();
  const letGo = (uid, sum) => updateDoc(billOf(uid,'big'),{letGoAmount:sum,creditedAmount:sum,amountDue:5000-sum});
  await seedPaid('big');
  await assertSucceeds(letGo('staffA',6));
  await assertSucceeds(letGo('staffA',10));
  await assertFails(letGo('staffA',11));
  await assertSucceeds(letGo('managerA',50));
  await assertFails(letGo('staffA',50.5));
  // The last 40 paise go with the last payment, also where the owner let go more.
  return assertSucceeds(updateDoc(billOf('staffA','big'),{payments:[paidIn('p1',4949.6)],amountPaid:4949.6,letGoAmount:50.4,creditedAmount:50.4,amountDue:0,status:'paid'}));
});
await check('a customers bill is called off by who may change bills, a suppliers with its goods', async () => {
  await seedKhata();
  await seedPaid('theirs',{invoiceType:'purchase',status:'sent',customerId:'',vendorId:'gupta'});
  await assertFails(updateDoc(billOf('staffA','b0'),{status:'cancelled',updatedAt:new Date()}));
  await assertFails(updateDoc(billOf('staffA','b0'),{status:'gone',updatedAt:new Date()}));
  await assertSucceeds(updateDoc(billOf('staffA','b0'),{status:'overdue',updatedAt:new Date()}));
  await assertSucceeds(updateDoc(billOf('managerA','b0'),{status:'cancelled',updatedAt:new Date()}));
  return assertSucceeds(updateDoc(billOf('staffA','theirs'),{status:'cancelled',amountDue:0,updatedAt:new Date()}));
});
await check('a khata stays that of a customer, or that of a supplier', async () => {
  await seedKhata();
  await seedPerson('buyer',{canViewInvoices:true,canEditVendors:true});
  await assertFails(updateDoc(khataOf('staffA'),{side:'supplier'}));
  await assertFails(updateDoc(khataOf('managerA'),{side:'supplier'}));
  await assertFails(updateDoc(khataOf('buyer'),{side:'supplier',oldLeft:0}));
  await assertFails(updateDoc(khataOf('buyer'),{oldLeft:0}));
  // The owner puts a mistake right.
  return assertSucceeds(updateDoc(khataOf('ownerA'),{side:'supplier'}));
});
await check('a sum is a number that ends, on a slip and in a khata', async () => {
  await seedKhata();
  const slip = (more) => setDoc(slipOf('staffA','r1'),{partyId:'sharma',amount:5,ways:inCash(5),state:'ok',sentBy:'staffA',...more});
  for (const no of [Infinity, NaN, -1, '5', null, [5]]) {
    await assertFails(slip({amount:no}));
    await assertFails(slip({letGo:no}));
    await assertFails(updateDoc(khataOf('managerA'),{kept:no}));
    await assertFails(updateDoc(khataOf('managerA'),{oldLeft:no}));
  }
  await assertSucceeds(updateDoc(khataOf('managerA'),{oldLeft:12.5,kept:0}));
  return assertSucceeds(slip({}));
});
await check('money is given back out of what was kept, and the khata says so', async () => {
  const c = 'companies/companyA';
  const back = (amount, khata, party = 'sharma') => {
    const db = as('staffA'), step = writeBatch(db);
    step.set(doc(db,`${c}/receipts/g1`),{partyId:party,side:'customer',kind:'givenBack',amount,letGo:0,state:'ok',sentBy:'staffA',ways:[{method:'cash',amount}],date:new Date()});
    if (khata) step.update(doc(db,`${c}/khata/sharma`),{keptFor:{},lastReceipt:'g1',updatedAt:new Date(),updatedBy:'staffA',...khata});
    return step.commit();
  };
  await seedKhata({ khata:{ side:'customer', old:0, oldLeft:0, kept:500 } });
  await assertFails(back(200));
  await assertFails(back(200,{kept:400}));
  await assertFails(back(200,{kept:300,lastReceipt:'other'}));
  await assertFails(back(200,{kept:300},'gupta'));
  await assertSucceeds(back(200,{kept:300}));
  // GiveBackService: a supplier pays for what the van took.
  return assertSucceeds(setDoc(slipOf('staffA','took_9'),{partyId:'gupta',side:'supplier',kind:'givenBack',amount:500,ways:inCash(500),letGo:0,state:'ok',sentBy:'staffA'}));
});
await check('who may not see bills sees no khata and no slips', async () => {
  await seedKhata();
  await assertSucceeds(takeMoney('staffA','r1'));
  await assertFails(getDoc(khataOf('blindA')));
  await assertFails(getDoc(slipOf('blindA','r1')));
  await assertFails(getDoc(khataOf('ownerB')));
  await assertFails(getDoc(slipOf('ownerB','r1')));
  return assertSucceeds(getDocs(collection(as('staffA'),'companies/companyA/receipts')));
});
await check('a supplier\'s old balance needs the right to change suppliers', async () => {
  await seedKhata();
  await assertFails(setDoc(khataOf('managerA','metro'),{partyId:'metro',side:'supplier',old:500,oldLeft:500}));
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/roles/manager'),{name:'Manager',permissions:{...STAFF_ROLE,canEditVendors:true}}));
  return assertSucceeds(setDoc(khataOf('managerA','metro'),{partyId:'metro',side:'supplier',old:500,oldLeft:500}));
});

// --- A name slip becomes a bill ----------------------------------------------
// Whoever makes bills hands out what is tied up for somebody, with the money they
// gave for it, also without a right on kept goods or on money. Only together with
// the bill, and only what the bill says.
const BILLER = {canViewInvoices:true, canCreateInvoices:true, canStockOut:true, canUseFastPos:true};
async function seedSlip(rights = BILLER) {
  await seedCounter();
  await seedPerson('biller', rights);
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore(), c = 'companies/companyA';
    await setDoc(doc(db,`${c}/stockHolds/s1-0`),{productId:'line0',quantity:3,consumedQuantity:0,releasedQuantity:0,status:'active',sourceType:'slip',sourceId:'s1',customerName:'Sharma',price:920,createdBy:'ownerA'});
    await setDoc(doc(db,`${c}/stockHolds/o1-0`),{productId:'line0',quantity:1,consumedQuantity:0,releasedQuantity:0,status:'active',sourceType:'sales_order',sourceId:'o1',createdBy:'ownerA'});
    await setDoc(doc(db,`${c}/khata/sharma`),{partyId:'sharma',side:'customer',partyName:'Sharma',old:0,oldLeft:0,kept:500,keptFor:{s1:500}});
    await setDoc(doc(db,`${c}/invoices/old`),{status:'paid',customerId:'sharma',nameSlipId:'s1',amountPaid:500,updatedAt:new Date(2026,11,1)});
  });
}
function slipBill({ uid = 'biller', bill = {}, hold = {}, khata = {}, line = 's1-0', withBill = true, at = new Date() } = {}) {
  const db = as(uid), c = 'companies/companyA';
  return runTransaction(db, async (txn) => {
    const seq = await txn.get(doc(db,`${c}/billingSequences/default`));
    const next = seq.data().nextInvoiceNumber;
    await txn.get(doc(db,`${c}/stockHolds/${line}`));
    await txn.get(doc(db,`${c}/khata/sharma`));
    if (withBill) {
      txn.set(seq.ref,{nextInvoiceNumber:next+1},{merge:true});
      txn.set(doc(db,`${c}/invoices/b1`),{status:'paid',invoiceNumber:`INV-${next}`,customerId:'sharma',nameSlipId:'s1',grandTotal:1840,amountPaid:1840,createdBy:uid,updatedAt:at,...bill});
      txn.update(doc(db,c),{'counts.invoices':increment(1)});
    }
    if (hold) txn.update(doc(db,`${c}/stockHolds/${line}`),{consumedQuantity:2,releasedQuantity:0,status:'partially_consumed',updatedAt:at,lastConsumedBy:uid,lastConsumedByName:'B',lastConsumedSourceType:'invoice',lastConsumedSourceId:'b1',...hold});
    if (khata) txn.update(doc(db,`${c}/khata/sharma`),{kept:0,keptFor:{},lastBill:'b1',updatedAt:at,updatedBy:uid,...khata});
    txn.update(doc(db,`${c}/products/line0`),{quantity:3,locationQuantities:{Main:3},heldQuantity:1,updatedAt:at});
    txn.set(doc(db,`${c}/transactions/t1`),{type:'stock_out',quantity:2,userId:uid});
    txn.set(doc(db,`${c}/auditLogs/sale_b1`),{action:'counter_sale',userId:uid});
  });
}
await check('who only makes bills hands out a slip with its bill and its money', async () => {
  await seedSlip();
  return assertSucceeds(slipBill());
});
await check('a part of it, or without touching the money', async () => {
  await seedSlip();
  await assertSucceeds(slipBill({ hold:{ consumedQuantity:1 }, khata:null }));
  await seedSlip();
  // Nothing is left on the slip, so the rest is theirs for any bill.
  return assertSucceeds(slipBill({ khata:{ kept:500, keptFor:{} } }));
});
await check('the goods of a slip do not leave without its bill', async () => {
  await seedSlip();
  await assertFails(slipBill({ withBill:false, khata:null }));
  await assertFails(slipBill({ bill:{ nameSlipId:'other' }, khata:null }));
  await assertFails(slipBill({ bill:{ status:'draft' }, khata:null }));
  // A bill that lay there already does not cover it.
  await assertFails(slipBill({ hold:{ lastConsumedSourceId:'old' }, khata:null }));
  await assertFails(slipBill({ bill:{ updatedAt:new Date(2026,0,1) }, khata:null }));
  // Nor does somebody else's name.
  return assertFails(slipBill({ hold:{ lastConsumedBy:'ownerA' }, khata:null }));
});
await check('a bill hands out a slip in the step that makes it, and not again', async () => {
  const day = new Date(2026,11,1);
  await seedSlip();
  await assertFails(slipBill({ withBill:false, at:day, hold:{ lastConsumedSourceId:'old' }, khata:null }));
  await assertFails(slipBill({ withBill:false, at:day, hold:null, khata:{ lastBill:'old' } }));
  // One that was put down unfinished is made now.
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/companyA/invoices/b1'),
    {status:'draft',invoiceNumber:'',customerId:'sharma',nameSlipId:'s1',amountPaid:0,createdBy:'biller',updatedAt:day}));
  return assertSucceeds(slipBill());
});
await check('no more leaves than is tied up, and nothing else on it changes', async () => {
  await seedSlip();
  await assertFails(slipBill({ hold:{ consumedQuantity:4 }, khata:null }));
  await assertFails(slipBill({ hold:{ consumedQuantity:0 }, khata:null }));
  await assertFails(slipBill({ hold:{ releasedQuantity:1 }, khata:null }));
  await assertFails(slipBill({ hold:{ price:1 }, khata:null }));
  await assertFails(slipBill({ hold:{ customerName:'Me' }, khata:null }));
  await assertFails(slipBill({ line:'o1-0', hold:{ consumedQuantity:1 }, khata:null }));
  return assertFails(slipBill({ line:'o1-0', bill:{ nameSlipId:'o1' }, hold:{ consumedQuantity:1 }, khata:null }));
});
await check('the money goes on the bill of the same person, and nowhere else', async () => {
  await seedSlip();
  await assertFails(slipBill({ withBill:false, hold:null }));
  await assertFails(slipBill({ bill:{ customerId:'gupta' }, hold:null }));
  // The bill says less was paid than is taken away.
  await assertFails(slipBill({ bill:{ amountPaid:100 }, hold:null }));
  await assertFails(slipBill({ khata:{ kept:900 }, hold:null }));
  await assertFails(slipBill({ khata:{ oldLeft:0, old:-500 }, hold:null }));
  await assertFails(slipBill({ khata:{ lastBill:'old' }, hold:null }));
  return assertSucceeds(slipBill({ hold:null }));
});
await check('who may not make bills cannot hand out a slip', async () => {
  await seedSlip({canViewInvoices:true, canStockOut:true});
  return assertFails(slipBill({ khata:null }));
});
await check('the rights that could change what is kept still can', async () => {
  for (const right of ['canReleaseStock','canHoldStock','canConfirmSalesOrders','canEditSalesOrders','canDispatchSalesOrders','canCancelSalesOrders']) {
    await seedSlip({[right]:true});
    await assertSucceeds(updateDoc(doc(as('biller'),'companies/companyA/stockHolds/s1-0'),{releasedQuantity:1,soldQuantity:1}));
  }
  await seedSlip();
  return assertFails(updateDoc(doc(as('biller'),'companies/companyA/stockHolds/s1-0'),{releasedQuantity:1}));
});

console.log('\n--- A COMPANY IS OPENED ONCE ---');
// Everything a shop needs to be deleted with, as after a sign-up.
const seedOwnerRole = (c = 'companyA') => env.withSecurityRulesDisabled((ctx) =>
  setDoc(doc(ctx.firestore(),`companies/${c}/roles/owner`),{name:'Owner',permissions:{canStockIn:true},isSystem:true}));
await check('a company is deleted by whoever opened it, and by nobody else', async () => {
  await seedRemoval();
  await seedOwnerRole();
  const shop = (uid) => doc(as(uid),'companies/companyA');
  for (const uid of ['adminA2','userMgrA','staffA','ownerB','root']) await assertFails(deleteDoc(shop(uid)));
  return assertSucceeds(deleteDoc(shop('ownerA')));
});
await check('the role of the owner stays, whatever becomes of the shop', async () => {
  await seedRemoval();
  await seedOwnerRole();
  const role = (uid) => doc(as(uid),'companies/companyA/roles/owner');
  await assertSucceeds(updateDoc(role('ownerA'),{isSystem:false}));
  for (const uid of ['ownerA','adminA2']) await assertFails(deleteDoc(role(uid)));
  await assertSucceeds(openDoor('root','companyA'));
  await assertFails(deleteDoc(role('root')));
  // One that the shop made for itself goes as always.
  await assertSucceeds(setDoc(doc(as('ownerA'),'companies/companyA/roles/job_x'),{name:'X',permissions:{},isSystem:false}));
  await assertSucceeds(deleteDoc(doc(as('ownerA'),'companies/companyA/roles/job_x')));
  await assertSucceeds(deleteDoc(doc(as('ownerA'),'companies/companyA')));
  for (const uid of ['ownerA','adminA2','root']) await assertFails(deleteDoc(role(uid)));
});
for (const status of ['active','suspended']) {
  await check(`a company that is gone does not come back: it was ${status}`, async () => {
    await seedRemoval();
    await seedOwnerRole();
    await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'companies/companyA'),{status,plan:{planId:'starter',status:'active'}}));
    const shop = (uid) => doc(as(uid),'companies/companyA');
    const fresh = (uid) => ({companyName:'A',adminUid:uid,createdAt:new Date()});
    // Not in one step either.
    const db = as('ownerA'), step = writeBatch(db);
    step.delete(doc(db,'companies/companyA'));
    step.set(doc(db,'companies/companyA'),fresh('ownerA'));
    await assertFails(step.commit());
    await assertSucceeds(deleteDoc(shop('ownerA')));
    for (const uid of ['ownerA','adminA2','mallory','root']) await assertFails(setDoc(shop(uid),fresh(uid)));
    await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA/products/p1'),{quantity:1}));
    // Another one, with an id of its own.
    return assertSucceeds(setDoc(doc(collection(as('ownerA'),'companies')),fresh('ownerA')));
  });
}
await check('nor does one that the server has erased', async () => {
  // Nothing is left of it but the line in the log.
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'platformAuditLogs/purge-companyG'),{actorUid:'root',action:'company.purge',targetId:'companyG',state:'done'}));
  for (const uid of ['mallory','root']) await assertFails(setDoc(doc(as(uid),'companies/companyG'),{companyName:'G',adminUid:uid}));
  return assertSucceeds(setDoc(doc(as('mallory'),'companies/companyH'),{companyName:'H',adminUid:'mallory'}));
});
await check('a new company has a plain id, and nothing on it that is for the platform to write', async () => {
  const open = (id, more = {}) => setDoc(doc(as('newbie'),`companies/${id}`),{companyName:'New',adminUid:'newbie',createdAt:new Date(),...more});
  for (const id of ['x'.repeat(65),'a b','a.b','shop#1','दुकान']) await assertFails(open(id));
  for (const more of [{erasing:true},{erasing:false},{statusNote:'x'},{statusChangedAt:new Date()},{createdBy:'platform'},{createdBy:'newbie'},
                      {counts:'x'},{counts:7},{counts:null},{counts:['products']}]) {
    await assertFails(open('cOdd',more));
  }
  await assertSucceeds(open('x'.repeat(64)));
  await assertSucceeds(open('Shop_2-b',{status:'active',counts:{users:1},settings:{hiddenFeatures:[]}}));
  // As the app does it: with an id the database makes up.
  return assertSucceeds(setDoc(doc(collection(as('newbie'),'companies')),{companyName:'New',adminUid:'newbie',createdAt:new Date()}));
});

console.log('\n--- THE PLATFORM: WHO LOOKS, AND WHO CHANGES ---');
// 'root' and 'second' run the platform. A record without a level is from before there
// were two, and has full rights. 'looker' may look, and that is all.
async function seedPlatform() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'superAdmins/second'),{level:'full'});
    await setDoc(doc(db,'superAdmins/looker'),{level:'look'});
    await setDoc(doc(db,'plans/growth'),{label:'Growth',limits:{products:5000}});
    await setDoc(doc(db,'publicConfig/platform'),{support:{phone:'1800'}},{merge:true});
    await setDoc(doc(db,'platformConfig/ai'),{on:true});
    await setDoc(doc(db,'platformNotes/companyA'),{text:'Pays on the 5th'});
    await setDoc(doc(db,'platformAuditLogs/line1'),{actorUid:'root',action:'plan.set'});
    await setDoc(doc(db,'announcements/all'),{everyone:true,companyId:'',title:'New: khata',live:true});
    await setDoc(doc(db,'companies/companyA/feedback/f1'),{userId:'staffA',message:'Where is the printer?',createdAt:new Date(1)});
    await setDoc(doc(db,'keyTags/KX7M2QPA'),{companyId:'companyA',shop:'A',name:'Sunita'});
  });
}
// What the console changes, and none of it needs a door.
const CONSOLE = {
  'give a company another plan': (db) => updateDoc(doc(db,'companies/companyA'),{plan:{planId:'growth',status:'active',limitOverrides:{users:0},featureOverrides:{boms:true},aiRupees:50}}),
  'stop a company': (db) => updateDoc(doc(db,'companies/companyA'),{status:'suspended',statusNote:'Not paid',statusChangedAt:serverTimestamp()}),
  'change the settings of a company': (db) => updateDoc(doc(db,'companies/companyA'),{'settings.pricingEnabled':false}),
  'change a plan': (db) => updateDoc(doc(db,'plans/growth'),{'limits.products':6000}),
  'make a plan': (db) => setDoc(doc(db,'plans/tiny'),{label:'Tiny',limits:{products:10}}),
  'delete a plan': (db) => deleteDoc(doc(db,'plans/growth')),
  'say something to every app': (db) => setDoc(doc(db,'publicConfig/platform'),{signups:{open:false}},{merge:true}),
  'write app-wide metadata': (db) => updateDoc(doc(db,'metadata/app'),{firstUserCreated:false}),
  'change what the platform goes by': (db) => setDoc(doc(db,'platformConfig/ai'),{on:false}),
  'write a note about a company': (db) => setDoc(doc(db,'platformNotes/companyB'),{text:'Asked for a call'}),
  'send a message': (db) => setDoc(doc(db,'announcements/one'),{everyone:false,companyId:'companyA',title:'Your trial ends on Friday'}),
  'take a message back': (db) => deleteDoc(doc(db,'announcements/all')),
  'answer what a shop wrote': (db) => updateDoc(doc(db,'companies/companyA/feedback/f1'),{state:'answered',reply:'Under More',repliedAt:serverTimestamp(),repliedBy:'root',repliedByName:'H'}),
};
// What reaches into a person's account, or takes a whole company along. The server
// does these, and writes each into the log. An app of a super admin that asks the
// database itself is refused, whatever rights they have.
const BY_THE_SERVER = {
  'delete a company': (db) => deleteDoc(doc(db,'companies/companyA')),
  'change the record of a person': (db) => updateDoc(doc(db,'users/staffA'),{name:'Ravi',companyId:'companyB'}),
  'block a person': (db) => updateDoc(doc(db,'users/staffA'),{blocked:true,blockedAt:serverTimestamp(),blockedBy:'root',blockedNote:'Write to us'}),
  'delete the record of an owner': (db) => deleteDoc(doc(db,'users/ownerA')),
  'delete the record of a person': (db) => deleteDoc(doc(db,'users/staffA')),
  'take a code out of the index': (db) => deleteDoc(doc(db,'joinCodeIndex/ABC123')),
  'take the tag off a key': (db) => deleteDoc(doc(db,'keyTags/KX7M2QPA')),
};
for (const [what, write] of Object.entries(BY_THE_SERVER)) {
  await check(`the app of a super admin does not ${what} by itself`, async () => {
    await seedPlatform();
    for (const uid of ['root','looker']) await assertFails(write(as(uid)));
  });
}
await check('through a door people, codes and tags of that company are looked after', async () => {
  await seedPlatform();
  await assertSucceeds(openDoor('root','companyB'));
  const db = as('root');
  const job = () => updateDoc(doc(db,'users/staffA'),{role:'manager',roleId:'manager'});
  await assertFails(job());
  await assertFails(deleteDoc(doc(db,'joinCodeIndex/ABC123')));
  await assertFails(deleteDoc(doc(db,'keyTags/KX7M2QPA')));
  await assertSucceeds(openDoor('root','companyA'));
  await assertSucceeds(job());
  // Never the owner, never a block, and never into a company they are not in.
  await assertFails(updateDoc(doc(db,'users/ownerA'),{role:'staff',roleId:'staff'}));
  await assertFails(deleteDoc(doc(db,'users/ownerA')));
  await assertFails(updateDoc(doc(db,'users/staffA'),{blocked:true}));
  await assertFails(updateDoc(doc(db,'users/staffA'),{companyId:'companyB'}));
  await assertFails(deleteDoc(doc(db,'companies/companyA')));
  await assertSucceeds(deleteDoc(doc(db,'joinCodeIndex/ABC123')));
  await assertSucceeds(deleteDoc(doc(db,'keyTags/KX7M2QPA')));
  return assertSucceeds(deleteDoc(doc(db,'users/staffA')));
});
await check('a shop does not write what the server says about it', async () => {
  for (const said of [{erasing:true},{createdBy:'platform'},{adminUid:'staffA'}]) {
    await assertFails(updateDoc(doc(as('ownerA'),'companies/companyA'),said));
  }
  return assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{'settings.units':['kg']}));
});
await check('whose a company is, and that it is being erased, only the server says', async () => {
  await seedPlatform();
  const change = (fields) => updateDoc(doc(as('root'),'companies/companyA'),fields);
  // From the console, and through a door to it.
  for (const inside of [false,true]) {
    if (inside) await assertSucceeds(openDoor('root','companyA'));
    for (const said of [{adminUid:'root'},{adminUid:'staffA',status:'active'},{adminUid:deleteField()},{erasing:true},{erasing:deleteField(),adminUid:''}]) {
      await assertFails(change(said));
    }
    await assertSucceeds(change({status:'suspended',statusNote:'Not paid'}));
    await assertSucceeds(change({status:'active',statusNote:'',plan:{planId:'growth',status:'active'},'settings.units':['kg']}));
  }
  // What the server wrote stays when something else changes.
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'companies/companyA'),{erasing:true}));
  await assertFails(change({erasing:false}));
  return assertSucceeds(change({statusNote:'Going'}));
});
for (const [what, write] of Object.entries(CONSOLE)) {
  await check(`with full rights one may ${what}`, async () => {
    for (const uid of ['root','second']) {
      await seed();
      await seedPlatform();
      await assertSucceeds(write(as(uid)));
    }
  });
  await check(`who only looks may not ${what}, nor may another shop`, async () => {
    await seedPlatform();
    await assertFails(write(as('looker')));
    return assertFails(write(as('ownerB')));
  });
}
await check('a code and a tag of a company that is gone are for the server too', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(),'joinCodeIndex/GONE22'),{companyId:'companyGone',companyName:'Gone'});
    await setDoc(doc(ctx.firestore(),'keyTags/KX7M2QPZ'),{companyId:'companyGone',shop:'Gone',name:'x'});
  });
  await assertFails(deleteDoc(doc(as('root'),'joinCodeIndex/GONE22')));
  return assertFails(deleteDoc(doc(as('root'),'keyTags/KX7M2QPZ')));
});

const ONLY_THEIRS = ['platformConfig','platformNotes','platformAuditLogs','platformDoors','superAdmins'];
await check('who only looks sees a company as its people do, and what the platform knows', async () => {
  await seedPlatform();
  await assertSucceeds(openDoor('second','companyB'));
  for (const uid of ['looker','root']) {
    const db = as(uid);
    for (const all of [...ONLY_THEIRS,'companies','users','plans','publicConfig','announcements','keyTags','companies/companyA/imports/l1/parts',
                       ...['products','members','removedMembers','roles','invoices','khata','feedback','auditLogs','budgets'].flatMap((c) => [`companies/companyA/${c}`,`companies/companyB/${c}`])]) {
      await assertSucceeds(getDocs(collection(db,all)));
    }
    for (const one of ['companies/companyB','companies/companyB/products/p9','users/ownerB','users/nobody','superAdmins/second',
                       'platformDoors/second','platformConfig/ai','platformNotes/companyA','platformAuditLogs/line1']) {
      await assertSucceeds(getDoc(doc(db,one)));
    }
  }
});
await check('the digits of the keys are for those who may also work in a shop', async () => {
  await giveKey('ownerA','sunita');
  await seedPlatform();
  const one = (uid) => getDoc(doc(as(uid),'companies/companyA/keys/sunita'));
  const all = (uid) => getDocs(collection(as(uid),'companies/companyA/keys'));
  for (const read of [one,all]) {
    await assertFails(read('looker'));
    for (const uid of ['root','second']) await assertSucceeds(read(uid));
  }
  // The tag with the names is no secret from them.
  return assertSucceeds(getDocs(collection(as('looker'),'keyTags')));
});
// What Nova remembers and was asked to do, what the server has counted and learned,
// the photographed bills it took in. And anything it may begin to write one day.
const OF_THE_SERVER = ['ai_sessions','ai_pending','ai_usage','bill_commits','something_new'];
await check('what only the server keeps under a company is seen with full rights alone, and changed by nobody', async () => {
  await seedPlatform();
  await env.withSecurityRulesDisabled(async (ctx) => {
    for (const kind of OF_THE_SERVER) await setDoc(doc(ctx.firestore(),`companies/companyA/${kind}/one`),{by:'staffA'});
  });
  await assertSucceeds(openDoor('root','companyA'));
  for (const kind of OF_THE_SERVER) {
    const one = (uid, id = 'one') => doc(as(uid),`companies/companyA/${kind}/${id}`);
    await assertSucceeds(getDoc(one('root')));
    await assertSucceeds(getDocs(collection(as('root'),`companies/companyA/${kind}`)));
    for (const uid of ['looker','ownerA','staffA']) {
      await assertFails(getDoc(one(uid)));
      await assertFails(getDocs(collection(as(uid),`companies/companyA/${kind}`)));
    }
    for (const uid of ['root','ownerA','staffA']) {
      await assertFails(setDoc(one(uid,'two'),{by:uid}));
      await assertFails(updateDoc(one(uid),{by:uid}));
      await assertFails(deleteDoc(one(uid)));
    }
  }
});
await check('every collection of a shop says what support may do in it', () => {
  // Either an admin may do everything there, then it stands in the first list and has
  // no line for support. Or a rule binds them, then support has a line beside it. Or
  // only the server writes it.
  const rules = fs.readFileSync(RULES,'utf8');
  const [shop, rest] = rules.split('match /companies/{companyId} {')[1].split('match /{kind}/{document=**} {');
  const listed = (name) => new Set([...rest.split(`function ${name}()`)[1].split(']')[0].matchAll(/'(\w+)'/g)].map((m) => m[1]));
  const open = listed('isOpenToAdmins'), bound = listed('hasItsOwnLine');
  const blocks = shop.split(/\n {6}match \//).slice(1);
  if (blocks.length < 40) throw new Error(`only ${blocks.length} collections were found`);
  for (const block of blocks) {
    const kind = block.split('/')[0], hasLine = block.includes('hasDoorTo(companyId)');
    const right = block.includes('allow read, write: if false;') ? !hasLine && !open.has(kind) && !bound.has(kind)
      : kind === 'keys' ? hasLine && !open.has(kind) && !bound.has(kind)
      : hasLine ? bound.has(kind) && !open.has(kind)
      : open.has(kind) && !bound.has(kind);
    if (!right) throw new Error(`${kind}: what may support do there?`);
    open.delete(kind);
    bound.delete(kind);
  }
  if (open.size + bound.size) throw new Error(`no rule for ${[...open,...bound]}`);
});
await check('and changes nothing inside a company', async () => {
  await seedPlatform();
  const at = (path) => doc(as('looker'),`companies/companyA/${path}`);
  await assertFails(setDoc(at('products/pNew'),{name:'X',quantity:1}));
  await assertFails(updateDoc(at('products/p1'),{quantity:1}));
  await assertFails(deleteDoc(at('products/p1')));
  await assertFails(setDoc(at('members/looker'),{uid:'looker',role:'admin',roleId:'admin'}));
  await assertFails(openDoor('looker','companyA'));
  return assertFails(updateDoc(at('products/p1'),{quantity:1}));
});
await check('what only the platform knows is for nobody else', async () => {
  await seedPlatform();
  await assertSucceeds(openDoor('second','companyA'));
  const nobody = env.unauthenticatedContext().firestore();
  for (const db of [as('ownerA'),as('x'),nobody]) {
    for (const all of ONLY_THEIRS) await assertFails(getDocs(collection(db,all)));
    for (const one of ['platformConfig/ai','platformNotes/companyA','platformAuditLogs/line1','platformDoors/second','superAdmins/root']) {
      await assertFails(getDoc(doc(db,one)));
    }
  }
});
await check('no app gives or takes the right to run the platform', async () => {
  await seedPlatform();
  for (const uid of ['looker','root','ownerA']) {
    await assertFails(setDoc(doc(as(uid),'superAdmins/looker'),{level:'full'}));
    await assertFails(updateDoc(doc(as(uid),'superAdmins/looker'),{level:'full'}));
    await assertFails(deleteDoc(doc(as(uid),'superAdmins/second')));
  }
});
await check('only the word full, or no word at all, is full rights', async () => {
  for (const level of ['look','Full','',null,true,['full']]) {
    await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'superAdmins/root'),{level}));
    await assertSucceeds(getDocs(collection(as('root'),'companies')));
    await assertFails(updateDoc(doc(as('root'),'companies/companyA'),{status:'suspended'}));
  }
});
// PlatformLog.addTo.
const lineOf = (uid, action, more = {}) => ({actorUid:uid,action,targetType:'company',targetId:'companyA',targetName:'A',companyId:'companyA',timestamp:serverTimestamp(),...more});
await check('a line in the log is in ones own name, and stays as it is', async () => {
  await seedPlatform();
  const line = (uid, actorUid) => setDoc(doc(as(uid),`platformAuditLogs/${uid}_${actorUid}`),{actorUid,action:'inspect.enter',timestamp:serverTimestamp()});
  await assertSucceeds(line('root','root'));
  // Whoever only looks writes that down as well.
  await assertSucceeds(line('looker','looker'));
  await assertFails(line('root','second'));
  await assertFails(line('ownerA','ownerA'));
  await assertFails(setDoc(doc(as('root'),'platformAuditLogs/unsigned'),{action:'plan.set',timestamp:serverTimestamp()}));
  // Nor is a line written for another day.
  await assertFails(setDoc(doc(as('root'),'platformAuditLogs/late'),{actorUid:'root',action:'plan.set',timestamp:new Date(1)}));
  await assertFails(setDoc(doc(as('root'),'platformAuditLogs/never'),{actorUid:'root',action:'plan.set'}));
  await assertFails(updateDoc(doc(as('root'),'platformAuditLogs/line1'),{action:'nothing'}));
  return assertFails(deleteDoc(doc(as('root'),'platformAuditLogs/line1')));
});
await check('the email in a line is the one they signed in with, or it is left out', async () => {
  await seedPlatform();
  const mail = {email:'root@s.com'};
  const line = (claims, more) => setDoc(doc(collection(as('root',claims),'platformAuditLogs')),lineOf('root','plan.set',more));
  await assertSucceeds(line(mail,{actorEmail:'root@s.com'}));
  await assertSucceeds(line(mail,{}));
  await assertSucceeds(line({},{}));
  for (const actorEmail of ['second@s.com','Root@s.com','',null]) await assertFails(line(mail,{actorEmail}));
  return assertFails(line({},{actorEmail:'root@s.com'}));
});
await check('whoever only looks writes down that they went in and came out, and nothing else', async () => {
  await seedPlatform();
  const line = (uid, action) => setDoc(doc(collection(as(uid),'platformAuditLogs')),lineOf(uid,action));
  for (const action of ['inspect.enter','inspect.exit']) {
    for (const uid of ['looker','root']) await assertSucceeds(line(uid,action));
  }
  for (const action of ['plan.set','company.purge','company.download','person.block','work.enter','inspect.enter.x','',null]) await assertFails(line('looker',action));
  await assertFails(setDoc(doc(collection(as('looker'),'platformAuditLogs')),{actorUid:'looker',timestamp:serverTimestamp()}));
  for (const action of ['plan.set','company.download','work.enter']) await assertSucceeds(line('root',action));
});
await check('how far something came, and that a company was erased, is written by the server', async () => {
  await seedPlatform();
  const line = (id, more = {}, uid = 'root') => setDoc(doc(as(uid),'platformAuditLogs',id),lineOf(uid,'inspect.enter',more));
  for (const id of ['purge-companyA','purge-','purge-x\ny']) {
    await assertFails(line(id));
    await assertFails(line(id,{},'looker'));
  }
  for (const state of ['begun','done','',null]) await assertFails(line('one',{state}));
  await assertSucceeds(line('one'));
  return assertSucceeds(line('my-purge-1'));
});
await check('a change and its line in the log are one step', async () => {
  await seedPlatform();
  const stop = (uid, actorUid = uid) => {
    const db = as(uid), step = writeBatch(db);
    step.update(doc(db,'companies/companyA'),{status:'suspended',statusNote:'Not paid'});
    step.set(doc(db,`platformAuditLogs/stop_${uid}`),{actorUid,action:'status.suspended',targetId:'companyA',timestamp:serverTimestamp()});
    return step.commit();
  };
  await assertFails(stop('root','second'));
  await assertFails(stop('looker'));
  return assertSucceeds(stop('root'));
});

console.log('\n--- THE PLATFORM: A DOOR INTO ONE COMPANY ---');
// One that is there, whatever the rules would say to it.
const seedDoor = (uid, companyId, hours = 8) => env.withSecurityRulesDisabled((ctx) =>
  setDoc(doc(ctx.firestore(),`platformDoors/${uid}`),{companyId,companyName:'The shop',openedAt:new Date(),until:new Date(Date.now()+hours*HOUR)}));
await check('a door names one company, and closes after twelve hours at the latest', async () => {
  await assertSucceeds(openDoor('root','companyA'));
  // Into another company, or for longer: it is opened anew.
  await assertSucceeds(openDoor('root','companyB',{hours:11.9}));
  await assertFails(updateDoc(doc(as('root'),'platformDoors/root'),{until:new Date(Date.now()+11*HOUR)}));
  for (const hours of [12.1,24*365,0,-1]) await assertFails(openDoor('root','companyA',{hours}));
  for (const wrong of [{until:null},{until:'tonight'},{until:Date.now()+HOUR},{openedAt:new Date()},{openedAt:new Date(Date.now()+HOUR)},
                       {companyId:''},{companyId:null},{companyId:'gone'},{companyId:['companyA']},{companyName:7},{note:'x'}]) {
    await assertFails(openDoor('root','companyA',wrong));
  }
  for (const field of ['companyId','companyName','openedAt','until']) {
    const door = doorTo('companyA');
    delete door[field];
    await assertFails(setDoc(doc(as('root'),'platformDoors/root'),door));
  }
});
await check('one opens and closes only ones own door, and all of them see it', async () => {
  await seedPlatform();
  await assertSucceeds(openDoor('second','companyB'));
  await assertFails(setDoc(doc(as('root'),'platformDoors/second'),doorTo('companyA')));
  await assertFails(deleteDoc(doc(as('root'),'platformDoors/second')));
  await assertSucceeds(getDoc(doc(as('root'),'platformDoors/second')));
  for (const uid of ['looker','ownerA','x']) await assertFails(openDoor(uid,'companyA'));
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(),'platformDoors/x'),doorTo('companyA')));
  await assertSucceeds(deleteDoc(doc(as('second'),'platformDoors/second')));
  return assertFails(updateDoc(doc(as('second'),'companies/companyB/products/p9'),{quantity:1}));
});
await check('going in and coming out are written down in the same step', async () => {
  await seedPlatform();
  // SuperAdminService.enterCompany and leaveCompany.
  const go = (uid, action, door) => {
    const email = `${uid}@s.com`, db = as(uid,{email}), step = writeBatch(db), mine = doc(db,`platformDoors/${uid}`);
    if (door === 'opens') step.set(mine,doorTo('companyA',{hours:11.5}));
    if (door === 'closes') step.delete(mine);
    step.set(doc(collection(db,'platformAuditLogs')),lineOf(uid,action,{actorEmail:email}));
    return step.commit();
  };
  const write = () => setDoc(doc(collection(as('root'),'companies/companyA/products')),{name:'X',quantity:1});
  await assertSucceeds(go('looker','inspect.enter'));
  await assertFails(go('looker','work.enter','opens'));
  await assertSucceeds(go('root','work.enter','opens'));
  await assertSucceeds(write());
  await assertSucceeds(go('root','work.exit','closes'));
  return assertFails(write());
});
await check('a door leads into one company and into no other', async () => {
  await seedPlatform();
  const writes = (c, p) => [
    () => setDoc(doc(as('root'),`${c}/products/pNew`),{name:'X',quantity:1}),
    () => updateDoc(doc(as('root'),`${c}/products/${p}`),{quantity:1}),
    () => setDoc(doc(as('root'),`${c}/roles/job_x`),{name:'X',permissions:{canStockIn:true},isSystem:false}),
    () => setDoc(doc(as('root'),`${c}/members/newbie`),{uid:'newbie',role:'manager',roleId:'manager'}),
    () => setDoc(doc(as('root'),`${c}/imports/l1/parts/0`),{by:'root',lines:'[]'}),
    () => deleteDoc(doc(as('root'),`${c}/products/${p}`)),
  ];
  await assertSucceeds(openDoor('root','companyA'));
  for (const write of writes('companies/companyA','p1')) await assertSucceeds(write());
  for (const write of writes('companies/companyB','p9')) await assertFails(write());
  // Into the other one now, and with that out of the first.
  await assertSucceeds(openDoor('root','companyB'));
  for (const write of writes('companies/companyB','p9')) await assertSucceeds(write());
  return assertFails(writes('companies/companyA','p1')[0]());
});
await check('a door that has closed leads nowhere, nor does that of somebody else', async () => {
  await seedPlatform();
  const write = (uid, c = 'companyA') => setDoc(doc(as(uid),`companies/${c}/products/pNew`),{name:'X',quantity:1});
  await seedDoor('root','companyA',-0.01);
  await assertFails(write('root'));
  await seedDoor('second','companyA');
  await assertFails(write('root'));
  await assertSucceeds(write('second'));
  // Full rights are asked for each time, and not only when it is opened.
  await seedDoor('looker','companyA');
  await assertFails(write('looker'));
  await seedDoor('mallory','companyB');
  await assertFails(write('mallory','companyB'));
  // It is open before one goes in.
  const db = as('root'), step = writeBatch(db);
  step.set(doc(db,'platformDoors/root'),doorTo('companyB'));
  step.set(doc(db,'companies/companyB/products/pNew'),{name:'X',quantity:1});
  return assertFails(step.commit());
});
await check('through a door support sells, takes back and takes money, as at the counter', async () => {
  await seedCounter(100);
  await assertSucceeds(openDoor('root','companyA'));
  await assertSucceeds(counterSale('root','s1',{lines:100,order:true}));
  await assertSucceeds(counterRefund('root','r1',{order:true}));
  await seedKhata({ bills:60 });
  await assertSucceeds(openDoor('root','companyA'));
  return assertSucceeds(takeMoney('root','r1',{ bills:60, letGo:50 }));
});
await check('and brings a whole list, and takes it back', async () => {
  await seedLists({plan:{planId:'growth',status:'active',limitOverrides:{users:5}},counts:{users:3,products:7,invoices:900}});
  await assertSucceeds(openDoor('root','companyA'));
  await assertSucceeds(begin('root'));
  await assertSucceeds(bring('root'));
  return assertSucceeds(takeBack('root',{ids:Array.from({length:120},(_,i)=>`n0_${i}`)}));
});
await check('and takes on a person with a key, lets one go, and changes the code', async () => {
  await seedRemoval();
  await assertFails(giveKey('root','sunita'));
  await assertFails(removeAndChangeCode('root','staffA'));
  await assertSucceeds(openDoor('root','companyA'));
  await assertSucceeds(giveKey('root','sunita'));
  await assertSucceeds(getDocs(collection(as('sunita'),'companies/companyA/products')));
  await assertSucceeds(updateDoc(doc(as('root'),`keyTags/${NUMBER}`),{shop:'A and Sons'}));
  return assertSucceeds(removeAndChangeCode('root','staffA',{invite:'PRE001'}));
});
await check('a person, a code and a tag are made for the company behind the door', async () => {
  const person = (companyId, more = {}) => setDoc(doc(as('root'),'users/newbie'),{uid:'newbie',email:'n@a.com',role:'manager',roleId:'manager',companyId,permissions:{},companyMemberships:[{companyId}],...more});
  const code = (companyId, more = {companyName:'A'}) => setDoc(doc(as('root'),'joinCodeIndex/NEWCD7'),{companyId,...more});
  const tag = (companyId, more = {}) => setDoc(doc(as('root'),'keyTags/KX7M2QPB'),{companyId,shop:'A',name:'x',...more});
  for (const make of [person,code,tag]) await assertFails(make('companyA'));
  await assertSucceeds(openDoor('root','companyB'));
  for (const make of [person,code,tag]) await assertFails(make('companyA'));
  await assertSucceeds(openDoor('root','companyA'));
  // They look as they do when the shop makes them.
  await assertFails(person('companyA',{permissions:{canStockIn:true}}));
  await assertFails(person(''));
  await assertFails(code('companyA',{}));
  await assertFails(code('companyA',{companyName:5}));
  await assertFails(tag('companyA',{digits:'471902'}));
  await assertSucceeds(person('companyA',{permissions:{canStockIn:true},permissionsCompanyId:'companyA'}));
  for (const make of [code,tag]) await assertSucceeds(make('companyA'));
  // A tag stays with its shop.
  return assertFails(tag('companyB'));
});
await check('a door gives support no place of its own in the shop', async () => {
  await seedRemoval();
  await seedPlatform();
  await assertSucceeds(openDoor('root','companyA'));
  const place = (uid) => doc(as('root'),`companies/companyA/members/${uid}`), person = (uid) => doc(as('root'),`users/${uid}`);
  const record = (uid, more = {}) => ({uid,email:`${uid}@s.com`,role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}],...more});
  for (const job of [{role:'admin',roleId:'admin'},{role:'staff',roleId:'staff'}]) {
    await assertFails(setDoc(place('root'),{uid:'root',...job}));
    await assertFails(setDoc(person('root'),record('root',job)));
  }
  // Nor where the shop gave them one: it stays what the shop made it.
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(),'companies/companyA/members/root'),{uid:'root',role:'staff',roleId:'staff'});
    await setDoc(doc(ctx.firestore(),'users/root'),record('root'));
  });
  await assertFails(updateDoc(place('root'),{role:'admin',roleId:'admin'}));
  await assertFails(updateDoc(person('root'),{role:'admin',roleId:'admin'}));
  await assertSucceeds(updateDoc(person('root'),{name:'Me'}));
  // The people of the shop they look after, as a second admin does.
  await assertSucceeds(setDoc(place('newbie'),{uid:'newbie',role:'staff',roleId:'staff'}));
  await assertSucceeds(setDoc(person('newbie'),record('newbie')));
  await assertSucceeds(updateDoc(place('newbie'),{role:'manager',roleId:'manager'}));
  await assertSucceeds(updateDoc(person('newbie'),{role:'manager',roleId:'manager'}));
  await assertSucceeds(deleteDoc(place('newbie')));
  for (const by of ['root','adminA2']) {
    const owner = doc(as(by),'companies/companyA/members/ownerA');
    await assertFails(updateDoc(owner,{role:'staff',roleId:'staff'}));
    await assertFails(deleteDoc(owner));
  }
  return assertFails(setDoc(person('other'),record('other',{blocked:true})));
});
await check('a stopped company is put right through a door, but gives out no keys', async () => {
  await assertSucceeds(openDoor('root','companyS'));
  await assertSucceeds(updateDoc(doc(as('root'),'companies/companyS/products/p1'),{quantity:2}));
  return assertFails(setDoc(doc(as('root'),'keyTags/KX7M2QPB'),{companyId:'companyS',shop:'S',name:'x'}));
});
await check('support that has a shop of its own works there as anybody does', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyR'),{companyName:'R',adminUid:'root',counts:{products:1},plan:{planId:'growth',status:'active'},settings:{companies:['Tata']}});
    await setDoc(doc(db,'companies/companyR/roles/owner'),{name:'Owner',permissions:{},isSystem:true});
    await setDoc(doc(db,'users/root'),{uid:'root',email:'r@r.com',role:'admin',roleId:'owner',companyId:'companyR',permissions:{},companyMemberships:[{companyId:'companyR'}]});
  });
  const db = as('root'), step = writeBatch(db);
  step.set(doc(db,'companies/companyR/products/p1'),{name:'X',quantity:1});
  step.update(doc(db,'companies/companyR'),{counts:{products:2}});
  await assertSucceeds(step.commit());
  // Its plan is changed by the platform, also when that is the same person.
  await assertSucceeds(updateDoc(doc(db,'companies/companyR'),{plan:{planId:'max',status:'active'},settings:{companies:['Tata']}}));
  return assertFails(setDoc(doc(db,'companies/companyA/products/pNew'),{name:'X',quantity:1}));
});

console.log('\n--- PEOPLE THE PLATFORM KEEPS OUT ---');
// PlatformNewsService asks for the messages that are sent, to all or to one shop.
const messages = (db, ...which) => getDocs(query(collection(db,'announcements'),where('live','==',true),...which.map(([field, value]) => where(field,'==',value))));
const keepOut = (uid) => setUser(uid,{blocked:true,blockedAt:new Date(),blockedBy:'root',blockedNote:'Write to us'});
// Each of these steps goes through, and none does once the person is blocked.
async function onlyUntilBlocked(uid, steps) {
  for (const [what, step] of Object.entries(steps)) {
    for (const blocked of [false,true]) {
      await seed();
      await seedRemoval();
      await seedPlatform();
      await env.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await setDoc(doc(db,'announcements/forA'),{everyone:false,companyId:'companyA',title:'Hello',live:true});
        await setDoc(doc(db,'companies/companyA/imports/l1'),{by:'ownerA',done:0,back:0});
        await setDoc(doc(db,'companies/companyA/roles/owner'),{name:'Owner',permissions:{},isSystem:true});
      });
      if (blocked) await keepOut(uid);
      try { await (blocked ? assertFails : assertSucceeds)(step(as(uid))); }
      catch (e) { throw new Error(`${blocked ? 'blocked' : 'not blocked'}, ${what}: ${e.message}`); }
    }
  }
}
const inA = (path = '') => `companies/companyA${path}`;
await check('an owner who is blocked reads nothing of their shop', () => onlyUntilBlocked('ownerA',{
  'the shop': (db) => getDoc(doc(db,inA())),
  'a product': (db) => getDoc(doc(db,inA('/products/p1'))),
  'all products': (db) => getDocs(collection(db,inA('/products'))),
  'one of the people': (db) => getDoc(doc(db,'users/staffA')),
  'all the people': (db) => getDocs(query(collection(db,'users'),where('companyId','==','companyA'))),
  'the members': (db) => getDocs(collection(db,inA('/members'))),
  'a role': (db) => getDoc(doc(db,inA('/roles/viewer'))),
  'the invites': (db) => getDocs(collection(db,inA('/invites'))),
  'the bills': (db) => getDocs(collection(db,inA('/invoices'))),
  'a list that was brought': (db) => getDoc(doc(db,inA('/imports/l1'))),
  'what the shop wrote to us': (db) => getDocs(collection(db,inA('/feedback'))),
  'what we wrote to the shop': (db) => messages(db,['companyId','companyA']),
}));
await check('and writes nothing in it, nor anywhere for it', () => onlyUntilBlocked('ownerA',{
  'a new product': (db) => setDoc(doc(db,inA('/products/pNew')),{name:'X',quantity:1}),
  'the stock': (db) => updateDoc(doc(db,inA('/products/p1')),{quantity:1}),
  'a product away': (db) => deleteDoc(doc(db,inA('/products/p1'))),
  'the name of the shop': (db) => updateDoc(doc(db,inA()),{companyName:'New name'}),
  'the code of the shop': (db) => updateDoc(doc(db,inA()),{permanentJoinCode:'NEWCD7'}),
  'the counters': (db) => updateDoc(doc(db,inA()),{counts:{products:1}}),
  'the shop away': (db) => deleteDoc(doc(db,inA())),
  'a role': (db) => setDoc(doc(db,inA('/roles/job_x')),{name:'X',permissions:{},isSystem:false}),
  'an invite': (db) => setDoc(doc(db,inA('/invites/NEWCD7')),{code:'NEWCD7',companyId:'companyA',createdAt:serverTimestamp()}),
  'a member': (db) => setDoc(doc(db,inA('/members/newbie')),{uid:'newbie',role:'staff',roleId:'staff'}),
  'their own place': (db) => updateDoc(doc(db,inA('/members/ownerA')),{name:'Me'}),
  'their own place away': (db) => deleteDoc(doc(db,inA('/members/ownerA'))),
  'a list away': (db) => deleteDoc(doc(db,inA('/imports/l1'))),
  'a line of the log': (db) => setDoc(doc(db,inA('/auditLogs/a1')),{userId:'ownerA',action:'x'}),
  'something to us': (db) => setDoc(doc(db,inA('/feedback/f2')),{userId:'ownerA',message:'x'}),
  'a code into the index': (db) => setDoc(doc(db,'joinCodeIndex/NEWCD7'),{companyId:'companyA',companyName:'A'}),
  'a code out of the index': (db) => deleteDoc(doc(db,'joinCodeIndex/ABC123')),
  'a tag for a key': (db) => setDoc(doc(db,'keyTags/KX7M2QPB'),{companyId:'companyA',shop:'A',name:'x'}),
  'a tag away': (db) => deleteDoc(doc(db,'keyTags/KX7M2QPA')),
  'another job for somebody': (db) => updateDoc(doc(db,'users/staffA'),{role:'manager',roleId:'manager'}),
  'somebody new': (db) => setDoc(doc(db,'users/newbie'),{uid:'newbie',role:'staff',roleId:'staff',companyId:'companyA',permissions:{},companyMemberships:[]}),
  'somebody away': (db) => deleteDoc(doc(db,'users/staffA')),
  'their own name': (db) => updateDoc(doc(db,'users/ownerA'),{name:'Me'}),
  'their own record away': (db) => deleteDoc(doc(db,'users/ownerA')),
  'another shop': (db) => setDoc(doc(db,'companies/cNew'),{companyName:'New',adminUid:'ownerA'}),
}));
await check('whoever is in a shop only by their place there is kept out too', () => onlyUntilBlocked('roamer',{
  // roamer has B open and is in A as well.
  'the other shop': (db) => getDoc(doc(db,inA())),
  'the shop that is open': (db) => getDoc(doc(db,'companies/companyB/products/p9')),
  'over to the other': (db) => updateDoc(doc(db,'users/roamer'),{companyId:'companyA',companyName:'A',role:'staff',roleId:'staff'}),
  'out of it': (db) => deleteDoc(doc(db,inA('/members/roamer'))),
}));
await check('whoever is blocked comes into no shop and opens none', () => onlyUntilBlocked('drifter',{
  'in with the code': (db) => setDoc(doc(db,inA('/members/drifter')),{uid:'drifter',role:'staff',roleId:'staff',joinCode:'ABC123'}),
  'in with an invite': (db) => setDoc(doc(db,inA('/members/drifter')),{uid:'drifter',role:'staff',roleId:'staff',joinCode:'PRE001'}),
  'a new shop': (db) => setDoc(doc(db,'companies/cNew'),{companyName:'New',adminUid:'drifter',createdAt:new Date()}),
}));
await check('an owner without a place in their shop does not take it again while blocked', async () => {
  const place = () => setDoc(doc(as('ownerA'),inA('/members/ownerA')),{uid:'ownerA',role:'admin',roleId:'owner'});
  await keepOut('ownerA');
  await assertFails(place());
  await setUser('ownerA',{blocked:deleteField()});
  return assertSucceeds(place());
});
for (const uid of ['staffA','ownerA']) {
  await check(`whoever is blocked reads why, and the record stays as it is: ${uid}`, async () => {
    await keepOut(uid);
    const mine = doc(as(uid),`users/${uid}`);
    const record = await assertSucceeds(getDoc(mine));
    if (record.data().blockedNote !== 'Write to us') throw new Error('no reason to read');
    await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'announcements/all'),{everyone:true,companyId:'',title:'New: khata',live:true}));
    await assertSucceeds(messages(as(uid),['everyone',true]));
    for (const change of [{blocked:false},{blocked:deleteField()},{blockedNote:''},{blockedNote:deleteField()},{blockedAt:new Date()},{blockedBy:uid},
                          {name:'Ravi'},{companyId:'',role:'staff',roleId:''}]) {
      await assertFails(updateDoc(mine,change));
    }
    const {blocked, blockedAt, blockedBy, blockedNote, ...clean} = record.data();
    await assertFails(setDoc(mine,clean));
    await assertFails(deleteDoc(mine));
    const again = writeBatch(mine.firestore);
    again.delete(mine);
    again.set(mine,clean);
    await assertFails(again.commit());
    return assertFails(getDoc(doc(as(uid),inA('/products/p1'))));
  });
}
await check('nobody in a shop writes a block, takes one off or takes the record away', async () => {
  await seedRemoval();
  const on = (by, uid) => doc(as(by),`users/${uid}`);
  const made = (more) => ({uid:'newbie',email:'n@a.com',role:'staff',roleId:'',companyId:'',permissions:{},companyMemberships:[],...more});
  // Not blocked: neither about oneself nor about somebody else.
  for (const said of [{blocked:true},{blocked:false},{blockedNote:'x'},{blockedAt:new Date()},{blockedBy:'root'}]) {
    await assertFails(updateDoc(on('staffA','staffA'),said));
    await assertFails(updateDoc(on('ownerA','staffA'),said));
    await assertFails(updateDoc(on('userMgrA','staffA'),said));
    await assertFails(updateDoc(on('ownerA','ownerA'),said));
    await assertFails(setDoc(on('newbie','newbie'),made(said)));
    await assertFails(setDoc(on('ownerA','newbie'),made({companyId:'companyA',roleId:'staff',...said})));
  }
  await assertSucceeds(setDoc(on('newbie','newbie'),made({})));
  // Blocked: the shop may give them another job or let them go, and that is all.
  await keepOut('staffA');
  for (const by of ['ownerA','userMgrA']) {
    await assertFails(updateDoc(on(by,'staffA'),{blocked:false}));
    await assertFails(updateDoc(on(by,'staffA'),{blocked:deleteField(),blockedAt:deleteField(),blockedBy:deleteField(),blockedNote:deleteField()}));
    await assertFails(deleteDoc(on(by,'staffA')));
  }
  await assertSucceeds(updateDoc(on('ownerA','staffA'),{role:'manager',roleId:'manager'}));
  await assertSucceeds(removeFromA('ownerA','staffA'));
  return assertFails(getDoc(doc(as('staffA'),inA('/products/p1'))));
});
await check('the platform blocks somebody and lets them in again, both at once', async () => {
  await seedPlatform();
  const product = () => getDoc(doc(as('ownerA'),inA('/products/p1')));
  // The server says it, which these rules do not ask.
  const say = (fields) => env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'users/ownerA'),fields));
  const blocked = {blocked:true,blockedAt:serverTimestamp(),blockedBy:'root',blockedNote:'Write to us'};
  await assertSucceeds(product());
  await say(blocked);
  await assertFails(product());
  const free = Object.fromEntries(Object.keys(blocked).map((key) => [key,deleteField()]));
  await say(free);
  return assertSucceeds(product());
});
await check('only true is blocked', async () => {
  for (const blocked of [false,null,'true',0]) {
    await setUser('staffA',{blocked});
    await assertSucceeds(getDoc(doc(as('staffA'),inA('/products/p1'))));
  }
  // An account without a record is not blocked either: it may ask for what is not there.
  return assertSucceeds(deleteDoc(doc(as('x'),'users/x')));
});

console.log('\n--- WHAT A NEW COMPANY STARTS WITH ---');
const platformSaysOnly = (says) => env.withSecurityRulesDisabled((ctx) => {
  const all = doc(ctx.firestore(),'publicConfig/platform');
  return says ? setDoc(all,says) : deleteDoc(all);
});
// With what is no question here: everybody may sign up, and the plans count.
const platformSays = (says) => platformSaysOnly({...says,signups:{byInvitation:false,...says.signups},freeForAll:false});
const DAY = 24*HOUR, inDays = (n) => new Date(Date.now()+n*DAY);
const opens = (plan, more = {}) => setDoc(doc(as('newbie'),`companies/c${Math.random().toString(36).slice(2)}`),
  {companyName:'New',phone:'',adminUid:'newbie',createdAt:new Date(),settings:{},...(plan === undefined ? {} : {plan}),...more});
// What the apps in people's hands write: the first at sign-up, the second for one more shop.
const asBefore = [{planId:'max',status:'active',startedAt:new Date(),note:'One of the first 100 businesses'},undefined];
// AuthService.register, step by step.
async function signUp(uid, plan) {
  const db = as(uid), id = `shop_${uid}`, c = `companies/${id}`;
  await setDoc(doc(db,c),{companyName:'New',phone:'',adminUid:uid,createdAt:new Date(),...(plan && {plan}),settings:{billing:{enableRoundOff:true}}});
  await runTransaction(db, async (txn) => {
    if ((await txn.get(doc(db,'joinCodeIndex/NEWCD7'))).exists()) throw new Error('taken');
    txn.set(doc(db,'joinCodeIndex/NEWCD7'),{companyId:id,companyName:'New',createdAt:serverTimestamp()});
  });
  await updateDoc(doc(db,c),{permanentJoinCode:'NEWCD7'});
  await setDoc(doc(db,`users/${uid}`),{uid,name:'N',email:'n@n.com',role:'admin',roleId:'owner',companyId:id,companyName:'New',phone:'',createdAt:new Date(),permissions:{},companyMemberships:[{companyId:id,companyName:'New',role:'admin',roleId:'owner'}]});
  await setDoc(doc(db,`${c}/members/${uid}`),{uid,role:'admin',roleId:'owner',email:'n@n.com',name:'N',joinedAt:new Date()},{merge:true});
  const roles = writeBatch(db);
  for (const role of ['owner','admin','manager','staff','viewer']) roles.set(doc(db,`${c}/roles/${role}`),{name:role,permissions:{},isSystem:true});
  await roles.commit();
  return setDoc(doc(db,`${c}/products/p1`),{name:'First',quantity:1});
}
await check('where the platform says nothing about it, a new company starts as it always did', async () => {
  // The last is all that the console writes, with nothing chosen.
  for (const says of [{},{newCompany:{}},{newCompany:null},{signups:{open:true,note:''},newCompany:{planId:'max',trialDays:0,afterPlanId:''},
                      pause:{on:false,note:''},app:{oldestBuild:0},support:{email:'s@s.com',phone:''},updatedAt:new Date(),updatedBy:'root'}]) {
    await seed();
    await platformSays(says);
    for (const plan of [...asBefore,{planId:'max'},{planId:'max',status:'active',note:'',afterPlanId:''}]) await assertSucceeds(opens(plan));
    for (const wrong of [{planId:'pro'},{planId:'starter',status:'active'},{status:'active'},{planId:'max',status:'cancelled'},{planId:'max',status:'pastDue'},
                         {planId:'max',afterPlanId:'pro'},{planId:'max',trialEndsAt:inDays(5)},{planId:'max',limitOverrides:{products:9}},
                         {planId:'max',featureOverrides:{boms:true}},{planId:'max',aiRupees:-1},null,'max',['max']]) {
      await assertFails(opens(wrong));
    }
  }
});
await check('a whole sign-up goes through, step by step', async () => {
  await assertSucceeds(signUp('newbie',asBefore[0]));
  await seed();
  await platformSays({signups:{open:true},newCompany:{planId:'growth',trialDays:14,afterPlanId:'starter'}});
  return assertSucceeds(signUp('newbie',{planId:'growth',status:'active',startedAt:new Date(),note:'',trialEndsAt:inDays(14),afterPlanId:'starter'}));
});
await check('no new company is opened while the platform takes none', async () => {
  await seedRemoval();
  await platformSays({signups:{open:false}});
  for (const plan of asBefore) await assertFails(opens(plan));
  // Somebody new can still come into a shop that is there.
  await assertSucceeds(rejoinA('drifter','ABC123'));
  await platformSays({signups:{open:false},newCompany:{planId:'growth'}});
  await assertFails(opens({planId:'growth'}));
  await platformSays({signups:{open:true},newCompany:{planId:'growth'}});
  return assertSucceeds(opens({planId:'growth'}));
});
await check('a new company gets the plan the platform names, for that long, and the one after it', async () => {
  await platformSays({newCompany:{planId:'growth',trialDays:14,afterPlanId:'starter'}});
  const trial = {planId:'growth',status:'active',startedAt:new Date(),note:'',trialEndsAt:inDays(14),afterPlanId:'starter'};
  await assertSucceeds(opens(trial));
  // The clock of a phone is ahead, but not by days.
  await assertSucceeds(opens({...trial,trialEndsAt:inDays(14.9)}));
  await assertSucceeds(opens({...trial,trialEndsAt:inDays(3)}));
  for (const wrong of [{trialEndsAt:inDays(15.1)},{trialEndsAt:inDays(400)},{trialEndsAt:null},{trialEndsAt:'never'},{planId:'max'},{planId:'starter'},
                       {afterPlanId:''},{afterPlanId:'max'},{status:'cancelled'},{limitOverrides:{products:-1}}]) {
    await assertFails(opens({...trial,...wrong}));
  }
  for (const field of ['planId','trialEndsAt','afterPlanId']) {
    const plan = {...trial};
    delete plan[field];
    await assertFails(opens(plan));
  }
  for (const plan of asBefore) await assertFails(opens(plan));
  // Everything else about it is as before.
  await assertFails(opens(trial,{adminUid:'somebody'}));
  return assertFails(opens(trial,{status:'suspended'}));
});
await check('a plan that is no trial has no end', async () => {
  await platformSays({newCompany:{planId:'starter'}});
  await assertSucceeds(opens({planId:'starter',status:'active',startedAt:new Date(),note:''}));
  await assertFails(opens({planId:'starter',trialEndsAt:inDays(5)}));
  await assertFails(opens({planId:'starter',afterPlanId:'max'}));
  for (const plan of asBefore) await assertFails(opens(plan));
});
await check('whatever the platform chose has to stand on the new company', async () => {
  // The biggest plan as always, but something about it was chosen.
  for (const [chosen, plan] of [
    [{trialDays:30,afterPlanId:'starter'},{planId:'max',trialEndsAt:inDays(30),afterPlanId:'starter'}],
    [{trialDays:30},{planId:'max',trialEndsAt:inDays(30)}],
    [{afterPlanId:'starter'},{planId:'max',afterPlanId:'starter'}],
  ]) {
    await platformSays({newCompany:chosen});
    await assertSucceeds(opens(plan));
    for (const before of asBefore) await assertFails(opens(before));
  }
});

console.log('\n--- A PLAN THAT ENDS, AND A LIMIT OF NONE ---');
// One more in a shop that has [counts] of them already, counted as the app does.
async function oneMore(kind, plan, counts) {
  await seedPlanCompany({...(plan !== undefined && {plan}),counts});
  const db = as('ownerA'), step = writeBatch(db);
  step.set(doc(collection(db,inA(`/${kind}`))),{name:'X',quantity:1,invoiceNumber:'INV-1'});
  step.update(doc(db,inA()),{[`counts.${kind}`]:increment(1)});
  return step.commit();
}
const oneMoreBill = (plan, counts = {invoices:100}) => oneMore('invoices',plan,counts);
const oneMoreProduct = (plan, counts) => oneMore('products',plan,counts);
await check('a trial that is over leads to the plan that was chosen for afterwards', async () => {
  // Starter stops at 100 bills, and the shop has them.
  const trial = (days, more = {}) => ({planId:'max',status:'active',trialEndsAt:inDays(days),afterPlanId:'starter',...more});
  await assertSucceeds(oneMoreBill(trial(1)));
  await assertFails(oneMoreBill(trial(-0.01)));
  await assertSucceeds(oneMoreBill(trial(-0.01),{invoices:99}));
  // Where none was chosen it keeps what it has.
  await assertSucceeds(oneMoreBill(trial(-9,{afterPlanId:''})));
  // It leads up as well as down.
  await assertFails(oneMoreBill(trial(1,{planId:'starter',afterPlanId:'max'})));
  await assertSucceeds(oneMoreBill(trial(-1,{planId:'starter',afterPlanId:'max'})));
  // What was agreed with the shop itself goes on.
  return assertSucceeds(oneMoreBill(trial(-1,{limitOverrides:{invoices:500}})));
});
await check('so does a plan that was cancelled, and not one that is only late', async () => {
  await assertFails(oneMoreBill({planId:'max',status:'cancelled',afterPlanId:'starter'}));
  await assertFails(oneMoreBill({planId:'max',status:'cancelled',afterPlanId:'starter',trialEndsAt:inDays(9)}));
  await assertSucceeds(oneMoreBill({planId:'max',status:'cancelled'}));
  await assertSucceeds(oneMoreBill({planId:'max',status:'pastDue',afterPlanId:'starter'}));
  await assertSucceeds(oneMoreBill({planId:'max',status:'active',afterPlanId:'starter'}));
  // The same for products, and with a plan from the console.
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'plans/free'),{label:'Free',limits:{products:20}}));
  await assertFails(oneMoreProduct({planId:'max',status:'cancelled',afterPlanId:'free'},{products:20}));
  return assertSucceeds(oneMoreProduct({planId:'max',status:'cancelled',afterPlanId:'free'},{products:19}));
});
await check('odd words in a plan stop nobody', async () => {
  for (const plan of [undefined,null,'max',7,[],{},{planId:null},{planId:7},{planId:''},{planId:'a plan that is gone'},
                      {afterPlanId:7,status:'cancelled'},{afterPlanId:null,status:'cancelled'},{afterPlanId:['starter'],status:'cancelled'},
                      {planId:'max',afterPlanId:'starter',trialEndsAt:'yesterday'},{planId:'max',afterPlanId:'starter',trialEndsAt:0},{planId:'max',afterPlanId:'starter',status:null},
                      {planId:'max',limitOverrides:'none'},{planId:'max',limitOverrides:null},{planId:'max',limitOverrides:{invoices:'many'}}]) {
    try { await assertSucceeds(oneMoreBill(plan)); } catch (e) { throw new Error(`${JSON.stringify(plan)}: ${e.message}`); }
  }
  // A word where a number belongs is no limit, on a plan too.
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'plans/odd'),{label:'Odd',limits:{invoices:'100'}}));
  await assertSucceeds(oneMoreBill({planId:'odd'}));
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'plans/odd'),{label:'Odd',limits:'none'}));
  return assertSucceeds(oneMoreBill({planId:'odd'}));
});
await check('a limit of 0 is none at all, and below 0 there is no limit', async () => {
  const plan = (limits) => env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'plans/own'),{label:'Own',limits}));
  await plan({invoices:0,products:0});
  await assertFails(oneMoreBill({planId:'own'},{invoices:0}));
  await assertFails(oneMoreProduct({planId:'own'},{products:0}));
  // One company alone may have more, or none where its plan has plenty.
  await assertSucceeds(oneMoreBill({planId:'own',limitOverrides:{invoices:1}},{invoices:0}));
  await assertSucceeds(oneMoreBill({planId:'own',limitOverrides:{invoices:-1}},{invoices:9999}));
  await assertSucceeds(oneMoreProduct({planId:'own',limitOverrides:{products:-1}},{products:9999}));
  await assertFails(oneMoreBill({planId:'max',limitOverrides:{invoices:0}},{invoices:0}));
  await assertFails(oneMoreProduct({planId:'max',limitOverrides:{products:0}},{products:0}));
  await plan({invoices:-1,products:-1});
  await assertSucceeds(oneMoreBill({planId:'own'},{invoices:9999}));
  await assertSucceeds(oneMoreProduct({planId:'own'},{products:9999}));
  // Nothing written down is no limit either, on a plan and in the plans of old.
  await plan({users:3});
  await assertSucceeds(oneMoreBill({planId:'own'},{invoices:9999}));
  await assertSucceeds(oneMoreProduct({planId:'own'},{products:9999}));
  await assertSucceeds(oneMoreBill({planId:'pro'},{invoices:9999}));
  // A shop that does not count yet is let through, as before.
  await seedPlanCompany({plan:{planId:'max',limitOverrides:{invoices:0,products:0}}});
  await assertSucceeds(setDoc(doc(as('ownerA'),inA('/invoices/i1')),{invoiceNumber:'INV-1'}));
  return assertSucceeds(setDoc(doc(as('ownerA'),inA('/products/pOne')),{name:'X',quantity:1}));
});
await check('it is so for people, too', async () => {
  const comes = (limit) => env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),inA()),
    {plan:{planId:'max',limitOverrides:{users:limit}},counts:{users:0}}));
  await seedRemoval();
  await comes(0);
  await assertFails(rejoinA('x','ABC123'));
  await assertFails(setDoc(doc(as('ownerA'),inA('/members/newbie')),{uid:'newbie',role:'staff',roleId:'staff'}));
  await comes(-1);
  await assertSucceeds(rejoinA('x','ABC123'));
  return assertSucceeds(setDoc(doc(as('ownerA'),inA('/members/newbie')),{uid:'newbie',role:'staff',roleId:'staff'}));
});
await check('no shop changes what was agreed about its plan', async () => {
  await seedPlanCompany({plan:{planId:'max',status:'active',trialEndsAt:inDays(-1),afterPlanId:'starter'},counts:{invoices:100}});
  for (const change of [{'plan.afterPlanId':'max'},{'plan.trialEndsAt':inDays(30)},{'plan.trialEndsAt':deleteField()},{'plan.limitOverrides':{invoices:-1}},{plan:deleteField()}]) {
    await assertFails(updateDoc(doc(as('ownerA'),inA()),change));
  }
});

console.log('\n--- MESSAGES FROM THE PLATFORM ---');
async function seedMessages() {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'announcements/all'),{everyone:true,companyId:'',live:true,title:'New: khata'});
    await setDoc(doc(db,'announcements/toA'),{everyone:false,companyId:'companyA',live:true,title:'Your trial ends'});
    // Only what they are for: the other field was left out.
    await setDoc(doc(db,'announcements/toB'),{companyId:'companyB',live:true,title:'For B'});
    await setDoc(doc(db,'announcements/toAll'),{everyone:true,live:true,title:'For all'});
    await setDoc(doc(db,'announcements/toNobody'),{everyone:false,companyId:'',live:true,title:'For nobody yet'});
    // Not sent yet, or taken back.
    await setDoc(doc(db,'announcements/laterAll'),{everyone:true,companyId:'',live:false,title:'Prices in March'});
    await setDoc(doc(db,'announcements/laterA'),{everyone:false,companyId:'companyA',live:false,title:'A word to A'});
    await setDoc(doc(db,'announcements/unsaidA'),{everyone:false,companyId:'companyA',title:'Nobody said if it is sent'});
    await setDoc(doc(db,'users/drifter'),{uid:'drifter',email:'d@x.com',role:'staff',roleId:'',companyId:'',permissions:{},companyMemberships:[]});
  });
}
await check('everybody reads the messages to all, and a shop those to it', async () => {
  await seedMessages();
  const ids = async (read) => (await assertSucceeds(read)).docs.map((d) => d.id).sort().join();
  for (const uid of ['ownerA','staffA','drifter','x']) {
    if (await ids(messages(as(uid),['everyone',true])) !== 'all,toAll') throw new Error(`${uid} misses one`);
  }
  for (const [uid, id] of [['ownerA','companyA'],['staffA','companyA'],['ownerB','companyB']]) {
    if (await ids(messages(as(uid),['companyId',id])) !== (id === 'companyA' ? 'toA' : 'toB')) throw new Error(`${uid} misses one`);
  }
  await assertSucceeds(getDoc(doc(as('staffA'),'announcements/toA')));
  await assertSucceeds(getDoc(doc(as('ownerB'),'announcements/toB')));
  return assertSucceeds(getDoc(doc(as('ownerB'),'announcements/toAll')));
});
await check('a message is read once it is sent, and the platform sees it before', async () => {
  await seedMessages();
  const read = (uid, id) => getDoc(doc(as(uid),`announcements/${id}`));
  for (const id of ['laterAll','laterA','unsaidA']) {
    for (const uid of ['ownerA','staffA']) await assertFails(read(uid,id));
    for (const uid of ['root','looker']) { await seedPlatform(); await assertSucceeds(read(uid,id)); }
  }
  // An app has to ask for those that are sent. The answer would hold others too.
  const all = collection(as('staffA'),'announcements');
  await assertFails(getDocs(query(all,where('everyone','==',true))));
  await assertFails(getDocs(query(all,where('companyId','==','companyA'))));
  await assertFails(getDocs(query(all,where('everyone','==',true),where('live','==',false))));
  await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'announcements/laterA'),{live:true}));
  return assertSucceeds(read('staffA','laterA'));
});
await check('and none that are for another shop, or for nobody yet', async () => {
  await seedMessages();
  const nobody = env.unauthenticatedContext().firestore();
  await assertFails(messages(as('staffA'),['companyId','companyB']));
  await assertFails(messages(as('staffA'),['companyId','']));
  await assertFails(messages(as('drifter'),['companyId','']));
  await assertFails(messages(as('x'),['companyId','companyA']));
  await assertFails(messages(as('staffA'),['everyone',false]));
  await assertFails(messages(as('staffA')));
  await assertFails(messages(nobody,['everyone',true]));
  await assertFails(getDoc(doc(as('staffA'),'announcements/toB')));
  await assertFails(getDoc(doc(as('ownerB'),'announcements/toA')));
  await assertFails(getDoc(doc(as('drifter'),'announcements/toNobody')));
  // A shop on ones own list that is not open now, or was only written there.
  await assertFails(messages(as('mallory'),['companyId','companyB']));
  // The platform sees all of them.
  await assertSucceeds(getDocs(collection(as('root'),'announcements')));
  // Nobody in a shop sends any.
  for (const uid of ['ownerA','staffA']) {
    await assertFails(setDoc(doc(as(uid),'announcements/mine'),{everyone:false,companyId:'companyA',live:true,title:'x'}));
    await assertFails(updateDoc(doc(as(uid),'announcements/toA'),{title:'x'}));
    await assertFails(deleteDoc(doc(as(uid),'announcements/toA')));
  }
});

console.log('\n--- WHAT SHOPS WRITE TO THE PLATFORM ---');
const wrote = (uid, more = {}) => ({message:'Where is the printer?',category:'General',userId:uid,userName:'S',userEmail:'s@a.com',createdAt:serverTimestamp(),platform:'app',...more});
const ANSWER = {state:'answered',reply:'Under More',repliedAt:serverTimestamp(),repliedBy:'root',repliedByName:'H'};
async function seedFeedback() {
  await seedPlatform();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,inA('/feedback/f2')),{userId:'viewerA',message:'Thanks',createdAt:new Date(2)});
    await setDoc(doc(db,'companies/companyB/feedback/f3'),{userId:'ownerB',message:'More colours',createdAt:new Date(3)});
  });
}
const letters = (db, ...how) => getDocs(query(collection(db,inA('/feedback')),...how));
await check('people write to the platform in their own name, and leave the answer to it', async () => {
  const sheet = (uid) => doc(collection(as(uid),inA('/feedback')));
  const send = (uid, more) => setDoc(sheet(uid),wrote(uid,more));
  for (const uid of ['ownerA','staffA','plainA']) await assertSucceeds(send(uid));
  await assertFails(send('staffA',{userId:'ownerA'}));
  const {userId, ...unsigned} = wrote('staffA');
  await assertFails(setDoc(sheet('staffA'),unsigned));
  for (const [field, value] of Object.entries(ANSWER)) await assertFails(send('staffA',{[field]:value}));
  await assertFails(send('ownerB'));
  return assertFails(send('x'));
});
await check('whoever wrote reads the answer, and admins read all of the shop', async () => {
  await seedFeedback();
  const mine = await assertSucceeds(letters(as('staffA'),where('userId','==','staffA')));
  if (mine.size !== 1) throw new Error(`${mine.size} of my own`);
  await assertSucceeds(getDoc(doc(as('staffA'),inA('/feedback/f1'))));
  await assertFails(getDoc(doc(as('staffA'),inA('/feedback/f2'))));
  await assertFails(letters(as('staffA'),where('userId','==','viewerA')));
  await assertFails(letters(as('staffA')));
  if ((await assertSucceeds(letters(as('ownerA')))).size !== 2) throw new Error('the owner misses one');
  await assertFails(letters(as('ownerB')));
  await assertFails(letters(as('x')));
  // Nobody in the shop changes what was written, nor the answer.
  for (const uid of ['staffA','ownerA']) {
    await assertFails(updateDoc(doc(as(uid),inA('/feedback/f1')),{message:'x'}));
    await assertFails(updateDoc(doc(as(uid),inA('/feedback/f1')),ANSWER));
    await assertFails(deleteDoc(doc(as(uid),inA('/feedback/f1'))));
  }
  // Whoever is in the shop no more reads nothing of it, their own words neither.
  await setUser('staffA',{companyId:''});
  await assertFails(getDoc(doc(as('staffA'),inA('/feedback/f1'))));
  return assertFails(letters(as('staffA'),where('userId','==','staffA')));
});
await check('the platform reads what all shops wrote, newest first, and answers', async () => {
  await seedFeedback();
  const all = (uid, ...how) => getDocs(query(collectionGroup(as(uid),'feedback'),...how));
  for (const uid of ['root','looker']) {
    const found = await assertSucceeds(all(uid,orderBy('createdAt','desc')));
    if (found.docs.map((d) => d.id).join() !== 'f3,f2,f1') throw new Error(`${uid} reads ${found.docs.map((d) => d.id)}`);
  }
  await assertFails(all('ownerA'));
  await assertFails(all('ownerA',orderBy('createdAt','desc')));
  await assertFails(all('staffA',where('userId','==','staffA')));
  const letter = (uid) => doc(as(uid),inA('/feedback/f1'));
  await assertFails(updateDoc(letter('looker'),ANSWER));
  await assertSucceeds(updateDoc(letter('root'),ANSWER));
  if ((await getDoc(letter('staffA'))).data().reply !== 'Under More') throw new Error('the answer does not reach them');
  await assertSucceeds(updateDoc(letter('second'),{state:'done'}));
  // Their words stay theirs, and without a door nothing is added or taken away.
  await assertFails(updateDoc(letter('root'),{message:'x'}));
  await assertFails(updateDoc(letter('root'),{...ANSWER,state:'new',userId:'root'}));
  await assertFails(deleteDoc(letter('root')));
  return assertFails(setDoc(doc(as('root'),inA('/feedback/f9')),wrote('root')));
});

console.log('\n--- THE BOOKS, FOR THE OWNER AND THROUGH A DOOR ---');
// Support works in a shop like its owner, and no further. So each step is made twice,
// by the owner and by support through a door, and both get the same answer.
async function seedBooks() {
  await seedPlatform();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore(), put = (path, data) => setDoc(doc(db,inA(`/${path}`)),data);
    await put('invoices/made',{invoiceType:'sales',status:'partiallyPaid',invoiceNumber:'INV-0006',customerId:'sharma',customerName:'Sharma',invoiceDate:new Date(1),
      items:[{productId:'p1',quantity:1,unitPrice:100}],totalTax:18,grandTotal:400,amountPaid:300,amountDue:100,creditedAmount:0,payments:[{id:'kh.slip.0',amount:300,method:'cash'}],createdBy:'staffA'});
    await put('invoices/begun',{invoiceType:'sales',status:'draft',invoiceNumber:'',customerId:'sharma',items:[],grandTotal:50,amountPaid:0,createdBy:'staffA',createdAt:new Date(1)});
    await put('receipts/slip',{partyId:'sharma',side:'customer',kind:'taken',amount:300,ways:inCash(300),letGo:0,kept:0,state:'ok',sentBy:'staffA',date:new Date(1)});
    await put('khata/sharma',{partyId:'sharma',side:'customer',partyName:'Sharma',old:900,oldLeft:900,kept:200,keptFor:{}});
    await put('transactions/move',{type:'stock_out',quantity:3,productId:'p1',productName:'Widget',location:'Main',userId:'staffA',date:new Date(1)});
    await put('billingSequences/default',{nextInvoiceNumber:7,nextPurchaseNumber:3});
    await put('auditLogs/line',{userId:'staffA',action:'stock_out'});
    await put('priceHistory/line',{productId:'p1',field:'sellingPrice',changedBy:'staffA'});
    await put('imports/list',{by:'staffA',title:'Stock.xlsx',done:1,back:0});
    await put('imports/list/parts/0',{by:'staffA',lines:'[]',done:new Date(1),was:'{}',made:2});
    await put('transferOrders/parcel',{status:'draft',fromLocation:'Godown',toLocation:'Shop',lines:[],openings:[]});
    await put('roles/staff',{name:'Staff',permissions:{canStockIn:true},isSystem:true});
    await put('roles/job_x',{name:'X',permissions:{canStockIn:true},isSystem:false});
    await put('keys/sunita',{number:'KX7M2QPA',digits:'471902',name:'Sunita'});
  });
}
const by = { 'the owner':'ownerA', 'support':'root' };
async function atTheBooks(uid) {
  await seed();
  await seedBooks();
  if (uid === 'root') await assertSucceeds(openDoor('root','companyA'));
  const db = as(uid);
  return (path) => doc(db,inA(`/${path}`));
}
const now = () => ({updatedAt:new Date()});
const BOTH_MAY = {
  'call a bill off': (at) => updateDoc(at('invoices/made'),{status:'cancelled',...now()}),
  'put a payment on a bill': (at) => updateDoc(at('invoices/made'),{payments:[{id:'kh.slip.0',amount:300,method:'cash'},{id:'p2',amount:100,method:'upi'}],amountPaid:400,amountDue:0,status:'paid',...now()}),
  'write on a bill when it is due': (at) => updateDoc(at('invoices/made'),{notes:'On Friday',dueDate:new Date(),status:'overdue',...now()}),
  'write down what the GST portal said': (at) => updateDoc(at('invoices/made'),{irn:'IRN-1',ackNumber:'A-1',signedQrCode:'QR',...now()}),
  'finish a bill that was begun': (at) => updateDoc(at('invoices/begun'),{status:'sent',invoiceNumber:'INV-0007',items:[{productId:'p1',quantity:1}],grandTotal:80}),
  'throw away a bill that was only begun': (at) => deleteDoc(at('invoices/begun')),
  'write a slip and let a part go': (at, uid) => setDoc(at('receipts/new'),{partyId:'sharma',side:'customer',kind:'taken',amount:50,ways:[{method:'upi',amount:50}],letGo:40,kept:0,state:'ok',sentBy:uid,date:new Date()}),
  // KhataService.takeBack.
  'take money back that was written down': (at, uid) => {
    const step = writeBatch(at('x/x').firestore);
    step.update(at('invoices/made'),{payments:[],amountPaid:0,amountDue:400,status:'sent',...now()});
    step.update(at('receipts/slip'),{state:'takenBack',stateAt:new Date(),stateBy:uid,stateByName:'S',why:'Wrong person'});
    step.update(at('khata/sharma'),{oldLeft:900,kept:200,keptFor:{},...now(),updatedBy:uid});
    step.set(at('auditLogs/new'),{action:'money_taken_back',userId:uid});
    return step.commit();
  },
  // KhataService.giveBackKept.
  'give kept money back': (at, uid) => {
    const step = writeBatch(at('x/x').firestore);
    step.set(at('receipts/back'),{partyId:'sharma',side:'customer',kind:'givenBack',amount:200,ways:inCash(200),letGo:0,kept:0,state:'ok',sentBy:uid,date:new Date()});
    step.update(at('khata/sharma'),{kept:0,keptFor:{},lastReceipt:'back',...now(),updatedBy:uid});
    return step.commit();
  },
  'set the old balance of a khata': (at) => setDoc(at('khata/sharma'),{old:1000,oldLeft:1000,oldNote:'x',...now()},{merge:true}),
  'open a khata': (at) => setDoc(at('khata/gupta'),{partyId:'gupta',side:'supplier',old:500,oldLeft:500,kept:0}),
  'write a stock move': (at, uid) => setDoc(at('transactions/new'),{type:'adjustment',quantity:2,productId:'p1',userId:uid}),
  'put the place of a stock move right': (at) => updateDoc(at('transactions/move'),{location:'Back'}),
  'take the next bill number': (at) => updateDoc(at('billingSequences/default'),{nextInvoiceNumber:8,nextPurchaseNumber:3,updatedAt:serverTimestamp()}),
  'go on from a higher bill number': (at) => setDoc(at('billingSequences/default'),{nextInvoiceNumber:100,updatedAt:serverTimestamp()},{merge:true}),
  'sign in the log of the shop': (at, uid) => setDoc(at('auditLogs/new'),{action:'x',userId:uid}),
  'sign for a new price': (at, uid) => setDoc(at('priceHistory/new'),{productId:'p1',changedBy:uid}),
  'bring a list': async (at, uid) => {
    await setDoc(at('imports/new'),{by:uid,title:'x',done:0,back:0});
    await setDoc(at('imports/new/parts/0'),{by:uid,lines:'[]'});
    await updateDoc(at('imports/new/parts/0'),{done:new Date(),was:'{}',made:0,changed:0,same:0,gone:0});
    return updateDoc(at('imports/new'),{done:1,doneCount:1});
  },
  'take a list back': (at) => updateDoc(at('imports/list/parts/0'),{back:new Date()}),
  'send a parcel': (at) => updateDoc(at('transferOrders/parcel'),{status:'dispatched',lines:[{productId:'p1',quantity:1}]}),
  'change a job': (at) => updateDoc(at('roles/staff'),{'permissions.canStockOut':true}),
  'take a job away that the shop made': (at) => deleteDoc(at('roles/job_x')),
  'write down that somebody was taken out': (at) => setDoc(at('removedMembers/staffA'),{uid:'staffA',removedAt:serverTimestamp()}),
  'give a key and change its digits': async (at) => {
    await setDoc(at('keys/meena'),{number:'KX7M2QPB',digits:'208331',name:'Meena'});
    return updateDoc(at('keys/sunita'),{digits:'208331'});
  },
  'write to the platform': (at, uid) => setDoc(at('feedback/new'),wrote(uid)),
};
for (const [what, step] of Object.entries(BOTH_MAY)) {
  await check(`the owner may ${what}, and so may support`, async () => {
    for (const [who, uid] of Object.entries(by)) {
      const at = await atTheBooks(uid);
      try { await assertSucceeds(step(at,uid)); } catch (e) { throw new Error(`${who}: ${e.message}`); }
    }
  });
}
// Changes to what is there, and `gone` when it is deleted.
const gone = 'gone';
const STAYS = {
  'a bill that was made': ['invoices/made',{grandTotal:1},{items:[]},{totalTax:0},{invoiceNumber:'INV-0001'},{invoiceNumber:deleteField()},{customerName:'Gupta'},{customerId:'gupta'},
    {invoiceDate:new Date()},{createdBy:'ownerA'},{invoiceType:'proforma'},{status:'draft'},{status:'cancelled',grandTotal:0},gone],
  'the money on a slip': ['receipts/slip',{amount:1},{letGo:5},{kept:5},{ways:[]},{partyId:'gupta'},{sentBy:'ownerA'},{state:'takenBack',stateBy:'staffA'},{state:'takenBack',amount:0},gone],
  'what moved': ['transactions/move',{quantity:1},{productId:'p2'},{type:'stock_in'},{userId:'ownerA'},{date:new Date()},{unitCostAtSale:1},{location:'Back',quantity:1},gone],
  'the row of bill numbers': ['billingSequences/default',{nextInvoiceNumber:6},{nextInvoiceNumber:1},{nextPurchaseNumber:deleteField()},{nextInvoiceNumber:'8'},{nextInvoiceNumber:8.5},{note:'x'},gone],
  'a sum in a khata, as a number from nought up': ['khata/sharma',{kept:-1},{oldLeft:'5'},{oldLeft:Infinity},gone],
  'a line in the log of the shop': ['auditLogs/line',{action:'x'},{userId:'ownerA'},{userName:'x'},gone],
  'a line in the history of prices': ['priceHistory/line',{field:'costPrice'},{changedBy:'ownerA'},gone],
  'what somebody wrote to the platform': ['feedback/f1',{message:'All is well'},{userId:'ownerA'},{createdAt:new Date()},gone],
  'what a list did': ['imports/list/parts/0',{was:'{"x":1}'},{made:9},{by:'ownerA'},{lines:'[1]'}],
  'whose list it is': ['imports/list',{by:'ownerA'},{title:'Other'}],
  'a parcel, made of lists': ['transferOrders/parcel',{lines:'x'},{openings:5}],
  'a role that every shop has': ['roles/staff',gone],
};
for (const [what, [path, ...changes]] of Object.entries(STAYS)) {
  await check(`for the owner and for support ${what} stays`, async () => {
    for (const [who, uid] of Object.entries(by)) {
      const at = await atTheBooks(uid);
      for (const change of changes) {
        try { await assertFails(change === gone ? deleteDoc(at(path)) : updateDoc(at(path),change)); }
        catch (e) { throw new Error(`${who}, ${JSON.stringify(change)}: ${e.message}`); }
      }
    }
  });
}
await check('what is new in the books is right from the beginning, whoever writes it', async () => {
  for (const [who, uid] of Object.entries(by)) {
    const at = await atTheBooks(uid);
    const slip = (more) => ({partyId:'sharma',side:'customer',kind:'taken',amount:50,ways:inCash(50),letGo:0,kept:0,state:'ok',sentBy:uid,date:new Date(),...more});
    const kept = {invoiceType:'sales',status:'paid',invoiceNumber:'INV-0007',customerId:'sharma',grandTotal:100,amountPaid:100,createdBy:uid};
    for (const [path, data] of [
      ['receipts/new',slip({amount:-5,ways:[]})],['receipts/new',slip({ways:[]})],['receipts/new',slip({sentBy:'staffA'})],['receipts/new',slip({state:'takenBack'})],['receipts/new',slip({kind:'givenBack'})],
      // Kept money leaves the khata in the same step, and a note is signed.
      ['invoices/new',{...kept,payments:[{id:'p1',amount:100,method:'advance'}]}],
      ['invoices/new',{...kept,invoiceType:'debitNote',createdBy:'staffA',payments:[{id:'p1',amount:100,method:'cash'}]}],
      ['khata/gupta',{partyId:'gupta',side:'supplier',kept:-5}],['billingSequences/second',{nextInvoiceNumber:0}],['billingSequences/second',{nextInvoiceNumber:1,note:'x'}],
      ['auditLogs/new',{action:'x',userId:'staffA'}],['auditLogs/new',{action:'x'}],['priceHistory/new',{productId:'p1',changedBy:'staffA'}],
      ['imports/new',{by:'staffA',done:0,back:0}],['imports/new',{by:uid,done:3,back:0}],['imports/list/parts/1',{by:uid,lines:'[]',done:new Date()}],
      ['transferOrders/new',{status:'draft',lines:5}],['keys/meena',{number:'KX7M2QPB',digits:'12'}],[`keys/${uid}`,{number:'KX7M2QPB',digits:'208331'}],
      ['removedMembers/staffA',{uid:'staffA',removedAt:new Date(0)}],['removedMembers/staffA',{uid:'viewerA',removedAt:serverTimestamp()}],['removedMembers/ownerA',{uid:'ownerA',removedAt:serverTimestamp()}],
      [`removedMembers/${uid}`,{uid,removedAt:serverTimestamp()}],
      ['feedback/new',wrote('staffA')],['feedback/new',wrote(uid,{reply:'Yes'})],
    ]) {
      try { await assertFails(setDoc(at(path),data)); } catch (e) { throw new Error(`${who}, ${path} ${JSON.stringify(data)}: ${e.message}`); }
    }
  }
});
await check('a row of bill numbers goes on with all of its numbers', async () => {
  for (const [uid, next] of [['ownerA',8],['root',8],['billerA',6]]) {
    const at = await atTheBooks(uid);
    if (uid === 'billerA') await seedLedger();
    const all = {nextInvoiceNumber:next,nextPurchaseNumber:3,nextCreditNoteNumber:1};
    const {nextPurchaseNumber, ...less} = all;
    await assertFails(setDoc(at('billingSequences/default'),less));
    await assertSucceeds(setDoc(at('billingSequences/default'),all));
  }
});
await check('a letter to the platform stays as it was sent, also ones own', async () => {
  for (const uid of ['ownerA','root']) {
    const letter = (await atTheBooks(uid))('feedback/own');
    await assertSucceeds(setDoc(letter,wrote(uid)));
    await assertFails(updateDoc(letter,{message:'Forget it'}));
    await assertFails(deleteDoc(letter));
  }
});
await check('a list that was brought is not deleted through a door', async () => {
  const at = await atTheBooks('root');
  await assertFails(deleteDoc(at('imports/list/parts/0')));
  return assertFails(deleteDoc(at('imports/list')));
});
await check('through a door goes everything the app does at the counter and in the store', async () => {
  const inside = () => assertSucceeds(openDoor('root','companyA'));
  await seedCounter(3);
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),inA('/invoices/begun')),{invoiceType:'sales',invoiceNumber:'',status:'draft',grandTotal:100,createdBy:'ownerA',createdAt:new Date(1)}));
  await inside();
  await assertSucceeds(finishDraft('root','begun',{lines:3}));
  await seedDelivery(3);
  await inside();
  await assertSucceeds(delivery('root','goods_1',{lines:3,order:true,bill:true}));
  await assertSucceeds(takeGoodsBack('root','goods_1',{lines:3}));
  await seedParcel({canStockIn:true});
  await inside();
  await assertSucceeds(parcelStep('root','parcel','received'));
  await assertSucceeds(parcelStep('root','new1','dispatched'));
  await seedSlip();
  await inside();
  return assertSucceeds(slipBill({uid:'root'}));
});
await check('and with bills, notes and the khata', async () => {
  const inside = () => assertSucceeds(openDoor('root','companyA'));
  await seedKhata();
  await inside();
  await assertSucceeds(creditBill('root','cn1'));
  await assertSucceeds(updateDoc(billOf('root','cn1'),{status:'cancelled',updatedAt:new Date()}));
  await seedGoodsBack({letGo:20});
  await inside();
  await assertSucceeds(goodsBack('root','n1',{letGo:20,letGoBack:20,noteMoney:220,keep:220,broken:true,asked:true}));
  await seedPile();
  await inside();
  await assertSucceeds(theyGave('root'));
  // Money that was kept pays for a new bill, together with cash.
  await seedKhata({khata:{side:'customer',old:0,oldLeft:0,kept:500}});
  await inside();
  const db = as('root'), step = writeBatch(db), at = new Date();
  step.update(doc(db,inA('/khata/sharma')),{kept:100,lastBill:'new',updatedAt:at,updatedBy:'root'});
  step.set(doc(db,inA('/invoices/new')),{invoiceType:'sales',status:'paid',invoiceNumber:'INV-0010',customerId:'sharma',grandTotal:500,amountPaid:500,createdBy:'root',
    payments:[paidIn('pay-1',100),paidIn('new-kept',400,'advance')],updatedAt:at});
  return assertSucceeds(step.commit());
});

console.log('\n--- BY INVITATION ---');
// An invitation as the console writes it.
const invitationOf = (more = {}) => ({name:'Sharma Kirana',places:1,used:0,until:inDays(30),stopped:false,createdAt:serverTimestamp(),...more});
const invite = (code, more) => env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),`invitations/${code}`),{...invitationOf(more)}));
const ownRecord = (uid, id) => ({uid,name:'N',email:'n@n.com',role:'admin',roleId:'owner',companyId:id,companyName:'New',phone:'',createdAt:new Date(),permissions:{},companyMemberships:[{companyId:id,companyName:'New',role:'admin',roleId:'owner'}]});
// ShopOpening.open: the shop, the record of its owner and the place on the invitation, in one step.
function opensWith(uid, code, { id = `shop_${uid}`, shop = {}, taken = {}, record = {}, noPlace = false, noShop = false, noRecord = false, names = code } = {}) {
  const db = as(uid), step = writeBatch(db);
  if (!noShop) step.set(doc(db,`companies/${id}`),{companyName:'New',phone:'',adminUid:uid,createdAt:new Date(),plan:asBefore[0],settings:{},...(names && {invitation:names}),...shop});
  if (!noPlace) step.update(doc(db,`invitations/${code}`),{used:increment(1),lastCompany:id,lastUsedAt:serverTimestamp(),...taken});
  if (!noRecord) step.set(doc(db,`users/${uid}`),{...ownRecord(uid,id),...record});
  return step.commit();
}
await check('before anybody has said so, a new shop needs an invitation', async () => {
  // Also after the console has written other things.
  // As the console writes it: not open, but with an invitation. An older console only knew open.
  for (const says of [null,{},{signups:{}},{signups:null},{signups:{open:true,note:''}},{signups:{open:false,byInvitation:true}},{signups:{open:true,byInvitation:true}},{support:{phone:'1800'}}]) {
    await seed();
    await platformSaysOnly(says);
    for (const plan of asBefore) await assertFails(opens(plan));
    await assertFails(signUp('newbie',asBefore[0]));
    await invite('KX7M2QPA');
    await assertSucceeds(opensWith('newbie','KX7M2QPA'));
  }
});
await check('with an invitation the whole sign-up goes through', async () => {
  await platformSaysOnly(null);
  await invite('KX7M2QPA');
  await assertSucceeds(opensWith('newbie','KX7M2QPA'));
  const db = as('newbie'), c = 'companies/shop_newbie';
  await runTransaction(db, async (txn) => {
    await txn.get(doc(db,'joinCodeIndex/NEWCD7'));
    txn.set(doc(db,'joinCodeIndex/NEWCD7'),{companyId:'shop_newbie',companyName:'New',createdAt:serverTimestamp()});
  });
  await assertSucceeds(updateDoc(doc(db,c),{permanentJoinCode:'NEWCD7'}));
  await assertSucceeds(setDoc(doc(db,`${c}/members/newbie`),{uid:'newbie',role:'admin',roleId:'owner',email:'n@n.com',name:'N',joinedAt:new Date()},{merge:true}));
  const roles = writeBatch(db);
  for (const role of ['owner','admin','manager','staff','viewer']) roles.set(doc(db,`${c}/roles/${role}`),{name:role,permissions:{},isSystem:true});
  await assertSucceeds(roles.commit());
  await assertSucceeds(setDoc(doc(db,`${c}/products/p1`),{name:'First',quantity:1}));
  const after = (await getDoc(doc(as('root'),'invitations/KX7M2QPA'))).data();
  if (after.used !== 1 || after.lastCompany !== 'shop_newbie') throw new Error(`not counted: ${JSON.stringify(after)}`);
  // Which one it was stays on the shop.
  for (const change of [{invitation:'AAAA2222'},{invitation:deleteField()}]) await assertFails(updateDoc(doc(db,c),change));
});
await check('one place is one shop', async () => {
  await platformSaysOnly(null);
  await invite('KX7M2QPA');
  await assertSucceeds(opensWith('newbie','KX7M2QPA'));
  await assertFails(opensWith('second1','KX7M2QPA'));
  await invite('GR9UPABC',{places:2,name:''});
  await assertSucceeds(opensWith('third1','GR9UPABC'));
  await assertSucceeds(opensWith('fourth1','GR9UPABC'));
  return assertFails(opensWith('fifth1','GR9UPABC'));
});
await check('two who come at the same moment do not both get the last place', async () => {
  await platformSaysOnly(null);
  await invite('KX7M2QPA');
  const done = await Promise.allSettled(['one1','two2','three3','four4'].map((uid) => opensWith(uid,'KX7M2QPA')));
  const came = done.filter((d) => d.status === 'fulfilled').length;
  if (came !== 1) throw new Error(`${came} came in`);
});
await check('one that is over, stopped, unknown or odd lets nobody in', async () => {
  await platformSaysOnly(null);
  await invite('VER2LATE',{until:inDays(-0.01)});
  await invite('ST2PPEDA',{stopped:true});
  await invite('ENDLESSA',{until:null});
  for (const code of ['VER2LATE','ST2PPEDA','N2BXDYAA']) await assertFails(opensWith('newbie',code));
  for (const odd of ['',7,null,true,['KX7M2QPA'],'../users/x','kx7m2qpa']) await assertFails(opens(asBefore[0],{invitation:odd}));
  return assertSucceeds(opensWith('newbie','ENDLESSA'));
});
await check('naming an invitation is not enough, and nobody uses one up for nothing', async () => {
  await platformSaysOnly(null);
  await invite('KX7M2QPA',{places:5,used:1});
  // A shop that takes no place, a place without a shop, and both that do not belong together.
  await assertFails(opensWith('newbie','KX7M2QPA',{noPlace:true}));
  await assertFails(opensWith('newbie','KX7M2QPA',{noShop:true,noRecord:true}));
  await assertFails(opensWith('newbie','KX7M2QPA',{names:null}));
  await assertFails(opensWith('newbie','KX7M2QPA',{names:'GR9UPABC'}));
  await assertFails(opensWith('newbie','KX7M2QPA',{taken:{lastCompany:'companyA'}}));
  await assertFails(opensWith('newbie','KX7M2QPA',{taken:{lastCompany:'another'}}));
  for (const taken of [{used:1},{used:3},{used:0},{used:-1},{places:900},{stopped:false,places:6},{name:'Mine'},{until:null},{lastUsedAt:new Date(1)}]) {
    await assertFails(opensWith('newbie','KX7M2QPA',{taken}));
  }
  // For somebody else.
  await assertFails(opensWith('newbie','KX7M2QPA',{shop:{adminUid:'ownerA'}}));
  // One place for two shops.
  const db = as('newbie'), step = writeBatch(db);
  for (const id of ['s1','s2']) step.set(doc(db,`companies/${id}`),{companyName:'New',adminUid:'newbie',createdAt:new Date(),invitation:'KX7M2QPA'});
  step.update(doc(db,'invitations/KX7M2QPA'),{used:increment(1),lastCompany:'s1',lastUsedAt:serverTimestamp()});
  await assertFails(step.commit());
  // Nobody who is signed out.
  return assertFails(setDoc(doc(env.unauthenticatedContext().firestore(),'companies/cOut'),{companyName:'New',adminUid:'x',invitation:'KX7M2QPA'}));
});
await check('a shop that is there does not take a place again', async () => {
  await platformSaysOnly(null);
  await invite('KX7M2QPA',{places:5});
  await assertSucceeds(opensWith('newbie','KX7M2QPA'));
  const db = as('newbie');
  await assertFails(updateDoc(doc(db,'invitations/KX7M2QPA'),{used:increment(1),lastCompany:'shop_newbie',lastUsedAt:serverTimestamp()}));
  return assertFails(updateDoc(doc(as('ownerA'),'invitations/KX7M2QPA'),{used:increment(1),lastCompany:'companyA',lastUsedAt:serverTimestamp()}));
});
await check('whoever has a shop here opens the next one without', async () => {
  await platformSaysOnly(null);
  const next = (uid) => setDoc(doc(as(uid),`companies/next_${uid}`),{companyName:'Next',adminUid:uid,createdAt:new Date(),plan:asBefore[0],settings:{}});
  await assertSucceeds(next('ownerA'));
  // A helper has none. Nor has somebody who says so of themselves, an owner whose shop was
  // stopped, and one who is kept out.
  await assertFails(next('staffA'));
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'users/liar'),ownRecord('liar','companyB'));
    await setDoc(doc(db,'users/ghost'),ownRecord('ghost','companyGone'));
    await setDoc(doc(db,'users/ownerS'),ownRecord('ownerS','companyS'));
    await setDoc(doc(db,'users/nowhere'),{...ownRecord('nowhere',''),role:'staff',roleId:''});
    await updateDoc(doc(db,'users/ownerB'),{blocked:true});
  });
  for (const uid of ['liar','ghost','ownerS','nowhere','ownerB']) await assertFails(next(uid));
  // With an invitation a helper gets a shop of their own.
  await invite('KX7M2QPA');
  return assertSucceeds(opensWith('staffA','KX7M2QPA',{noRecord:true}));
});
await check('an invitation opens nothing while the platform takes nobody, or somebody is blocked', async () => {
  await invite('KX7M2QPA',{places:9});
  for (const signups of [{open:false},{open:false,byInvitation:false},{open:false,byInvitation:'yes'}]) {
    await platformSaysOnly({signups});
    await assertFails(opensWith('newbie','KX7M2QPA'));
    // Nor does an owner open one more.
    await assertFails(setDoc(doc(as('ownerA'),'companies/nextA'),{companyName:'Next',adminUid:'ownerA',createdAt:new Date()}));
  }
  await platformSaysOnly(null);
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'users/banned'),{...ownRecord('banned',''),blocked:true}));
  await assertFails(opensWith('banned','KX7M2QPA',{noRecord:true}));
  // It gives a place, and no better plan.
  await assertFails(opensWith('newbie','KX7M2QPA',{shop:{plan:{planId:'max',limitOverrides:{products:-1}}}}));
  return assertSucceeds(opensWith('newbie','KX7M2QPA'));
});
await check('one that is still about counts also when anybody may come', async () => {
  await platformSays({signups:{open:true,byInvitation:false}});
  await invite('KX7M2QPA');
  await assertSucceeds(opens(asBefore[0]));
  await assertFails(opens(asBefore[0],{invitation:'KX7M2QPA'}));
  await assertSucceeds(opensWith('newbie','KX7M2QPA'));
  return assertFails(opensWith('second1','KX7M2QPA'));
});
await check('only whoever runs the platform makes invitations and changes them', async () => {
  await seedPlatform();
  await platformSaysOnly(null);
  await invite('KX7M2QPA',{used:0,places:5});
  const make = (uid, code, more) => setDoc(doc(as(uid),`invitations/${code}`),invitationOf(more));
  const change = (uid, more) => updateDoc(doc(as(uid),'invitations/KX7M2QPA'),more);
  for (const uid of ['looker','ownerA','staffA','newbie']) {
    await assertFails(make(uid,'MADEBYME'));
    await assertFails(change(uid,{places:50}));
    await assertFails(change(uid,{stopped:true}));
    await assertFails(deleteDoc(doc(as(uid),'invitations/KX7M2QPA')));
  }
  await assertSucceeds(make('root','AAAA2222'));
  await assertSucceeds(make('root','AAAA3333',{until:null,places:1000,name:''}));
  for (const odd of [{places:0},{places:-1},{places:1001},{places:'5'},{places:2.5},{used:1},{until:'never'},{stopped:null},{name:7},{name:'x'.repeat(101)},
                     {note:'pays late'},{createdAt:new Date(1)},{lastCompany:'companyA'}]) {
    await assertFails(make('root','AAAA4444',odd));
  }
  for (const code of ['SHORT2','aaaa4444','AAAA444O','AAAA44445']) await assertFails(make('root',code));
  await assertSucceeds(change('root',{places:9,name:'The market',until:null}));
  await assertSucceeds(change('root',{stopped:true}));
  await assertSucceeds(change('root',{stopped:false}));
  // How often it was used is counted, and not written.
  for (const odd of [{used:3},{used:4,places:9},{createdAt:new Date()},{lastCompany:'x'},{places:0}]) await assertFails(change('root',odd));
  return assertFails(deleteDoc(doc(as('root'),'invitations/KX7M2QPA')));
});
await check('whoever has the code may look at it before they have an account, and nobody lists them', async () => {
  await seedPlatform();
  await invite('KX7M2QPA');
  const out = env.unauthenticatedContext().firestore();
  await assertSucceeds(getDoc(doc(out,'invitations/KX7M2QPA')));
  await assertSucceeds(getDoc(doc(out,'invitations/N2BXDYAA')));
  await assertFails(getDocs(collection(out,'invitations')));
  for (const uid of ['ownerA','newbie']) await assertFails(getDocs(collection(as(uid),'invitations')));
  for (const uid of ['root','looker']) await assertSucceeds(getDocs(collection(as(uid),'invitations')));
});
await check('a record in one step with a shop is for the shop one opens, and for no other', async () => {
  await platformSaysOnly(null);
  await invite('KX7M2QPA',{places:9});
  // The shop of somebody else, a right one was not given, and another person.
  await assertFails(opensWith('newbie','KX7M2QPA',{record:{companyId:'companyA'}}));
  await assertFails(opensWith('newbie','KX7M2QPA',{record:{permissions:{canManageUsers:true}}}));
  await assertFails(opensWith('newbie','KX7M2QPA',{record:{uid:'ownerA'}}));
  await assertFails(opensWith('newbie','KX7M2QPA',{record:{blocked:false}}));
  const db = as('newbie'), step = writeBatch(db);
  step.set(doc(db,'companies/mine'),{companyName:'New',adminUid:'newbie',createdAt:new Date(),invitation:'KX7M2QPA'});
  step.update(doc(db,'invitations/KX7M2QPA'),{used:increment(1),lastCompany:'mine',lastUsedAt:serverTimestamp()});
  step.set(doc(db,'users/newbie'),ownRecord('newbie','companyB'));
  return assertFails(step.commit());
});

// The database as anybody can talk to it, without the client that checks what it sends.
async function commits(uid, writes) {
  const part = (o) => Buffer.from(JSON.stringify(o)).toString('base64url'), now = Math.floor(Date.now()/1000);
  const pass = `${part({alg:'none',type:'JWT'})}.${part({iss:`https://securetoken.google.com/${env.projectId}`,aud:env.projectId,iat:now,exp:now+3600,auth_time:now,sub:uid,user_id:uid,firebase:{sign_in_provider:'custom',identities:{}}})}.`;
  const said = await fetch(`http://${host}:${port}/v1/projects/${env.projectId}/databases/(default)/documents:commit`,
    {method:'POST',headers:{'content-type':'application/json',authorization:`Bearer ${pass}`},body:JSON.stringify({writes})});
  return said.ok ? 'ok' : (await said.json()).error.status;
}
await check('an invitation names a shop by its id, and by nothing else', async () => {
  const at = `projects/${env.projectId}/databases/(default)/documents`, text = (stringValue) => ({stringValue});
  const names = (lastCompany) => ({update:{name:`${at}/invitations/KX7M2QPA`,fields:{lastCompany}},updateMask:{fieldPaths:['lastCompany']},currentDocument:{exists:true},
    updateTransforms:[{fieldPath:'used',increment:{integerValue:'1'}},{fieldPath:'lastUsedAt',setToServerValue:'REQUEST_TIME'}]});
  const makes = (path) => ({update:{name:`${at}/companies/${path}`,fields:{companyName:text('N'),adminUid:text('newbie'),by:text('newbie'),invitation:text('KX7M2QPA')}},currentDocument:{exists:false}});
  await platformSaysOnly(null);
  await invite('KX7M2QPA',{places:9});
  // Something in a shop they have already, which looks like a shop.
  await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'companies/databases'),{companyName:'N',adminUid:'newbie'}));
  const inside = 'imports/documents/parts/x1';
  for (const odd of [{referenceValue:`projects/${env.projectId}/databases/${inside}`},{referenceValue:`${at}/companies/new1`},text(`databases/${inside}`),text(''),{nullValue:null},{integerValue:'5'}]) {
    if (await commits('newbie',[makes(`databases/${inside}`),names(odd)]) === 'ok') throw new Error(`took a place with ${JSON.stringify(odd)}`);
  }
  // The same way of talking opens a shop when all is right. So it was the name.
  const said = await commits('newbie',[makes('new1'),names(text('new1'))]);
  if (said !== 'ok') throw new Error(`a right one was refused: ${said}`);
});

console.log('\n--- FREE FOR EVERYONE ---');
await check('while everything is free, no plan limits anything', async () => {
  for (const says of [null,{},{freeForAll:true},{freeForAll:null},{signups:{open:true}}]) {
    await seed();
    await platformSaysOnly(says);
    await env.withSecurityRulesDisabled((ctx) => setDoc(doc(ctx.firestore(),'plans/growth'),{label:'Growth',limits:{products:5}}));
    for (const planId of ['starter','growth']) {
      await seedPlanCompany({plan:{planId,status:'active'}, counts:{products:250}});
      const db = as('ownerA'), step = writeBatch(db);
      step.set(doc(db,`companies/companyA/products/p_${planId}`),{name:'Over',quantity:1});
      step.update(doc(db,'companies/companyA'),{counts:{products:251}});
      await assertSucceeds(step.commit());
    }
  }
});
await check('what was said for one company alone still limits it', async () => {
  await platformSaysOnly(null);
  await seedPlanCompany({plan:{planId:'max',status:'active',limitOverrides:{products:10}}, counts:{products:10}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/products/pOver'),{name:'Over',quantity:1}));
});
await check('the day it ends, the plan of each company counts again', async () => {
  await platformSaysOnly({freeForAll:false});
  await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{products:250}});
  return assertFails(setDoc(doc(as('ownerA'),'companies/companyA/products/pOver'),{name:'Over',quantity:1}));
});

// A save may look at ten records, and support comes in last: after whose shop it is, and
// what they may do there. So the plan has to leave them enough of the ten.
await check('and support still adds everything through a door', async () => {
  for (const [kind, body] of [['products',{name:'Soap',quantity:1}],['purchaseOrders',{status:'draft'}],
                              ['salesOrders',{status:'draft'}],['invoices',{invoiceNumber:'I1',status:'sent'}]]) {
    for (const free of [false,true]) {
      await seed();
      await platformSaysOnly({freeForAll:free});
      await env.withSecurityRulesDisabled(async (ctx) => {
        const db = ctx.firestore();
        await setDoc(doc(db,'plans/max'),{label:'MAX',limits:{}});
        // Somebody who runs the platform has a shop of their own as well.
        await setDoc(doc(db,'users/root'),ownRecord('root','companyC'));
        await setDoc(doc(db,'superAdmins/root'),{level:'full'});
      });
      await assertSucceeds(openDoor('root','companyA'));
      await assertSucceeds(setDoc(doc(as('root'),`companies/companyA/${kind}/one`),body));
      await env.withSecurityRulesDisabled((ctx) => updateDoc(doc(ctx.firestore(),'companies/companyA'),{counts:{[kind]:3}}));
      const db = as('root'), step = writeBatch(db);
      step.set(doc(db,`companies/companyA/${kind}/two`),body);
      step.update(doc(db,'companies/companyA'),{[`counts.${kind}`]:increment(1)});
      await assertSucceeds(step.commit());
    }
  }
});
await check('and people still join a shop that counts them', async () => {
  await platformSaysOnly({freeForAll:false});
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'plans/max'),{label:'MAX',limits:{}});
    await updateDoc(doc(db,'companies/companyA'),{counts:{users:2}});
    await setDoc(doc(db,'users/known'),{...ownRecord('known',''),role:'staff',roleId:'staff',companyId:'',companyMemberships:[]});
  });
  return assertSucceeds(setDoc(doc(as('known'),'companies/companyA/members/known'),
    {uid:'known',role:'staff',roleId:'staff',email:'k@k.com',name:'K',joinedAt:new Date(),joinCode:'ABC123'},{merge:true}));
});
await check('a shop over the limits of its plan goes on while everything is free', async () => {
  for (const [kind, body] of [['products',{name:'Soap',quantity:1}],['invoices',{invoiceNumber:'I1',status:'sent'}]]) {
    await seed();
    await platformSaysOnly({freeForAll:true});
    await seedPlanCompany({plan:{planId:'starter',status:'active'}, counts:{[kind]:900}});
    const adds = () => {
      const db = as('ownerA'), step = writeBatch(db);
      step.set(doc(db,`companies/companyA/${kind}/n${Math.random().toString(36).slice(2)}`),body);
      step.update(doc(db,'companies/companyA'),{[`counts.${kind}`]:increment(1)});
      return step.commit();
    };
    await assertSucceeds(adds());
    await platformSaysOnly({freeForAll:false});
    await assertFails(adds());
  }
});

await env.cleanup();
console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail===0?0:1);
