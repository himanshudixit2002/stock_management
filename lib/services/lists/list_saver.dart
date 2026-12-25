import 'dart:convert';
import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../../models/audit_log_model.dart';
import '../../models/brought_list.dart';
import '../../models/category_model.dart';
import '../../models/price_history_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../models/vendor_model.dart';
import '../../utils/error_helpers.dart';
import '../../utils/parse_helpers.dart';
import '../../utils/place_names.dart';
import '../../utils/stock_places.dart';
import '../change_book.dart';
import 'list_write.dart';

/// A list that cannot be saved or taken back, in words for the person.
class ListSaveException implements UserFacingException {
  const ListSaveException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// How far it is: things that are in, of all.
typedef ListProgress = void Function(int done, int all);

/// How a list went in, or out again.
class ListOutcome {
  const ListOutcome({
    this.made = 0,
    this.changed = 0,
    this.same = 0,
    this.gone = 0,
    this.removed = 0,
    this.putBack = 0,
    this.stayed = const [],
    this.keptAside = const [],
    this.needed = const [],
  });

  /// New things that are in the shop now.
  final int made;

  /// Things the shop had, with something new about them.
  final int changed;

  /// Things that were like in the list already.
  final int same;

  /// Things somebody has deleted in the meantime.
  final int gone;

  /// Taking back: new ones that went out, and known ones that are as before.
  final int removed;
  final int putBack;

  /// Taking back: what stayed, because it was sold or changed since.
  final List<String> stayed;

  /// Things of which more had to stay than the list says, because they are kept
  /// aside for somebody.
  final List<String> keptAside;

  /// Taking back: people who came with the list and stay, because a bill or
  /// something else names them by now.
  final List<String> needed;

  ListOutcome operator +(ListOutcome other) => ListOutcome(
    made: made + other.made,
    changed: changed + other.changed,
    same: same + other.same,
    gone: gone + other.gone,
    removed: removed + other.removed,
    putBack: putBack + other.putBack,
    stayed: [...stayed, ...other.stayed],
    keptAside: [...keptAside, ...other.keptAside],
    needed: [...needed, ...other.needed],
  );
}

/// Puts a list into the shop, and takes it out again.
///
/// The whole list is written down first, in parts: what each thing should get.
/// Then part by part goes in, each in one transaction with its goods, its lines
/// in the history and the count of goods. So at any moment it is known what is
/// in. When the internet goes at 240 of 412, or the button is pressed twice, or
/// the same is done on a second phone, nothing is added twice, and any phone
/// can carry on.
///
/// What a part changed is written beside it. Taking back subtracts what was
/// added, and gives a price back only where it is still the one of the list:
/// what was sold or changed since stays true.
class ListSaver {
  ListSaver({required this.companyId, FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final FirebaseFirestore _db;

  /// Writes in one transaction. Firestore takes 500, and with less the count
  /// on the page moves more often.
  static const int writesPerPart = 300;
  static const int thingsPerPart = 120;

  /// Parts that are written down at once. A request may have 10 MB.
  static const int _partsAtOnce = 20;

  DocumentReference<Map<String, dynamic>> get _shop =>
      _db.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _shop.collection(name);
  CollectionReference<Map<String, dynamic>> get _lists => _col('imports');
  DocumentReference<Map<String, dynamic>> _part(String list, int number) =>
      _lists.doc(list).collection('parts').doc('$number');

  /// The same rows have the same mark, whatever the file is called.
  static String markOf(Iterable<String> rows) {
    // FNV-1a in two halves: whole numbers stay exact on the web below 2^53.
    var high = 0x811c;
    var low = 0x9dc5;
    var count = 0;
    void eat(int unit) {
      low ^= unit & 0xffff;
      final next = low * 0x0193;
      high = (high * 0x0193 + low * 0x0100 + (next >> 16)) & 0xffff;
      low = next & 0xffff;
    }

    var second = 7;
    for (final row in rows) {
      count++;
      for (final unit in row.codeUnits) {
        eat(unit);
        second = (second * 31 + unit) % 0x3fffffff;
      }
      eat(10);
      second = (second * 31 + 10) % 0x3fffffff;
    }
    String hex(int n, int width) => n.toRadixString(16).padLeft(width, '0');
    return '${hex(high, 4)}${hex(low, 4)}${hex(second, 8)}_$count';
  }

  /// The latest lists, the newest first.
  Future<List<BroughtList>> latest({int limit = 20}) async {
    final found = await _lists
        .orderBy('at', descending: true)
        .limit(limit)
        .get();
    return [
      for (final doc in found.docs) BroughtList.fromMap(doc.data(), doc.id),
    ];
  }

  DocumentReference<Map<String, dynamic>> _namesOf(String list) =>
      _lists.doc(list).collection('parts').doc('names');

  /// What was said about the names in the latest of [lists]: things of the shop,
  /// by what they are called there. A shop that brings its list out of another
  /// app every month is asked once.
  Future<Map<String, String>> namesSaid(Iterable<BroughtList> lists) async {
    final own = [
      for (final list in lists)
        if (list.about == ListAbout.goods && !list.isBack) list,
    ];
    final said = await Future.wait([
      for (final list in own.take(4)) _namesOf(list.id).get(),
    ]);
    return {
      // The latest has the last word.
      for (final doc in said.reversed)
        if (safeString(doc.data()?['names']) case final text
            when text.isNotEmpty)
          for (final MapEntry(:key, :value)
              in (jsonDecode(text) as Map<String, dynamic>).entries)
            key: '$value',
    };
  }

  /// The times this same list was brought before, the latest first.
  Future<List<BroughtList>> allWithMark(String mark) async {
    final found = await _lists.where('mark', isEqualTo: mark).get();
    return [
      for (final doc in found.docs) BroughtList.fromMap(doc.data(), doc.id),
    ]..sort((a, b) => b.at.compareTo(a.at));
  }

  /// How many more goods the plan of the shop has room for. Null: no limit.
  Future<int?> roomFor(int? limit) async {
    if (limit == null) return null;
    final has = await _col('products').count().get();
    return math.max(0, limit - (has.count ?? 0));
  }

  /// Makes shelves and suppliers a list has and the shop does not. Gives back
  /// their names by id.
  Future<({Map<String, String> categories, Map<String, String> suppliers})>
  makeNames({
    Iterable<String> categories = const [],
    Iterable<String> suppliers = const [],
    required String userId,
    required String userName,
  }) async {
    final now = DateTime.now();
    final shelves = <String, String>{};
    final people = <String, String>{};
    var batch = _db.batch();
    var writes = 0;
    Future<void> put(
      DocumentReference<Map<String, dynamic>> doc,
      Map<String, dynamic> data,
    ) async {
      batch.set(doc, data);
      if (++writes % 400 == 0) {
        await batch.commit();
        batch = _db.batch();
      }
    }

    for (final name in categories) {
      final doc = _col('categories').doc();
      shelves[doc.id] = name;
      await put(
        doc,
        CategoryModel(
          id: doc.id,
          name: name,
          createdAt: now,
          createdBy: userId,
          createdByName: userName,
        ).toMap(),
      );
    }
    for (final name in suppliers) {
      final doc = _col('vendors').doc();
      people[doc.id] = name;
      await put(
        doc,
        VendorModel(
          id: doc.id,
          name: name,
          createdAt: now,
          updatedAt: now,
          createdBy: userId,
          createdByName: userName,
        ).toMap(),
      );
    }
    if (writes % 400 != 0) await batch.commit();
    return (categories: shelves, suppliers: people);
  }

  /// Writes the list down. Nothing in the shop changes by it.
  ///
  /// [id] is made by the page, once for each time somebody says "put it in". A
  /// second call with the same one, after a lost answer, finds it there.
  Future<BroughtList> begin({
    required String id,
    required String title,
    required List<ListWrite> writes,
    required String mark,
    required String mainPlace,
    BroughtNames made = const BroughtNames(),
    Map<String, String> names = const {},
    required String userId,
    required String userName,
  }) async {
    final there = await _lists.doc(id).get();
    if (there.data() case final data?) return BroughtList.fromMap(data, id);
    final parts = _split(writes);
    var number = 0;
    for (var from = 0; from < parts.length; from += _partsAtOnce) {
      final batch = _db.batch();
      final to = math.min(from + _partsAtOnce, parts.length);
      for (var i = from; i < to; i++) {
        batch.set(_part(id, i), {
          'by': userId,
          'count': parts[i].length,
          // As one text: a thousand little fields would each get an index.
          'lines': jsonEncode([
            for (final write in parts[i])
              {
                ...write.toJson(),
                // It follows from the list. Written down twice, or put in twice,
                // it is the same thing and not another one.
                if (write.isNew) 'id': '${id}_${number++}',
              },
          ]),
        });
      }
      await batch.commit();
    }
    final list = BroughtList(
      id: id,
      title: title,
      at: DateTime.now(),
      byId: userId,
      byName: userName,
      count: writes.length,
      fresh: writes.where((w) => w.isNew).length,
      parts: parts.length,
      mark: mark,
      mainPlace: mainPlace,
      made: made,
    );
    final batch = _db.batch();
    batch.set(_lists.doc(id), list.toMap());
    if (names.isNotEmpty) {
      batch.set(_namesOf(id), {'by': userId, 'names': jsonEncode(names)});
    }
    batch.set(
      _col('auditLogs').doc(),
      AuditLogModel(
        id: '',
        action: 'list_brought',
        entityType: 'List',
        entityId: id,
        entityName: title,
        userId: userId,
        userName: userName,
        changes: {'new': list.fresh, 'known': list.count - list.fresh},
        timestamp: list.at,
      ).toMap(),
    );
    await batch.commit();
    return list;
  }

  static List<List<ListWrite>> _split(List<ListWrite> writes) {
    final parts = <List<ListWrite>>[];
    var weight = writesPerPart;
    for (final write in writes) {
      final own =
          1 +
          write.add.length +
          (write.count?.length ?? 0) +
          _prices.where(write.set.containsKey).length;
      if (weight + own > writesPerPart || parts.last.length >= thingsPerPart) {
        parts.add([]);
        weight = 0;
      }
      parts.last.add(write);
      weight += own;
    }
    return parts;
  }

  static const _prices = ['costPrice', 'sellingPrice', 'mrp'];

  /// Puts in what is not in yet. Can be called again at any time.
  Future<ListOutcome> run(
    BroughtList list, {
    required String userId,
    required String userName,
    ListProgress? onStep,
  }) async {
    var all = const ListOutcome();
    var things = 0;
    for (var i = 0; i < list.parts; i++) {
      final step = await _bring(list, i, userId, userName);
      all += step.outcome;
      things += step.count;
      onStep?.call(things, list.count);
    }
    return all;
  }

  Future<({ListOutcome outcome, int count})> _bring(
    BroughtList list,
    int number,
    String userId,
    String userName,
  ) => _db.runTransaction((txn) async {
    final part = (await txn.get(_part(list.id, number))).data();
    if (part == null) {
      throw const ListSaveException(
        'A part of this list is missing. Bring the file again.',
      );
    }
    final count = safeInt(part['count']);
    if (part['back'] != null) return (outcome: const ListOutcome(), count: 0);
    if (part['done'] != null) {
      return (outcome: _outcomeOf(part), count: count);
    }
    final lines = [
      for (final line in jsonDecode(safeString(part['lines'])) as List)
        ListWrite.fromJson(Map<String, dynamic>.from(line as Map)),
    ];
    final known = [
      for (final line in lines)
        if (!line.isNew) line.productId,
    ];
    final snaps = await Future.wait([
      for (final id in known) txn.get(_col('products').doc(id)),
    ]);
    final now = DateTime.now();
    final stamp = Timestamp.fromDate(now);
    final by = {
      'updatedAt': stamp,
      'updatedBy': userId,
      'updatedByName': userName,
    };
    final things = {for (final (i, id) in known.indexed) id: ?snaps[i].data()};
    await PlaceNames.learn(txn, _shop, things.values);
    final was = <String, Object?>{};
    var outcome = const ListOutcome();
    void moved(ListWrite line, String place, int pieces, {bool count = false}) {
      if (pieces == 0) return;
      txn.set(
        _col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: line.productId,
          productName: line.name,
          type: count ? TransactionType.adjustment : TransactionType.stockIn,
          quantity: pieces.abs(),
          quantityDelta: count ? pieces : null,
          location: place,
          reason: line.isNew ? openingStock : 'List: ${list.title}',
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    }

    for (final line in lines) {
      final ref = _col('products').doc(line.productId);
      if (line.isNew) {
        final places = <String, int>{};
        line.add.forEach((place, pieces) {
          final at = shelfOr(place, list.mainPlace);
          if (pieces > 0) places[at] = (places[at] ?? 0) + pieces;
        });
        txn.set(ref, {
          ...line.make,
          // What a supplier asks for it, as of today.
          if (safeMap(line.make['vendorPrices']) case final prices
              when prices.isNotEmpty)
            'vendorPriceDays': {for (final id in prices.keys) id: stamp},
          'quantity': _sum(places),
          'locationQuantities': places,
          'heldQuantity': 0,
          'heldLocationQuantities': <String, int>{},
          'unitsConvertedAt': null,
          'createdAt': stamp,
          'createdBy': userId,
          'createdByName': userName,
          ...by,
          'listId': list.id,
        });
        places.forEach((place, pieces) => moved(line, place, pieces));
        was[line.productId] = {'n': line.name, 'new': _sum(places)};
        outcome += const ListOutcome(made: 1);
        continue;
      }
      final data = things[line.productId];
      if (data == null) {
        outcome += const ListOutcome(gone: 1);
        continue;
      }
      final patch = <String, Object?>{
        for (final MapEntry(:key, :value) in line.set.entries)
          if (!ChangeBook.sameValue(value, data[key])) key: value,
        for (final MapEntry(:key, :value) in line.fill.entries)
          if (_isEmpty(key, data[key])) key: value,
      };
      // Somebody has filled it in meanwhile: its id goes with its name.
      for (final (name, id) in const [
        ('categoryName', 'categoryId'),
        ('preferredVendorName', 'preferredVendorId'),
        ('unitsPerPack', 'packUnit'),
      ]) {
        if (line.fill.containsKey(name) && !patch.containsKey(name)) {
          patch.remove(id);
        }
      }
      final stock = _stockOf(line, data, list.mainPlace);
      if (stock.short) outcome += ListOutcome(keptAside: [line.name]);
      if (patch.isEmpty && stock.moved.isEmpty) {
        outcome += const ListOutcome(same: 1);
        continue;
      }
      was[line.productId] = {
        'n': line.name,
        if (patch.isNotEmpty)
          'f': {
            for (final MapEntry(:key, :value) in patch.entries)
              key: [_plain(data[key]), value],
          },
        if (stock.moved.isNotEmpty) 'q': stock.moved,
      };
      txn.update(ref, {
        ...patch,
        if (stock.moved.isNotEmpty) ...{
          'quantity': _sum(stock.places),
          'locationQuantities': stock.places,
        },
        ...by,
      });
      stock.moved.forEach(
        (place, pieces) =>
            moved(line, place, pieces, count: line.count != null),
      );
      _notePrices(
        txn,
        line.productId,
        line.name,
        data,
        patch,
        list.id,
        userId,
        userName,
        now,
      );
      outcome += const ListOutcome(changed: 1);
    }
    if (outcome.made > 0) {
      _count(txn, list.id, number, outcome.made);
    }
    txn.update(_part(list.id, number), {
      'done': stamp,
      'was': jsonEncode(was),
      'made': outcome.made,
      'changed': outcome.changed,
      'same': outcome.same,
      'gone': outcome.gone,
      if (outcome.keptAside.isNotEmpty) 'kept': outcome.keptAside,
    });
    txn.update(_lists.doc(list.id), {
      'done': FieldValue.increment(1),
      'doneCount': FieldValue.increment(count),
    });
    return (outcome: outcome, count: count);
  });

  /// Moves the count of goods the plan of the shop goes by.
  ///
  /// The rules let it jump only together with a part of a list, so it says
  /// which.
  void _count(Transaction txn, String list, int part, int by) =>
      txn.set(_shop, {
        'counts': {'products': FieldValue.increment(by)},
        'listStep': {'list': list, 'part': '$part'},
      }, SetOptions(merge: true));

  /// How the history names the stock a new thing starts with. The same words as
  /// for one that is added by hand.
  static const openingStock = 'Opening stock';

  static ListOutcome _outcomeOf(Map<String, dynamic> part) => ListOutcome(
    made: safeInt(part['made']),
    changed: safeInt(part['changed']),
    same: safeInt(part['same']),
    gone: safeInt(part['gone']),
    keptAside: [
      for (final name in (part['kept'] as List?) ?? const []) '$name',
    ],
  );

  static int _sum(Map<String, int> places) =>
      places.values.fold(0, (a, b) => a + b);

  static bool _isEmpty(String key, Object? value) =>
      value == null || value == '' || key == 'unitsPerPack' && value == 1;

  /// What JSON can hold. The fields a list changes are texts and numbers.
  static Object? _plain(Object? value) =>
      value is String || value is num || value is bool ? value : null;

  /// The places of a thing after [line], and by how much each has changed.
  /// [short] when goods kept aside had to stay.
  static ({Map<String, int> places, Map<String, int> moved, bool short})
  _stockOf(ListWrite line, Map<String, dynamic> data, String usual) {
    final mainPlace = PlaceNames.now.of(usual);
    final unit = safeString(data['baseUnit'], safeString(data['unit'], 'pcs'));
    final asks = line.add.isNotEmpty || line.count != null;
    // "24 box" means something else since the shop counts pieces.
    if (!asks || line.unit.isNotEmpty && line.unit != unit) {
      return (places: const {}, moved: const {}, short: false);
    }
    final first = line.add.keys.followedBy(line.count?.keys ?? const []).first;
    final places = placesBeforeAdding(data, shelfOr(first, mainPlace));
    final kept = countsOf(data['heldLocationQuantities']);
    final moved = <String, int>{};
    var short = false;
    void change(String place, int by) {
      if (by == 0) return;
      final next = (places[place] ?? 0) + by;
      next > 0 ? places[place] = next : places.remove(place);
      moved[place] = (moved[place] ?? 0) + by;
    }

    /// Takes up to [pieces] away and says how many it could.
    int take(String place, int pieces) {
      final can = math.min(pieces, freeAtPlace(places, kept, place));
      change(place, -can);
      return can;
    }

    if (line.count case final count?) {
      count.forEach((named, target) {
        final place = PlaceNames.now.of(named);
        if (place.isNotEmpty) {
          if (!isShelf(place)) return;
          final by = target - (places[place] ?? 0);
          if (by >= 0) {
            change(place, by);
          } else if (take(place, -by) < -by) {
            short = true;
          }
          return;
        }
        // One number for all places: the difference is in the main one first.
        final shelves = [
          for (final name in places.keys)
            if (isShelf(name)) name,
        ]..sort((a, b) => (places[b] ?? 0) - (places[a] ?? 0));
        if (shelves.remove(mainPlace)) shelves.insert(0, mainPlace);
        var by = target - onShelves(places);
        if (by >= 0) {
          change(shelves.firstOrNull ?? mainPlace, by);
          return;
        }
        for (final name in shelves) {
          if (by < 0) by += take(name, -by);
        }
        if (by < 0) short = true;
      });
    } else {
      line.add.forEach(
        (place, pieces) => change(shelfOr(place, mainPlace), pieces),
      );
    }
    moved.removeWhere((_, by) => by == 0);
    return (places: places, moved: moved, short: short);
  }

  void _notePrices(
    Transaction txn,
    String productId,
    String name,
    Map<String, dynamic> before,
    Map<String, Object?> after,
    String listId,
    String userId,
    String userName,
    DateTime now,
  ) {
    for (final field in _prices) {
      if (!after.containsKey(field)) continue;
      txn.set(
        _col('priceHistory').doc(),
        PriceHistoryModel(
          id: '',
          productId: productId,
          productName: name,
          field: field,
          oldValue: safeDouble(before[field]),
          newValue: safeDouble(after[field]),
          changedBy: userId,
          changedByName: userName,
          timestamp: now,
          changeId: listId,
        ).toMap(),
      );
    }
  }

  // -------------------------------------------------------------- taking back

  /// Takes the list out of the shop again. Can be called again when it stopped.
  Future<ListOutcome> takeBack(
    BroughtList list, {
    required String userId,
    required String userName,
    ListProgress? onStep,
  }) async {
    var all = const ListOutcome();
    var things = 0;
    for (var i = list.parts - 1; i >= 0; i--) {
      final step = await _putBack(list, i, userId, userName);
      all += step.outcome;
      things += step.count;
      onStep?.call(things, list.doneCount);
    }
    await _col('auditLogs').add(
      AuditLogModel(
        id: '',
        action: 'list_taken_back',
        entityType: 'List',
        entityId: list.id,
        entityName: list.title,
        userId: userId,
        userName: userName,
        changes: {'out': all.removed, 'asBefore': all.putBack},
        timestamp: DateTime.now(),
      ).toMap(),
    );
    return all;
  }

  Future<({ListOutcome outcome, int count})> _putBack(
    BroughtList list,
    int number,
    String userId,
    String userName,
  ) => _db.runTransaction((txn) async {
    final part = (await txn.get(_part(list.id, number))).data();
    if (part == null || part['back'] != null) {
      return (outcome: const ListOutcome(), count: 0);
    }
    final now = DateTime.now();
    final stamp = Timestamp.fromDate(now);
    final done = part['done'];
    if (done == null) {
      // It never went in, and now it never will.
      txn.update(_part(list.id, number), {'back': stamp});
      return (outcome: const ListOutcome(), count: 0);
    }
    final was = safeMap(jsonDecode(safeString(part['was'], '{}')));
    final ids = was.keys.toList();
    final snaps = await Future.wait([
      for (final id in ids) txn.get(_col('products').doc(id)),
    ]);
    await PlaceNames.learn(txn, _shop, [for (final snap in snaps) snap.data()]);
    var outcome = const ListOutcome();
    void moved(String id, String name, String place, int pieces) {
      if (pieces == 0) return;
      txn.set(
        _col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: id,
          productName: name,
          type: TransactionType.adjustment,
          quantity: pieces.abs(),
          quantityDelta: pieces,
          location: place,
          reason: '${StockTransactionModel.undoReason} list: ${list.title}',
          userId: userId,
          userName: userName,
          date: now,
        ).toMap(),
      );
    }

    for (final (i, id) in ids.indexed) {
      final data = snaps[i].data();
      if (data == null) continue;
      final before = safeMap(was[id]);
      final name = safeString(data['name'], safeString(before['n']));
      final ref = _col('products').doc(id);
      if (before.containsKey('new')) {
        final touched =
            safeInt(data['quantity']) != safeInt(before['new']) ||
            safeInt(data['heldQuantity']) > 0 ||
            _millis(data['updatedAt']) != _millis(done);
        if (touched) {
          outcome += ListOutcome(stayed: [name]);
          continue;
        }
        countsOf(
          data['locationQuantities'],
        ).forEach((place, pieces) => moved(id, name, place, -pieces));
        txn.delete(ref);
        outcome += const ListOutcome(removed: 1);
        continue;
      }
      final patch = <String, Object?>{};
      var since = false;
      safeMap(before['f']).forEach((field, pair) {
        final [old, own] = pair as List;
        if (ChangeBook.sameValue(data[field], own)) {
          patch[field] = old;
        } else if (!ChangeBook.sameValue(data[field], old)) {
          since = true;
        }
      });
      final places = placesBeforeAdding(data, shelfOr(list.mainPlace, 'Main'));
      final kept = countsOf(data['heldLocationQuantities']);
      final stock = <String, int>{};
      safeMap(before['q']).forEach((named, value) {
        final place = PlaceNames.now.of(named);
        var by = -safeInt(value);
        if (by < 0) {
          final can = freeAtPlace(places, kept, place);
          if (can < -by) since = true;
          by = -math.min(-by, can);
        }
        if (by == 0) return;
        final next = (places[place] ?? 0) + by;
        next > 0 ? places[place] = next : places.remove(place);
        stock[place] = (stock[place] ?? 0) + by;
      });
      if (patch.isNotEmpty || stock.isNotEmpty) {
        txn.update(ref, {
          ...patch,
          if (stock.isNotEmpty) ...{
            'quantity': _sum(places),
            'locationQuantities': places,
          },
          'updatedAt': stamp,
          'updatedBy': userId,
          'updatedByName': userName,
        });
        stock.forEach((place, by) => moved(id, name, place, by));
        _notePrices(txn, id, name, data, patch, list.id, userId, userName, now);
      }
      outcome += since
          ? ListOutcome(stayed: [name])
          : const ListOutcome(putBack: 1);
    }
    if (outcome.removed > 0) {
      _count(txn, list.id, number, -outcome.removed);
    }
    txn.update(_part(list.id, number), {'back': stamp});
    txn.update(_lists.doc(list.id), {
      'back': FieldValue.increment(1),
      'backAt': stamp,
      'backBy': userId,
      'backByName': userName,
      'stayed': FieldValue.increment(outcome.stayed.length),
    });
    return (outcome: outcome, count: safeInt(part['count']));
  });

  static int _millis(Object? stamp) =>
      stamp is Timestamp ? stamp.millisecondsSinceEpoch : 0;

  /// Of the names a list brought, those nothing in the shop uses any more.
  Future<BroughtNames> unusedOf(BroughtNames made) async {
    Future<bool> used(String field, String value) async => (await _col(
      'products',
    ).where(field, isEqualTo: value).limit(1).get()).docs.isNotEmpty;
    Future<List<String>> free(List<String> names, String field) async => [
      for (final name in names)
        if (!await used(field, name)) name,
    ];
    return BroughtNames(
      categories: {
        for (final MapEntry(key: id, value: name) in made.categories.entries)
          if (!await used('categoryId', id)) id: name,
      },
      companies: await free(made.companies, 'company'),
      sizes: await free(made.sizes, 'size'),
    );
  }

  /// Removes shelves that came with a list and are empty again.
  Future<void> removeShelves(Iterable<String> ids) async {
    final batch = _db.batch();
    for (final id in ids) {
      batch.delete(_col('categories').doc(id));
    }
    await batch.commit();
  }
}
