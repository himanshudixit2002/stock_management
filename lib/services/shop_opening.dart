import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/company_model.dart';
import '../models/platform_config_model.dart';
import '../utils/person_key.dart';
import 'invitation_service.dart';
import 'platform_news_service.dart';

/// What a new shop starts with, once it is known that it may open.
class ShopStart {
  const ShopStart({required this.plan, this.invitation, this.begun});

  final Map<String, dynamic> plan;

  /// The code whose place it takes. Null when none is needed.
  final String? invitation;

  /// The shop that is there already: they opened it a moment ago, and the line dropped
  /// before it stood on their own record. It took the place on their invitation, so they
  /// go on with this one.
  final ({String id, String name})? begun;
}

/// Opens a new shop: first whether somebody may, then all that has to be there
/// with it, in one step.
class ShopOpening {
  ShopOpening({FirebaseFirestore? firestore}) : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  FirebaseFirestore get _db => _injectedFirestore ?? FirebaseFirestore.instance;

  late final _invitations = InvitationService(firestore: _injectedFirestore);

  /// What a new shop gets now: the plan the platform gives, which is MAX until it
  /// says something else. The rules let nobody write another one.
  ///
  /// Throws, in words for whoever is there, when they cannot open one. That has to
  /// be known before an account is made: without a shop it was of no use, and its
  /// email was taken.
  ///
  /// [uid] is somebody who has an account already. When a shop here is theirs they
  /// need no [invitation], because they were let in once.
  Future<ShopStart> start({String invitation = '', String uid = ''}) async {
    final platform = await PlatformNewsService(
      firestore: _injectedFirestore,
    ).fetchConfig();
    final plan = platform.startingPlan().toMap();
    switch (platform.newShops) {
      case NewShops.nobody:
        throw Exception(
          platform.signupsNote.isEmpty
              ? 'New shops cannot be opened right now. Please try again later.'
              : platform.signupsNote,
        );
      case NewShops.anybody:
        return ShopStart(plan: plan);
      case NewShops.byInvitation:
        final person = uid.isEmpty ? null : await _recordOf(uid);
        if (person != null && await _hasShop(uid, person)) {
          return ShopStart(plan: plan);
        }
        final code = InvitationCode.read(invitation);
        if (code == null) {
          throw Exception(
            invitation.trim().isEmpty
                ? 'New shops come in by invitation now. Ask us for one.'
                : 'An invitation has 8 letters and digits. Look again.',
          );
        }
        final found = await _invitations.find(code);
        if (found == null) {
          throw Exception('We do not know this invitation. Look again.');
        }
        if (person != null) {
          if (await _begunBy(uid, person, found.lastCompany) case final shop?) {
            return ShopStart(plan: plan, invitation: code, begun: shop);
          }
        }
        if (found.whyNot case final why?) throw Exception(why);
        return ShopStart(plan: plan, invitation: code);
    }
  }

  Future<Map<String, dynamic>> _recordOf(String uid) async =>
      (await _db.collection('users').doc(uid).get()).data() ?? const {};

  /// Whether the shop that they have open is their own, and not stopped. The rules ask
  /// the same (`hasShopHere`).
  Future<bool> _hasShop(String uid, Map<String, dynamic> person) async =>
      await _shopOf(uid, person['companyId']) != null;

  /// The shop [id] when it is one of [uid], and open.
  Future<CompanyModel?> _shopOf(String uid, Object? id) async {
    if (id is! String || id.isEmpty) return null;
    try {
      final shop = await _db.collection('companies').doc(id).get();
      final data = shop.data();
      if (data == null || data['adminUid'] != uid) return null;
      final company = CompanyModel.fromMap(data, id);
      return company.isActive ? company : null;
    } on FirebaseException {
      // One they may not look at is not theirs.
      return null;
    }
  }

  /// The shop [id] when they opened it, but their own record does not know it yet.
  Future<({String id, String name})?> _begunBy(
    String uid,
    Map<String, dynamic> person,
    String id,
  ) async {
    final known = {
      person['companyId'],
      if (person['companyMemberships'] case final List all)
        for (final one in all)
          if (one is Map) one['companyId'],
    };
    if (known.contains(id)) return null;
    final shop = await _shopOf(uid, id);
    return shop == null ? null : (id: id, name: shop.companyName);
  }

  /// Opens the shop [id] with what is in [shop], and writes the record of its owner
  /// when they have none yet ([person]). All of it or nothing: a sign-up that broke
  /// off in the middle left a shop without an owner behind, and now it would also
  /// have used up an invitation.
  Future<void> open({
    required DocumentReference<Map<String, dynamic>> company,
    required Map<String, dynamic> shop,
    required ShopStart start,
    String uid = '',
    Map<String, dynamic>? person,
  }) {
    final code = start.invitation;
    final step = _db.batch()
      ..set(company, {...shop, 'plan': start.plan, 'invitation': ?code});
    if (code != null) {
      _invitations.use(step, code: code, companyId: company.id);
    }
    if (person != null) step.set(_db.collection('users').doc(uid), person);
    return step.commit();
  }

  /// Whether [error] says for sure that nothing was written. When nobody answered,
  /// it can still have worked.
  static bool wasRefused(Object error) =>
      error is FirebaseException &&
      const {
        'permission-denied',
        'not-found',
        'failed-precondition',
        'invalid-argument',
        'already-exists',
        'aborted',
      }.contains(error.code);
}
