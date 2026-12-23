import fs from 'fs';
import {
  initializeTestEnvironment, assertFails, assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, updateDoc, getDoc, collection, getDocs, deleteDoc, writeBatch, serverTimestamp,
  runTransaction, increment,
} from 'firebase/firestore';

const RULES = new URL('../../firestore.rules', import.meta.url).pathname;
const env = await initializeTestEnvironment({
  projectId: 'rules-test',
  firestore: { rules: fs.readFileSync(RULES, 'utf8'), host: '127.0.0.1', port: 8080 },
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
const as = (uid) => env.authenticatedContext(uid).firestore();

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
// The platform admin's write powers are lifecycle only (plan and status on the
// company doc). The catch-all grants read and delete, never create/update —
// that is what makes the read-only workspace inspector a server-enforced
// control rather than a UI convention. This test used to assert the opposite
// and had been failing ever since the inspector was tightened.
await check('super admin cannot write inside a company', () =>
  assertFails(setDoc(doc(as('root'),'companies/companyB/products/pNew'),{name:'X',quantity:1})));
await check('super admin can delete inside any company (purge)', () =>
  assertSucceeds(deleteDoc(doc(as('root'),'companies/companyB/products/p9'))));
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
await check('a company admin can still rename their own company', () =>
  assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{companyName:'Renamed'})));
await check('a company admin can still edit their own settings', () =>
  assertSucceeds(updateDoc(doc(as('ownerA'),'companies/companyA'),{settings:{pricingEnabled:false}})));
await check('a half-finished signup can delete its own empty company', async () => {
  // If the user doc write fails, belongsToCompany() is false because the doc
  // is what it reads. Without a creator branch the company is undeletable and
  // the account is stranded: unusable, and the email cannot be reused.
  await env.withSecurityRulesDisabled(async (ctx) =>
    setDoc(doc(ctx.firestore(),'companies/companyOrphan'),{companyName:'Half',adminUid:'halfUser'}));
  return assertSucceeds(deleteDoc(doc(as('halfUser'),'companies/companyOrphan')));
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

await check('a credit controller may set limits but not rewrite a customer', async () => {
  // The permission is scoped to the credit fields at the server, not just in
  // the UI: otherwise granting credit control would quietly grant the right to
  // change an address or a phone number.
  await assertSucceeds(updateDoc(doc(as('creditorA'),'companies/companyA/customers/cust1'),
    {creditLimit:50000, paymentTermDays:30, creditHold:false, updatedAt:new Date()}));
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

await check('a super admin still cannot write the new collections', async () => {
  await assertFails(setDoc(doc(as('root'),'companies/companyA/priceLists/x'),{name:'x'}));
  return assertFails(setDoc(doc(as('root'),'companies/companyA/budgets/x'),{name:'x'}));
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
const setUser = (uid, data) => env.withSecurityRulesDisabled(async (ctx) =>
  updateDoc(doc(ctx.firestore(),`users/${uid}`), data));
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
await check('canCreateInvoices-only user may promote draft to sent but not revert sent to draft', async () => {
  await seedLedger();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db,'companies/companyA/roles/creator'),{name:'Creator',permissions:{canViewInvoices:true, canCreateInvoices:true}});
    await setDoc(doc(db,'users/creatorA'),{uid:'creatorA',email:'create@a.com',role:'staff',roleId:'creator',companyId:'companyA',permissions:{},companyMemberships:[{companyId:'companyA'}]});
  });
  await assertFails(updateDoc(doc(as('creatorA'),'companies/companyA/invoices/draft1'),{grandTotal:1}));
  await assertSucceeds(updateDoc(doc(as('creatorA'),'companies/companyA/invoices/draft1'),{
    status:'sent', stockDeducted:true, updatedAt:new Date(),
  }));
  await assertFails(updateDoc(doc(as('creatorA'),'companies/companyA/invoices/sent1'),{status:'draft'}));
  return assertFails(updateDoc(doc(as('creatorA'),'companies/companyA/invoices/sent1'),{status:'cancelled'}));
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

await env.cleanup();
console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail===0?0:1);
