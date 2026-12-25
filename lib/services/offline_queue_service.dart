import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/error_helpers.dart';

class QueuedMutation {
  const QueuedMutation({
    required this.id,
    required this.companyId,
    required this.operation,
    required this.payload,
    required this.createdAt,
    this.retryCount = 0,
    this.lastError = '',
  });

  final String id;
  final String companyId;
  final String operation;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final int retryCount;
  final String lastError;

  QueuedMutation copyWith({int? retryCount, String? lastError}) =>
      QueuedMutation(
        id: id,
        companyId: companyId,
        operation: operation,
        payload: payload,
        createdAt: createdAt,
        retryCount: retryCount ?? this.retryCount,
        lastError: lastError ?? this.lastError,
      );

  Map<String, dynamic> toMap() => {
    'id': id,
    'companyId': companyId,
    'operation': operation,
    'payload': payload,
    'createdAt': createdAt.toIso8601String(),
    'retryCount': retryCount,
    'lastError': lastError,
  };

  factory QueuedMutation.fromMap(Map<String, dynamic> map) => QueuedMutation(
    id: (map['id'] ?? '').toString(),
    companyId: (map['companyId'] ?? '').toString(),
    operation: (map['operation'] ?? '').toString(),
    payload: map['payload'] is Map
        ? Map<String, dynamic>.from(map['payload'] as Map)
        : const {},
    createdAt:
        DateTime.tryParse((map['createdAt'] ?? '').toString()) ??
        DateTime.now(),
    retryCount: (map['retryCount'] as num?)?.toInt() ?? 0,
    lastError: (map['lastError'] ?? '').toString(),
  );
}

/// The queue could not take another item. Said out loud, because the caller
/// is holding something that exists nowhere else yet.
class OfflineQueueException implements UserFacingException {
  const OfflineQueueException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Persistent offline-first write queue backed by `shared_preferences`.
/// Keeps mutations made without connectivity and replays them idempotently via
/// the caller-supplied executor when the network returns.
class OfflineQueueService {
  static const String storageKey = 'smartshelf_offline_write_queue_v1';
  static const int maxQueuedItems = 500;

  /// Every read-modify-write goes through here, one at a time. Several
  /// instances exist (the banner makes its own), so the lock is shared.
  static Future<void> _tail = Future.value();

  static Future<T> _exclusive<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// Every widget test has a clock of its own. A lock from the one before would
  /// wait for a clock that stands still.
  @visibleForTesting
  static void debugNewLock() => _tail = Future.value();

  Future<List<QueuedMutation>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
    // Another tab of the web app shares this storage.
    await prefs.reload();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((m) => QueuedMutation.fromMap(Map<String, dynamic>.from(m)))
        .toList();
  }

  Future<List<QueuedMutation>> loadForCompany(String companyId) async {
    final all = await loadAll();
    return all.where((m) => m.companyId == companyId).toList();
  }

  /// Keeps [item], replacing one with the same id so a retry never adds a
  /// second copy.
  ///
  /// Throws [OfflineQueueException] when it cannot be kept. This used to make
  /// room by dropping the oldest item, which for a sale meant losing it.
  Future<void> enqueue(QueuedMutation item) => _exclusive(() async {
    final all = await loadAll();
    all.removeWhere((e) => e.id == item.id);
    if (all.length >= maxQueuedItems) {
      throw const OfflineQueueException(
        'This phone is full of changes that are not sent yet. Connect to '
        'the internet to send them.',
      );
    }
    all.add(item);
    await _save(all);
  });

  Future<void> remove(String id) => _exclusive(() async {
    final all = await loadAll();
    all.removeWhere((e) => e.id == id);
    await _save(all);
  });

  Future<void> _markFailed(QueuedMutation item, Object error) =>
      _exclusive(() async {
        final all = await loadAll();
        final index = all.indexWhere((e) => e.id == item.id);
        if (index == -1) return;
        all[index] = all[index].copyWith(
          retryCount: all[index].retryCount + 1,
          lastError: error.toString(),
        );
        await _save(all);
      });

  /// Runs each item through [executor], oldest first, and returns how many
  /// succeeded.
  ///
  /// Items are settled one at a time against the stored list. Writing back a
  /// list read before the first item ran erased anything queued meanwhile.
  ///
  /// [stopOn] ends the run at an error that would meet every other item too,
  /// such as the connection dropping again. That item is not marked as failed.
  Future<int> flush(
    Future<void> Function(QueuedMutation item) executor, {
    String? companyId,
    bool Function(Object error)? stopOn,
  }) async {
    var succeeded = 0;
    for (final item in await loadAll()) {
      if (companyId != null && item.companyId != companyId) continue;
      try {
        await executor(item);
      } catch (error) {
        if (stopOn?.call(error) ?? false) break;
        await _markFailed(item, error);
        continue;
      }
      await remove(item.id);
      succeeded++;
    }
    return succeeded;
  }

  Future<void> _save(List<QueuedMutation> items) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      storageKey,
      jsonEncode(items.map((e) => e.toMap()).toList()),
    );
    if (!saved) {
      throw const OfflineQueueException(
        'This phone could not save the change. Free some space and try again.',
      );
    }
  }
}
