import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';

/// The pretended database, with transactions as the real one has them.
///
/// The package writes at once, also when the transaction fails after that, and it
/// never takes a key out of a map: a shelf that was emptied stayed full. Here
/// everything is written at the end or nothing is, and a map is replaced.
class ExactFirestore extends FakeFirebaseFirestore {
  /// The other phone: done once, after the next transaction has read and before
  /// it writes. When it changed something that was read, the transaction starts
  /// again, as a real one does.
  Future<void> Function()? meanwhile;

  /// How often a transaction was tried, counted over all of them.
  int tries = 0;

  /// The next answer gets lost: everything is written, and the phone is told that
  /// it could not reach the server.
  bool losesAnswer = false;

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    for (var attempt = 1; ; attempt++) {
      tries++;
      final transaction = _Exact();
      final result = await transactionHandler(transaction);
      if (meanwhile case final other?) {
        meanwhile = null;
        await other();
      }
      if (await transaction.isOutdated()) {
        if (attempt < maxAttempts) continue;
        throw FirebaseException(plugin: 'cloud_firestore', code: 'aborted');
      }
      await transaction.write();
      if (losesAnswer) {
        losesAnswer = false;
        throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
      }
      return result;
    }
  }
}

class _Exact implements Transaction {
  final _read = <DocumentReference<Object?>, String>{};
  final _writes = <Future<void> Function()>[];

  Future<bool> isOutdated() async {
    for (final MapEntry(key: doc, value: seen) in _read.entries) {
      if ('${(await doc.get()).data()}' != seen) return true;
    }
    return false;
  }

  Future<void> write() async {
    for (final write in _writes) {
      await write();
    }
  }

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) async {
    if (_writes.isNotEmpty) {
      throw StateError('A transaction reads everything before it writes.');
    }
    final snapshot = await documentReference.get();
    _read[documentReference] = '${snapshot.data()}';
    return snapshot;
  }

  @override
  Transaction delete(DocumentReference documentReference) {
    _writes.add(documentReference.delete);
    return this;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    _writes.add(() => documentReference.set(data, options));
    return this;
  }

  @override
  Transaction update(
    DocumentReference documentReference,
    Map<Object, Object?> data,
  ) {
    _writes.add(() async {
      final maps = <List<String>, Map<Object?, Object?>>{};
      final rest = <Object, Object?>{};
      for (final MapEntry(:key, :value) in data.entries) {
        if (value is Map) {
          final path = key is FieldPath ? key.components : '$key'.split('.');
          maps[path] = value;
        } else {
          rest[key] = value;
        }
      }
      final doc = documentReference as DocumentReference<Map<String, dynamic>>;
      if (maps.isNotEmpty) {
        final now = (await doc.get()).data();
        if (now == null) {
          throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
        }
        var whole = now;
        maps.forEach((path, map) => whole = _with(whole, path, map));
        await doc.set(whole);
      }
      if (rest.isNotEmpty) await doc.update(rest);
    });
    return this;
  }

  static Map<String, dynamic> _with(
    Map<String, dynamic> data,
    List<String> path,
    Object value,
  ) => {
    ...data,
    path.first: path.length == 1
        ? value
        : _with(
            {...?data[path.first] as Map<String, dynamic>?},
            path.sublist(1),
            value,
          ),
  };
}
