import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '../config/plan_limits.dart';
import '../models/audit_log_model.dart';
import '../models/billing_settings_model.dart';
import '../models/company_plan_model.dart';
import '../models/delivery.dart';
import '../models/goods_in.dart';
import '../models/invoice_model.dart';
import '../models/price_history_model.dart';
import '../models/purchase_order_model.dart';
import '../models/return_model.dart';
import '../models/stock_transaction_model.dart';
import '../utils/date_formats.dart';
import '../utils/error_helpers.dart';
import '../utils/give_back.dart';
import '../utils/json_timestamps.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';
import '../utils/supplier_prices.dart' show priceBeforeThis;
import '../utils/unit_conversion.dart' show sameLabel;
import 'give_back_service.dart' show PileInHand;
import 'goods_in_book.dart';
import 'goods_on_order.dart';
import 'goods_sums.dart';

/// Goods that could not be put in or taken back, in words for the person who
/// stands beside them.
class GoodsInException implements UserFacingException {
  const GoodsInException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// Somebody else has put goods in on the same order since it was opened. It may
/// be the same van, counted by two people. Nothing was saved.
class OrderMovedOnException extends GoodsInException {
  OrderMovedOnException({required this.by, required this.at})
    : super(
        '${by.isEmpty ? 'Goods came' : '$by put goods'} in on this order'
        '${at == null ? '' : ' at ${AppDates.time.format(at)}'}.',
      );

  final String by;
  final DateTime? at;
}

/// Some of a delivery is sold already, so not all of it can go back.
class GoodsSoldException extends GoodsInException {
  GoodsSoldException(this.sold, {required this.left})
    : super(
        '${piecesOf(sold)} ${piecesOf(sold) == 1 ? 'is' : 'are'} sold already. '
        '${left == 0 ? 'Nothing' : '$left'} can go back.',
      );

  /// What is not there any more, with how many of it.
  final List<PutIn> sold;

  /// Pieces that can still go back.
  final int left;
}

/// What a delivery makes of one product.
class GoodsEffect {
  const GoodsEffect({
    required this.places,
    required this.put,
    required this.fields,
    required this.before,
  });

  /// All of its stock afterwards, place by place.
  final Map<String, int> places;

  /// The pieces that went in, place by place.
  final Map<String, int> put;

  /// Everything else that changes, by field.
  final Map<String, Object?> fields;

  /// What those had, and what they got, to take it back with.
  final Map<String, List<Object?>> before;
}

/// A saved delivery.
class GoodsInResult {
  const GoodsInResult({
    required this.id,
    this.alreadySaved = false,
    this.stock = const {},
    this.fields = const {},
    this.reload = const {},
    this.bill,
    this.billLeft = false,
    this.leftOut = const [],
    this.orderGone = false,
  });

  final String id;

  /// All of it had gone in before. The answer to the first try was lost, or the
  /// button was pressed twice.
  final bool alreadySaved;

  /// Stock by place of every product that came, as it stands now.
  final Map<String, Map<String, int>> stock;

  /// The other new values, by product and field.
  final Map<String, Map<String, Object?>> fields;

  /// Products that went in with an earlier try, whose numbers are not known here.
  final Set<String> reload;
  final InvoiceModel? bill;

  /// An amount was typed and no bill made: the plan is full, or this person may
  /// not make bills. The owner finds it on the list of what is left to do.
  final bool billLeft;

  /// Things that came and could not go in, because the product was deleted or is
  /// counted in another unit now. Noted for the owner.
  final List<GoodsLine> leftOut;

  /// The order was called off in the meantime. The goods are in all the same:
  /// they stand in the shop.
  final bool orderGone;
}

/// Goods that went back.
class TakenBack {
  const TakenBack({
    this.pieces = 0,
    this.sold = const [],
    this.stock = const {},
    this.fields = const {},
    this.billStays = false,
    this.alreadyDone = false,
  });

  final int pieces;

  /// What stayed, because it is sold.
  final List<PutIn> sold;
  final Map<String, Map<String, int>> stock;
  final Map<String, Map<String, Object?>> fields;

  /// Some of the goods stayed, so the supplier is still owed something. How much
  /// is for a person to say.
  final bool billStays;
  final bool alreadyDone;
}

/// Puts a whole delivery in as one step, and takes it back as one.
///
/// Stock, buying prices, what each supplier charges, the history, the order it
/// was asked with and the supplier's bill are written together or not at all. A
/// delivery of forty things used to be forty saves: closing the page halfway
/// said nothing was saved while all of it was, and trying again counted it
/// twice.
///
/// Every delivery carries an id made on the device. Saving it a second time
/// finds the first, which is what makes a retry, and a delivery that waited for
/// the internet, safe. See [GoodsInBook] for where it is kept.
class GoodsInService {
  GoodsInService({
    required this.companyId,
    FirebaseFirestore? firestore,
    this.plan = const CompanyPlan(),
  }) : _db = firestore ?? FirebaseFirestore.instance;

  final String companyId;
  final CompanyPlan plan;
  final FirebaseFirestore _db;

  late final GoodsInBook book = GoodsInBook(
    companyId: companyId,
    firestore: _db,
  );

  /// Products in one transaction. Each costs up to four writes, and with the
  /// bill, the order and the book it stays under what one commit may hold.
  static const int perPart = 100;

  static const String _prefix = 'goods_';

  /// Whether a supplier's bill was made by a delivery. Then the goods are taken
  /// back there, and cancelling the bill is only about the money.
  static bool madeBill(InvoiceModel bill) => bill.id.startsWith(_prefix);

  DocumentReference<Map<String, dynamic>> get _company =>
      _db.collection('companies').doc(companyId);
  CollectionReference<Map<String, dynamic>> _col(String name) =>
      _company.collection(name);

  /// An id for a delivery, made without a round trip. The latest one sorts
  /// first, so a list of them needs no index.
  String newId() {
    final left = 9999999999999 - DateTime.now().millisecondsSinceEpoch;
    final tail = math.Random().nextInt(1 << 30).toRadixString(36);
    return '$_prefix${left.toString().padLeft(13, '0')}_$tail';
  }

  /// An id for a product that is made with a delivery.
  String newProductId() => _col('products').doc().id;

  // --- Putting in ----------------------------------------------------------

  /// Puts [goods] in.
  ///
  /// [userId] is whoever is signed in now. It can be somebody else than who
  /// counted, when a delivery that waited is sent.
  ///
  /// [mayMakeBill] is whether that person may make bills. The rules refuse the
  /// whole delivery otherwise.
  ///
  /// [again] puts it in although more has come on the order since it was opened.
  ///
  /// [nobodyToAsk] is for a delivery that waited. The goods stand in the shop, so
  /// a product deleted since is noted, and does not keep the other forty out.
  Future<GoodsInResult> post(
    GoodsIn goods, {
    required String userId,
    required String userName,
    bool mayMakeBill = false,
    bool again = false,
    bool nobodyToAsk = false,
  }) async {
    _ready();
    if (goods.place.trim().isEmpty) {
      throw const GoodsInException('Choose where the goods are.');
    }
    for (final place in {
      goods.place,
      for (final line in goods.lines) line.place,
    }) {
      if (whyNoShelf(place) case final why?) throw GoodsInException(why);
    }
    return _write(
      _Job(
        goods: _withoutEmpty(goods),
        finishes: false,
        userId: userId,
        userName: userName,
        mayMakeBill: mayMakeBill,
        again: again,
        nobodyToAsk: nobodyToAsk,
      ),
    );
  }

  /// Writes what the person who counted could not: the prices, the bill, and the
  /// things that were only noted. [goods] is [Delivery.toGoods] with all of that
  /// filled in, line for line.
  Future<GoodsInResult> finish(
    Delivery delivery,
    GoodsIn goods, {
    required String userId,
    required String userName,
    bool mayMakeBill = false,
  }) async {
    _ready();
    if ((await book.backMark(delivery.id, 0).get()).exists) {
      throw const GoodsInException('These goods were taken back.');
    }
    return _write(
      _Job(
        goods: _withoutEmpty(goods),
        finishes: true,
        userId: userId,
        userName: userName,
        mayMakeBill: mayMakeBill && delivery.billId.isEmpty,
        again: true,
        nobodyToAsk: true,
      ),
    );
  }

  static GoodsIn _withoutEmpty(GoodsIn goods) {
    final lines = [
      for (final line in goods.lines)
        if (!line.isEmpty) line,
    ];
    if (lines.isEmpty) throw const GoodsInException('Write what came first.');
    return goods.copyWith(lines: lines);
  }

  Future<GoodsInResult> _write(_Job job) async {
    final goods = job.goods;
    final used = {for (final line in goods.lines) line.productId};
    for (final MapEntry(key: id, value: product) in goods.newThings.entries) {
      if (used.contains(id)) await _addProduct(id, product);
    }
    // One transaction finds every problem before it writes anything. With more
    // than one, the first would be in when the second finds something.
    if (job.parts.length > 1 && !job.nobodyToAsk) {
      final problem = await _problemWith(job);
      if (problem != null) throw problem;
    }
    final stock = <String, Map<String, int>>{};
    final fields = <String, Map<String, Object?>>{};
    final reload = <String>{};
    final leftOut = <GoodsLine>[];
    InvoiceModel? bill;
    var billLeft = false;
    var orderGone = false;
    var before = 0;
    for (final (number, part) in job.parts.indexed) {
      // Problems come back as values and are thrown out here. An exception thrown
      // inside the handler crosses into JavaScript on the web and loses its type.
      final step = await _db.runTransaction<_Step>(
        (txn) => _writePart(txn, job, number),
      );
      if (step.failure case final failure?) throw failure;
      if (step.wasThere) {
        before++;
        reload.addAll([for (final line in part) line.productId]);
        continue;
      }
      stock.addAll(step.stock);
      fields.addAll(step.fields);
      leftOut.addAll(step.leftOut);
      bill ??= step.bill;
      billLeft = billLeft || step.billLeft;
      orderGone = orderGone || step.orderGone;
    }
    return GoodsInResult(
      id: goods.id,
      alreadySaved: before == job.parts.length,
      stock: stock,
      fields: fields,
      reload: reload..remove(''),
      bill: bill,
      billLeft: billLeft,
      leftOut: leftOut,
      orderGone: orderGone,
    );
  }

  Future<_Step> _writePart(Transaction txn, _Job job, int number) async {
    final goods = job.goods;
    final first = number == 0;
    final last = number == job.parts.length - 1;
    final mark = job.finishes
        ? book.doneMark(goods.id, number)
        : book.things(goods.id, number);
    if ((await txn.get(mark)).exists) return const _Step.wasThere();

    // --- Read, and work out --------------------------------------------------
    final orderRef = goods.orderId.isEmpty || !(first || last)
        ? null
        : _col('purchaseOrders').doc(goods.orderId);
    final order = orderRef == null ? null : (await txn.get(orderRef)).data();
    final orderLives =
        order != null && safeString(order['status']) != 'cancelled';
    if (first && orderLives && !job.again) {
      final moved = _movedOn(goods, order);
      if (moved != null) return _Step.failed(moved);
    }

    final byProduct = _byProduct(job.parts[number]);
    final products = await _readAll(txn, byProduct.keys);
    final effects = <String, GoodsEffect>{};
    final leftOut = <GoodsLine>[];
    for (final MapEntry(key: id, value: typed) in byProduct.entries) {
      final data = products[id];
      final lines = data == null ? null : inUnitsOf(data, typed);
      if (data == null || lines == null) {
        if (!job.mayLeaveOut) {
          return _Step.failed(_problemOf(typed.first, data));
        }
        leftOut.addAll(typed);
        continue;
      }
      effects[id] = effectOn(data, lines, goods);
    }

    final wantsBill = first && (goods.bill?.total ?? 0) > 0;
    // A bill made for the order before the goods came is this money already.
    final otherBill = safeString(order?['invoiceId']);
    final billed = otherBill.isNotEmpty && !otherBill.startsWith(_prefix);
    final counter = wantsBill && !billed && job.mayMakeBill
        ? await _readCounter(txn)
        : null;
    // Broken and missing ones wait for the supplier's next van. A delivery whose
    // prices are written later has laid them down already.
    final goesBack = first && goods.vendorId.isNotEmpty
        ? goesBackOf(goods)
        : const <ReturnItem>[];
    final pile = goesBack.isEmpty
        ? null
        : await PileInHand.read(
            txn,
            _company,
            supplierId: goods.vendorId,
            supplierName: goods.vendorName,
          );

    // --- Write ----------------------------------------------------------------
    final now = DateTime.now();
    for (final MapEntry(key: id, value: effect) in effects.entries) {
      _putProduct(txn, job, id, products[id]!, effect, now);
    }

    InvoiceModel? bill;
    if (counter != null) {
      bill = GoodsSums.billOf(
        goods,
        number: _takeNumber(txn, counter, goods.bill!.prefix),
        now: now,
        userId: job.userId,
        userName: job.userName,
        isLater: job.finishes,
      );
      txn.set(_col('invoices').doc(bill.id), bill.toMap());
      txn.update(_company, {
        'counts.${PlanLimitKeys.invoices}': FieldValue.increment(1),
      });
    }

    var steps = const <OrderStep>[];
    if (orderRef != null && orderLives && (last || bill != null)) {
      final patch = <String, Object?>{
        if (bill != null && otherBill.isEmpty) 'invoiceId': bill.id,
        'lastGoodsIn': {
          // Prices written later are not a new van.
          if (job.finishes) ...safeMap(order['lastGoodsIn']),
          if (!job.finishes) ...{
            'by': job.countedBy,
            'at': Timestamp.fromDate(now),
          },
          'id': goods.id,
          'userId': job.userId,
          'changedAt': Timestamp.fromDate(now),
        },
        'updatedAt': Timestamp.fromDate(now),
      };
      if (last) {
        final was = PurchaseOrderModel.fromMap(order, goods.orderId);
        final done = job.finishes
            ? pricesOntoOrder(was, _chargedFor(goods), at: now)
            : goodsOntoOrder(was, _without(goods, leftOut), at: now);
        steps = done.steps;
        patch.addAll(_orderFields(done.order));
      }
      txn.update(orderRef, patch);
    }

    if (pile != null) {
      final changed = job.finishes
          ? pile.priceDelivery(goods.id, _chargedFor(goods))
          : pile.addAll(goesBack);
      if (changed) {
        pile.write(txn, userId: job.userId, userName: job.countedBy, at: now);
      }
    }

    final billLeft = wantsBill && bill == null && !billed;
    txn.set(mark, {
      'userId': job.userId,
      'of': goods.id,
      ..._stored({
        'lines': [for (final line in job.parts[number]) line.toMap()],
        'putIn': [
          for (final MapEntry(key: id, value: effect) in effects.entries)
            for (final MapEntry(key: place, value: pieces)
                in effect.put.entries)
              {
                'productId': id,
                'name': byProduct[id]!.first.name,
                'place': place,
                'pieces': pieces,
              },
        ],
        'before': {
          for (final MapEntry(key: id, value: effect) in effects.entries)
            if (effect.before.isNotEmpty) id: effect.before,
        },
        if (steps.isNotEmpty)
          'order': {
            'before': safeString(order?['status']),
            'steps': [for (final step in steps) step.toMap()],
          },
      }),
      if (job.finishes && first) ...{
        ..._lineOf(job, mark.id, 'prices_written', now),
        GoodsInBook.done: goods.id,
        ..._stored({
          'delivery': {
            'bill': goods.bill?.toMap(),
            'tax': goods.tax.toMap(),
            'billId': bill?.id ?? '',
          },
        }),
      },
    });
    if (first && !job.finishes) {
      _writeLine(txn, job, now, bill: bill, billLeft: billLeft, out: leftOut);
    }

    return _Step(
      stock: {
        for (final MapEntry(:key, :value) in effects.entries)
          if (value.put.isNotEmpty) key: value.places,
      },
      fields: {
        for (final MapEntry(:key, :value) in effects.entries)
          if (value.fields.isNotEmpty) key: value.fields,
      },
      leftOut: leftOut,
      bill: bill,
      billLeft: billLeft,
      orderGone: goods.orderId.isNotEmpty && last && !orderLives,
    );
  }

  /// The product, its rows in the history, and its price if that moved.
  void _putProduct(
    Transaction txn,
    _Job job,
    String id,
    Map<String, dynamic> data,
    GoodsEffect effect,
    DateTime now,
  ) {
    if (effect.put.isEmpty && effect.fields.isEmpty) return;
    final goods = job.goods;
    final name = safeString(data['name']);
    txn.update(_col('products').doc(id), {
      if (effect.put.isNotEmpty) ...{
        'quantity': _sum(effect.places),
        'locationQuantities': effect.places,
      },
      ...effect.fields,
      'updatedAt': Timestamp.fromDate(now),
    });
    for (final MapEntry(key: place, value: pieces) in effect.put.entries) {
      txn.set(
        _col('transactions').doc(),
        StockTransactionModel(
          id: '',
          productId: id,
          productName: name,
          type: TransactionType.stockIn,
          quantity: pieces,
          location: place,
          reason: _reasonOf(goods),
          userId: goods.byId.isEmpty ? job.userId : goods.byId,
          userName: job.countedBy,
          // A delivery that waited came when it came, not when it was sent.
          date: _dayOf(goods.at, now),
          vendorId: goods.vendorId,
          vendorName: goods.vendorName,
          deliveryId: goods.id,
        ).toMap(),
      );
    }
    // Nobody wants to read that something new was ₹0 a minute ago.
    if (goods.newThings.containsKey(id)) return;
    if (effect.before['costPrice'] case final cost?) {
      _notePrice(txn, id, name, cost, goods.id, job.userId, job.userName, now);
    }
  }

  /// The one line that people read, and that the lists of deliveries are made of.
  void _writeLine(
    Transaction txn,
    _Job job,
    DateTime now, {
    required InvoiceModel? bill,
    required bool billLeft,
    required List<GoodsLine> out,
  }) {
    final goods = job.goods;
    // What is in later parts and has no product cannot be known yet, except for
    // what never had one.
    final notes =
        goods.lines.where((l) => l.productId.isEmpty).length + out.length;
    txn.set(book.line(goods.id), {
      ..._lineOf(job, goods.id, 'goods_came_in', now),
      GoodsInBook.all: goods.id,
      if (goods.vendorId.isNotEmpty)
        GoodsInBook.bySupplier: GoodsInBook.supplierKey(
          goods.vendorId,
          goods.id,
        ),
      if (goods.pricesLeft || notes > 0 || billLeft) GoodsInBook.open: goods.id,
      if (goods.broken + goods.missing > 0) GoodsInBook.owed: goods.id,
      ..._stored({
        'delivery': {
          'place': PlaceNames.now.of(goods.place),
          'vendorId': goods.vendorId,
          'vendorName': goods.vendorName,
          'orderId': goods.orderId,
          'byId': goods.byId.isEmpty ? job.userId : goods.byId,
          'byName': job.countedBy,
          'at': goods.at,
          'things': goods.things,
          'pieces': goods.pieces,
          'broken': goods.broken,
          'missing': goods.missing,
          'parts': job.parts.length,
          if (goods.bill != null) 'bill': goods.bill!.toMap(),
          'tax': goods.tax.toMap(),
          'billId': bill?.id ?? '',
          if (billLeft) 'billLeft': true,
          'pricesLeft': goods.pricesLeft,
          'notes': notes,
        },
      }),
    });
  }

  /// What of [goods] the supplier owes: pieces that came broken, and pieces that
  /// stand on their bill and were not in the cart.
  static List<ReturnItem> goesBackOf(GoodsIn goods) {
    final prices = _chargedFor(goods);
    return [
      for (final MapEntry(key: id, value: lines) in _byProduct(
        goods.lines,
      ).entries)
        for (final (why, many) in [
          (BackWhy.broken, lines.fold(0, (n, line) => n + line.broken)),
          (BackWhy.missing, lines.fold(0, (n, line) => n + line.missing)),
        ])
          if (many > 0)
            ReturnItem(
              productId: id,
              productName: lines.first.name,
              quantity: many,
              condition: why.stored,
              lineId: lineOfDelivery(goods.id, id, why),
              price: prices[id],
              unit: lines.first.unit,
              since: goods.at,
              byName: goods.byName,
            ),
    ];
  }

  /// What [lines] make of the product stored as [now]. Also for the list on the
  /// screen, while a delivery waits for the internet.
  static GoodsEffect effectOn(
    Map<String, dynamic> now,
    List<GoodsLine> lines,
    GoodsIn goods,
  ) {
    final put = <String, int>{};
    for (final line in lines) {
      if (line.good <= 0 || line.inStock) continue;
      final place = PlaceNames.now.of(
        line.place.isEmpty ? goods.place : line.place,
      );
      put[place] = (put[place] ?? 0) + line.good;
    }
    final places = placesBeforeAdding(
      now,
      put.keys.firstOrNull ?? PlaceNames.now.of(goods.place),
    );
    put.forEach((place, n) => places[place] = (places[place] ?? 0) + n);

    final fields = <String, Object?>{};
    final before = <String, List<Object?>>{};
    void change(String field, Object? next) {
      fields[field] = next;
      before[field] = [now[field], next];
    }

    final vendor = goods.vendorId;
    if (vendor.isNotEmpty && safeString(now['lastVendorId']) != vendor) {
      change('lastVendorId', vendor);
      change('lastVendorName', goods.vendorName);
    }
    final days = safeMap(now['vendorPriceDays']);
    // A delivery that waited two days must not bring back a price from before
    // the last one.
    final late = days.values.any(
      (day) => day != null && safeTimestamp(day).isAfter(goods.at),
    );
    final price = late ? null : GoodsSums.priceOf(lines, goods.tax);
    if (price != null) {
      if ((safeDouble(now['costPrice']) - price.cost).abs() >= 0.005) {
        change('costPrice', price.cost);
      }
      if (vendor.isNotEmpty) {
        final prices = safeMap(now['vendorPrices']);
        final day = Timestamp.fromDate(goods.at);
        fields['vendorPrices'] = {...prices, vendor: price.charged};
        fields['vendorPriceDays'] = {...days, vendor: day};
        // It stays when the goods are taken back: then it is the price there is, and
        // says nothing.
        fields.addAll(priceBeforeThis(now, vendor, price.charged));
        before['vendorPrice'] = [prices[vendor], price.charged];
        before['vendorDay'] = [days[vendor], day];
      }
    }
    return GoodsEffect(
      places: places,
      put: put,
      fields: fields,
      before: before,
    );
  }

  /// [lines] in the unit the product is counted in now, or null when nobody can
  /// know what they mean. What was one box when it was counted is 24 pieces if
  /// the product was changed to pieces since.
  static List<GoodsLine>? inUnitsOf(
    Map<String, dynamic> product,
    List<GoodsLine> lines,
  ) {
    if (product['unitsConvertedAt'] == null) return lines;
    final unit = safeString(
      product['baseUnit'],
      safeString(product['unit'], 'pcs'),
    );
    final box = safeString(product['packUnit']);
    final inBox = safeInt(product['unitsPerPack'], 1);
    final result = <GoodsLine>[];
    for (final line in lines) {
      if (sameLabel(unit, line.unit)) {
        result.add(line);
      } else if (sameLabel(box, line.unit) && inBox > 1) {
        result.add(
          line.copyWith(
            unit: unit,
            paid: line.paid * inBox,
            free: line.free * inBox,
            missing: line.missing * inBox,
            broken: line.broken * inBox,
          ),
        );
      } else {
        return null;
      }
    }
    return result;
  }

  // --- Taking back ---------------------------------------------------------

  /// Takes a delivery out of the stock again, with its prices, its bill and its
  /// ticks on the order.
  ///
  /// When some of it is sold it stops with a [GoodsSoldException] and writes
  /// nothing. With [whatIsLeft] the rest goes back. The sold pieces did come, so
  /// they stay on the order, and the bill stays for a person to look at.
  Future<TakenBack> takeBack(
    Delivery delivery, {
    required String userId,
    required String userName,
    bool whatIsLeft = false,
  }) async {
    _ready();
    final job = _BackJob(
      delivery,
      await book.notesOf(delivery.id, delivery.parts),
      userId: userId,
      userName: userName,
    );
    // Without them nobody knows what to take out. A delivery of which nothing is
    // in the stock, only names that somebody wrote down, can go like any other.
    if (job.isUnknown) {
      throw const GoodsInException('Could not read what came. Try again.');
    }
    // What is sold decides about the bill and the order too, so with more than one
    // part all of it is looked at first.
    var sold = const <PutIn>[];
    if (job.parts.length > 1) {
      final products = <String, Map<String, dynamic>>{};
      for (final part in job.parts) {
        final snaps = await Future.wait([
          for (final id in part) _col('products').doc(id).get(),
        ]);
        for (final snap in snaps) {
          if (snap.data() case final data?) products[snap.id] = data;
        }
      }
      sold = _soldOf(job.putIn, products);
      if (sold.isNotEmpty && !whatIsLeft) throw _soldProblem(job.putIn, sold);
    }

    var pieces = 0;
    var done = 0;
    var billStays = false;
    final stayed = <PutIn>[];
    final stock = <String, Map<String, int>>{};
    final fields = <String, Map<String, Object?>>{};
    for (var number = 0; number < job.parts.length; number++) {
      final step = await _db.runTransaction<_Step>(
        (txn) => _takePart(
          txn,
          job,
          number,
          whatIsLeft: whatIsLeft || number > 0,
          soldElsewhere: sold,
        ),
      );
      if (step.failure case final failure?) throw failure;
      if (step.wasThere) {
        done++;
        continue;
      }
      pieces += step.pieces;
      stayed.addAll(step.sold);
      billStays = billStays || step.billStays;
      stock.addAll(step.stock);
      fields.addAll(step.fields);
    }
    return TakenBack(
      pieces: pieces,
      sold: stayed,
      stock: stock,
      fields: fields,
      billStays: billStays,
      alreadyDone: done == job.parts.length,
    );
  }

  Future<_Step> _takePart(
    Transaction txn,
    _BackJob job,
    int number, {
    required bool whatIsLeft,
    required List<PutIn> soldElsewhere,
  }) async {
    final delivery = job.delivery;
    final first = number == 0;
    final mark = book.backMark(delivery.id, number);
    if ((await txn.get(mark)).exists) return const _Step.wasThere();

    final ids = job.parts[number];
    final putIn = {for (final id in ids) id: job.putIn[id] ?? const {}};
    final products = await _readAll(txn, ids);
    for (final data in products.values) {
      final converted = data['unitsConvertedAt'];
      if (converted != null &&
          safeTimestamp(converted).isAfter(delivery.savedAt)) {
        return _Step.failed(
          GoodsInException(
            '${safeString(data['name'])} is counted in another unit now. '
            'Change its stock by hand.',
          ),
        );
      }
    }
    final sold = _soldOf(putIn, products);
    if (sold.isNotEmpty && !whatIsLeft) {
      return _Step.failed(_soldProblem(putIn, sold));
    }
    // All that stays, in this part and in the others.
    final stays = <String, int>{};
    for (final row in [
      ...sold,
      for (final row in soldElsewhere)
        if (!putIn.containsKey(row.productId)) row,
    ]) {
      stays[row.productId] = (stays[row.productId] ?? 0) + row.pieces;
    }

    final billRef = first && delivery.billId.isNotEmpty
        ? _col('invoices').doc(delivery.billId)
        : null;
    final bill = switch (billRef == null
        ? null
        : (await txn.get(billRef)).data()) {
      final data? => InvoiceModel.fromMap(data, delivery.billId),
      null => null,
    };
    final owes = bill != null && !bill.isCancelled;
    if (owes && stays.isEmpty) {
      final later = bill.payments
          .where((p) => p.id != 'pay_${delivery.id}')
          .fold(0.0, (all, p) => all + p.amount);
      if (later > 0.005) {
        return _Step.failed(
          GoodsInException(
            'Money was paid on bill ${bill.invoiceNumber} since. Take that '
            'payment back first.',
          ),
        );
      }
    }
    final orderRef = first && job.ticks.isNotEmpty
        ? _col('purchaseOrders').doc(delivery.orderId)
        : null;
    final order = orderRef == null ? null : (await txn.get(orderRef)).data();
    // What of it waits for their van goes with it. What they have taken since
    // stays written down with them.
    final pile =
        first &&
            stays.isEmpty &&
            delivery.vendorId.isNotEmpty &&
            delivery.broken + delivery.missing > 0
        ? await PileInHand.read(
            txn,
            _company,
            supplierId: delivery.vendorId,
            supplierName: delivery.vendorName,
          )
        : null;

    final now = DateTime.now();
    if (pile?.takeDelivery(delivery.id) ?? false) {
      pile!.write(txn, userId: job.userId, userName: job.userName, at: now);
    }
    final stock = <String, Map<String, int>>{};
    final fields = <String, Map<String, Object?>>{};
    var pieces = 0;
    for (final MapEntry(key: id, value: data) in products.entries) {
      final places = countsOf(data['locationQuantities']);
      final rows = _whatGoes(putIn[id]!.values, sold);
      for (final row in rows) {
        pieces += row.pieces;
        final left = (places[row.place] ?? 0) - row.pieces;
        left > 0 ? places[row.place] = left : places.remove(row.place);
        txn.set(_col('transactions').doc(), _backRow(job, row, now).toMap());
      }
      // The sold pieces were bought at the new price.
      final patch = stays.containsKey(id)
          ? const <String, Object?>{}
          : _fieldsBack(data, job.before[id], delivery.vendorId);
      if (rows.isEmpty && patch.isEmpty) continue;
      if (rows.isNotEmpty) stock[id] = places;
      if (patch.isNotEmpty) fields[id] = patch;
      txn.update(_col('products').doc(id), {
        if (rows.isNotEmpty) ...{
          'quantity': _sum(places),
          'locationQuantities': places,
        },
        for (final MapEntry(:key, :value) in patch.entries)
          key: value ?? FieldValue.delete(),
        'updatedAt': Timestamp.fromDate(now),
      });
      if (safeDouble(patch['costPrice']) > 0) {
        _notePrice(
          txn,
          id,
          safeString(data['name']),
          [data['costPrice'], patch['costPrice']],
          delivery.id,
          job.userId,
          job.userName,
          now,
        );
      }
    }

    if (owes && stays.isEmpty) {
      txn.update(billRef!, {
        'status': InvoiceStatus.cancelled.name,
        'amountDue': 0,
        'updatedAt': Timestamp.fromDate(now),
      });
    }
    if (orderRef != null && order != null) {
      var back = PurchaseOrderModel.fromMap(order, delivery.orderId);
      // The last thing written comes off first.
      for (final tick in job.ticks.reversed) {
        back = goodsOffOrder(
          back,
          tick.steps,
          at: now,
          before: tick.before == 'draft' ? POStatus.draft : POStatus.sent,
          stays: stays,
        );
      }
      txn.update(orderRef, {
        ..._orderFields(back),
        if (stays.isEmpty && safeString(order['invoiceId']) == delivery.billId)
          'invoiceId': '',
        'lastGoodsIn': {
          ...safeMap(order['lastGoodsIn']),
          'id': delivery.id,
          'userId': job.userId,
          'changedAt': Timestamp.fromDate(now),
        },
        'updatedAt': Timestamp.fromDate(now),
      });
    }

    txn.set(mark, {
      'userId': job.userId,
      'of': delivery.id,
      if (first) ...{
        ...AuditLogModel(
          id: mark.id,
          action: 'goods_taken_back',
          entityType: 'Delivery',
          entityId: delivery.id,
          entityName: _titleOf(delivery.vendorName, delivery.things),
          userId: job.userId,
          userName: job.userName,
          changes: {
            'pieces': pieces,
            if (sold.isNotEmpty) 'soldAlready': piecesOf(sold),
          },
          timestamp: now,
        ).toMap(),
        GoodsInBook.back: delivery.id,
      },
    });
    return _Step(
      stock: stock,
      fields: fields,
      pieces: pieces,
      sold: sold,
      billStays: owes && stays.isNotEmpty,
    );
  }

  /// What of [putIn] is still there to go.
  static List<PutIn> _whatGoes(Iterable<PutIn> putIn, List<PutIn> sold) => [
    for (final row in putIn)
      if (row.pieces - _soldFrom(row, sold) case final n when n > 0)
        (productId: row.productId, name: row.name, place: row.place, pieces: n),
  ];

  static int _soldFrom(PutIn row, List<PutIn> sold) => piecesOf(
    sold.where((s) => s.productId == row.productId && s.place == row.place),
  );

  static StockTransactionModel _backRow(_BackJob job, PutIn row, DateTime at) {
    final from = job.delivery.vendorName;
    return StockTransactionModel(
      id: '',
      productId: row.productId,
      productName: row.name,
      // Not a stock out: every report sells those.
      type: TransactionType.adjustment,
      quantity: row.pieces,
      quantityDelta: -row.pieces,
      location: row.place,
      reason: from.isEmpty
          ? '${StockTransactionModel.undoReason}, goods taken back'
          : '${StockTransactionModel.undoReason}, goods from $from taken back',
      userId: job.userId,
      userName: job.userName,
      date: at,
      vendorId: job.delivery.vendorId,
      vendorName: from,
      deliveryId: job.delivery.id,
    );
  }

  /// The old values of the fields a delivery changed. Only where a field is still
  /// what the delivery wrote: whoever set another price since meant it.
  static Map<String, Object?> _fieldsBack(
    Map<String, dynamic> now,
    Map<String, List<Object?>>? before,
    String vendorId,
  ) {
    if (before == null) return const {};
    bool isOurs(Object? stored, String field) =>
        before[field] != null && _same(stored, before[field]!.last);
    final prices = safeMap(now['vendorPrices']);
    final days = safeMap(now['vendorPriceDays']);
    Map<String, dynamic> withOld(Map<String, dynamic> map, String field) => {
      for (final MapEntry(:key, :value) in map.entries)
        if (key != vendorId) key: value,
      vendorId: ?before[field]?.first,
    };
    return {
      for (final field in ['costPrice', 'lastVendorId', 'lastVendorName'])
        if (isOurs(now[field], field)) field: before[field]!.first,
      if (isOurs(prices[vendorId], 'vendorPrice')) ...{
        'vendorPrices': withOld(prices, 'vendorPrice'),
        'vendorPriceDays': withOld(days, 'vendorDay'),
      },
    };
  }

  /// Pieces of a delivery that are not free at their place any more.
  static List<PutIn> _soldOf(
    Map<String, Map<String, PutIn>> putIn,
    Map<String, Map<String, dynamic>> products,
  ) {
    final sold = <PutIn>[];
    for (final MapEntry(key: id, value: here) in putIn.entries) {
      final data = products[id];
      final places = countsOf(data?['locationQuantities']);
      final held = countsOf(data?['heldLocationQuantities']);
      for (final row in here.values) {
        final back = math.min(row.pieces, freeAtPlace(places, held, row.place));
        // The next place of the same product finds these gone.
        places[row.place] = (places[row.place] ?? 0) - back;
        if (back >= row.pieces) continue;
        sold.add((
          productId: id,
          name: safeString(data?['name'], row.name),
          place: row.place,
          pieces: row.pieces - back,
        ));
      }
    }
    return sold;
  }

  static GoodsSoldException _soldProblem(
    Map<String, Map<String, PutIn>> putIn,
    List<PutIn> sold,
  ) => GoodsSoldException(
    sold,
    left:
        piecesOf([for (final here in putIn.values) ...here.values]) -
        piecesOf(sold),
  );

  // --- Small things --------------------------------------------------------

  void _ready() {
    if (companyId.isEmpty) {
      throw const GoodsInException(
        'Your shop is still loading. Try again in a moment.',
      );
    }
  }

  /// Makes a product that came with a delivery, once. One in a commit: the rules
  /// count them.
  Future<void> _addProduct(String id, Map<String, dynamic> product) async {
    final capped = plan.limitFor(PlanLimitKeys.products) != null;
    final isFull = await _db.runTransaction<bool>((txn) async {
      final ref = _col('products').doc(id);
      if ((await txn.get(ref)).exists) return false;
      if (capped) {
        final company = (await txn.get(_company)).data() ?? const {};
        if (_atLimit(PlanLimitKeys.products, company)) return true;
      }
      txn.set(ref, _stored(product));
      txn.update(_company, {
        'counts.${PlanLimitKeys.products}': FieldValue.increment(1),
      });
      return false;
    });
    if (isFull) {
      throw PlanLimitException(
        key: PlanLimitKeys.products,
        limit: plan.limitFor(PlanLimitKeys.products)!,
        planLabel: plan.label,
      );
    }
  }

  static Map<String, List<GoodsLine>> _byProduct(Iterable<GoodsLine> lines) {
    final result = <String, List<GoodsLine>>{};
    for (final line in lines) {
      if (line.productId.isEmpty) continue;
      result.putIfAbsent(line.productId, () => []).add(line);
    }
    return result;
  }

  static GoodsIn _without(GoodsIn goods, List<GoodsLine> out) => out.isEmpty
      ? goods
      : goods.copyWith(
          lines: [
            for (final line in goods.lines)
              if (!out.contains(line)) line,
          ],
        );

  /// The first thing that is wrong with a delivery in several parts, before any
  /// of them is written.
  Future<GoodsInException?> _problemWith(_Job job) async {
    final goods = job.goods;
    // Half of it is in from a try that broke off. Go on with it.
    if ((await book.things(goods.id, 0).get()).exists) return null;
    if (goods.orderId.isNotEmpty && !job.again) {
      final order = (await _col(
        'purchaseOrders',
      ).doc(goods.orderId).get()).data();
      if (order != null && safeString(order['status']) != 'cancelled') {
        final moved = _movedOn(goods, order);
        if (moved != null) return moved;
      }
    }
    for (final part in job.parts) {
      final snaps = await Future.wait([
        for (final id in _byProduct(part).keys) _col('products').doc(id).get(),
      ]);
      final products = {for (final snap in snaps) snap.id: snap.data()};
      for (final line in part) {
        if (line.productId.isEmpty) continue;
        final data = products[line.productId];
        if (data == null || inUnitsOf(data, [line]) == null) {
          return _problemOf(line, data);
        }
      }
    }
    return null;
  }

  static GoodsInException _problemOf(
    GoodsLine line,
    Map<String, dynamic>? product,
  ) => GoodsInException(
    product == null
        ? '${line.name} is not in your products now. Take it off the list, or '
              'add it again.'
        : '${line.name} is counted in ${safeString(product['baseUnit'], 'pcs')} '
              'now, not in ${line.unit}. Write again how many came.',
  );

  static OrderMovedOnException? _movedOn(
    GoodsIn goods,
    Map<String, dynamic> order,
  ) {
    final seen = goods.orderSeen;
    if (seen == null) return null;
    final came = PurchaseOrderModel.fromMap(
      order,
      goods.orderId,
    ).items.fold(0, (n, i) => n + i.receivedQuantity);
    if (came <= seen) return null;
    final last = safeMap(order['lastGoodsIn']);
    return OrderMovedOnException(
      by: safeString(last['by']),
      at: last['at'] == null ? null : safeTimestamp(last['at']),
    );
  }

  static Map<String, double> _chargedFor(GoodsIn goods) => {
    for (final MapEntry(:key, :value) in _byProduct(goods.lines).entries)
      if (GoodsSums.priceOf(value, goods.tax) case final price?)
        key: price.charged,
  };

  static Map<String, Object?> _orderFields(PurchaseOrderModel order) {
    final map = order.toMap();
    return {
      'items': map['items'],
      'status': map['status'],
      'totalAmount': map['totalAmount'],
      'receivedDate': map['receivedDate'] ?? FieldValue.delete(),
    };
  }

  static Map<String, dynamic> _lineOf(
    _Job job,
    String id,
    String action,
    DateTime at,
  ) => AuditLogModel(
    id: id,
    action: action,
    entityType: 'Delivery',
    entityId: job.goods.id,
    entityName: _titleOf(job.goods.vendorName, job.goods.things),
    userId: job.userId,
    userName: job.userName,
    changes: {
      'things': job.goods.things,
      'pieces': job.goods.pieces,
      if (job.goods.broken > 0) 'broken': job.goods.broken,
      if (job.goods.missing > 0) 'missing': job.goods.missing,
      if (job.goods.bill != null) 'total': job.goods.bill!.total,
    },
    timestamp: at,
  ).toMap();

  static String _titleOf(String vendorName, int things) => [
    if (vendorName.isNotEmpty) vendorName,
    '$things ${things == 1 ? 'thing' : 'things'}',
  ].join(', ');

  /// For the history: "From Sharma Traders, bill 4471".
  static String _reasonOf(GoodsIn goods) {
    final number = goods.bill?.number ?? '';
    final words = [
      if (goods.vendorName.isNotEmpty) 'from ${goods.vendorName}',
      if (number.isNotEmpty) 'bill $number',
    ].join(', ');
    return words.isEmpty ? '' : words[0].toUpperCase() + words.substring(1);
  }

  void _notePrice(
    Transaction txn,
    String id,
    String name,
    List<Object?> change,
    String deliveryId,
    String userId,
    String userName,
    DateTime at,
  ) => txn.set(
    _col('priceHistory').doc(),
    PriceHistoryModel(
      id: '',
      productId: id,
      productName: name,
      field: 'costPrice',
      oldValue: safeDouble(change.first),
      newValue: safeDouble(change.last),
      changedBy: userId,
      changedByName: userName,
      timestamp: at,
      changeId: deliveryId,
    ).toMap(),
  );

  bool _atLimit(String key, Map<String, dynamic> company) {
    final stored = safeMap(company['counts'])[key];
    if (stored is! num) return false;
    return PlanLimits.check(plan, key, stored.toInt()).isBlocked;
  }

  DocumentReference<Map<String, dynamic>> get _counters =>
      _col('billingSequences').doc('default');

  /// Where the numbers of the bills stand, or null when the plan is full.
  Future<({bool exists, Map<String, dynamic> now})?> _readCounter(
    Transaction txn,
  ) async {
    final stored = (await txn.get(_counters)).data();
    final needsCompany =
        stored == null || plan.limitFor(PlanLimitKeys.invoices) != null;
    final company = needsCompany
        ? (await txn.get(_company)).data() ?? const <String, dynamic>{}
        : const <String, dynamic>{};
    if (_atLimit(PlanLimitKeys.invoices, company)) return null;
    return (
      exists: stored != null,
      // Workspaces from before the sequence document start from the counter in
      // their billing settings.
      now: stored ?? safeMap(safeMap(company['settings'])['billing']),
    );
  }

  String _takeNumber(
    Transaction txn,
    ({bool exists, Map<String, dynamic> now}) counter,
    String prefix,
  ) {
    final next = safeInt(counter.now['nextPurchaseNumber'], 1);
    final counters = {
      'nextInvoiceNumber': safeInt(counter.now['nextInvoiceNumber'], 1),
      'nextPurchaseNumber': next + 1,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    counter.exists
        ? txn.update(_counters, counters)
        : txn.set(_counters, counters);
    return BillingSettings.documentNumber(prefix, next);
  }

  /// Reads products side by side, twenty at a time.
  Future<Map<String, Map<String, dynamic>>> _readAll(
    Transaction txn,
    Iterable<String> ids,
  ) async {
    final found = <String, Map<String, dynamic>>{};
    final all = ids.toList();
    for (var i = 0; i < all.length; i += 20) {
      final snaps = await Future.wait([
        for (final id in all.skip(i).take(20))
          txn.get(_col('products').doc(id)),
      ]);
      for (final snap in snaps) {
        if (snap.data() case final data?) found[snap.id] = data;
      }
    }
    await PlaceNames.learn(txn, _company, found.values);
    return found;
  }

  /// A phone with a wrong clock must not write goods into next year.
  static DateTime _dayOf(DateTime at, DateTime now) =>
      at.isAfter(now) || now.difference(at).inDays > 60 ? now : at;

  static Map<String, dynamic> _stored(Map<String, dynamic> map) =>
      safeMap(documentFromJson(documentToJson(map)));

  static int _sum(Map<String, int> counts) =>
      counts.values.fold(0, (a, b) => a + b);

  static bool _same(Object? a, Object? b) => a is num && b is num
      ? (a - b).abs() < 0.0005
      : a == b || (a ?? '') == (b ?? '');

  /// [all] in steps of [perPart].
  static List<List<T>> _inParts<T>(List<T> all) => [
    for (var i = 0; i < math.max(1, all.length); i += perPart)
      all.sublist(i, math.min(i + perPart, all.length)),
  ];
}

/// One delivery on its way into the database.
class _Job {
  _Job({
    required this.goods,
    required this.finishes,
    required this.userId,
    required this.userName,
    required this.mayMakeBill,
    required this.again,
    required this.nobodyToAsk,
  });

  final GoodsIn goods;

  /// It is in already, and its prices are written now.
  final bool finishes;
  final String userId;
  final String userName;
  final bool mayMakeBill;
  final bool again;
  final bool nobodyToAsk;

  String get countedBy => goods.byName.isEmpty ? userName : goods.byName;

  /// Once the first part is in, the rest has to follow whatever is found.
  bool get mayLeaveOut => nobodyToAsk || parts.length > 1;

  /// All lines of one product stay together: its price is worked out from all
  /// of them.
  late final List<List<GoodsLine>> parts = () {
    final groups = <String, List<GoodsLine>>{};
    for (final (i, line) in goods.lines.indexed) {
      final key = line.productId.isEmpty ? '#$i' : line.productId;
      groups.putIfAbsent(key, () => []).add(line);
    }
    return [
      for (final part in GoodsInService._inParts(groups.values.toList()))
        [for (final group in part) ...group],
    ];
  }();
}

/// One delivery on its way out again: all that was written for it, together.
class _BackJob {
  _BackJob(
    this.delivery,
    this._notes, {
    required this.userId,
    required this.userName,
  });

  final Delivery delivery;
  final List<DeliveryNote> _notes;
  final String userId;
  final String userName;

  /// What came with it could not be read.
  bool get isUnknown => _notes.isEmpty;

  /// By product and place.
  late final Map<String, Map<String, PutIn>> putIn = () {
    final result = <String, Map<String, PutIn>>{};
    for (final note in _notes) {
      for (final row in note.putIn) {
        final here = result.putIfAbsent(row.productId, () => {});
        // The place can have another name since.
        final place = PlaceNames.now.of(row.place);
        here[place] = (
          productId: row.productId,
          name: row.name,
          place: place,
          pieces: row.pieces + (here[place]?.pieces ?? 0),
        );
      }
    }
    return result;
  }();

  /// Prices written later stand on top of the first ones: what a field had
  /// before the first of them, and what the last one made of it.
  late final Map<String, Map<String, List<Object?>>> before = () {
    final result = <String, Map<String, List<Object?>>>{};
    for (final note in _notes) {
      note.before.forEach((id, fields) {
        final mine = result.putIfAbsent(id, () => {});
        fields.forEach((field, change) {
          mine[field] = [(mine[field] ?? change).first, change.last];
        });
      });
    }
    return result;
  }();

  late final List<({String before, List<OrderStep> steps})> ticks = [
    for (final note in _notes) ?note.order,
  ];

  late final List<List<String>> parts = GoodsInService._inParts(
    {...putIn.keys, ...before.keys}.toList(),
  );
}

/// What one transaction did.
class _Step {
  const _Step({
    this.wasThere = false,
    this.failure,
    this.stock = const {},
    this.fields = const {},
    this.leftOut = const [],
    this.bill,
    this.billLeft = false,
    this.billStays = false,
    this.orderGone = false,
    this.pieces = 0,
    this.sold = const [],
  });

  /// It had gone through before.
  const _Step.wasThere() : this(wasThere: true);
  const _Step.failed(GoodsInException failure) : this(failure: failure);

  final bool wasThere;
  final GoodsInException? failure;
  final Map<String, Map<String, int>> stock;
  final Map<String, Map<String, Object?>> fields;
  final List<GoodsLine> leftOut;
  final InvoiceModel? bill;
  final bool billLeft;
  final bool billStays;
  final bool orderGone;
  final int pieces;
  final List<PutIn> sold;
}
