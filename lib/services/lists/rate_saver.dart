import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../../models/audit_log_model.dart';
import '../../models/brought_list.dart';
import '../../models/next_price.dart';
import '../../models/vendor_model.dart';
import '../../utils/parse_helpers.dart';
import '../change_book.dart';
import 'list_saver.dart' show ListOutcome, ListProgress;

/// What a list does to one product, worked out from what the database has.
typedef RatePatch = Map<String, Object?>? Function(Map<String, dynamic> now);

/// Everything the rate list of a supplier changes, handed from the page to the
/// saver.
class RateOrder {
  const RateOrder({
    required this.id,
    required this.mark,
    required this.supplierId,
    required this.supplierName,
    this.supplierIsNew = false,
    this.gstInside,
    this.layout = '',
    this.columns = const {},
    this.names = '',
    required this.costs,
    required this.prices,
    required this.costsChange,
    required this.pricesChange,
    required this.count,
  });

  final String id;
  final String mark;
  final String supplierId;
  final String supplierName;

  /// They are not in the shop yet, and get [supplierId].
  final bool supplierIsNew;
  final bool? gstInside;
  final String layout;
  final Map<String, String> columns;

  /// What this supplier calls things, for their next list. See `RateMemory`.
  final String names;

  /// What the shop pays, by product: also where nothing changed, because a price
  /// that was seen today is a price again.
  final Map<String, RatePatch> costs;

  /// What it is sold for, and the MRP, by product.
  final Map<String, RatePatch> prices;

  /// The two changes in the book. The same for a second try, so that nothing is
  /// changed twice.
  final String costsChange;
  final String pricesChange;

  /// Things with a new price.
  final int count;
}

/// How a rate list went in.
class RateOutcome {
  const RateOutcome({
    this.supplier = '',
    this.costs = const ChangeOutcome(),
    this.prices = const ChangeOutcome(),
  });

  final String supplier;
  final ChangeOutcome costs;
  final ChangeOutcome prices;

  /// The new values of all of it, by product.
  Map<String, Map<String, Object?>> get changed => {
    for (final id in {...costs.changed.keys, ...prices.changed.keys})
      id: {...?costs.changed[id], ...?prices.changed[id]},
  };

  int get newSelling =>
      prices.changed.values.where((f) => f.containsKey('sellingPrice')).length;

  /// Whose tag on the shelf says an old price.
  List<String> get oldTags => [
    for (final MapEntry(:key, :value) in prices.changed.entries)
      if (value.containsKey('sellingPrice') || value.containsKey('mrp')) key,
  ];

  /// Whose new price waits until the old packs are sold.
  int get waiting => prices.changed.values
      .where((f) => NextPrice.from(f[NextPrice.field]) != null)
      .length;
}

/// Writes the prices of a supplier down, and puts them back.
///
/// Both halves go through the book of changes, each with its old values: what the
/// shop pays, which not everybody may see, and what it asks. So they stand in
/// "What was changed" like any other price. The list itself is kept beside the
/// other lists that were brought, with what was said about it.
class RateSaver {
  RateSaver({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  late final ChangeBook _book = ChangeBook(
    companyId: companyId,
    firestore: _db,
  );

  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _db.collection('companies').doc(companyId).collection(name);
  CollectionReference<Map<String, dynamic>> get _lists => _col('imports');
  DocumentReference<Map<String, dynamic>> _namesOf(String list) =>
      _lists.doc(list).collection('parts').doc('names');

  String newChangeId() => _book.newId();

  /// Can be called again when it stopped: what is written stays, and the rest
  /// follows.
  Future<RateOutcome> run(
    RateOrder order, {
    required String userId,
    required String userName,
    ListProgress? onStep,
  }) async {
    if (order.supplierIsNew) await _addSupplier(order, userId, userName);
    Future<ChangeOutcome> write(
      String kind,
      String title,
      Map<String, RatePatch> patches,
      String changeId, [
      ListProgress? onStep,
    ]) async {
      if (patches.isEmpty) return const ChangeOutcome();
      final done = await _book.change(
        kind: kind,
        title: '${order.supplierName}, $title',
        productIds: patches.keys,
        next: (id, now) => patches[id]!(now),
        userId: userId,
        userName: userName,
        changeId: changeId,
        onStep: onStep,
      );
      if (done.interrupted case final error?) throw error;
      return done;
    }

    final costs = await write(
      ChangeKind.costs,
      'new buying prices',
      order.costs,
      order.costsChange,
      onStep,
    );
    final prices = await write(
      ChangeKind.prices,
      'new selling prices',
      order.prices,
      order.pricesChange,
    );
    try {
      await _keep(order, [?costs.id, ?prices.id], userId, userName);
    } catch (e) {
      // The prices are in. Only their next list asks the same once more.
      debugPrint('RateSaver: the list is not kept: $e');
    }
    return RateOutcome(
      supplier: order.supplierName,
      costs: costs,
      prices: prices,
    );
  }

  Future<void> _addSupplier(
    RateOrder order,
    String userId,
    String userName,
  ) async {
    final doc = _col('vendors').doc(order.supplierId);
    if ((await doc.get()).exists) return;
    final now = DateTime.now();
    await doc.set(
      VendorModel(
        id: doc.id,
        name: order.supplierName,
        createdAt: now,
        updatedAt: now,
        createdBy: userId,
        createdByName: userName,
      ).toMap(),
    );
  }

  Future<void> _keep(
    RateOrder order,
    List<String> changes,
    String userId,
    String userName,
  ) async {
    final doc = _lists.doc(order.id);
    if ((await doc.get()).exists) return;
    final batch = _db.batch()
      ..set(
        doc,
        BroughtList(
          id: order.id,
          about: ListAbout.rates,
          title: order.supplierName,
          at: DateTime.now(),
          byId: userId,
          byName: userName,
          count: order.count,
          mark: order.mark,
          supplierId: order.supplierId,
          supplierName: order.supplierName,
          gstInside: order.gstInside,
          layout: order.layout,
          columns: order.columns,
          changes: changes,
        ).toMap(),
      );
    if (order.names.isNotEmpty) {
      batch.set(_namesOf(order.id), {'by': userId, 'names': order.names});
    }
    await batch.commit();
  }

  /// What the earlier lists of a supplier have taught: whether GST is in their
  /// prices, and what they call things.
  Future<({bool? gstInside, String names})> memoryOf(String supplierId) async {
    final found = await _lists.where('supplierId', isEqualTo: supplierId).get();
    final lists = [
      for (final doc in found.docs) BroughtList.fromMap(doc.data(), doc.id),
    ]..sort((a, b) => b.at.compareTo(a.at));
    var names = '';
    // Each has all that was known until then.
    for (final list in lists.take(3)) {
      names = safeString((await _namesOf(list.id).get()).data()?['names']);
      if (names.isNotEmpty) break;
    }
    return (
      gstInside: lists.map((l) => l.gstInside).nonNulls.firstOrNull,
      names: names,
    );
  }

  /// Puts the prices of [list] back. What was changed since stays.
  Future<ListOutcome> takeBack(
    BroughtList list, {
    required String userId,
    required String userName,
  }) async {
    final back = <String>{};
    final since = <String>{};
    for (final id in list.changes.reversed) {
      final done = await _book.putBack(id, userId: userId, userName: userName);
      if (done.interrupted case final error?) throw error;
      back.addAll(done.changed.keys);
      since.addAll(done.newer);
    }
    final now = DateTime.now();
    final batch = _db.batch()
      ..update(_lists.doc(list.id), {
        'back': 1,
        'backAt': Timestamp.fromDate(now),
        'backBy': userId,
        'backByName': userName,
        'stayed': since.length,
      })
      ..set(
        _col('auditLogs').doc(),
        AuditLogModel(
          id: '',
          action: 'list_taken_back',
          entityType: 'List',
          entityId: list.id,
          entityName: list.title,
          userId: userId,
          userName: userName,
          changes: {'asBefore': back.length},
          timestamp: now,
        ).toMap(),
      );
    await batch.commit();
    return ListOutcome(putBack: back.length, stayed: since.toList());
  }
}
