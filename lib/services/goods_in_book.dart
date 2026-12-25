import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/delivery.dart';
import '../models/goods_in.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import 'goods_on_order.dart';

/// What was written beside a delivery: its things, and later its prices.
class DeliveryNote {
  DeliveryNote(this._data, {required this.finished});

  final Map<String, dynamic> _data;

  /// Written later, by somebody who could see the prices.
  final bool finished;

  static Iterable<Map<String, dynamic>> _maps(Object? raw) => [
    if (raw is List)
      for (final entry in raw)
        if (entry is Map) safeMap(entry),
  ];

  Map<String, dynamic> get delivery => safeMap(_data['delivery']);

  late final List<GoodsLine> lines = [
    for (final map in _maps(_data['lines'])) GoodsLine.fromMap(map),
  ];

  late final List<PutIn> putIn = [
    for (final map in _maps(_data['putIn']))
      (
        productId: safeString(map['productId']),
        name: safeString(map['name']),
        place: PlaceNames.now.of(safeString(map['place'])),
        pieces: safeInt(map['pieces']),
      ),
  ];

  /// What each product had and what it got, by product and field.
  late final Map<String, Map<String, List<Object?>>> before = {
    for (final MapEntry(key: id, value: fields) in safeMap(
      _data['before'],
    ).entries)
      id: {
        for (final MapEntry(key: field, value: pair) in safeMap(fields).entries)
          if (pair is List && pair.length == 2) field: List<Object?>.of(pair),
      },
  };

  /// What happened to the order: how it stood, and each step.
  late final ({String before, List<OrderStep> steps})? order = () {
    final map = safeMap(_data['order']);
    return map.isEmpty
        ? null
        : (
            before: safeString(map['before']),
            steps: [
              for (final step in _maps(map['steps'])) OrderStep.fromMap(step),
            ],
          );
  }();
}

/// The deliveries that were put in, to read.
///
/// They stand in the audit log, which every member can read and nobody can
/// change. One line for people has the id of the delivery (`goods_…`). Its things
/// are beside it (`…_lines_0`), without a time, so the audit page never loads
/// them. A mark follows when somebody writes the prices (`…_done_0`) or takes it
/// all back (`…_back_0`).
class GoodsInBook {
  GoodsInBook({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  /// Only the lines of this book have these fields.
  static const all = 'goods';
  static const bySupplier = 'goodsFrom';
  static const open = 'goodsOpen';
  static const owed = 'goodsOwed';
  static const done = 'goodsDone';
  static const back = 'goodsBack';

  CollectionReference<Map<String, dynamic>> get _log =>
      _db.collection('companies').doc(companyId).collection('auditLogs');

  DocumentReference<Map<String, dynamic>> line(String id) => _log.doc(id);
  DocumentReference<Map<String, dynamic>> things(String id, int part) =>
      _log.doc('${id}_lines_$part');
  DocumentReference<Map<String, dynamic>> doneMark(String id, int part) =>
      _log.doc('${id}_done_$part');
  DocumentReference<Map<String, dynamic>> backMark(String id, int part) =>
      _log.doc('${id}_back_$part');

  static String supplierKey(String vendorId, String id) => '$vendorId|$id';

  /// The latest deliveries, the newest first, or only those of one supplier.
  Future<List<Delivery>> latest({String vendorId = '', int limit = 30}) async =>
      _marked(
        vendorId.isEmpty
            ? await _having(all, limit)
            : await _log
                  .where(bySupplier, isGreaterThan: supplierKey(vendorId, ''))
                  .where(bySupplier, isLessThan: supplierKey(vendorId, '~'))
                  .orderBy(bySupplier)
                  .limit(limit)
                  .get(),
      );

  /// Deliveries on which something is left to do: prices to write, something new
  /// to add, a bill that could not be made.
  Future<List<Delivery>> toFinish({int limit = 20}) async => [
    for (final delivery in await _marked(await _having(open, limit)))
      if (delivery.isOpen) delivery,
  ];

  /// Deliveries with something missing or broken, which the supplier owes.
  Future<List<Delivery>> withSomethingOwed({int limit = 20}) async => [
    for (final delivery in await _marked(await _having(owed, limit)))
      if (!delivery.takenBack) delivery,
  ];

  /// One delivery with all its things, or null when there is none.
  Future<Delivery?> read(String id) async {
    final (header, gone) = await (line(id).get(), backMark(id, 0).get()).wait;
    final data = header.data();
    if (data == null || data[all] == null) return null;
    final delivery = Delivery.fromMap(id, data, takenBack: gone.exists);
    final notes = await notesOf(id, delivery.parts);
    final later = notes.where((n) => n.finished).toList();
    final foot = later.firstOrNull?.delivery ?? const <String, dynamic>{};
    final billId = safeString(foot['billId']);
    return delivery.copyWith(
      stayed: safeInt(safeMap(gone.data()?['changes'])['soldAlready']),
      finished: later.isNotEmpty,
      // What was written later is the whole of it once more, with prices.
      lines: [for (final note in later.isEmpty ? notes : later) ...note.lines],
      putIn: [for (final note in notes) ...note.putIn],
      billId: billId.isEmpty ? null : billId,
      bill: foot['bill'] is Map
          ? GoodsBill.fromMap(safeMap(foot['bill']))
          : null,
      tax: foot['tax'] is Map ? GoodsTax.fromMap(safeMap(foot['tax'])) : null,
    );
  }

  /// What was written beside a delivery, in the order it was written.
  Future<List<DeliveryNote>> notesOf(String id, int parts) async {
    final (came, later) = await (
      Future.wait([for (var i = 0; i < parts; i++) things(id, i).get()]),
      Future.wait([for (var i = 0; i < parts; i++) doneMark(id, i).get()]),
    ).wait;
    return [
      for (final snap in came)
        if (snap.data() case final data?) DeliveryNote(data, finished: false),
      for (final snap in later)
        if (snap.data() case final data?) DeliveryNote(data, finished: true),
    ];
  }

  /// The latest id sorts first, so this needs no index of its own.
  Future<QuerySnapshot<Map<String, dynamic>>> _having(
    String field,
    int limit,
  ) => _log.where(field, isGreaterThan: '').orderBy(field).limit(limit).get();

  /// [lines] with what became of each.
  Future<List<Delivery>> _marked(
    QuerySnapshot<Map<String, dynamic>> lines,
  ) async {
    if (lines.docs.isEmpty) return const [];
    // Ids run with the time, so the marks of these lie between the first and the
    // last of them. Most deliveries have none, and those cost nothing.
    Future<Map<Object?, Map<String, dynamic>>> between(String field) async => {
      for (final doc
          in (await _log
                  .where(field, isGreaterThanOrEqualTo: lines.docs.first.id)
                  .where(field, isLessThanOrEqualTo: lines.docs.last.id)
                  .get())
              .docs)
        doc.data()[field]: doc.data(),
    };
    final (gone, finished) = await (between(back), between(done)).wait;
    return [
      for (final doc in lines.docs)
        Delivery.fromMap(
          doc.id,
          doc.data(),
          takenBack: gone.containsKey(doc.id),
          finished: finished.containsKey(doc.id),
        ).copyWith(
          // A bill that was written with the prices, later.
          bill: switch (safeMap(finished[doc.id]?['delivery'])['bill']) {
            final Map<dynamic, dynamic> bill => GoodsBill.fromMap(
              safeMap(bill),
            ),
            _ => null,
          },
        ),
    ];
  }
}
