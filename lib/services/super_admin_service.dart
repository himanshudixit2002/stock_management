import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/feature_map.dart';
import '../models/announcement_model.dart';
import '../models/company_model.dart';
import '../models/company_plan_model.dart';
import '../models/feedback_model.dart';
import '../models/invitation_model.dart';
import '../models/platform_config_model.dart';
import '../utils/parse_helpers.dart';
import '../utils/person_key.dart';
import 'company_settings_writer.dart';
import 'platform_log.dart';

export 'platform_log.dart' show NoAnswer, PlatformActor, PlatformLog;

/// One kind of record a company has, by the collection it lies in.
class CompanyCollection {
  const CompanyCollection(
    this.name,
    this.label, {
    this.orderBy = 'createdAt',
    this.nested = const [],
    this.isSecret = false,
  });

  /// The Firestore collection id under `companies/{id}`.
  final String name;

  /// How the console labels it.
  final String label;

  /// Field the browser sorts newest-first by. Empty means the collection has
  /// no timestamp worth ordering on (a sequence counter, a lock document), and
  /// the browser leaves it in document-id order.
  final String orderBy;

  /// Collections under each of its documents. Firestore keeps those when the
  /// document is deleted.
  final List<String> nested;

  /// What people of the shop sign in with. The console does not show it, and it
  /// is in no file that leaves the app.
  final bool isSecret;
}

/// The door somebody from the platform has open: into which company, and until
/// when.
class PlatformDoor {
  const PlatformDoor({required this.companyId, required this.until});

  final String companyId;
  final DateTime until;

  static PlatformDoor? fromMap(Map<String, dynamic>? map) =>
      switch (map?['until']) {
        final Timestamp until => PlatformDoor(
          companyId: safeString(map!['companyId']),
          until: until.toDate(),
        ),
        _ => null,
      };

  bool leadsTo(String company) =>
      companyId == company && until.isAfter(DateTime.now());
}

/// What the console reads and writes itself, across all companies.
///
/// Everything here is for whoever has a `superAdmins/{uid}` record. The rules see
/// to that and not this class: for anybody else the reads and writes simply fail.
///
/// What is changed here is a plan, a state, a switch or a message: one record,
/// and its line in the platform's log in the same step ([PlatformLog]). What
/// touches a sign-in account or many records is done by the server
/// (`PlatformApi`).
class SuperAdminService {
  SuperAdminService({FirebaseFirestore? firestore})
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  /// Resolved lazily so a subclass that overrides every method it needs can be
  /// constructed in a test without Firebase being initialised.
  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _companies =>
      _firestore.collection('companies');

  /// What [uid] may do here: `full`, `look`, or null for somebody who does not
  /// run the platform.
  Future<String?> levelOf(String uid) async {
    if (uid.isEmpty) return null;
    try {
      return _levelIn(
        await _firestore.collection('superAdmins').doc(uid).get(),
      );
    } on FirebaseException {
      // A denied read means "not a super admin" as far as the UI is concerned.
      return null;
    }
  }

  static String? _levelIn(DocumentSnapshot<Map<String, dynamic>> doc) =>
      !doc.exists
      ? null
      : doc.data()?['level'] == 'look'
      ? 'look'
      : 'full';

  /// The same for as long as the console is open: somebody else can change it.
  ///
  /// What only this device remembers is passed over. Without internet that is
  /// nothing, and nothing would be "not a super admin any more".
  Stream<String?> watchLevel(String uid) => _firestore
      .collection('superAdmins')
      .doc(uid)
      .snapshots()
      .where((doc) => !doc.metadata.isFromCache)
      .map(_levelIn);

  /// Everybody who runs the platform. The server adds and removes them.
  Stream<List<Map<String, dynamic>>> watchAdmins() => _firestore
      .collection('superAdmins')
      .snapshots()
      .map(
        (snap) => [
          for (final d in snap.docs) {...d.data(), 'id': d.id},
        ],
      );

  /// Every company, newest first.
  ///
  /// Put in order here and not by the database: that leaves out a company
  /// without a `createdAt`, and nobody would ever see it.
  Stream<List<CompanyModel>> watchCompanies() {
    final first = DateTime.fromMillisecondsSinceEpoch(0);
    return _companies.snapshots().map(
      (snap) => [
        for (final d in snap.docs) CompanyModel.fromMap(d.data(), d.id),
      ]..sort((a, b) => (b.createdAt ?? first).compareTo(a.createdAt ?? first)),
    );
  }

  /// How many people are in [companyId], or null if the count could not be
  /// read. A confident zero here once hid a missing rule.
  ///
  /// Its list of members, or whoever has it open when that is more: the list is
  /// missing somebody whose first step into the company broke off. Only the
  /// second was counted before, and so nobody who had another company open.
  Future<int?> userCount(String companyId) async {
    try {
      final counts = await Future.wait([
        _companies.doc(companyId).collection('members').count().get(),
        _firestore
            .collection('users')
            .where('companyId', isEqualTo: companyId)
            .count()
            .get(),
      ]);
      return counts
          .map((snap) => snap.count ?? 0)
          .reduce((a, b) => a > b ? a : b);
    } on FirebaseException {
      return null;
    }
  }

  /// Counts for one company, made by the database, so that nothing is
  /// downloaded however much it has.
  ///
  /// Throws when one of them cannot be counted. It used to be a 0 then, which
  /// looked like a company with nothing in it.
  Future<CompanyStats> companyStats(String companyId) async {
    Future<int> countOf(String collection) async =>
        (await _companies.doc(companyId).collection(collection).count().get())
            .count ??
        0;

    final (users, products, invoices, salesOrders, purchaseOrders) = await (
      userCount(companyId),
      countOf('products'),
      countOf('invoices'),
      countOf('salesOrders'),
      countOf('purchaseOrders'),
    ).wait;
    return CompanyStats(
      users: users ?? 0,
      usersUnknown: users == null,
      products: products,
      invoices: invoices,
      salesOrders: salesOrders,
      purchaseOrders: purchaseOrders,
    );
  }

  /// How many records a company has of each kind, by the name of the collection.
  ///
  /// Counted by the database, so nothing is downloaded however many there are.
  /// Null could not be counted, and that is not a zero.
  Future<Map<String, int?>> collectionCounts(String companyId) async {
    final shown = shownCollections;
    final counts = await Future.wait([
      for (final collection in shown)
        _companies
            .doc(companyId)
            .collection(collection.name)
            .count()
            .get()
            .then<int?>((snap) => snap.count ?? 0)
            .catchError((Object _) => null),
    ]);
    return {
      for (final (i, collection) in shown.indexed) collection.name: counts[i],
    };
  }

  /// The document of one company as it is stored, live. Null when it is gone.
  Stream<Map<String, dynamic>?> watchCompanyDocument(String companyId) =>
      _companies.doc(companyId).snapshots().map((snap) => snap.data());

  /// A live read of any company subcollection, for the console browser.
  ///
  /// Generic on purpose: a module added later is browsable the moment it is
  /// listed in [companyCollections], with no new stream, provider field or tab.
  Stream<List<Map<String, dynamic>>> watchCompanyCollection(
    String companyId,
    String name, {
    int limit = 200,
  }) {
    final spec = collectionNamed(name);
    Query<Map<String, dynamic>> query = _companies
        .doc(companyId)
        .collection(name);
    final orderBy = spec?.orderBy ?? '';
    if (orderBy.isNotEmpty) {
      query = query.orderBy(orderBy, descending: true);
    }
    return query
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  /// Everybody on the company's own list of members, also while they have
  /// another company open.
  Stream<List<Map<String, dynamic>>> watchCompanyUsers(String companyId) {
    return _companies
        .doc(companyId)
        .collection('members')
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  Stream<List<Map<String, dynamic>>> watchCompanyRoles(String companyId) {
    return _companies
        .doc(companyId)
        .collection('roles')
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  /// What a company itself says of [uid], or null when it does not know them.
  /// The list of companies on somebody's own record is only what they say.
  Stream<Map<String, dynamic>?> watchMembership(String companyId, String uid) =>
      _companies
          .doc(companyId)
          .collection('members')
          .doc(uid)
          .snapshots()
          .map((snap) => snap.data());

  /// The numbers the next papers of a company get (`BillNumbers`). Null while it
  /// has made none.
  Stream<Map<String, dynamic>?> watchBillCounters(String companyId) =>
      _companies
          .doc(companyId)
          .collection('billingSequences')
          .doc('default')
          .snapshots()
          .map((snap) => snap.data());

  /// Everybody's record.
  ///
  /// Not in any order: asked for by `createdAt`, a record without that field is
  /// left out, and then its owner looks like somebody without a record. And each is
  /// known by where it lies, whatever stands in it.
  Stream<List<Map<String, dynamic>>> watchPeople() => _firestore
      .collection('users')
      .snapshots()
      .map(
        (snap) => [
          for (final d in snap.docs) {...d.data(), 'id': d.id},
        ],
      );

  /// Every document of a collection of a company, whatever is in it, with those
  /// of the collections under it ([CompanyCollection.nested]). For a backup.
  ///
  /// By their id: ordered by a field, a document without that field is left out.
  Future<List<Map<String, dynamic>>> wholeCollection(
    String companyId,
    CompanyCollection collection,
  ) async {
    const atOnce = 500;
    final out = <Map<String, dynamic>>[];
    final ref = _companies.doc(companyId).collection(collection.name);
    DocumentSnapshot? last;
    while (true) {
      var query = ref.orderBy(FieldPath.documentId).limit(atOnce);
      if (last != null) query = query.startAfterDocument(last);
      final docs = (await query.get()).docs;
      for (final doc in docs) {
        out.add({
          ...doc.data(),
          'id': doc.id,
          for (final under in collection.nested)
            under: [
              for (final part
                  in (await doc.reference.collection(under).get()).docs)
                {...part.data(), 'id': part.id},
            ],
        });
      }
      if (docs.length < atOnce) return out;
      last = docs.last;
    }
  }

  /// The document of a company itself, as it is stored.
  Future<Map<String, dynamic>> companyDocument(String companyId) async =>
      (await _companies.doc(companyId).get()).data() ?? const {};

  /// An id for something new. Made before it is sent, so that sending it once more
  /// does not make a second one.
  String newId() => _companies.doc().id;

  // ---------------------------------------------------------------------------
  // The log
  // ---------------------------------------------------------------------------

  /// The newest lines of the log, live. [companyId] keeps those about one
  /// company and the people in it, [targetId] those about one person.
  Stream<List<Map<String, dynamic>>> watchPlatformAuditLogs({
    int limit = 200,
    String? companyId,
    String? targetId,
  }) {
    Query<Map<String, dynamic>> query = _firestore.collection(
      PlatformLog.collection,
    );
    if (companyId != null) {
      query = query.where('companyId', isEqualTo: companyId);
    }
    if (targetId != null) query = query.where('targetId', isEqualTo: targetId);
    return query
        .orderBy('timestamp', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => snap.docs.map((d) => {...d.data(), 'id': d.id}).toList(),
        );
  }

  /// Writes one change and its line in the log as one step.
  Future<void> _change(
    PlatformActor actor,
    void Function(WriteBatch batch) write, {
    required String action,
    required String targetType,
    required String targetId,
    String targetName = '',
    String companyId = '',
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
  }) => PlatformLog(actor, firestore: _firestore).write(
    write,
    action: action,
    targetType: targetType,
    targetId: targetId,
    targetName: targetName,
    companyId: companyId,
    before: before,
    after: after,
  );

  /// The same for the document of one company.
  Future<void> _changeCompany(
    PlatformActor actor,
    CompanyModel company,
    Map<Object, Object?> fields, {
    required String action,
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
  }) => _change(
    actor,
    (batch) => batch.update(_companies.doc(company.id), fields),
    action: action,
    targetType: 'company',
    targetId: company.id,
    targetName: company.displayName,
    companyId: company.id,
    before: before,
    after: after,
  );

  // ---------------------------------------------------------------------------
  // Looking and working inside a company
  // ---------------------------------------------------------------------------

  /// How long a door stays open when nobody closes it. The rules allow no more.
  static const Duration doorOpen = Duration(hours: 12);

  DocumentReference<Map<String, dynamic>> _door(PlatformActor actor) =>
      _firestore.collection('platformDoors').doc(actor.uid);

  /// The door [uid] has open right now, or null.
  Stream<PlatformDoor?> watchDoor(String uid) => _firestore
      .collection('platformDoors')
      .doc(uid)
      .snapshots()
      // Without internet this device knows of none, which is not the same.
      .where((doc) => doc.exists || !doc.metadata.isFromCache)
      .map((doc) => PlatformDoor.fromMap(doc.data()));

  /// Goes into [company]. With [work] also the door is opened that lets one
  /// change things there: a record that names this company and closes by itself.
  /// Gives back that door.
  Future<PlatformDoor?> enterCompany({
    required PlatformActor actor,
    required CompanyModel company,
    bool work = false,
  }) async {
    final door = !work
        ? null
        : PlatformDoor(
            companyId: company.id,
            // A little less than the rules allow: the clock here may be ahead.
            until: DateTime.now().add(doorOpen - const Duration(minutes: 30)),
          );
    await _change(
      actor,
      (batch) {
        if (door == null) return;
        batch.set(_door(actor), {
          'companyId': company.id,
          'companyName': company.displayName,
          'openedAt': FieldValue.serverTimestamp(),
          'until': Timestamp.fromDate(door.until),
        });
      },
      action: work ? 'work.enter' : 'inspect.enter',
      targetType: 'company',
      targetId: company.id,
      targetName: company.displayName,
      companyId: company.id,
    );
    return door;
  }

  /// Leaves it again. [closeDoor] when the door that is open is the one of this
  /// company: by now it can lead into another one.
  Future<void> leaveCompany({
    required PlatformActor actor,
    required String companyId,
    required String companyName,
    bool worked = false,
    bool closeDoor = false,
  }) => _change(
    actor,
    (batch) {
      if (closeDoor) batch.delete(_door(actor));
    },
    action: worked ? 'work.exit' : 'inspect.exit',
    targetType: 'company',
    targetId: companyId,
    targetName: companyName,
    companyId: companyId,
  );

  // ---------------------------------------------------------------------------
  // One company
  // ---------------------------------------------------------------------------

  /// Moves a company onto another plan, or gives it limits of its own. [company] is
  /// as it was when somebody began to change it.
  ///
  /// Only what is another now is written, each by its path. A company doc also
  /// carries settings owned by the shop, and the features of the same plan can be
  /// opened on another page at this moment.
  Future<void> setPlan({
    required PlatformActor actor,
    required CompanyModel company,
    required CompanyPlan plan,
  }) => _changePlan(
    actor,
    company,
    // "Since" is when it came onto this plan, and not when a note was written.
    plan.copyWith(
      startedAt: plan.planId == company.plan.planId
          ? company.plan.startedAt
          : DateTime.now(),
    ),
    // While everything is free for everyone nobody changes a plan, only a limit.
    action:
        (plan.planId, plan.status, plan.trialEndsAt, plan.afterPlanId) ==
            (
              company.plan.planId,
              company.plan.status,
              company.plan.trialEndsAt,
              company.plan.afterPlanId,
            )
        ? 'company.limits'
        : 'plan.set',
  );

  Future<void> _changePlan(
    PlatformActor actor,
    CompanyModel company,
    CompanyPlan next, {
    required String action,
  }) async {
    final was = {'plan': company.plan.toMap()}, now = {'plan': next.toMap()};
    final changed = changesBetween(was, now);
    if (changed.isEmpty) return;
    await _changeCompany(
      actor,
      company,
      {
        for (final MapEntry(:key, :value) in changed.entries)
          key: value ?? FieldValue.delete(),
      },
      action: action,
      before: changesBetween(now, was),
      after: changed,
    );
  }

  /// Switches features on or off for one company, whatever holds for all shops and
  /// whatever its plan says. Null in [changes] lets it go along with them again.
  Future<void> setFeatures({
    required PlatformActor actor,
    required CompanyModel company,
    required Map<String, bool?> changes,
  }) => _changeCompany(
    actor,
    company,
    {
      for (final MapEntry(key: id, value: open) in changes.entries)
        // A page that took over another one stands for both.
        for (final part in FeatureMap.partsOf(id))
          'plan.featureOverrides.$part': open ?? FieldValue.delete(),
    },
    action: 'company.features',
    after: {
      for (final MapEntry(:key, :value) in changes.entries)
        key: switch (value) {
          null => 'as for all shops',
          true => 'on',
          false => 'off',
        },
    },
  );

  /// Switches features on (true) or off (false) for all shops. What was said for one
  /// shop alone goes on.
  ///
  /// Each has a field of its own. So two people can switch two of them at once, and
  /// the apps, which listen to this record, show it a moment later.
  /// [name] is what they are in the log: one feature, or a part of the app.
  Future<void> setFeaturesForAll({
    required PlatformActor actor,
    required Map<String, bool> changes,
    required String name,
  }) => _change(
    actor,
    (batch) => batch.set(_publicConfig, {
      'features': {
        for (final MapEntry(key: id, value: on) in changes.entries)
          for (final part in FeatureMap.partsOf(id))
            part: on ? FieldValue.delete() : false,
      },
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': actor.uid,
    }, SetOptions(merge: true)),
    action: changes.values.contains(false) ? 'features.off' : 'features.on',
    targetType: 'platform',
    targetId: PlatformConfig.docId,
    targetName: name,
    after: {
      for (final MapEntry(key: id, value: on) in changes.entries)
        id: on ? 'on' : 'off',
    },
  );

  /// Suspends, reactivates, or soft-deletes a company.
  ///
  /// Suspension and soft deletion are both reversible and take effect at once:
  /// `companyActive()` in the rules stops writes as soon as this lands.
  Future<void> setStatus({
    required PlatformActor actor,
    required CompanyModel company,
    required CompanyStatus status,
    String note = '',
  }) => _changeCompany(
    actor,
    company,
    {
      'status': CompanyModel.statusToString(status),
      'statusNote': note,
      'statusChangedAt': Timestamp.now(),
    },
    action: 'status.${CompanyModel.statusToString(status)}',
    before: {'status': CompanyModel.statusToString(company.status)},
    after: {
      'status': CompanyModel.statusToString(status),
      if (note.isNotEmpty) 'statusNote': note,
    },
  );

  /// Changes settings the company has made itself. [fields] go by their path
  /// under `settings`: `barcodeEnabled`, `billing.businessName`. A [phone] that is
  /// null stays, and an empty one goes away.
  Future<void> saveSettings({
    required PlatformActor actor,
    required CompanyModel company,
    required Map<String, Object?> fields,
    Map<String, Object?> before = const {},
    String? phone,
  }) => _changeCompany(
    actor,
    company,
    {
      ...CompanySettingsWriter.paths(fields),
      'phone': ?phone,
      // An app that is open looks at this, and reads its settings again.
      'settingsChangedAt': FieldValue.serverTimestamp(),
    },
    action: 'company.settings',
    before: before.isEmpty ? null : {...before},
    after: {...fields, 'phone': ?phone},
  );

  /// Writes down that somebody takes all records of [company] along as a file.
  Future<void> noteDownload({
    required PlatformActor actor,
    required CompanyModel company,
  }) => _change(
    actor,
    (_) {},
    action: 'company.download',
    targetType: 'company',
    targetId: company.id,
    targetName: company.displayName,
    companyId: company.id,
  );

  // ---------------------------------------------------------------------------
  // Notes only the platform reads
  // ---------------------------------------------------------------------------

  DocumentReference<Map<String, dynamic>> _note(String id) =>
      _firestore.collection('platformNotes').doc(id);

  /// What was noted about a company or a person, by its id.
  Stream<String> watchNote(String id) => _note(
    id,
  ).snapshots().map((snap) => snap.data()?['text'] as String? ?? '');

  Future<void> saveNote({
    required PlatformActor actor,
    required String id,
    required String about,
    required String name,
    required String text,
  }) => _change(
    actor,
    (batch) => text.trim().isEmpty
        ? batch.delete(_note(id))
        : batch.set(_note(id), {
            'text': text.trim(),
            'updatedAt': FieldValue.serverTimestamp(),
            'updatedBy': actor.uid,
          }),
    action: '$about.note',
    targetType: about,
    targetId: id,
    targetName: name,
    companyId: about == 'company' ? id : '',
  );

  // ---------------------------------------------------------------------------
  // What shops write, and what the platform tells them
  // ---------------------------------------------------------------------------

  /// What shops wrote, from every company, the newest first.
  Stream<List<ShopFeedback>> watchFeedback({int limit = 300}) => _firestore
      .collectionGroup('feedback')
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((snap) => [for (final d in snap.docs) ShopFeedback.fromDoc(d)]);

  /// Answers somebody, or only says that it is done ([reply] empty). They read
  /// the answer on their Help page.
  Future<void> answerFeedback({
    required PlatformActor actor,
    required ShopFeedback feedback,
    required bool done,
    String? reply,
  }) => _change(
    actor,
    (batch) => batch.update(
      _companies
          .doc(feedback.companyId)
          .collection('feedback')
          .doc(feedback.id),
      {
        'state': done ? 'done' : 'open',
        if (reply != null) ...{
          'reply': reply.trim(),
          'repliedAt': FieldValue.serverTimestamp(),
          'repliedBy': actor.uid,
          'repliedByName': actor.name,
        },
      },
    ),
    action: reply != null
        ? 'feedback.reply'
        : done
        ? 'feedback.done'
        : 'feedback.open',
    targetType: 'feedback',
    targetId: feedback.id,
    targetName: feedback.userName,
    companyId: feedback.companyId,
    after: reply == null ? null : {'reply': reply.trim()},
  );

  CollectionReference<Map<String, dynamic>> get _announcements =>
      _firestore.collection('announcements');

  Stream<List<Announcement>> watchAnnouncements() => _announcements
      .orderBy('createdAt', descending: true)
      .limit(200)
      .snapshots()
      .map(
        (snap) => [
          for (final d in snap.docs) Announcement.fromMap(d.data(), d.id),
        ],
      );

  /// Saves a message. The shops can read who made it, so that is only an id.
  Future<void> saveAnnouncement({
    required PlatformActor actor,
    required Announcement message,
    bool isNew = false,
  }) => _change(
    actor,
    (batch) => batch.set(_announcements.doc(message.id), {
      ...message.toMap(),
      if (isNew) 'createdBy': actor.uid,
      'updatedAt': FieldValue.serverTimestamp(),
    }),
    action: isNew
        ? 'announce.new'
        : message.live
        ? 'announce.edit'
        : 'announce.end',
    targetType: 'message',
    targetId: message.id,
    targetName: message.title,
    companyId: message.everyone ? '' : message.companyId,
  );

  Future<void> deleteAnnouncement({
    required PlatformActor actor,
    required Announcement message,
  }) => _change(
    actor,
    (batch) => batch.delete(_announcements.doc(message.id)),
    action: 'announce.delete',
    targetType: 'message',
    targetId: message.id,
    targetName: message.title,
  );

  // ---------------------------------------------------------------------------
  // Invitations
  // ---------------------------------------------------------------------------

  CollectionReference<Map<String, dynamic>> get _invitations =>
      _firestore.collection(Invitation.collection);

  /// All of them, the newest first.
  Stream<List<Invitation>> watchInvitations() => _invitations
      .orderBy('createdAt', descending: true)
      .limit(1000)
      .snapshots()
      .map(
        (snap) => [
          for (final d in snap.docs) Invitation.fromMap(d.data(), d.id),
        ],
      );

  /// Makes an invitation, or changes what is another than [before]. How often it
  /// was used is not among that: it counts by itself.
  Future<void> saveInvitation({
    required PlatformActor actor,
    required Invitation invitation,
    Invitation? before,
  }) async {
    final doc = _invitations.doc(invitation.code);
    final changed = changesBetween(before?.terms ?? const {}, invitation.terms);
    if (before != null && changed.isEmpty) return;
    await _change(
      actor,
      (batch) => before == null
          ? batch.set(doc, {
              ...invitation.terms,
              'used': 0,
              'createdAt': FieldValue.serverTimestamp(),
            })
          : batch.update(doc, changed),
      action: before == null
          ? 'invitation.new'
          : changed['stopped'] == true
          ? 'invitation.stop'
          : changed['stopped'] == false
          ? 'invitation.start'
          : 'invitation.change',
      targetType: 'invitation',
      targetId: invitation.code,
      targetName: invitation.name.isEmpty
          ? InvitationCode.shown(invitation.code)
          : invitation.name,
      before: before == null
          ? null
          : changesBetween(invitation.terms, before.terms),
      after: before == null
          ? {'places': invitation.places, 'until': invitation.terms['until']}
          : changed,
    );
  }

  // ---------------------------------------------------------------------------
  // The platform itself
  // ---------------------------------------------------------------------------

  /// What every app and the website may read, signed in or not.
  DocumentReference<Map<String, dynamic>> get _publicConfig =>
      _firestore.collection('publicConfig').doc(PlatformConfig.docId);

  Future<void> saveConfig({
    required PlatformActor actor,
    required PlatformConfig before,
    required PlatformConfig after,
  }) => _saveChanges(
    actor,
    _publicConfig,
    before.toMap(),
    after.toMap(),
    action: 'platform.settings',
  );

  DocumentReference<Map<String, dynamic>> get _aiLimits =>
      _firestore.collection('platformConfig').doc(AiLimits.docId);

  Stream<AiLimits> watchAiLimits() =>
      _aiLimits.snapshots().map((snap) => AiLimits.fromMap(snap.data()));

  /// The limits are only for the server to read. That the AI is off is told to the
  /// apps as well, in the same step: they hide what would not answer.
  Future<void> saveAiLimits({
    required PlatformActor actor,
    required AiLimits before,
    required AiLimits after,
  }) => _saveChanges(
    actor,
    _aiLimits,
    before.toMap(),
    after.toMap(),
    action: 'platform.ai',
    also: (batch) => batch.set(_publicConfig, {
      'ai': {'on': after.on},
    }, SetOptions(merge: true)),
  );

  /// Writes what is another in [now] than in [was], and nothing else.
  Future<void> _saveChanges(
    PlatformActor actor,
    DocumentReference<Map<String, dynamic>> doc,
    Map<String, dynamic> was,
    Map<String, dynamic> now, {
    required String action,
    void Function(WriteBatch batch)? also,
  }) async {
    final changed = changesBetween(was, now);
    if (changed.isEmpty) return;
    await _change(
      actor,
      (batch) {
        batch.set(doc, {
          ..._nested(changed),
          'updatedAt': FieldValue.serverTimestamp(),
          'updatedBy': actor.uid,
        }, SetOptions(merge: true));
        also?.call(batch);
      },
      action: action,
      targetType: 'platform',
      targetId: doc.id,
      before: changesBetween(now, was),
      after: changed,
    );
  }

  /// `support.phone` as a map in a map. So a record can be written to that may
  /// not be there yet, and the rest of it stays.
  static Map<String, dynamic> _nested(Map<String, dynamic> paths) {
    final out = <String, dynamic>{};
    for (final MapEntry(:key, :value) in paths.entries) {
      final steps = key.split('.');
      var at = out;
      for (final step in steps.take(steps.length - 1)) {
        at = at.putIfAbsent(step, () => <String, dynamic>{});
      }
      at[steps.last] = value;
    }
    return out;
  }

  /// Every subcollection a company owns, in one place.
  ///
  /// One list, three jobs: the console counts from it, the browser of a
  /// company's records renders it, and a backup reads it — all of them only the
  /// [shownCollections]. Erasing a company does not go by it: the server asks the
  /// database what there is.
  static const List<CompanyCollection> companyCollections = [
    CompanyCollection('products', 'Products', orderBy: 'updatedAt'),
    CompanyCollection('categories', 'Categories'),
    CompanyCollection('transactions', 'Stock ledger', orderBy: 'date'),
    CompanyCollection('stockHolds', 'Stock holds'),
    CompanyCollection('vendors', 'Suppliers'),
    CompanyCollection('purchaseOrders', 'Purchase orders'),
    CompanyCollection('salesOrders', 'Sales orders'),
    CompanyCollection('returns', 'Returns'),
    CompanyCollection('customers', 'Customers'),
    CompanyCollection('batches', 'Batches'),
    CompanyCollection('stockTakes', 'Stock takes'),
    CompanyCollection('auditLogs', 'Audit log', orderBy: 'timestamp'),
    CompanyCollection('notifications', 'Notifications'),
    CompanyCollection('priceHistory', 'Price history', orderBy: 'timestamp'),
    CompanyCollection('warehouseZones', 'Warehouse zones'),
    CompanyCollection('invoices', 'Invoices'),
    CompanyCollection('khata', 'Khatas', orderBy: 'updatedAt'),
    CompanyCollection('receipts', 'Money slips', orderBy: 'date'),
    CompanyCollection(
      'imports',
      'Lists brought in',
      orderBy: 'at',
      nested: ['parts'],
    ),
    CompanyCollection('billingSequences', 'Billing sequences', orderBy: ''),
    CompanyCollection('roles', 'Roles'),
    CompanyCollection('invites', 'Invites'),
    CompanyCollection('feedback', 'Feedback'),
    CompanyCollection('members', 'Members', orderBy: ''),
    CompanyCollection(
      'keys',
      'Keys of helpers',
      orderBy: 'givenAt',
      isSecret: true,
    ),
    CompanyCollection(
      'removedMembers',
      'Removed members',
      orderBy: 'removedAt',
    ),
    CompanyCollection('boms', 'Bills of materials'),
    CompanyCollection('serials', 'Serial numbers'),
    CompanyCollection('transferOrders', 'Transfer orders'),
    CompanyCollection('requisitions', 'Stock requests'),
    CompanyCollection('recurringInvoices', 'Billing schedules'),
    CompanyCollection('priceLists', 'Price lists'),
    CompanyCollection('landedCosts', 'Landed costs'),
    CompanyCollection('quotations', 'Quotations'),
    CompanyCollection('shipments', 'Shipments'),
    CompanyCollection('expenses', 'Expenses', orderBy: 'expenseDate'),
    CompanyCollection(
      'registerSessions',
      'Register shifts',
      orderBy: 'openedAt',
    ),
    CompanyCollection('commissionPlans', 'Commission plans'),
    CompanyCollection('budgets', 'Budgets', orderBy: 'periodStart'),
    CompanyCollection('serviceJobs', 'Service jobs', orderBy: 'receivedAt'),
    CompanyCollection('jobWorkOrders', 'Job work'),
  ];

  /// Without the ones that are nobody's business here.
  static List<CompanyCollection> get shownCollections => [
    for (final one in companyCollections)
      if (!one.isSecret) one,
  ];

  static CompanyCollection? collectionNamed(String name) {
    final idx = companyCollections.indexWhere((c) => c.name == name);
    return idx == -1 ? null : companyCollections[idx];
  }

  /// Names only.
  static List<String> get companySubcollections =>
      companyCollections.map((c) => c.name).toList(growable: false);
}
