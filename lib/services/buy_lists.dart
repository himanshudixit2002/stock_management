import 'dart:math' as math;

import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/vendor_model.dart';
import '../utils/date_formats.dart';
import '../utils/finished.dart';
import '../utils/supplier_message.dart';
import 'stock_plan.dart';

/// Why a thing stands on a supplier's list.
enum BuyReason {
  /// It will not last until they come, says the plan.
  low,

  /// Somebody in the shop said it is finished.
  finished,

  /// They were asked for it last time, and it did not come.
  missing,

  /// A person wrote it there.
  added,
}

/// One thing to ask a supplier for.
class BuyLine {
  const BuyLine({
    required this.plan,
    required this.quantity,
    required this.reason,
    this.byHand = false,
    this.missing = 0,
    this.notThereOn,
  });

  final ProductPlan plan;

  /// In the smallest unit. 0 when it was crossed out.
  final int quantity;
  final BuyReason reason;

  /// A person chose the number. It stays, whatever the plan says tomorrow.
  final bool byHand;

  /// How many did not come last time.
  final int missing;

  /// The day this supplier wrote back that they have none. Their next van brings
  /// the other things, so somebody else may be the quicker way.
  final DateTime? notThereOn;

  ProductModel get product => plan.product;

  /// The same thing with a number that a person typed.
  BuyLine withQuantity(int quantity) => BuyLine(
    plan: plan,
    quantity: quantity,
    reason: reason,
    byHand: true,
    missing: missing,
    notThereOn: notThereOn,
  );

  /// Without its note it would leave the list again.
  bool get onlyByHand => byHand && reason == BuyReason.added;

  /// What one piece costs at this supplier, as far as anybody knows.
  double priceFrom(String supplierId) =>
      product.vendorPrices[supplierId] ?? product.costPrice;

  /// Why it is here, in one line for the person who sends the list.
  String get why => notThereOn == null
      ? _why
      : [
          'They did not have it on '
              '${AppDates.of('d MMM').format(notThereOn!)}.',
          if (reason != BuyReason.missing) _why,
        ].join(' ');

  String get _why => switch (reason) {
    BuyReason.finished => saidFinishedWords(product),
    BuyReason.missing =>
      missing == 1
          ? '1 did not come last time.'
          : '$missing did not come last time.',
    BuyReason.added => [
      'Added by hand. ${product.availableQuantity} left.',
      if (plan.onTheWay > 0) '${plan.onTheWay} on the way.',
    ].join(' '),
    BuyReason.low => [
      plan.why,
      if (missing > 0 && notThereOn == null) '$missing did not come last time.',
    ].join(' '),
  };
}

/// The slip for one supplier: what they are asked for the next time.
///
/// It is worked out each time, from what the shop holds. Only what a person
/// changed is stored, on an open order of the supplier. A list that was written
/// down whole on Monday would still ask for Monday's goods on Friday.
class BuyList {
  const BuyList({
    required this.supplierId,
    required this.supplierName,
    this.lines = const [],
    this.notNow = const [],
  });

  /// Empty for things that nobody is known to sell.
  final String supplierId;
  final String supplierName;

  /// In the order they are sent in, so that a number means the same thing here
  /// and in the message.
  final List<BuyLine> lines;

  /// Crossed out until the next list, or for a week.
  final List<BuyLine> notNow;

  Iterable<BuyLine> get all => lines.followedBy(notNow);

  /// What it will cost, about: a round number, for nobody knows today's prices.
  /// Things without a price are not in it.
  double get about {
    final sum = lines.fold(
      0.0,
      (sum, line) => sum + line.quantity * line.priceFrom(supplierId),
    );
    final step = sum < 1000
        ? 10
        : sum < 100000
        ? 100
        : 1000;
    return (sum / step).roundToDouble() * step;
  }

  BuyList copyWith({List<BuyLine>? lines, List<BuyLine>? notNow}) => BuyList(
    supplierId: supplierId,
    supplierName: supplierName,
    lines: lines ?? this.lines,
    notNow: notNow ?? this.notNow,
  );
}

/// Everything the shop has to buy, as one slip for each supplier, and what
/// became of the lists before.
class BuyLists {
  const BuyLists({
    required this.toBuy,
    required this.onTheWay,
    required this.earlier,
    this.drafts = const [],
  });

  /// The most pressing first. What has no supplier yet stands last.
  final List<BuyList> toBuy;

  /// Asked for, and not all here. The one that should come first is in front.
  final List<PurchaseOrderModel> onTheWay;

  /// Came, or was called off. Newest first.
  final List<PurchaseOrderModel> earlier;

  /// The open orders that people wrote on, newest first, also those with nothing
  /// left on them: the next note goes there.
  final List<PurchaseOrderModel> drafts;

  /// So long a thing that was crossed out stays off the list. For ever would
  /// hide it until the shelf is empty and nobody remembers why.
  static const int notNowDays = 7;

  /// So long somebody still waits for what did not come.
  static const int missingDays = 30;

  BuyList? of(String supplierId) =>
      toBuy.where((list) => list.supplierId == supplierId).firstOrNull;

  /// The open orders that can hold a note for this supplier, newest first. One
  /// without a supplier can too: a request that somebody approved.
  List<PurchaseOrderModel> papersOf(String supplierId) => [
    for (final paper in drafts)
      if (paper.vendorId == supplierId || paper.vendorId.isEmpty) paper,
  ];

  /// From whom [product] is bought: who was chosen for it, else who brought it
  /// last. Not from somebody the shop has stopped buying from.
  static String supplierOf(
    ProductModel product,
    Map<String, VendorModel> suppliers,
  ) =>
      [
        product.preferredVendorId,
        product.lastVendorId,
      ].where((id) => suppliers[id]?.isActive ?? false).firstOrNull ??
      '';

  /// [history] is the stock history, newest first.
  factory BuyLists.of({
    required StockPlan plan,
    required List<PurchaseOrderModel> orders,
    required List<VendorModel> vendors,
    List<StockTransactionModel> history = const [],
    DateTime? now,
  }) {
    final time = now ?? DateTime.now();
    // As with the plan: the same lists on the same day are the same answer, and
    // a page may ask on every build.
    final from = (
      plan,
      orders,
      vendors,
      history,
      DateTime(time.year, time.month, time.day),
    );
    if (_last case (final asked, final lists) when asked == from) return lists;
    final lists = BuyLists._work(plan, orders, vendors, history, time);
    _last = (from, lists);
    return lists;
  }

  static (Object, BuyLists)? _last;

  factory BuyLists._work(
    StockPlan plan,
    List<PurchaseOrderModel> orders,
    List<VendorModel> vendors,
    List<StockTransactionModel> history,
    DateTime time,
  ) {
    final suppliers = {for (final v in vendors) v.id: v};

    final drafts = <PurchaseOrderModel>[];
    final onTheWay = <PurchaseOrderModel>[];
    final earlier = <PurchaseOrderModel>[];
    for (final order in orders) {
      // Written along with a bill, for goods that were here already.
      if (order.originInvoiceId.isNotEmpty) continue;
      switch (order.status) {
        case POStatus.draft:
          drafts.add(order);
        case POStatus.sent || POStatus.partial:
          onTheWay.add(order);
        case POStatus.received || POStatus.cancelled:
          earlier.add(order);
      }
    }
    drafts.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    onTheWay.sort((a, b) => a.expectedDate.compareTo(b.expectedDate));
    earlier.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final byHand = _writtenOn(drafts, plan, suppliers, time);
    final askedElsewhere = {
      for (final MapEntry(key: supplier, value: lines) in byHand.entries)
        for (final MapEntry(key: product, value: quantity) in lines.entries)
          if (quantity > 0) (product, supplier),
    };
    final last = _lastAsked(orders);

    final lists = <String, _Slip>{};
    _Slip slipOf(String supplier) =>
        lists[supplier] ??= _Slip(last: supplier.isEmpty);

    for (final line in plan.lines) {
      final product = line.product;
      final own = supplierOf(product, suppliers);
      final written = byHand[own]?.remove(product.id);
      final asked = last[product.id];
      final missing = asked == null ? 0 : _missingOf(asked, line, time);
      final notThere =
          asked != null &&
          asked.order.vendorId == own &&
          asked.line.isNotThere &&
          _isOnTheWay(asked.order);
      final finished = line.onTheWay == 0 && isSaidFinished(product, history);
      final wanted = line.demand.buyNow || finished || missing > 0;
      if (written == null) {
        if (!wanted) continue;
        // They are asked for it this time, so its usual supplier is not.
        if (askedElsewhere.any((e) => e.$1 == product.id && e.$2 != own)) {
          continue;
        }
      }
      final quantity =
          written ??
          (line.demand.buyNow
              ? line.demand.quantity
              : missing > 0
              ? missing
              : usualQuantity(line, asked?.line.asked ?? 0));
      slipOf(own).add(
        BuyLine(
          plan: line,
          quantity: quantity,
          byHand: written != null,
          missing: missing,
          notThereOn: notThere
              ? asked.order.answeredAt ?? asked.order.updatedAt
              : null,
          reason: finished
              ? BuyReason.finished
              : line.demand.buyNow
              ? BuyReason.low
              : missing > 0
              ? BuyReason.missing
              : BuyReason.added,
        ),
      );
    }
    // What is asked from somebody else than usual.
    for (final MapEntry(key: supplier, value: lines) in byHand.entries) {
      for (final MapEntry(key: product, value: quantity) in lines.entries) {
        final line = plan[product];
        if (line == null) continue;
        slipOf(supplier).add(
          BuyLine(
            plan: line,
            quantity: quantity,
            byHand: true,
            reason: line.demand.buyNow ? BuyReason.low : BuyReason.added,
          ),
        );
      }
    }

    final slips = lists.entries.toList();
    // Not sorted by a number that a tap changes: the slips would jump about
    // under the finger.
    int rank(_Slip slip) => slip.last ? 2 : (slip.lines.isEmpty ? 1 : 0);
    final ordered = [
      for (var r = 0; r < 3; r++)
        for (final slip in slips)
          if (rank(slip.value) == r) slip,
    ];
    return BuyLists(
      toBuy: [
        for (final MapEntry(key: id, value: slip) in ordered)
          BuyList(
            supplierId: id,
            supplierName: suppliers[id]?.name ?? '',
            lines: slip.lines,
            notNow: slip.notNow,
          ),
      ],
      onTheWay: onTheWay,
      earlier: earlier,
      drafts: drafts,
    );
  }

  /// How many people wrote, by supplier and product. The newest paper counts.
  static Map<String, Map<String, int>> _writtenOn(
    List<PurchaseOrderModel> newestFirst,
    StockPlan plan,
    Map<String, VendorModel> suppliers,
    DateTime now,
  ) {
    final written = <String, Map<String, int>>{};
    for (final draft in newestFirst) {
      final old = now.difference(draft.updatedAt).inDays >= notNowDays;
      for (final line in draft.items) {
        final product = plan[line.productId]?.product;
        if (product == null || (line.quantity <= 0 && old)) continue;
        final supplier = draft.vendorId.isNotEmpty
            ? draft.vendorId
            : supplierOf(product, suppliers);
        (written[supplier] ??= {}).putIfAbsent(
          product.id,
          () => math.max(0, line.quantity),
        );
      }
    }
    return written;
  }

  /// The last time each product was asked for or came.
  static Map<String, _Asked> _lastAsked(List<PurchaseOrderModel> orders) {
    final last = <String, _Asked>{};
    for (final order in orders) {
      if (order.status == POStatus.draft ||
          order.status == POStatus.cancelled) {
        continue;
      }
      final day = order.askedOn;
      for (final line in order.items) {
        final before = last[line.productId];
        if (before != null && before.day.isAfter(day)) continue;
        last[line.productId] = _Asked(order, line, day);
      }
    }
    return last;
  }

  static bool _isOnTheWay(PurchaseOrderModel order) =>
      order.status == POStatus.sent || order.status == POStatus.partial;

  /// How many of it are still missed from the last time. Not when it sells and
  /// the shelf holds enough without them: then nobody needs them any more.
  static int _missingOf(_Asked asked, ProductPlan line, DateTime now) {
    // They wrote back that they have none, and the van is still to come.
    final isNotThere = asked.line.isNotThere && _isOnTheWay(asked.order);
    if (asked.order.status != POStatus.received && !isNotThere ||
        now.difference(asked.day).inDays > missingDays) {
      return 0;
    }
    // A broken one did come. It goes back with their next van, and what they give
    // for it is said there.
    final missing =
        asked.line.asked -
        asked.line.receivedQuantity -
        asked.line.brokenQuantity;
    if (missing <= 0) return 0;
    final product = line.product;
    final needed =
        !line.sells || product.availableQuantity <= product.lowStockThreshold;
    return needed || line.demand.buyNow ? missing : 0;
  }

  /// One more, or one less, the way people count: by the box where there are
  /// boxes, one by one up to ten, then in steps that end on a round number.
  static int nextQuantity(int now, {required int pack, required bool more}) {
    if (pack > 1) {
      final packs = more ? now ~/ pack + 1 : (now - 1) ~/ pack;
      return math.max(0, packs * pack);
    }
    final from = more ? now : now - 1;
    final step = from < 10
        ? 1
        : from < 50
        ? 5
        : from < 200
        ? 10
        : 50;
    return more ? (now ~/ step + 1) * step : math.max(0, from ~/ step * step);
  }

  /// How many to begin with when somebody puts a thing on a list by hand: what
  /// the plan says, else as many as last time.
  int quantityToStartWith(ProductPlan line) {
    PurchaseOrderModel? last;
    var asked = 0;
    for (final order in [...onTheWay, ...earlier]) {
      if (order.status == POStatus.cancelled) continue;
      if (last != null && !order.askedOn.isAfter(last.askedOn)) continue;
      for (final item in order.items) {
        if (item.productId != line.product.id || item.asked <= 0) continue;
        last = order;
        asked = item.asked;
      }
    }
    return usualQuantity(line, asked);
  }

  /// What the last list to [supplierId] was written in, or null.
  ListLanguage? languageOf(String supplierId) {
    PurchaseOrderModel? last;
    for (final order in [...onTheWay, ...earlier]) {
      if (order.vendorId != supplierId || order.language.isEmpty) continue;
      if (last == null || order.askedOn.isAfter(last.askedOn)) last = order;
    }
    return last == null ? null : ListLanguage.of(last.language);
  }

  /// How many to begin with, for a thing the plan gives no number for: as many
  /// as [lastTime], else up to twice its limit. In whole packs.
  static int usualQuantity(ProductPlan line, [int lastTime = 0]) {
    if (line.demand.quantity > 0) return line.demand.quantity;
    if (lastTime > 0) return lastTime;
    final product = line.product;
    final pack = math.max(1, product.unitsPerPack);
    final wanted = math.max(
      1,
      product.lowStockThreshold * 2 - product.availableQuantity,
    );
    return (wanted + pack - 1) ~/ pack * pack;
  }
}

class _Slip {
  _Slip({required this.last});

  final bool last;
  final List<BuyLine> lines = [];
  final List<BuyLine> notNow = [];

  void add(BuyLine line) => (line.quantity > 0 ? lines : notNow).add(line);
}

class _Asked {
  const _Asked(this.order, this.line, this.day);

  final PurchaseOrderModel order;
  final POItem line;
  final DateTime day;
}
