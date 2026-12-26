# Firestore security rules tests

Covers the workspace-takeover paths these rules exist to close:

- a staff user setting `role: 'admin'` on their own document made `isAdmin()`
  true, which unlocked the admin branch of every other rule;
- the same escalation through `roleId`, which the `role` guard did not cover —
  permissions resolve through `companies/{cid}/roles/{roleId}`, and the seeded
  admin/owner role docs carry every permission, so a viewer could grant
  themselves everything in one self-write while `role` stayed `'staff'`;
- delete-then-recreate of your own user doc pointed at someone else's
  `companyId`, which `create` never constrained — a complete cross-tenant read;
- the admin branch of the user-doc `update` rule, which constrained the written
  data not at all and also matched an admin's own doc. Every signup administers
  its own workspace, so anyone could repoint their `companyId` at any tenant;
- removing a member: the owner (the company's `adminUid`) cannot be removed or
  demoted by anyone else, a removed account cannot rejoin with a code it already
  knows (only an invite issued after the removal re-admits it), and expired
  invites or retired codes no longer mint member docs;
- invite gets: knowing `companyId` is not enough to read `invites/{code}` —
  the caller must belong to the workspace or present a code `joinCodeIndex`
  maps there, which is what join-by-code actually does;
- ledger integrity: `unitCostAtSale` and other historical transaction fields
  cannot be rewritten, ledger rows cannot be deleted, issued invoices keep
  their GST snapshot, and only draft invoices may be hard-deleted;
- opening a shop: while new shops come in by invitation, one that opens names its
  invitation and takes a place of it in the same batch. Neither goes alone, two
  who come at the same moment do not both get the last place, and nobody but the
  platform changes what an invitation says. Whoever has a shop here needs none;
- how much a save looks at: ten other records are allowed for one, and support, who come
  in through a door, need the most. So a new product, order or bill of theirs is tried
  alone and with its counter, while everything is free and once the plans count. Which
  records a batch shares changes from one load of the rules to the next, so one that is
  near the limit fails only sometimes: the single save is the one to trust;
- billing sequences: counters cannot roll backward; invoice allocation
  advances by one, while a settings admin may still jump a series forward.

It also pins the legitimate flows (signup, staff provisioning, workspace
switching, join codes) so tightening the rules cannot silently break sign-in.

## Running

Needs a JDK 21+ (the emulator refuses older ones):

```bash
cd test/rules && npm ci
JAVA_HOME=/opt/homebrew/opt/openjdk PATH="/opt/homebrew/opt/openjdk/bin:$PATH" \
  npx firebase emulators:exec --only firestore --project rules-test \
    "node firestore_rules_test.mjs"
```

Two gotchas that cost time before:

- Use the `firebase` binary directly, **not** `npx firebase`. Under `npx` the
  CLI resolved a different `java` and reported the system JDK 17 even with a 21+
  JDK first on `PATH`, failing with "no longer supports Java version before 21".
- `/usr/libexec/java_home -v 21+` returns nothing on a Homebrew-only install.
  Homebrew's current `openjdk` lives at `/opt/homebrew/opt/openjdk` while
  `openjdk@17` owns the default `java` on `PATH`, so point `JAVA_HOME` at the
  unversioned formula explicitly, as above.

Every test re-seeds first: an earlier version shared state between tests and
one test's write masked another's failure.

## `settings_write_semantics.mjs`

A second suite in this directory, run the same way (`npm run test:semantics`,
or `test:all` for both). It is not about rules — it pins Firestore's dotted-key
behaviour, which a whole class of settings bugs turned on:

> A dotted string key is a field **path** in `update()`, and a literal field
> **name** in `set()`.

Every settings write in the app was `set({'settings.locations': …}, merge)`,
which therefore created a top-level field genuinely called
`"settings.locations"` and never touched the nested map the providers read back.
Nothing errored — the providers update their own state optimistically — so each
change appeared to work and was gone on the next cold start.

It lives here rather than in `flutter test` because **`fake_cloud_firestore`
does not reproduce the distinction**: it nests a dotted key in `set()` too, so
the bug is invisible to it. The emulator is the real engine. The Dart-side unit
tests in `test/services/company_settings_writer_test.dart` cover the parts the
fake does model.
