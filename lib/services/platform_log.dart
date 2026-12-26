import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/error_helpers.dart';
import '../utils/parse_helpers.dart';

/// Who performed a platform action, for the log.
class PlatformActor {
  const PlatformActor({required this.uid, this.email = '', this.name = ''});

  final String uid;

  /// As it stands in the pass they signed in with, or empty. The rules take no
  /// other.
  final String email;
  final String name;
}

/// Nobody answered in time. That is no "no": without internet a change waits on
/// this device, and goes out when the internet is back.
class NoAnswer implements UserFacingException {
  const NoAnswer();

  @override
  String get message =>
      'There is no answer yet. Check the internet. This may still be saved '
      'when it is back.';

  @override
  String toString() => message;
}

/// The log of what the people who run the platform did.
///
/// A line is written in the same step as what it tells of, so neither is there
/// without the other. It used to be added afterwards, and when that failed
/// nobody heard of it. The rules let nobody change a line, or take one away.
class PlatformLog {
  PlatformLog(this.actor, {FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final PlatformActor actor;
  final FirebaseFirestore _firestore;

  static const String collection = 'platformAuditLogs';

  /// So long somebody waits before they are told that there is no answer.
  static const Duration patience = Duration(seconds: 20);

  /// Does [change] and writes its line, both or neither.
  Future<void> write(
    void Function(WriteBatch batch) change, {
    required String action,
    required String targetType,
    required String targetId,
    String targetName = '',

    /// The company it is about, also when it was done to somebody in it.
    String companyId = '',
    Map<String, dynamic>? before,
    Map<String, dynamic>? after,
  }) {
    final batch = _firestore.batch();
    change(batch);
    batch.set(_firestore.collection(collection).doc(), {
      'actorUid': actor.uid,
      if (actor.email.isNotEmpty) 'actorEmail': actor.email,
      'action': action,
      'targetType': targetType,
      'targetId': targetId,
      if (targetName.isNotEmpty) 'targetName': targetName,
      if (companyId.isNotEmpty) 'companyId': companyId,
      'before': ?before,
      'after': ?after,
      'timestamp': FieldValue.serverTimestamp(),
    });
    return batch.commit().timeout(
      patience,
      onTimeout: () => throw const NoAnswer(),
    );
  }
}

/// What is another in [now] than in [was], by its path: `support.phone`. What is
/// not there any more is null.
///
/// Settings are written like that. Whoever changed the support phone used to
/// write all of them back as they were when the form was opened, and a break that
/// somebody had switched on in the meantime was off again.
Map<String, dynamic> changesBetween(
  Map<String, dynamic> was,
  Map<String, dynamic> now, [
  String head = '',
]) => {
  for (final key in {...was.keys, ...now.keys})
    if (was[key] is Map || now[key] is Map)
      ...changesBetween(safeMap(was[key]), safeMap(now[key]), '$head$key.')
    else if (was[key] != now[key])
      '$head$key': now[key],
};
