import 'dart:math' as math;

import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/transfer_order_model.dart';
import '../utils/date_formats.dart';
import '../utils/finished.dart';
import 'demand.dart';

/// One thing that is nearly finished in a place, while another place has it.
class BringLine {
  const BringLine({
    required this.product,
    required this.left,
    required this.there,
    required this.quantity,
    required this.perDay,
  });

  final ProductModel product;

  /// How many are left to sell here, with those that are on their way.
  final int left;

  /// How many can leave there: kept aside for nobody.
  final int there;

  /// How many to bring.
  final int quantity;

  /// How many go here on a day.
  final double perDay;

  bool get isFinished => left <= 0;
}

/// Which list to open: what comes into [to], and from where when that is known.
class BringStart {
  const BringStart({required this.to, this.from = ''});

  final String to;
  final String from;
}

/// What to bring from one place of the shop to another: the goods that a place
/// sells and has nearly none of any more, and how many of each.
///
/// In a shop with a godown this is the walk of every morning. Nobody has to write
/// it down: what a place sells is in the stock history, and what lies where is
/// known.
class BringList {
  const BringList({required this.from, required this.to, required this.lines});

  final String from;
  final String to;

  /// What is finished first, the one that is missed most in front, then what goes
  /// next.
  final List<BringLine> lines;

  /// All of it, as many as it says.
  List<({ProductModel product, int quantity})> get goods => [
    for (final line in lines) (product: line.product, quantity: line.quantity),
  ];

  /// "9 products are nearly finished in Main Store, and Godown has them".
  String get said {
    final first = lines.first;
    return switch (lines.length) {
      1 =>
        '${first.product.name} is '
            '${first.isFinished ? 'finished' : 'nearly finished'} in $to, and '
            '$from has ${first.product.formatQuantity(first.there)}',
      final n => '$n products are nearly finished in $to, and $from has them',
    };
  }

  /// Nearly finished: less than this many days of what the place sells.
  static const int nearly = 3;

  /// Enough for so many days.
  static const int days = Demand.coverDays;

  /// A box that lasts longer than this is opened, and a few are taken out.
  static const int _boxForDays = 60;

  /// The lists for [place], one for each other place that has some of it, the
  /// longest first. Empty where a place sells nothing, as a godown does.
  ///
  /// [history] newest first. [parcels] are those that are not taken in yet: what
  /// comes with them is not brought a second time.
  static List<BringList> into(
    String place, {
    required List<String> places,
    required Iterable<ProductModel> products,
    required List<StockTransactionModel> history,
    Iterable<TransferOrderModel> parcels = const [],
    bool historyIsCut = false,
    DateTime? now,
  }) {
    if (places.length < 2 || !places.contains(place)) return const [];
    final time = now ?? DateTime.now();
    // The providers replace their lists whole, so the same lists mean the same
    // answer, and a page may ask for it on every build.
    final asked = (
      place,
      places.join('\n'),
      products,
      history,
      parcels,
      historyIsCut,
      DateTime(time.year, time.month, time.day),
    );
    if (_last case (final last, final lists) when last == asked) return lists;
    final lists = _into(
      place,
      places: places,
      products: products,
      history: history,
      parcels: parcels,
      historyIsCut: historyIsCut,
      time: time,
    );
    _last = (asked, lists);
    return lists;
  }

  static (Object, List<BringList>)? _last;

  static List<BringList> _into(
    String place, {
    required List<String> places,
    required Iterable<ProductModel> products,
    required List<StockTransactionModel> history,
    required Iterable<TransferOrderModel> parcels,
    required bool historyIsCut,
    required DateTime time,
  }) {
    final moves = _Moves.of(place, history, time);
    final coming = <String, int>{};
    for (final parcel in parcels) {
      if (parcel.toLocation != place) continue;
      final packed = parcel.status == TransferOrderStatus.draft;
      if (!packed && parcel.status != TransferOrderStatus.dispatched) continue;
      for (final line in parcel.lines) {
        final many = packed ? line.quantity : line.inTransitQuantity;
        coming[line.productId] = (coming[line.productId] ?? 0) + many;
      }
    }
    final byPlace = <String, List<BringLine>>{};
    for (final product in products) {
      final sold = moves.perDayOf(product, historyIsCut: historyIsCut);
      if (sold <= 0) continue;
      final here = isSaidFinished(product, history)
          ? 0
          : product.availableAtLocation(place);
      final left = here + (coming[product.id] ?? 0);
      // Not a tenth of a piece: what goes once a month is brought when the last
      // one is gone.
      if (left > 0 && left >= sold * nearly) continue;
      var from = '';
      var there = 0;
      for (final other in places) {
        if (other == place) continue;
        final free = product.availableAtLocation(other);
        if (free > there) (from, there) = (other, free);
      }
      final many = _manyOf(product, left: left, there: there, perDay: sold);
      if (many < 1) continue;
      (byPlace[from] ??= []).add(
        BringLine(
          product: product,
          left: left,
          there: there,
          quantity: many,
          perDay: sold,
        ),
      );
    }
    return [
      for (final MapEntry(key: from, value: lines) in byPlace.entries)
        BringList(from: from, to: place, lines: lines..sort(_mostMissed)),
    ]..sort((a, b) => b.lines.length - a.lines.length);
  }

  /// What the place sells in [days], less what it has, in whole boxes. Never more
  /// than half of what the other place has more: that one may sell it too.
  static int _manyOf(
    ProductModel product, {
    required int left,
    required int there,
    required double perDay,
  }) {
    final most = (there - left) ~/ 2;
    final needs = math.max(1, (perDay * days - 1e-6).ceil() - left);
    final box = product.hasPackUnit ? product.unitsPerPack : 1;
    if (box > 1 && box <= perDay * _boxForDays) {
      final boxes = math.min((needs / box).ceil(), most ~/ box);
      if (boxes > 0) return boxes * box;
    }
    return math.min(needs, most);
  }

  static int _mostMissed(BringLine a, BringLine b) {
    if (a.isFinished != b.isFinished) return a.isFinished ? -1 : 1;
    final sooner = a.isFinished
        ? 0
        : (a.left / a.perDay).compareTo(b.left / b.perDay);
    if (sooner != 0) return sooner;
    final money = (b.perDay * b.product.sellingPrice).compareTo(
      a.perDay * a.product.sellingPrice,
    );
    return money != 0 ? money : a.product.name.compareTo(b.product.name);
  }
}

/// What went out of one place, and what came in, by product and day.
class _Moves {
  _Moves._(this._place, this._today, this._byProduct, this._oldest);

  factory _Moves.of(
    String place,
    List<StockTransactionModel> history,
    DateTime now,
  ) {
    final today = DateTime(now.year, now.month, now.day);
    final byProduct = <String, Map<int, (int, int)>>{};
    // How many of the unit a product is counted in now make one of the unit of an
    // older row.
    final unitsInOne = <String, int>{};
    var oldest = 0;
    for (final row in history) {
      final ago = math.max(0, -AppDates.daysUntil(row.date, now: today));
      oldest = math.max(oldest, ago);
      if (ago > Demand.lookBackDays) continue;
      final times = unitsInOne[row.productId] ?? 1;
      if (row.type == TransactionType.unitConversion && (row.factor ?? 0) > 1) {
        unitsInOne[row.productId] = times * row.factor!;
        continue;
      }
      final change = row.effectOn(place);
      final sold = row.location == place ? row.wentOut : 0;
      if (change == 0 && sold == 0) continue;
      final days = byProduct[row.productId] ??= {};
      final (had, by) = days[ago] ?? (0, 0);
      days[ago] = (had + sold * times, by + change * times);
    }
    return _Moves._(place, today, byProduct, oldest);
  }

  final String _place;
  final DateTime _today;
  final Map<String, Map<int, (int sold, int change)>> _byProduct;
  final int _oldest;

  /// How many of [product] the place sells on a day. The same sums as for the
  /// whole shop: the last days count more, and one with an empty shelf says
  /// nothing. What began to go only today counts by today.
  double perDayOf(ProductModel product, {required bool historyIsCut}) {
    final own = _byProduct[product.id];
    if (own == null || own.values.every((day) => day.$1 <= 0)) return 0;
    final age = own.keys.fold(
      -AppDates.daysUntil(product.createdAt, now: _today),
      math.max<int>,
    );
    final known = historyIsCut ? _oldest - 1 : _oldest;
    final here = product.locationQuantities[_place] ?? 0;
    final days = Demand.daysOf(
      own,
      onHand: here,
      daysKnown: math.max(0, math.min(age, known)),
    );
    final demand = Demand.judge(days.sold, days.hadStock, here, limit: 0);
    return demand.perDay > 0
        ? demand.perDay
        : math.max(0, own[0]?.$1 ?? 0).toDouble();
  }
}
