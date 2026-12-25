import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/billing_settings_model.dart';
import '../../models/delivery.dart';
import '../../models/goods_draft.dart';
import '../../models/goods_in.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../models/vendor_model.dart';
import '../../services/brought_before.dart';
import '../../services/goods_draft_store.dart';
import '../../services/goods_from_photo.dart' show MakeNew, vendorNamed;
import '../../services/goods_from_words.dart';
import '../../services/goods_message.dart';
import '../../services/goods_sums.dart';
import '../../services/total_check.dart';
import '../../utils/gst_helpers.dart';

/// What the page needs to know of the shop. Functions, because all of it can
/// change while somebody counts.
class GoodsShop {
  const GoodsShop({
    required this.companyId,
    required this.userId,
    required this.userName,
    required this.products,
    required this.history,
    required this.vendors,
    required this.billing,
    required this.orderById,
    required this.startPlace,
    this.asked = _nothingAsked,
    this.seesPrices = true,
    this.makesBills = true,
  });

  final String companyId;
  final String userId;
  final String userName;
  final List<ProductModel> Function() products;
  final List<StockTransactionModel> Function() history;
  final List<VendorModel> Function() vendors;
  final BillingSettings Function() billing;
  final PurchaseOrderModel? Function(String id) orderById;

  /// Lists that went to a supplier and have not all come, for whoever may take them
  /// in.
  final List<PurchaseOrderModel> Function() asked;
  static List<PurchaseOrderModel> _nothingAsked() => const [];

  /// The place goods go to until somebody says another one.
  final String Function() startPlace;

  /// Without it nobody sees or types what was paid, and the owner writes the
  /// prices later.
  final bool seesPrices;

  /// Bills are on in this shop, and this person may make them.
  final bool makesBills;
}

/// A delivery while it is being counted.
///
/// Every change is kept on the device at once. Nobody is asked "Leave without
/// saving?": the list stands there again when they come back.
class GoodsInController extends ChangeNotifier {
  GoodsInController({
    required this.shop,
    required this.newDeliveryId,
    GoodsDraftStore store = const GoodsDraftStore(),
    DateTime Function()? now,
  }) : _store = store,
       _now = now ?? DateTime.now;

  final GoodsShop shop;
  final String Function() newDeliveryId;
  final GoodsDraftStore _store;
  final DateTime Function() _now;

  GoodsDraft? _draft;
  List<GoodsDraft> _others = const [];
  int _lineNumber = 0;
  bool _disposed = false;

  /// The line that was added or changed last, to show it.
  String lastTouched = '';

  bool get isReady => _draft != null;
  GoodsDraft get draft => _draft!;

  /// Other deliveries that were begun on this device and are not in yet.
  List<GoodsDraft> get others => _others;

  // --- Beginning -----------------------------------------------------------

  /// A list that was left for a customer is gone on with. After this long it is
  /// another van that stands there.
  static const goOnWithin = Duration(hours: 3);

  /// Opens the delivery [start] is about: the one that was begun already, or a
  /// new one.
  Future<void> begin(GoodsInStart start) async {
    final kept = [
      for (final draft in await _store.load(shop.companyId, shop.userId))
        if (!draft.finishes) draft,
    ];
    final same = start.draftId.isNotEmpty
        ? kept.where((d) => d.id == start.draftId).firstOrNull
        : start.orderId.isNotEmpty
        ? kept.where((d) => d.orderId == start.orderId).firstOrNull
        : start.vendorId.isNotEmpty
        ? kept.where((d) => d.vendorId == start.vendorId).firstOrNull
        : start.productIds.isNotEmpty
        ? null
        : kept
              .where((d) => _now().difference(d.touchedAt) < goOnWithin)
              .firstOrNull;
    if (same != null) {
      open(same, among: kept);
      return;
    }
    var fresh = GoodsDraft(
      id: newDeliveryId(),
      startedAt: _now(),
      vendorId: start.vendorId,
      vendorName: start.vendorName,
      orderId: start.orderId,
      place: shop.startPlace(),
    );
    final order = start.orderId.isEmpty ? null : shop.orderById(start.orderId);
    if (order != null) fresh = _withOrder(fresh, order);
    if (start.productIds.isNotEmpty) fresh = _withProducts(fresh, start);
    open(fresh, among: kept);
  }

  GoodsDraft _withProducts(GoodsDraft draft, GoodsInStart start) {
    final products = [for (final id in start.productIds) ?productById(id)];
    final only = products.length == 1 ? products.single : null;
    return draft.copyWith(
      // One thing alone mostly comes from whom it always comes.
      vendorId: draft.vendorId.isEmpty ? only?.preferredVendorId : null,
      vendorName: draft.vendorId.isEmpty ? only?.preferredVendorName : null,
      lines: [for (final p in products) DraftLine.of(p, id: _nextId())],
    );
  }

  Delivery? _delivery;

  /// Prices are written for goods that are in already.
  bool get finishes => _delivery != null;

  /// Of these goods all is known but their bill, which came later.
  bool get onlyTheirBill => switch (_delivery) {
    final delivery? => !delivery.isOpen,
    null => false,
  };

  /// Opens [delivery] to write what was left open on it. What was typed for it
  /// before stands there again.
  Future<void> beginFinishing(Delivery delivery) async {
    _delivery = delivery;
    final kept = await _store.load(shop.companyId, shop.userId);
    final same = kept
        .where((d) => d.finishes && d.id == delivery.id)
        .firstOrNull;
    open(same ?? _draftOf(delivery), among: const []);
  }

  /// The list of a delivery that was taken back, to put right what was wrong with
  /// it. It goes in as another one: the first stays in the book as taken back.
  void openAgain(GoodsDraft taken) {
    open(taken.asNew(newDeliveryId(), _now()));
    _set(draft);
  }

  /// The same for one from another day, as it stands in the book.
  Future<void> beginAgain(Delivery delivery) async {
    final kept = await _store.load(shop.companyId, shop.userId);
    var list = _draftOf(delivery).asNew(newDeliveryId(), _now());
    final order = shop.orderById(delivery.orderId);
    if (order != null) {
      final came = {for (final line in list.lines) line.productId: line};
      final asked = _withOrder(
        GoodsDraft(id: list.id, startedAt: _now(), orderId: order.id),
        order,
      );
      list = asked.copyWith(
        place: list.place,
        total: list.total,
        billNumber: list.billNumber,
        billDate: list.billDate,
        paid: list.paid,
        method: list.method,
        lines: [
          for (final line in asked.lines)
            // What was asked for and had not come still has not.
            came.remove(line.productId)?.copyWith(asked: line.asked) ??
                line.copyWith(came: false),
          ...came.values,
        ],
      );
    }
    open(
      list,
      among: [
        for (final draft in kept)
          if (!draft.finishes) draft,
      ],
    );
    _set(list);
  }

  GoodsDraft _draftOf(Delivery delivery) => GoodsDraft(
    id: delivery.id,
    startedAt: _now(),
    vendorId: delivery.vendorId,
    vendorName: delivery.vendorName,
    place: delivery.place,
    total: delivery.bill?.total,
    billNumber: delivery.bill?.number ?? '',
    billDate: delivery.bill?.date,
    paid: delivery.bill?.paid,
    method: delivery.bill?.method ?? 'cash',
    finishes: true,
    lines: [
      for (final (i, line) in delivery.lines.indexed) _typedAs(line, id: 'd$i'),
    ],
  );

  DraftLine _typedAs(GoodsLine line, {required String id}) {
    final product = productById(line.productId);
    final bare = product == null
        ? DraftLine(
            id: id,
            productId: line.productId,
            name: line.name,
            unit: line.unit,
          )
        : DraftLine.of(product, id: id);
    Count count(int pieces) => Count.of(pieces, inBox: bare.inBox);
    final typed = bare.copyWith(
      paid: count(line.paid),
      free: count(line.free),
      missing: count(line.missing),
      broken: count(line.broken),
      place: line.place,
    );
    final amount = line.amount;
    return amount == null ? typed : typed.comingTo(amount);
  }

  /// Opens a list that was read off a photo. It is kept at once: reading it again
  /// takes a minute.
  Future<void> beginWith(GoodsDraft read) async {
    final kept = await _store.load(shop.companyId, shop.userId);
    open(
      read,
      among: [
        for (final draft in kept)
          if (!draft.finishes) draft,
      ],
    );
    _set(read);
  }

  /// Somebody looked at [line], and it is right as it stands.
  void looked(DraftLine line) {
    if (line.look.isNotEmpty) change(line.copyWith(look: ''));
  }

  /// Goes to another delivery that was begun, or to [draft].
  void open(GoodsDraft draft, {List<GoodsDraft>? among}) {
    final before = _draft;
    _draft = draft;
    _others = [
      for (final other
          in among ??
              [if (before != null && !before.isEmpty) before, ..._others])
        if (other.id != draft.id) other,
    ];
    // Looking at a list is no reason to keep it.
    if (!_disposed) notifyListeners();
  }

  /// A second van, while the first one still waits to be counted.
  void beginAnother() {
    final now = draft;
    open(
      GoodsDraft(
        id: newDeliveryId(),
        startedAt: _now(),
        place: shop.startPlace(),
      ),
      among: [if (!now.isEmpty) now, ..._others],
    );
  }

  GoodsDraft _withOrder(GoodsDraft draft, PurchaseOrderModel order) {
    final lines = <DraftLine>[];
    for (final item in order.items) {
      final open = item.quantity - item.receivedQuantity;
      if (open <= 0 || item.productId.isEmpty) continue;
      final product = productById(item.productId);
      final line = product == null
          ? DraftLine(
              id: _nextId(),
              productId: item.productId,
              name: item.productName,
            )
          : DraftLine.of(product, id: _nextId());
      lines.add(
        line.copyWith(
          asked: open,
          paid: Count.of(open, inBox: line.inBox),
        ),
      );
    }
    return draft.copyWith(
      vendorId: order.vendorId,
      vendorName: order.vendorName,
      orderSeen: order.items.fold<int>(0, (n, i) => n + i.receivedQuantity),
      lines: lines,
    );
  }

  // --- What is known -------------------------------------------------------

  List<ProductModel>? _indexed;
  Map<String, ProductModel> _byId = const {};

  ProductModel? productById(String id) {
    final products = shop.products();
    if (!identical(products, _indexed)) {
      _indexed = products;
      _byId = {for (final p in products) p.id: p};
    }
    return _byId[id];
  }

  /// The suppliers, whoever probably came first: those who were asked, then those
  /// who come on such a day.
  List<VendorModel> get suppliers {
    final all = [
      for (final v in shop.vendors())
        if (v.isActive) v,
    ];
    final likely = likelySuppliers(shop.history(), now: _now());
    final asked = {for (final order in shop.asked()) order.vendorId};
    final order = {
      for (final (i, id) in [
        ...likely.where(asked.contains),
        ...asked.where((id) => !likely.contains(id)),
        ...likely.where((id) => !asked.contains(id)),
      ].indexed)
        id: i,
    };
    return all..sort((a, b) {
      final x = order[a.id] ?? 1 << 20;
      final y = order[b.id] ?? 1 << 20;
      return x != y
          ? x.compareTo(y)
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  }

  VendorModel? get supplier {
    for (final v in shop.vendors()) {
      if (v.id == draft.vendorId) return v;
    }
    return null;
  }

  (String, List<StockTransactionModel>, List<ProductModel>)? _knownFor;
  List<BroughtBefore> _known = const [];

  /// All they have brought before, whether it is on the list or not.
  List<BroughtBefore> get known {
    final history = shop.history();
    final products = shop.products();
    final last = _knownFor;
    if (last == null ||
        last.$1 != draft.vendorId ||
        !identical(last.$2, history) ||
        !identical(last.$3, products)) {
      _knownFor = (draft.vendorId, history, products);
      _known = broughtBefore(
        draft.vendorId,
        history: history,
        products: products,
      );
    }
    return _known;
  }

  /// What they usually bring and that is not on the list yet.
  List<BroughtBefore> get usual {
    final listed = {for (final line in draft.lines) line.productId};
    return [
      for (final one in known)
        if (!listed.contains(one.product.id)) one,
    ];
  }

  /// The supplier's price for one piece the last time, as this paper would
  /// write it. Falls back to what the shop paid last, to anybody. Null for who may
  /// not know it, so that no page can tell them by a comparison.
  double? lastPriceOf(DraftLine line) {
    if (!shop.seesPrices) return null;
    final product = productById(line.productId);
    if (product == null) return null;
    final price =
        _toldPrice(line) ??
        product.vendorPrices[draft.vendorId] ??
        product.costPrice;
    if (price <= 0) return null;
    return GoodsSums.onPaper(price, tax.rateOf(line.toLine()), tax);
  }

  /// Whether [lastPriceOf] is what they wrote back that it costs now, see
  /// `BuyListService.answer`.
  bool isPriceTold(DraftLine line) =>
      shop.seesPrices && _toldPrice(line) != null;

  double? _toldPrice(DraftLine line) {
    final id = draft.orderId.isEmpty ? _delivery?.orderId ?? '' : draft.orderId;
    final order = id.isEmpty ? null : shop.orderById(id);
    if (order?.answeredAt == null) return null;
    for (final asked in order!.items) {
      if (asked.productId == line.productId &&
          asked.priceBefore != null &&
          asked.unitPrice > 0 &&
          // A helper counted the goods, and nobody has written a price since.
          (asked.receivedQuantity == 0 || (_delivery?.pricesLeft ?? false))) {
        return asked.unitPrice;
      }
    }
    return null;
  }

  // --- Changing ------------------------------------------------------------

  void chooseSupplier(String id, String name) {
    _set(draft.copyWith(vendorId: id, vendorName: name));
  }

  void choosePlace(String place) => _set(draft.copyWith(place: place));

  /// What the supplier at the door was asked for and has not brought yet, the
  /// oldest list first. Nothing once one of them is the list that is counted.
  List<PurchaseOrderModel> get askedOfThem =>
      finishes || draft.orderId.isNotEmpty || draft.vendorId.isEmpty
      ? const []
      : ([
          for (final order in shop.asked())
            if (order.vendorId == draft.vendorId) order,
        ]..sort((a, b) => a.askedOn.compareTo(b.askedOn)));

  /// Counts against [order], as if the page had been opened from it. What is on the
  /// list already stays as it was counted. Gives back how to undo that.
  VoidCallback countAgainst(PurchaseOrderModel order) {
    final before = draft;
    final asked = _withOrder(before.copyWith(orderId: order.id), order);
    final theirs = {for (final line in asked.lines) line.productId};
    _set(
      asked.copyWith(
        lines: [
          for (final line in asked.lines)
            before.lines
                    .where((counted) => counted.productId == line.productId)
                    .firstOrNull
                    ?.copyWith(asked: line.asked) ??
                line,
          for (final line in before.lines)
            if (!theirs.contains(line.productId)) line,
        ],
      ),
    );
    return () => _set(before);
  }

  /// The line of [product], new or the one that is there already.
  DraftLine take(ProductModel product, {Count? paid}) {
    final there = draft.lines
        .where((line) => line.productId == product.id)
        .firstOrNull;
    if (there != null) {
      lastTouched = there.id;
      if (paid == null) return there;
      final more = there.copyWith(came: true, paid: _add(there, paid));
      change(more);
      return more;
    }
    final line = DraftLine.of(
      product,
      id: _nextId(),
    ).copyWith(paid: paid ?? const Count());
    add(line);
    return line;
  }

  static Count _add(DraftLine line, Count more) => Count(
    boxes: line.paid.boxes + more.boxes,
    loose: line.paid.loose + more.loose,
  );

  /// One tap: as much as the last time.
  DraftLine takeAsLastTime(BroughtBefore one) {
    final product = one.product;
    return take(
      product,
      paid: Count.of(
        one.pieces,
        inBox: product.hasPackUnit ? product.unitsPerPack : 1,
      ),
    );
  }

  /// Something that is in no list. With [product] it is made together with the
  /// delivery, without one it is a note for the owner.
  DraftLine takeNew(String name, {ProductModel? product, DraftLine? as}) {
    // What was typed with the name counts too: "sugar 10 pcs 420".
    final said = as ?? DraftLine(id: _nextId(), name: name.trim());
    final line = product == null
        ? said.copyWith(name: name.trim(), said: '')
        : said.meaning(product).copyWith(newProduct: product.toMap(), said: '');
    add(line);
    return line;
  }

  /// Puts [read] on the list: a list that was pasted, or a line that says how many
  /// as well. Something that is there already gets more.
  void takeAll(List<DraftLine> read) {
    mark();
    final lines = [...draft.lines];
    for (final line in read) {
      final at = line.isNote
          ? -1
          : lines.indexWhere((l) => l.productId == line.productId);
      if (at < 0) {
        lines.add(line);
        lastTouched = line.id;
        continue;
      }
      lines[at] = lines[at].copyWith(
        came: true,
        paid: _add(lines[at], line.paid),
        price: line.price,
        per: line.price == null ? null : line.per,
      );
      lastTouched = lines[at].id;
    }
    _set(draft.copyWith(lines: lines));
    mark();
  }

  /// The name in what somebody typed: "sugar" in "sugar 10 pcs 420".
  String nameIn(String words) => read(words).firstOrNull?.name ?? words;

  /// The lines that [text] says, or none when it says nothing with a number. With
  /// [makeNew] something like nothing in the shop is a new product.
  List<DraftLine> read(String text, {MakeNew? makeNew}) {
    final message = GoodsMessage.of(text);
    return message.saysGoods ? _goodsIn(message, makeNew: makeNew) : const [];
  }

  List<DraftLine> _goodsIn(
    GoodsMessage message, {
    MakeNew? makeNew,
    String Function()? newId,
  }) => goodsFromWords(
    message,
    products: shop.products(),
    usual: {for (final one in known) one.product.id},
    newId: newId ?? _nextId,
    lastPrice: (p) => lastPriceOf(DraftLine.of(p, id: '')),
    makeNew: makeNew,
  );

  /// Puts what [text] says on the list: one line, or all that a supplier wrote. The
  /// total at its foot checks the list, and the name under it says who came. Gives
  /// back how many lines those were.
  int takeWords(String text, {MakeNew? makeNew}) {
    var message = GoodsMessage.of(text);
    if (!message.saysGoods) return 0;
    VendorModel? from;
    final signed = <int>{};
    for (final line in message.list.lines) {
      // At the top it stands like a heading, at the foot like one more thing.
      from ??= _signedBy(line.category);
      if (line.count != null || line.loose.isNotEmpty) continue;
      if (_signedBy(line.name) case final vendor?) {
        from = vendor;
        signed.add(line.number);
      }
    }
    if (from != null && draft.vendorName.isEmpty) {
      chooseSupplier(from.id, from.name);
    }
    if (signed.isNotEmpty) message = message.without(signed);
    final read = _goodsIn(message, makeNew: makeNew);
    // One line without a product is a name to look for, and no list.
    if (read.isEmpty || read.length == 1 && read.single.isNote) return 0;
    takeAll(read);
    if (shop.seesPrices) {
      if (message.total != null && draft.total == null) {
        setTotal(message.total);
      }
      if (message.billNumber.isNotEmpty && draft.billNumber.isEmpty) {
        setBill(number: message.billNumber);
      }
    }
    return read.length;
  }

  /// The supplier [words] are the name of. One word of it is not enough, unless it
  /// is all: "Masala" over ten lines is a shelf, and not Mangal Masala Udyog.
  VendorModel? _signedBy(String words) {
    final name = words.trim();
    if (name.isEmpty) return null;
    final vendor = vendorNamed(name, shop.vendors());
    return name.contains(' ') ||
            vendor?.name.trim().toLowerCase() == name.toLowerCase()
        ? vendor
        : null;
  }

  /// More of the products are here than when these lines were read. Names that
  /// stood for nothing are looked for again, under the words they were typed with.
  /// What is still nothing becomes new with [makeNew], as in [read], or a question.
  void lookAgain({MakeNew? makeNew}) {
    final usual = {for (final one in known) one.product.id};
    final lines = [
      for (final line in draft.lines) _again(line, usual, makeNew),
    ];
    if (listEquals(lines, draft.lines)) return;
    _set(draft.copyWith(lines: lines));
  }

  DraftLine _again(DraftLine line, Set<String> usual, MakeNew? makeNew) {
    if (!line.isNote) {
      final product = productById(line.productId);
      // It stood here by its name alone, and nobody knew of its boxes.
      return product == null || line.hasBox || !product.hasPackUnit
          ? line
          : line.onto(product).copyWith(taxRate: line.taxRate);
    }
    if (line.said.isNotEmpty && !line.isTyped && !draft.isRead) {
      final read = _goodsIn(
        GoodsMessage.of(line.said),
        makeNew: makeNew,
        // It keeps its id: somebody may be typing in it right now.
        newId: () => line.id,
      );
      if (read.length == 1) return read.single;
    }
    final product = whichProduct(line.name, shop.products(), usual: usual);
    return product != null
        ? line.meaning(product)
        : makeNew == null || line.said.isNotEmpty
        ? line
        : line.copyWith(said: line.name);
  }

  void add(DraftLine line, {int? at}) {
    final lines = [...draft.lines];
    lines.insert(at ?? lines.length, line);
    lastTouched = line.id;
    _set(draft.copyWith(lines: lines));
  }

  void change(DraftLine line) {
    lastTouched = line.id;
    final before = draft.lines.where((l) => l.id == line.id).firstOrNull;
    // Whoever wrote another number has looked at the paper.
    if (before != null &&
        before.productId == line.productId &&
        (before.paid != line.paid ||
            before.free != line.free ||
            before.price != line.price)) {
      line = line.copyWith(look: '', isTyped: true);
    }
    _set(
      draft.copyWith(
        lines: [
          for (final other in draft.lines) other.id == line.id ? line : other,
        ],
      ),
    );
  }

  /// Takes a line off and gives back what puts it there again.
  VoidCallback remove(String id) {
    final at = draft.lines.indexWhere((line) => line.id == id);
    if (at < 0) return () {};
    final line = draft.lines[at];
    _set(draft.copyWith(lines: [...draft.lines]..removeAt(at)));
    return () => add(line, at: at.clamp(0, draft.lines.length));
  }

  // --- Back, step by step ----------------------------------------------------

  final _marks = <GoodsDraft>[];

  /// A line was finished: [undoLast] comes back to here.
  void mark() {
    if (_marks.isNotEmpty && identical(_marks.last.lines, draft.lines)) return;
    _marks.add(draft);
    if (_marks.length > 60) _marks.removeAt(0);
  }

  /// Takes back what was done to the list last. False when there is nothing.
  bool undoLast() {
    while (_marks.isNotEmpty && identical(_marks.last.lines, draft.lines)) {
      _marks.removeLast();
    }
    if (_marks.isEmpty) return false;
    _set(draft.copyWith(lines: _marks.last.lines));
    return true;
  }

  void setTotal(double? total) => _set(
    total == null
        ? draft.copyWith(withoutTotal: true, withoutAcceptedGap: true)
        : draft.copyWith(total: total, withoutAcceptedGap: true),
  );

  /// [paid] null means nobody has said it yet, 0 means they get it later.
  void setPaid(double? paid, {String? method}) => _set(
    paid == null
        ? draft.copyWith(withoutPaid: true, method: method)
        : draft.copyWith(paid: paid, method: method),
  );

  void setBill({String? number, DateTime? date}) =>
      _set(draft.copyWith(billNumber: number, billDate: date));

  void setRestIsComing(bool value) => _set(draft.copyWith(restIsComing: value));

  // --- Money ---------------------------------------------------------------

  GoodsTax get tax {
    final settings = shop.billing();
    final on = settings.billingEnabled && settings.enableTax;
    final foot = draft.footRate;
    return GoodsTax(
      onBills: on,
      usualRate: foot ?? (on ? settings.defaultTaxRate : 0),
      onPaper:
          draft.gstInside ??
          (foot == null && (settings.costIncludesTax ?? false)),
      inCosts: settings.costIncludesTax,
    );
  }

  /// A line the way the sums want it. In a shop without GST a product's own rate
  /// says nothing about this paper.
  GoodsLine _asLine(DraftLine line) {
    final typed = line.toLine(withPrice: shop.seesPrices);
    return tax.onBills
        ? typed
        : GoodsLine(
            productId: typed.productId,
            name: typed.name,
            unit: typed.unit,
            paid: typed.paid,
            free: typed.free,
            missing: typed.missing,
            broken: typed.broken,
            amount: typed.amount,
            hsnCode: typed.hsnCode,
            place: typed.place,
          );
  }

  /// What a line comes to on the paper: by its typed price, or by the price of
  /// the last time.
  ({double amount, bool isTyped})? amountOf(DraftLine line) {
    if (!shop.seesPrices) return null;
    if (line.amount case final amount?) return (amount: amount, isTyped: true);
    final last = lastPriceOf(line);
    return last == null || line.pieces == 0
        ? null
        : (amount: GoodsSums.paise(last * line.pieces), isTyped: false);
  }

  /// What the whole list comes to, and how many things have no price at all.
  ({double sum, double gst, int without}) get comesTo {
    var sum = 0.0;
    var gst = 0.0;
    var without = 0;
    for (final line in draft.counted) {
      if (line.pieces == 0) continue;
      final amount = amountOf(line)?.amount;
      if (amount == null) {
        without++;
        continue;
      }
      sum += amount;
      if (!tax.onPaper) gst += amount * tax.rateOf(_asLine(line)) / 100;
    }
    return (sum: GoodsSums.paise(sum + gst), gst: gst, without: without);
  }

  /// What the total on the paper says about the list. Null when nobody has typed
  /// it.
  TotalCheck? get check {
    final total = draft.total;
    if (total == null || total <= 0 || !shop.seesPrices) return null;
    final lines = draft.counted.toList();
    final result = checkTotal(
      total,
      [
        for (final line in lines)
          LineToCheck(
            _asLine(line),
            inBox: line.inBox,
            countedInBoxes: line.paid.boxes > 0 && line.paid.loose == 0,
            pricedPer: line.per,
            lastPrice: lastPriceOf(line),
            asked: line.asked,
          ),
      ],
      tax,
      usual: [
        for (final one in usual)
          if (one.pieces > 0)
            if (lastPriceOf(DraftLine.of(one.product, id: '')) case final each?)
              (
                productId: one.product.id,
                name: one.product.name,
                pieces: one.pieces,
                each: each,
              ),
      ],
    );
    final accepted = draft.acceptedGap;
    if (accepted != null && (result.gap - accepted).abs() <= 1) {
      return TotalCheck(
        state: TotalState.right,
        gap: result.gap,
        assumed: result.assumed,
      );
    }
    return result;
  }

  /// The line [index] of the last [check] is about.
  DraftLine lineAt(int index) => draft.counted.elementAt(index);

  /// Does what [hunch] says. [notHere] is for a number that is higher on the
  /// paper: the rest was not in the cart.
  void follow(Hunch hunch, {bool notHere = false}) {
    switch (hunch) {
      case WrongCount(:final index, :final paid):
        final line = lineAt(index);
        final count = Count.of(paid, inBox: line.inBox);
        change(
          notHere && paid > line.pieces
              ? line.copyWith(
                  paid: count,
                  missing: Count(
                    loose: line.missing.pieces(line.inBox) + paid - line.pieces,
                  ),
                )
              : line.copyWith(paid: count),
        );
      case WrongPrice(:final index, :final amount):
        change(lineAt(index).comingTo(amount));
      case TooMany(:final index):
        remove(lineAt(index).id);
      case LeftOut(:final thing):
        final product = productById(thing.productId);
        if (product == null) return;
        take(
          product,
          paid: Count.of(
            thing.pieces,
            inBox: product.hasPackUnit ? product.unitsPerPack : 1,
          ),
        );
      case Discount() || OtherCharge():
        acceptGap();
      case OtherGst(:final inside, :final rate):
        _set(
          draft.copyWith(
            gstInside: inside,
            footRate: rate,
            withoutFootRate: rate == null,
          ),
        );
    }
  }

  /// The difference has a reason that is on no line.
  void acceptGap() {
    final gap = check?.gap;
    if (gap != null) _set(draft.copyWith(acceptedGap: gap));
  }

  // --- Done ----------------------------------------------------------------

  /// What is wrong with the list, in words, or null when it can go in.
  String? get problem {
    if (draft.counted.isEmpty) return 'Write what came first.';
    if (onlyTheirBill && (draft.total ?? 0) <= 0) {
      return 'Write what their bill says first.';
    }
    if (draft.place.trim().isEmpty) return 'Choose where the goods are.';
    final owes =
        draft.total != null &&
        shop.seesPrices &&
        shop.makesBills &&
        (draft.paid ?? 0) < draft.total! - 0.005;
    if (owes && draft.vendorId.isEmpty && draft.vendorName.isEmpty) {
      return 'Choose who brought it, so that the app knows whom you owe.';
    }
    final total = draft.total;
    if (total != null && (draft.paid ?? 0) > total + 0.005) {
      return 'You wrote that they got more than their bill says.';
    }
    return null;
  }

  /// The delivery that is in already, with what was written now. Line for line, so
  /// that what stands in the stock stays there.
  GoodsIn toFinished() {
    final typed = toGoods();
    final byId = {
      for (final (i, line) in draft.counted.indexed) line.id: typed.lines[i],
    };
    final delivery = _delivery!;
    return delivery.toGoods().copyWith(
      lines: [
        for (final (i, line) in delivery.toGoods().lines.indexed)
          if (byId['d$i'] case final now?)
            line.copyWith(
              productId: now.productId,
              name: now.name,
              amount: now.amount,
              taxRate: now.taxRate,
              hsnCode: now.hsnCode,
            )
          else
            line,
      ],
      vendorId: typed.vendorId,
      vendorName: typed.vendorName,
      newThings: typed.newThings,
      bill: typed.bill,
      tax: typed.tax,
    );
  }

  /// The next line that has no price yet, after [id]. Names that are in no list
  /// come last: about those there is more to say than a number.
  DraftLine? nextWithoutPrice(String id) {
    final lines = draft.counted.toList();
    final from = lines.indexWhere((l) => l.id == id) + 1;
    final open = [
      for (final line in [...lines.skip(from), ...lines.take(from)])
        if (line.id != id && line.pieces > 0 && line.price == null) line,
    ];
    return open.where((line) => !line.isNote).firstOrNull ?? open.firstOrNull;
  }

  /// The list as a delivery. When the total on the paper is right, everything
  /// without a typed price was bought at the price of the last time.
  GoodsIn toGoods() {
    final check = this.check;
    final proven = check?.state == TotalState.right
        ? check!.assumed
        : const <int, double>{};
    final only = check?.onePrice;
    final lines = [
      for (final (i, line) in draft.counted.indexed)
        if (_asLine(line) case final typed)
          typed.amount != null
              ? typed
              : typed.copyWith(
                  amount: proven[i] ?? (only?.index == i ? only!.amount : null),
                ),
    ];
    final total = draft.total;
    final vendor = supplier;
    final settings = shop.billing();
    final state = vendor == null
        ? ''
        : GstHelpers.stateCodeOf(
            vendor.state.isNotEmpty ? vendor.state : vendor.gstin,
          );
    return GoodsIn(
      id: draft.id,
      place: draft.place,
      lines: lines,
      at: _now(),
      vendorId: draft.vendorId,
      vendorName: draft.vendorName,
      orderId: draft.orderId,
      orderSeen: draft.orderSeen,
      restIsComing: draft.restIsComing,
      newThings: {
        for (final line in draft.counted) line.productId: ?line.newProduct,
      },
      tax: tax,
      byId: shop.userId,
      byName: shop.userName,
      pricesLeft: !shop.seesPrices,
      bill:
          total == null ||
              total <= 0 ||
              !shop.seesPrices ||
              !settings.billingEnabled
          ? null
          : GoodsBill(
              total: total,
              number: draft.billNumber.trim(),
              date: draft.billDate,
              paid: draft.paid ?? 0,
              method: draft.method,
              vendorGstin: vendor?.gstin ?? '',
              placeOfSupply: state,
              otherState: GstHelpers.isInterStateSupply(
                sellerGstin: settings.taxId,
                sellerState: settings.businessState,
                partyGstin: vendor?.gstin ?? '',
                placeOfSupply: state,
              ),
              prefix: settings.purchasePrefix,
              taxLabel: settings.taxLabel,
              currencyCode: settings.baseCurrencyCode,
            ),
    );
  }

  /// The delivery is safe, so the list it was typed in can go.
  void letGo() {
    final gone = _draft;
    if (gone == null) return;
    _toKeep.remove(gone.id);
    _tail = _tail.then(
      (_) => _store.forget(shop.companyId, shop.userId, gone.id),
    );
  }

  /// It did not go in after all: the list stays.
  void keepAgain() => _set(draft);

  /// Throws the list away. [undo] puts it back.
  VoidCallback clear() {
    final gone = draft;
    letGo();
    open(
      GoodsDraft(
        id: newDeliveryId(),
        startedAt: _now(),
        place: shop.startPlace(),
      ),
      among: _others,
    );
    return () {
      open(gone, among: [if (!draft.isEmpty) draft, ..._others]);
      _set(gone);
    };
  }

  // --- Keeping -------------------------------------------------------------

  /// Lists that are to be written down, by their id.
  final _toKeep = <String, GoodsDraft>{};
  bool _keeping = false;
  Future<void> _tail = Future.value();

  /// All that was typed is on the device.
  Future<void> get kept => _tail;

  /// Writes the latest of each list down. While one is being written the next ones
  /// wait and only the last of them counts, so quick fingers cost nothing.
  void _keep(GoodsDraft draft) {
    // Again at the end: the one that was touched last is written last.
    _toKeep
      ..remove(draft.id)
      ..[draft.id] = draft;
    if (_keeping) return;
    _keeping = true;
    _tail = _tail.then((_) async {
      while (_toKeep.isNotEmpty) {
        final next = _toKeep.remove(_toKeep.keys.first)!;
        await _store.keep(shop.companyId, shop.userId, next);
      }
      _keeping = false;
    });
  }

  String _nextId() => 'l${_now().microsecondsSinceEpoch}_${_lineNumber++}';

  void _set(GoodsDraft next) {
    _draft = next.copyWith(touchedAt: _now());
    _keep(draft);
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
