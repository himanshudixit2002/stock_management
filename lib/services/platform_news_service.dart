import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/announcement_model.dart';
import '../models/feedback_model.dart';
import '../models/platform_config_model.dart';

/// Reads what the platform says to every app: `publicConfig/platform` and the
/// messages in `announcements`. Only the control room writes either.
class PlatformNewsService {
  PlatformNewsService({FirebaseFirestore? firestore})
    : _injectedFirestore = firestore;

  final FirebaseFirestore? _injectedFirestore;

  /// Resolved lazily, so that the class can be made before Firebase is ready.
  FirebaseFirestore get _firestore =>
      _injectedFirestore ?? FirebaseFirestore.instance;

  DocumentReference<Map<String, dynamic>> get _config =>
      _firestore.collection('publicConfig').doc(PlatformConfig.docId);

  Stream<PlatformConfig> watchConfig() =>
      _config.snapshots().map((snap) => PlatformConfig.fromMap(snap.data()));

  /// What holds right now, for a sign-up. Without an answer it is as usual: the
  /// database decides in the end.
  Future<PlatformConfig> fetchConfig() async {
    try {
      final snap = await _config.get().timeout(const Duration(seconds: 6));
      return PlatformConfig.fromMap(snap.data());
    } catch (_) {
      return const PlatformConfig();
    }
  }

  /// Messages for more than one company. Who of them is meant is worked out on
  /// the device ([Announcement.isFor]).
  Stream<List<Announcement>> watchForEverybody() =>
      _messages(_shown.where('everyone', isEqualTo: true));

  /// Messages for this company alone. The rules show them to nobody else.
  Stream<List<Announcement>> watchFor(String companyId) =>
      _messages(_shown.where('companyId', isEqualTo: companyId));

  /// Those that are shown now. The others are the platform's own, and the rules
  /// give out a list only when it asks for no more than these.
  Query<Map<String, dynamic>> get _shown =>
      _firestore.collection('announcements').where('live', isEqualTo: true);

  /// What [uid] wrote to the platform from this company, with the answers, the
  /// newest first.
  Stream<List<ShopFeedback>> watchLettersOf(String uid, String companyId) =>
      _firestore
          .collection('companies')
          .doc(companyId)
          .collection('feedback')
          .where('userId', isEqualTo: uid)
          .snapshots()
          .map((snap) {
            final first = DateTime.fromMillisecondsSinceEpoch(0);
            return [for (final d in snap.docs) ShopFeedback.fromDoc(d)]..sort(
              (a, b) => (b.createdAt ?? first).compareTo(a.createdAt ?? first),
            );
          });

  static Stream<List<Announcement>> _messages(
    Query<Map<String, dynamic>> query,
  ) => query.snapshots().map(
    (snap) => [for (final d in snap.docs) Announcement.fromMap(d.data(), d.id)],
  );
}
