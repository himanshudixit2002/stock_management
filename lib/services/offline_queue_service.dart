import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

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
    createdAt: DateTime.tryParse((map['createdAt'] ?? '').toString()) ??
        DateTime.now(),
    retryCount: (map['retryCount'] as num?)?.toInt() ?? 0,
    lastError: (map['lastError'] ?? '').toString(),
  );
}

/// Persistent offline-first write queue backed by `shared_preferences`.
/// Keeps mutations made without connectivity and replays them idempotently via
/// the caller-supplied executor when the network returns.
class OfflineQueueService {
  static const String storageKey = 'smartshelf_offline_write_queue_v1';
  static const int maxQueuedItems = 500;

  Future<List<QueuedMutation>> loadAll() async {
    final prefs = await SharedPreferences.getInstance();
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

  Future<void> enqueue(QueuedMutation item) async {
    final all = await loadAll();
    // Deduplicate by id so retries never enqueue a second copy.
    all.removeWhere((e) => e.id == item.id);
    all.add(item);
    if (all.length > maxQueuedItems) {
      all.removeRange(0, all.length - maxQueuedItems);
    }
    await _save(all);
  }

  Future<void> remove(String id) async {
    final all = await loadAll();
    all.removeWhere((e) => e.id == id);
    await _save(all);
  }

  Future<int> flush(
    Future<void> Function(QueuedMutation item) executor, {
    String? companyId,
  }) async {
    final all = await loadAll();
    final remaining = <QueuedMutation>[];
    var succeeded = 0;

    for (final item in all) {
      if (companyId != null && item.companyId != companyId) {
        remaining.add(item);
        continue;
      }
      try {
        await executor(item);
        succeeded++;
      } catch (e) {
        remaining.add(
          item.copyWith(
            retryCount: item.retryCount + 1,
            lastError: e.toString(),
          ),
        );
      }
    }
    await _save(remaining);
    return succeeded;
  }

  Future<void> _save(List<QueuedMutation> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      storageKey,
      jsonEncode(items.map((e) => e.toMap()).toList()),
    );
  }
}
