import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/promo_config_model.dart';
import 'platform_log.dart';

/// Reads and writes `publicConfig/promo`.
///
/// The read side runs **signed out** — it feeds the register and login banners
/// — which is why the document lives in a world-readable collection rather than
/// under `metadata`, whose read rule requires authentication.
class PromoService {
  PromoService({FirebaseFirestore? firestore}) : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;

  static const String docId = 'promo';

  DocumentReference<Map<String, dynamic>> get _doc =>
      _firestore.collection('publicConfig').doc(docId);

  /// The current offer, or null if there is none configured. Throws when it cannot
  /// be read: whoever asks decides whether that matters.
  Future<PromoConfig?> fetch() async {
    final snap = await _doc.get();
    return snap.exists ? PromoConfig.fromMap(snap.data()) : null;
  }

  /// Platform admin only, per the security rules. Writes what is another than
  /// [before], with its line in the platform's log.
  Future<void> save(
    PromoConfig config, {
    required PromoConfig before,
    required PlatformActor actor,
  }) async {
    final was = before.toMap()..remove('updatedAt');
    final now = config.toMap()..remove('updatedAt');
    final changed = changesBetween(was, now);
    if (changed.isEmpty) return;
    await PlatformLog(actor, firestore: _firestore).write(
      (batch) => batch.set(_doc, {
        ...changed,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
      action: 'offer.save',
      targetType: 'platform',
      targetId: docId,
      targetName: config.headline,
      before: changesBetween(now, was),
      after: changed,
    );
  }
}
