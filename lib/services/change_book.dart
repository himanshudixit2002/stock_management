import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/audit_log_model.dart';
import '../models/price_history_model.dart';
import '../utils/parse_helpers.dart';

/// The sorts of changes in the book. Stored, so never rename them.
abstract final class ChangeKind {
  /// Selling prices and MRP.
  static const prices = 'prices';

  /// Buying prices. Apart, because not everybody may see them.
  static const costs = 'costs';

  /// Kind, company, supplier, limit.
  static const together = 'together';
  static const list = 'list';

  /// A product that was deleted, with all it had.
  static const gone = 'gone';

  /// Goods that went to another shelf, with what became of the shelf. Its
  /// `ShelfBook` puts both back.
  static const shelf = 'shelf';
}

/// One change to many products, as it stands in the list: "Parle up 5%, 37
/// products, Ravi, Tuesday".
class ProductChange {
  const ProductChange({
    required this.id,
    required this.kind,
    required this.title,
    required this.count,
    required this.at,
    this.byId = '',
    this.byName = '',
    this.putBack = false,
    this.few = const [],
  });

  final String id;

  /// What sort of change it was, for the picture beside it: a [ChangeKind].
  final String kind;
  final String title;
  final int count;
  final DateTime at;
  final String byId;
  final String byName;

  /// The old values are in place again.
  final bool putBack;

  /// The first products of it, to know it by.
  final List<ChangedRow> few;

  /// It put another change back. Putting this one back does that one again.
  bool get isReturn => title.startsWith(returned);

  static const returned = 'Put back: ';
}

/// What one product had before a change, and what it got.
typedef ChangedRow = ({
  String productId,
  String name,
  Map<String, (Object? before, Object? after)> fields,
});

/// How a change went.
class ChangeOutcome {
  const ChangeOutcome({
    this.id,
    this.changed = const {},
    this.same = 0,
    this.gone = 0,
    this.changedSince = 0,
    this.newer = const [],
    this.alreadyDone = false,
    this.interrupted,
    this.left = 0,
    this.returned = const [],
  });

  /// To put it back with. Null when there was nothing to change.
  final String? id;

  /// The new values, by product and field, to show without loading anew.
  final Map<String, Map<String, Object?>> changed;

  /// Products that had these values already.
  final int same;

  /// Products somebody deleted in the meantime.
  final int gone;

  /// Only when putting back: products changed again since, which keep that. And
  /// how they are called.
  final int changedSince;
  final List<String> newer;

  /// It had gone through before, so nothing was written now. The answer to the
  /// first try was lost, or the button was pressed twice.
  final bool alreadyDone;

  /// What stopped it in the middle. [changed] is done all the same, and the same
  /// change once more, with the same id, goes on with the rest.
  final Object? interrupted;

  /// How many it did not come to then.
  final int left;

  /// Products that had been deleted, and are there again.
  final List<String> returned;
}

/// Changes many products at once, and remembers how they were.
///
/// "All Parle up 5%" is one wrong digit away from 700 wrong prices, and there
/// was no way back but typing. Here every change to many products keeps the
/// old values, so it can be put back today or next week.
///
/// Each new value is worked out from what the database has at that moment. From
/// the list on the screen, a price that somebody had just raised on another
/// phone went back to its old one.
///
/// It is kept in the audit log, which every member can read and nobody can
/// change: one line for people (`change_…`), the old values beside it
/// (`values_change_…`, without a time, so the audit page never loads them), and
/// a mark once it was put back (`back_change_…`).
class ChangeBook {
  ChangeBook({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  /// Products in one transaction. With three price lines each, and a few for the
  /// book, it stays under the 500 writes one commit may hold.
  static const int perStep = 120;

  static const String action = 'change_many';
  static const _prices = ['costPrice', 'sellingPrice', 'mrp'];
  static const _changes = 'change_';
  static const _values = 'values_';
  static const _back = 'back_';

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);

  static int _lastLeft = 9999999999999;

  /// An id for a change, made on the device. The latest one sorts first, so the
  /// list needs no index.
  String newId() {
    // Two changes in the same millisecond still have an order.
    final left = _lastLeft = math.min(
      9999999999999 - DateTime.now().millisecondsSinceEpoch,
      _lastLeft - 1,
    );
    // Not 1 << 32: in a browser that is 0.
    final tail = math.Random().nextInt(1 << 30).toRadixString(36);
    return '$_changes${left.toString().padLeft(13, '0')}_$tail';
  }

  /// Changes the products in [productIds].
  ///
  /// [next] gets what the database has now and gives back the fields to change,
  /// or null to leave this product. [title] is for people: "Parle up 5%".
  Future<ChangeOutcome> change({
    required String kind,
    required String title,
    required Iterable<String> productIds,
    required Map<String, Object?>? Function(String id, Map<String, dynamic> now)
    next,
    required String userId,
    required String userName,
    String? changeId,
    void Function(int done, int all)? onStep,
  }) async {
    final ids = productIds.where((id) => id.isNotEmpty).toSet().toList();
    final id = changeId ?? newId();
    final result = _Sum(id);
    final steps = (ids.length / perStep).ceil();
    for (var number = 0; number < steps; number++) {
      final from = number * perStep;
      final part = ids.sublist(from, math.min(from + perStep, ids.length));
      try {
        result.add(
          await _step(
            id: id,
            number: number,
            steps: steps,
            kind: kind,
            title: title,
            // Known only when all fit in one step. Else as many as were chosen.
            planned: steps > 1 ? ids.length : null,
            ids: part,
            next: next,
            userId: userId,
            userName: userName,
          ),
        );
      } catch (e) {
        // Some of it is done, and whoever asked has to know how much.
        if (!result.written) rethrow;
        return result.outcome(interrupted: e, left: ids.length - from);
      }
      onStep?.call(from + part.length, ids.length);
    }
    return result.outcome();
  }

  /// One transaction. A step that had gone through before its answer was lost
  /// gives back what it did then.
  Future<_Step> _step({
    required String id,
    required int number,
    required int steps,
    required String kind,
    required String title,
    required int? planned,
    required List<String> ids,
    required Map<String, Object?>? Function(String, Map<String, dynamic>) next,
    required String userId,
    required String userName,
  }) => _db.runTransaction<_Step>((txn) async {
    final line = _col('auditLogs').doc(id);
    final valuesRef = _col('auditLogs').doc('$_values${id}_$number');
    final [begun, before] = await Future.wait([
      txn.get(line),
      txn.get(valuesRef),
    ]);
    if (before.exists) {
      return _Step(
        already: true,
        changed: {
          for (final row in _rows(before.data()))
            row.productId: {
              for (final MapEntry(key: field, value: (_, after))
                  in row.fields.entries)
                field: after,
            },
        },
      );
    }
    final snaps = await Future.wait([
      for (final productId in ids) txn.get(_col('products').doc(productId)),
    ]);

    final now = DateTime.now();
    final values = <String, Map<String, Object?>>{};
    final changed = <String, Map<String, Object?>>{};
    var same = 0;
    var gone = 0;
    for (final snap in snaps) {
      final data = snap.data();
      if (data == null) {
        gone++;
        continue;
      }
      final patch = {
        for (final MapEntry(:key, :value)
            in (next(snap.id, data) ?? const {}).entries)
          if (!sameValue(value, data[key])) key: value,
      };
      if (patch.isEmpty) {
        same++;
        continue;
      }
      changed[snap.id] = patch;
      values[snap.id] = {
        'name': safeString(data['name']),
        for (final MapEntry(:key, :value) in patch.entries)
          'f:$key': [data[key], value],
      };
      txn.update(_col('products').doc(snap.id), {
        for (final MapEntry(:key, :value) in patch.entries)
          key: value ?? FieldValue.delete(),
        'updatedAt': Timestamp.fromDate(now),
        'updatedBy': userId,
        'updatedByName': userName,
      });
      for (final field in _prices) {
        if (!patch.containsKey(field)) continue;
        txn.set(
          _col('priceHistory').doc(),
          PriceHistoryModel(
            id: '',
            productId: snap.id,
            productName: safeString(data['name']),
            field: field,
            oldValue: safeDouble(data[field]),
            newValue: safeDouble(patch[field]),
            changedBy: userId,
            changedByName: userName,
            timestamp: now,
            changeId: id,
          ).toMap(),
        );
      }
    }
    if (changed.isEmpty) return _Step(same: same, gone: gone);

    txn.set(valuesRef, {'userId': userId, 'of': id, 'values': values});
    if (!begun.exists) {
      txn.set(line, {
        ...AuditLogModel(
          id: id,
          action: action,
          entityType: 'Product',
          entityId: id,
          entityName: title,
          userId: userId,
          userName: userName,
          changes: {'kind': kind, 'count': planned ?? changed.length},
          timestamp: now,
        ).toMap(),
        'change': id,
        // Where its old values lie. A step in which nothing changed has none, so
        // a gap is not the end.
        'steps': steps,
        'few': {for (final id in values.keys.take(3)) id: values[id]},
      });
    }
    return _Step(changed: changed, same: same, gone: gone);
  });

  /// The latest changes, the newest first.
  Future<List<ProductChange>> latest({int limit = 30}) async {
    // Only the lines of this book have these fields, and the latest id sorts
    // first.
    Future<QuerySnapshot<Map<String, dynamic>>> having(String field) => _col(
      'auditLogs',
    ).where(field, isGreaterThan: '').orderBy(field).limit(limit).get();
    final (lines, marks) = await (having('change'), having('back')).wait;
    final back = {for (final mark in marks.docs) mark.id};
    return [
      for (final doc in lines.docs)
        if (AuditLogModel.fromMap(doc.data(), doc.id) case final line)
          ProductChange(
            id: doc.id,
            kind: safeString(line.changes['kind']),
            title: line.entityName,
            count: safeInt(line.changes['count']),
            at: line.timestamp,
            byId: line.userId,
            byName: line.userName,
            putBack: back.contains('$_back${doc.id}'),
            few: _rows({'values': doc.data()['few']}),
          ),
    ];
  }

  /// Deletes a product, and keeps all it had: its old bills and its history know
  /// it by this id, so it has to come back as the same one. Gives back the id of
  /// the change, or null when it was gone already.
  Future<String?> delete(
    String productId, {
    required String userId,
    required String userName,
  }) => _db.runTransaction<String?>((txn) async {
    final ref = _col('products').doc(productId);
    final data = (await txn.get(ref)).data();
    if (data == null) return null;
    final id = newId();
    final name = safeString(data['name']);
    txn
      ..set(_col('auditLogs').doc('$_values${id}_0'), {
        'userId': userId,
        'of': id,
        'product': {productId: data},
      })
      ..set(_col('auditLogs').doc(id), {
        ...AuditLogModel(
          id: id,
          action: 'delete_product',
          entityType: 'Product',
          entityId: productId,
          entityName: name,
          userId: userId,
          userName: userName,
          changes: {'kind': ChangeKind.gone, 'count': 1},
          timestamp: DateTime.now(),
        ).toMap(),
        'change': id,
        'steps': 1,
      })
      ..delete(ref);
    return id;
  });

  /// Brings back what [delete] took away.
  Future<ChangeOutcome> _bringBack(
    String changeId, {
    required String userId,
    required String userName,
  }) => _db.runTransaction((txn) async {
    final stored = await txn.get(
      _col('auditLogs').doc('$_values${changeId}_0'),
    );
    final products = safeMap(stored.data()?['product']);
    if (products.isEmpty) return const ChangeOutcome();
    final MapEntry(key: id, value: data) = products.entries.first;
    final ref = _col('products').doc(id);
    if ((await txn.get(ref)).exists) {
      return const ChangeOutcome(alreadyDone: true);
    }
    txn
      ..set(ref, {
        ...safeMap(data),
        'updatedAt': Timestamp.now(),
        'updatedBy': userId,
        'updatedByName': userName,
      })
      // The database counts the products of a plan with every new one.
      ..set(_db.collection('companies').doc(companyId), {
        'counts': {'products': FieldValue.increment(1)},
      }, SetOptions(merge: true));
    return ChangeOutcome(returned: [id]);
  });

  Future<List<DocumentSnapshot<Map<String, dynamic>>>> _valuesOf(
    DocumentSnapshot<Map<String, dynamic>> line,
  ) async {
    final all = await Future.wait([
      for (var i = 0; i < safeInt(line.data()?['steps']); i++)
        _col('auditLogs').doc('$_values${line.id}_$i').get(),
    ]);
    return [
      for (final values in all)
        if (values.exists) values,
    ];
  }

  static List<ChangedRow> _rows(Map<String, dynamic>? data) => [
    for (final MapEntry(:key, :value) in safeMap(data?['values']).entries)
      (
        productId: key,
        name: safeString(safeMap(value)['name']),
        fields: {
          for (final MapEntry(key: field, value: pair) in safeMap(
            value,
          ).entries)
            if (field.startsWith('f:') && pair is List && pair.length == 2)
              field.substring(2): (pair[0], pair[1]),
        },
      ),
  ];

  /// What each product had before a change and what it got.
  Future<List<ChangedRow>> rowsOf(String changeId) async => [
    for (final snap in await _valuesOf(
      await _col('auditLogs').doc(changeId).get(),
    ))
      ..._rows(snap.data()),
  ];

  /// Gives every product of a change what it had before.
  ///
  /// Only where the value is still the one that change wrote. Whoever set
  /// another price since meant it.
  Future<ChangeOutcome> putBack(
    String changeId, {
    required String userId,
    required String userName,
  }) async {
    final mark = _col('auditLogs').doc('$_back$changeId');
    if ((await mark.get()).exists) {
      return const ChangeOutcome(alreadyDone: true);
    }
    final line = await _col('auditLogs').doc(changeId).get();
    final was = safeString(line.data()?['entityName']);
    // Putting back what was put back is doing it again.
    const returned = ProductChange.returned;
    final title = was.startsWith(returned)
        ? was.substring(returned.length)
        : '$returned$was';
    final kind = safeString(safeMap(line.data()?['changes'])['kind']);
    if (kind == ChangeKind.gone) {
      final back = await _bringBack(
        changeId,
        userId: userId,
        userName: userName,
      );
      await mark.set({'userId': userId, 'back': changeId, 'by': ''});
      return back;
    }
    final id = newId();
    final result = _Sum(id);
    final since = <String>[];
    final parts = await _valuesOf(line);
    for (final (number, snap) in parts.indexed) {
      final rows = {for (final row in _rows(snap.data())) row.productId: row};
      final newer = <String>{};
      try {
        result.add(
          await _step(
            id: id,
            number: number,
            steps: parts.length,
            kind: kind,
            title: title,
            planned: null,
            ids: rows.keys.toList(),
            next: (productId, now) {
              newer.remove(productId);
              final patch = <String, Object?>{};
              for (final MapEntry(key: field, value: (before, after))
                  in rows[productId]!.fields.entries) {
                if (sameValue(now[field], after)) {
                  patch[field] = before;
                } else if (_bySupplier.contains(field)) {
                  // What another one asked for it since is theirs, and stays.
                  final (value, since) = _undone(now[field], before, after);
                  patch[field] = value;
                  if (since) newer.add(productId);
                } else if (!sameValue(now[field], before)) {
                  newer.add(productId);
                }
              }
              return patch;
            },
            userId: userId,
            userName: userName,
          ),
        );
      } catch (e) {
        if (!result.written) rethrow;
        // Not marked as put back: once more, and the rest goes back too.
        return result.outcome(interrupted: e, since: since);
      }
      since.addAll([for (final id in newer) rows[id]!.name]);
    }
    await mark.set({'userId': userId, 'back': changeId, 'by': id});
    return result.outcome(since: since);
  }

  /// Fields that hold something for each supplier.
  static const _bySupplier = {
    'vendorPrices',
    'vendorPriceDays',
    'vendorPricesBefore',
  };

  /// [now] without what a change did to it, entry by entry, and whether one of
  /// those entries was changed again since.
  static (Map<String, Object?>, bool) _undone(
    Object? now,
    Object? before,
    Object? after,
  ) {
    final (had, got) = (safeMap(before), safeMap(after));
    final value = <String, Object?>{...safeMap(now)};
    var since = false;
    for (final key in {...had.keys, ...got.keys}) {
      if (sameValue(had[key], got[key]) || sameValue(value[key], had[key])) {
        continue;
      }
      if (!sameValue(value[key], got[key])) {
        since = true;
      } else if (had.containsKey(key)) {
        value[key] = had[key];
      } else {
        value.remove(key);
      }
    }
    return (value, since);
  }

  /// Whether two stored values say the same. 10 and 10.0 do, and so do an empty
  /// field and none.
  static bool sameValue(Object? a, Object? b) {
    if (a is num && b is num) return (a - b).abs() < 0.0005;
    if (a is Map && b is Map) {
      return a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && sameValue(a[k], b[k]));
    }
    if (a is List && b is List) {
      return a.length == b.length &&
          a.indexed.every((e) => sameValue(e.$2, b[e.$1]));
    }
    return a == b || (a ?? '') == (b ?? '');
  }
}

class _Step {
  const _Step({
    this.changed = const {},
    this.same = 0,
    this.gone = 0,
    this.already = false,
  });

  final Map<String, Map<String, Object?>> changed;
  final int same;
  final int gone;

  /// It was in the book before.
  final bool already;
}

/// Adds up the steps of one change.
class _Sum {
  _Sum(this.id);

  final String id;
  final Map<String, Map<String, Object?>> _changed = {};
  int _same = 0;
  int _gone = 0;
  bool _already = false;
  bool _new = false;

  /// The line of this change is in the book.
  bool get written => _changed.isNotEmpty;

  void add(_Step step) {
    _changed.addAll(step.changed);
    _same += step.same;
    _gone += step.gone;
    if (step.already) {
      _already = true;
    } else if (step.changed.isNotEmpty) {
      _new = true;
    }
  }

  ChangeOutcome outcome({
    Object? interrupted,
    int left = 0,
    List<String> since = const [],
  }) => ChangeOutcome(
    id: written ? id : null,
    changed: _changed,
    same: math.max(0, _same - since.length),
    gone: _gone,
    changedSince: since.length,
    newer: since,
    alreadyDone: _already && !_new,
    interrupted: interrupted,
    left: left,
  );
}
