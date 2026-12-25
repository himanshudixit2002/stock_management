import 'dart:math' as math;

import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/vendor_model.dart';
import '../utils/date_formats.dart';
import 'demand.dart';

/// One product: how fast it goes, how long it lasts, and what to buy of it.
class ProductPlan {
  const ProductPlan(
    this.product,
    this.demand, {
    this.daysKnown = 0,
    this.soldToday = false,
    this.onTheWay = 0,
    this.finishesOn,
  });

  final ProductModel product;
  final Demand demand;

  /// How many whole days the shop has known it for.
  final int daysKnown;

  /// Some went today. Its speed goes by that from tomorrow on, since half a day
  /// looks like a slow one.
  final bool soldToday;

  /// Ordered from a supplier, and not here yet.
  final int onTheWay;

  /// The day the last one goes at this speed. Null when nobody can say: it does
  /// not sell, it is finished already, or it lasts for years.
  final DateTime? finishesOn;

  double get perDay => demand.perDay;
  int? get daysLeft => demand.daysLeft;
  bool get sells => perDay > 0;

  /// [daysLeft] to a tenth of a day, to put things in order by. Nova goes by the
  /// same, so her list and the pages begin with the same product.
  double get exactDays => product.availableQuantity <= 0
      ? 0
      : sells
      ? (product.availableQuantity / perDay * 10).round() / 10
      : double.infinity;

  /// What it brings in on a day, and what an empty shelf loses.
  double get moneyADay => perDay * product.sellingPrice;

  /// No sale to go by, but nobody can say that it does not sell either: it came
  /// only now, or so did the first who bought it.
  bool get tooEarly => !sells && (daysKnown < 3 || soldToday);

  /// `about 2 a day`, `about 3 a week`: never a tenth of a biscuit.
  String get speed => speedOf(perDay);

  static String speedOf(double perDay) {
    if (perDay <= 0) return 'Not selling';
    if (perDay >= 1) return 'About ${perDay.round()} a day';
    final week = perDay * 7;
    if (week >= 1) return 'About ${week.round()} a week';
    return 'About ${math.max(1, (perDay * 30).round())} a month';
  }

  /// `23 days`, or that it is finished.
  String get lasts => switch (daysLeft) {
    null => '-',
    0 => product.availableQuantity <= 0 ? 'Finished' : 'Today',
    1 => '1 day',
    > 365 => 'Over a year',
    final days => '$days days',
  };

  /// Why it is on the list to buy: what is left and what is coming, the limit
  /// when it was reached, and how fast it goes.
  String get why {
    final left = product.availableQuantity;
    final limit = product.lowStockThreshold;
    return [
      if (left > 0)
        left <= limit ? '$left left, limit $limit.' : '$left left.'
      else if (limit > 0)
        'Your limit is $limit.',
      if (onTheWay > 0) '$onTheWay on the way.',
      if (sells) 'Sells ${speed.toLowerCase()}.',
    ].join(' ');
  }
}

/// How long everything in the shop lasts, and what to buy.
///
/// Every page that says so reads this one plan (`shopPlan` in
/// `lib/utils/shop_plan.dart`), so that no two can say different things about
/// the same product.
class StockPlan {
  StockPlan._(this.lines);

  /// Every product: finished first, the one that is missed most in front, then
  /// what will finish next. What does not sell comes last.
  final List<ProductPlan> lines;

  /// What to buy now, the most pressing first.
  late final List<ProductPlan> toBuy = [
    for (final line in lines)
      if (line.demand.buyNow) line,
  ];

  /// What to buy now from one supplier.
  List<ProductPlan> toBuyFrom(String supplierId) => [
    for (final line in toBuy)
      if (line.product.preferredVendorId == supplierId) line,
  ];

  late final Map<String, ProductPlan> _byId = {
    for (final line in lines) line.product.id: line,
  };

  ProductPlan? operator [](String productId) => _byId[productId];

  static (Object, StockPlan)? _last;

  /// [transactions] newest first, as the provider has them. [historyIsCut]: the
  /// oldest ones were not loaded. [usualLimit]: the low stock limit a new product
  /// gets in this shop.
  factory StockPlan.of(
    List<ProductModel> products,
    List<StockTransactionModel> transactions, {
    List<VendorModel> vendors = const [],
    List<PurchaseOrderModel> purchaseOrders = const [],
    int usualLimit = Demand.untouchedLimit,
    DateTime? now,
    bool historyIsCut = false,
  }) {
    final time = now ?? DateTime.now();
    final today = DateTime(time.year, time.month, time.day);
    // The providers replace their lists whole, so the same lists mean the same
    // answer, and a page may ask for it on every build.
    final from = (
      products,
      transactions,
      vendors,
      purchaseOrders,
      usualLimit,
      today,
      historyIsCut,
    );
    if (_last case (final asked, final plan) when asked == from) return plan;
    final plan = StockPlan._(
      _lines(
        products,
        transactions,
        vendors: vendors,
        purchaseOrders: purchaseOrders,
        usualLimit: usualLimit,
        today: today,
        historyIsCut: historyIsCut,
      ),
    );
    _last = (from, plan);
    return plan;
  }

  static List<ProductPlan> _lines(
    List<ProductModel> products,
    List<StockTransactionModel> transactions, {
    required List<VendorModel> vendors,
    required List<PurchaseOrderModel> purchaseOrders,
    required int usualLimit,
    required DateTime today,
    required bool historyIsCut,
  }) {
    int daysAgo(DateTime day) => -AppDates.daysUntil(day, now: today);

    // Per product: {days ago: (sold, change in stock)}.
    final moves = <String, Map<int, (int, int)>>{};
    // Per product: how many of the unit it is counted in now make one of the
    // unit of an older row.
    final unitsInOne = <String, int>{};
    var oldest = 0;
    for (final t in transactions) {
      // To a phone whose clock is behind, it can be tomorrow.
      final ago = math.max(0, daysAgo(t.date));
      oldest = math.max(oldest, ago);
      final times = unitsInOne[t.productId] ?? 1;
      if (t.type == TransactionType.unitConversion && (t.factor ?? 0) > 1) {
        // From boxes to pieces: nothing came or went, and what was sold before
        // as "5" is 50 now.
        unitsInOne[t.productId] = times * t.factor!;
        continue;
      }
      final days = moves[t.productId] ??= {};
      final (sold, change) = days[ago] ?? (0, 0);
      days[ago] = (
        sold + t.wentOut * times,
        change + (t.signedEffect ?? 0) * times,
      );
    }

    final onTheWay = <String, int>{};
    for (final order in purchaseOrders) {
      if (order.status != POStatus.sent && order.status != POStatus.partial) {
        continue;
      }
      if (daysAgo(order.expectedDate) > Demand.forgottenOrderDays) continue;
      for (final item in order.items) {
        final open = item.quantity - item.receivedQuantity;
        if (open <= 0) continue;
        onTheWay[item.productId] = (onTheWay[item.productId] ?? 0) + open;
      }
    }
    final leadDays = {for (final v in vendors) v.id: v.leadTimeDays};

    // Before the first change nobody wrote anything down, so a day without a
    // sale says nothing. Of the oldest day in a cut history the morning is
    // missing, so that one is left out as well.
    final written = historyIsCut ? oldest - 1 : oldest;
    ProductPlan planOf(ProductModel p) {
      final own = moves[p.id] ?? const <int, (int, int)>{};
      // Sales that were imported can be older than the product says it is.
      final age = own.keys.fold(daysAgo(p.createdAt), math.max<int>);
      final daysKnown = math.max(0, math.min(age, written));
      final days = Demand.daysOf(own, onHand: p.quantity, daysKnown: daysKnown);
      final coming = onTheWay[p.id] ?? 0;
      final demand = Demand.judge(
        days.sold,
        days.hadStock,
        // What is kept aside for somebody cannot be sold again.
        p.availableQuantity,
        leadDays:
            leadDays[p.preferredVendorId.isNotEmpty
                ? p.preferredVendorId
                : p.lastVendorId] ??
            0,
        limit: p.lowStockThreshold,
        usualLimit: usualLimit,
        onTheWay: coming,
        pack: p.unitsPerPack,
      );
      final left = demand.daysLeft;
      return ProductPlan(
        p,
        demand,
        daysKnown: daysKnown,
        soldToday: (own[0]?.$1 ?? 0) > 0,
        onTheWay: coming,
        finishesOn: left == null || p.availableQuantity <= 0 || left > 3650
            ? null
            : DateTime(today.year, today.month, today.day + left),
      );
    }

    return [for (final p in products) planOf(p)]..sort((a, b) {
      if (a.sells != b.sells) return a.sells ? -1 : 1;
      final sooner = a.exactDays.compareTo(b.exactDays);
      if (sooner != 0) return sooner;
      final money = b.moneyADay.compareTo(a.moneyADay);
      return money != 0 ? money : a.product.name.compareTo(b.product.name);
    });
  }
}
