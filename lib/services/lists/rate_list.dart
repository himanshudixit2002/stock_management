/// The rate list of a supplier against the goods of the shop: what got dearer,
/// what got cheaper, and what to sell it for now.
///
/// A wholesaler sends twelve hundred prices, and the shopkeeper asks about the
/// eighty-four things they buy. Stock is nowhere in here: such a list says what
/// things cost, never how many there are. No widgets and no database, so every
/// rule can stand in a table of cases.
library;

import 'dart:convert';

import '../../models/goods_in.dart' show GoodsTax;
import '../../models/next_price.dart';
import '../../models/product_model.dart';
import '../../utils/old_packs.dart';
import '../../utils/parse_helpers.dart';
import '../../utils/supplier_prices.dart';
import '../change_book.dart' show ChangeBook;
import '../goods_sums.dart';
import '../new_prices.dart' show isByTheGram, roundPrice;
import 'list_cells.dart';
import 'list_plan.dart';
import 'list_reader.dart';

/// What became of a price.
enum RateMove {
  dearer,
  cheaper,

  /// It costs the same, and the new packs say another MRP.
  newMrp,

  /// Nobody had written down what it costs.
  first,
  same,
}

/// What only the person knows.
enum RateAsk {
  /// More than once in the list, at different prices.
  twice,

  /// So far from the last price that it may be the price of a whole box.
  box,
}

/// What somebody has said about a name in the lists of a supplier: which product
/// it is, and for how many of it the price is. An empty id is none of ours.
typedef CalledName = ({String productId, double per});

/// What is known of a supplier from their earlier lists, so that nothing is asked
/// twice.
class RateMemory {
  const RateMemory({this.gstInside, this.names = const {}});

  final bool? gstInside;

  /// By [calledKey].
  final Map<String, CalledName> names;

  static String write(Map<String, CalledName> names) => jsonEncode({
    for (final MapEntry(:key, value: (:productId, :per)) in names.entries)
      key: [productId, if (per != 1) per],
  });

  static Map<String, CalledName> read(String json) {
    final Object? stored;
    try {
      stored = jsonDecode(json);
    } on FormatException {
      return const {};
    }
    return {
      for (final MapEntry(:key, :value) in safeMap(stored).entries)
        if (value is List && value.isNotEmpty)
          key: (
            productId: '${value.first}',
            per: value.length > 1 ? safeDouble(value[1], 1) : 1.0,
          ),
    };
  }
}

/// Two prices nobody would call different: 96 ÷ 144 is not the same number as
/// 0.67, and it is the same price.
bool samePrice(double a, double b) {
  final off = (a - b).abs();
  return off <= 0.0101 && off <= b.abs() * 0.0101;
}

/// A thing of the shop that is in the list.
class RateLine {
  RateLine._(this.plan, this.rows, this.product, {double? per}) : _per = per;

  final RatePlan plan;

  /// What the list says of it: one row, or several.
  final List<ListGoods> rows;
  final ProductModel product;

  bool leftOut = false;
  ListGoods? _row;
  double? _per;
  bool _perSeen = false;
  bool? _takes;
  double? _typed;

  // ------------------------------------------------------- what the list says

  /// The row that counts: the one with the MRP on the packs the shop has, else
  /// the last one.
  ListGoods get row =>
      _row ??
      rows.where((r) => r.mrp != null && r.mrp == product.mrp).lastOrNull ??
      rows.last;

  /// How the list calls it.
  String get calledName => [
    row.name,
    if (row.size.isNotEmpty && !row.name.contains(row.size)) row.size,
  ].join(' ');

  bool get _hasCost => (row.cost ?? 0) > 0;

  double get rate =>
      row.gst ??
      (plan.onBills ? product.taxRate ?? plan.usualRate : 0).toDouble();

  /// [price] of the list as the shop writes its buying prices.
  double _inShop(double price) =>
      GoodsSums.each(GoodsSums.inShop(price, rate, plan.tax), 1);

  /// For how many of what the shop counts the price is: 12 for "per doz", 24 for
  /// a box of 24.
  double get per {
    if (_per case final said?) return said;
    final said = _unitsFor(row, product);
    if (!_hasCost) return said ?? 1;
    // A column that says "box" is not always about the price.
    for (final n in [?said, 1.0]) {
      if (_fits(n)) return n;
    }
    return said ?? 1;
  }

  /// Whether one of them at the price for [n] costs about what it did.
  bool _fits(double n) {
    final one = _inShop(row.cost! / n);
    final old = _old;
    if (old > 0) return one <= old * 1.4 && one >= old * .6;
    // Nobody wrote what it cost. Then it is no more than what it is sold for.
    return sells <= 0 || one <= sells * 1.4;
  }

  /// What one costs now. Null when the list has no price for it.
  double? get now => _hasCost ? _inShop(row.cost! / per) : null;

  // ---------------------------------------------------------- what it was before

  /// Bought from this supplier: always, the last time, or as far as anybody
  /// knows.
  bool get isTheirs {
    final (usual, last) = (product.preferredVendorId, product.lastVendorId);
    return usual.isEmpty && last.isEmpty ||
        usual == plan.supplierId ||
        last == plan.supplierId;
  }

  double get _theirLast => product.vendorPrices[plan.supplierId] ?? 0;

  /// The last one it was bought from is this supplier, as far as anybody knows.
  bool get _paidThem =>
      product.lastVendorId == plan.supplierId ||
      product.lastVendorId.isEmpty && isTheirs;

  /// It was bought here before, or still is.
  bool get isBoughtHere => isTheirs || _theirLast > 0;

  /// What one cost before: the last price of this supplier, else what the shop
  /// paid. 0 when nobody knows.
  double get was => _theirLast > 0
      ? _theirLast
      : isTheirs
      ? product.costPrice
      : 0;

  /// The price to hold the new one against. For a thing of somebody else it is
  /// theirs.
  double get _old => was > 0 ? was : product.costPrice;

  bool get _moved => now != null && was > 0 && !samePrice(now!, was);

  RateMove get move {
    final now = this.now;
    if (now != null && was <= 0) return RateMove.first;
    if (_moved) return now! > was ? RateMove.dearer : RateMove.cheaper;
    final printed = mrpNext;
    return printed != null && (product.mrp > 0 || sells > printed + .005)
        ? RateMove.newMrp
        : RateMove.same;
  }

  /// 0.03 for 3% dearer.
  double get share => _moved ? now! / was - 1 : 0;

  // ------------------------------------------------------------------ questions

  /// The prices to choose from, where the list has the thing more than once.
  List<ListGoods> get choices {
    final seen = <double>{};
    return [
      for (final r in rows)
        if (seen.add(r.cost ?? 0)) r,
    ];
  }

  RateAsk? get ask {
    if (leftOut) return null;
    if (_row == null &&
        choices.length > 1 &&
        !rows.any((r) => r.mrp != null && r.mrp == product.mrp)) {
      return RateAsk.twice;
    }
    if (_perSeen || !_hasCost) return null;
    final unknown = _old <= 0 && _unitsFor(row, product) == null;
    return unknown || !_fits(per) ? RateAsk.box : null;
  }

  /// How many are most likely in the box the price is for. Null when nothing
  /// comes near the old price.
  int? get likelyBox {
    final old = _old;
    if (old <= 0 || !_hasCost) return null;
    final one = _inShop(row.cost!);
    // The other way round where the shop counts boxes, and the list pieces.
    final times = one > old ? one / old : old / one;
    int? best;
    void look(Iterable<int> counts, double within) {
      var off = within;
      for (final n in counts) {
        final by = (times / n - 1).abs();
        if (n > 1 && by < off) (best, off) = (n, by);
      }
    }

    look([product.unitsPerPack, row.inPack], .4);
    if (best == null) {
      look(const [6, 10, 12, 20, 24, 30, 48, 50, 100, 144], .12);
    }
    return best;
  }

  // ------------------------------------------------------------ what it sells for

  double get sells => product.sellingPrice;

  /// Sold for what the pack says.
  bool get sellsAtMrp => product.mrp > 0 && samePrice(sells, product.mrp);

  /// What the new packs say, when that is another MRP.
  double? get mrpNext {
    final said = row.mrp ?? 0;
    if (said <= 0 || !isTheirs) return null;
    // It stands on one pack, also where the price is for a box of them. Only one
    // that is as much as the whole box costs is for the box.
    final n = per;
    final isForAll = n < 1 || n > 1 && _hasCost && said >= row.cost!;
    final one = isForAll ? GoodsSums.each(said / n, 1) : said;
    // No pack says less than what it costs.
    if (now != null && one < now! - .005) return null;
    // Known already, and it waits until the old packs are sold.
    final waits = samePrice(one, product.nextPrice?.mrp ?? 0);
    return waits || samePrice(one, product.mrp) ? null : one;
  }

  /// What nobody may ask more than, or 0.
  double get mrp => mrpNext ?? product.mrp;

  /// What to sell it for, so that as much is kept as before. Null when the old
  /// price can stay, or when the pack says no more.
  double? get idea {
    if (!isTheirs) return null;
    final top = mrp;
    if (sells <= 0) return top > 0 ? top : null;
    // What sells at the MRP goes on doing so.
    if (mrpNext != null && sellsAtMrp) return top;
    if (top > 0 && sells > top + .005) return top;
    if (!_moved) return null;
    final now = this.now!;
    var next = roundPrice(
      sells + now - was,
      loose: isByTheGram(product.baseUnit),
    );
    if (top > 0 && next > top) next = top;
    final sensible = now > was
        ? next > sells
        : next < sells && next > now + .000005;
    return sensible && !samePrice(next, sells) ? next : null;
  }

  /// The selling price a person typed, else [idea].
  double? get next => _typed ?? idea;
  bool get isTyped => _typed != null;

  /// More than the pack says. It is not saved like that.
  bool get isAboveMrp => mrp > 0 && (next ?? 0) > mrp + .005;

  /// Raised by itself, and lowered only where it has to be: whoever pays less may
  /// as well keep it.
  bool get takes =>
      _takes ??
      (idea != null && (idea! > sells || mrp > 0 && sells > mrp + .005));

  /// The new selling price, or null when it stays.
  double? get sellNext {
    final next = this.next;
    return takes && next != null && !isAboveMrp && !samePrice(next, sells)
        ? next
        : null;
  }

  /// What is left of the selling price, now and before. Null when a price is not
  /// known.
  double? get keeps => sells > 0 && (now ?? was) > 0
      ? GoodsSums.each((sellNext ?? sells) - (now ?? was), 1)
      : null;
  double? get keepsWithout => sells > 0 && (now ?? was) > 0
      ? GoodsSums.each(sells - (now ?? was), 1)
      : null;
  double? get kept =>
      sells > 0 && was > 0 ? GoodsSums.each(sells - was, 1) : null;

  /// Packs with the old MRP are on the shelf, and the new price is more than they
  /// say.
  bool get hasOldPacks =>
      goesIn &&
      sellNext != null &&
      (mrpNext ?? 0) > product.mrp + .005 &&
      oldPacksWait(product, sellNext!);

  // ----------------------------------------------------------------- what is saved

  bool get goesIn => !leftOut && ask == null && (_hasCost || mrpNext != null);

  /// Something about it is another price than before.
  bool get changes => goesIn && (move != RateMove.same || sellNext != null);

  bool _isStill(Map<String, dynamic> stored) =>
      safeString(stored['baseUnit'], safeString(stored['unit'], 'pcs')) ==
      product.baseUnit;

  /// What changes about what the shop pays for it. [stored] is the product as the
  /// database has it now.
  Map<String, Object?>? costPatch(Map<String, dynamic> stored) {
    final price = now;
    // Counted in another unit since, the price would be for something else.
    if (!goesIn || price == null || !_isStill(stored)) return null;
    final patch = {
      ...supplierPricePatch(
        stored,
        supplierId: plan.supplierId,
        cost: price,
        day: plan.day,
      ),
    };
    // What the shop paid last was their price, also where nobody wrote it down
    // as theirs: "now ₹142, before ₹138" on the page of the supplier.
    if (_moved && _theirLast <= 0 && _paidThem) {
      patch['vendorPricesBefore'] = {
        ...safeMap(stored['vendorPricesBefore']),
        plan.supplierId: was,
      };
    }
    // At the same price as before the last one paid stays: some of it may have
    // been free.
    if (!plan.usesAsCosts || !isTheirs || !_moved && product.costPrice > 0) {
      patch.remove('costPrice');
    }
    return patch;
  }

  /// What changes about what it is sold for. With [oldFirst] the packs that say
  /// less are sold at the old price before the new one begins.
  Map<String, Object?>? pricePatch(
    Map<String, dynamic> stored, {
    required bool oldFirst,
    required DateTime since,
  }) {
    if (!goesIn || !_isStill(stored)) return null;
    final product = ProductModel.fromMap(stored, this.product.id);
    // Somebody set another price since this page was opened, and meant it.
    final sell =
        isTyped ||
            ChangeBook.sameValue(
              product.sellingPrice,
              this.product.sellingPrice,
            )
        ? sellNext
        : null;
    final printed = ChangeBook.sameValue(product.mrp, this.product.mrp)
        ? mrpNext
        : null;
    if (sell == null && printed == null) return null;
    final selling = sell ?? product.sellingPrice;
    if (oldFirst &&
        sell != null &&
        (printed ?? 0) > product.mrp + .005 &&
        oldPacksWait(product, selling)) {
      return {
        NextPrice.field: NextPrice(
          selling: selling,
          mrp: printed!,
          old: product.shelfQuantity,
          since: since,
        ).toMap(),
      };
    }
    return {'mrp': ?printed, 'sellingPrice': ?sell};
  }

  // --------------------------------------------------------------------- answers

  void _changed() => plan._forget();

  void takeRow(ListGoods row) {
    _row = row;
    _changed();
  }

  /// The price is for a box of [pieces], or for one where the shop counts boxes.
  void isForBox(int pieces) {
    final one = _hasCost ? _inShop(row.cost!) : 0;
    _per = _old > 0 && one < _old ? 1 / pieces : pieces.toDouble();
    _perSeen = true;
    _changed();
  }

  /// The price is right as it stands there.
  void isForOne() {
    _per = 1;
    _perSeen = true;
    _changed();
  }

  void askBoxAgain() {
    _per = null;
    _perSeen = false;
    _changed();
  }

  void sellFor(double? price) {
    _typed = price != null && price > 0 ? price : null;
    if (_typed != null) _takes = true;
    _changed();
  }

  void take(bool yes) {
    _takes = yes;
    _changed();
  }

  void leaveOut(bool out) {
    leftOut = out;
    _changed();
  }
}

/// For how many of what the shop counts a price in [row] is. Null for a box of
/// nobody knows how many.
double? _unitsFor(ListGoods row, ProductModel product) {
  final theirs = countUnitOf(row.unit);
  if (theirs == null) return 1;
  final mine = countUnitOf(product.baseUnit);
  if (mine != null && mine.name == theirs.name) {
    return theirs.times / mine.times;
  }
  if (isByTheGram(product.baseUnit)) {
    return const {'kg', 'ltr'}.contains(theirs.name) ? 1000 : 1;
  }
  if (product.hasPackUnit &&
      countUnitOf(product.packUnit)?.name == theirs.name) {
    return product.unitsPerPack.toDouble();
  }
  if (theirs.holds) return row.inPack > 1 ? row.inPack.toDouble() : null;
  // "per pkt" of a thing the shop counts in pieces.
  return theirs.times.toDouble();
}

/// Something in the list that the shop does not sell.
class RateOther {
  RateOther._(this.plan, this.goods);

  final RatePlan plan;
  final ListGoods goods;
  bool chosen = false;
  double? _typed;

  String get name => [
    goods.name,
    if (goods.size.isNotEmpty && !goods.name.contains(goods.size)) goods.size,
  ].join(' ');

  CountUnit? get _unit => countUnitOf(goods.unit);

  /// It comes in boxes, and the list says how many are in one: then the shop
  /// counts what is in them.
  bool get _opens => (_unit?.holds ?? false) && goods.inPack > 1;
  double get _per =>
      _opens ? goods.inPack.toDouble() : (_unit?.times ?? 1).toDouble();

  /// What one costs the shop, or null.
  double? get cost => (goods.cost ?? 0) <= 0
      ? null
      : GoodsSums.each(
          GoodsSums.inShop(
            goods.cost! / _per,
            goods.gst ?? plan.usualRate,
            plan.tax,
          ),
          1,
        );

  double? get mrp {
    final said = goods.mrp ?? 0;
    if (said <= 0) return null;
    return _per > 1 && goods.cost != null && said >= goods.cost!
        ? GoodsSums.each(said / _per, 1)
        : said;
  }

  /// What it is sold for: as typed, else what the pack says.
  double? get sells => _typed ?? mrp;

  void sellFor(double? price) {
    _typed = price != null && price > 0 ? price : null;
    plan._forget();
  }

  void choose(bool yes) {
    chosen = yes;
    plan._forget();
  }

  /// As a line of a list of the shop's own, with prices for one.
  ListGoods get _asOwn => ListGoods(
    source: goods.source,
    row: goods.row,
    name: goods.name,
    category: goods.category,
    company: goods.company,
    size: goods.size,
    barcode: goods.barcode,
    hsn: goods.hsn,
    gst: goods.gst,
    mrp: mrp,
    sell: sells,
    cost: cost,
    // "1x24" is no unit to count in.
    unit: _opens || (_unit?.times ?? 1) > 1
        ? 'pcs'
        : _unit == null
        ? ''
        : goods.unit,
    packUnit: _opens ? _unit!.name : goods.packUnit,
    inPack: _opens ? goods.inPack : 0,
    supplier: plan.supplierName,
  );
}

/// A rate list against the shop.
class RatePlan {
  RatePlan._({
    required this.list,
    required this.shop,
    required this.supplierId,
    required this.supplierName,
    required this.day,
    required this.memory,
    required this.onBills,
    required this.usualRate,
    required this.inCosts,
  }) : inList = list.costHasGst ?? memory.gstInside;

  final ReadList list;
  final ListShop shop;

  /// Also when they are not in the shop yet: then it is the id they get.
  final String supplierId;
  final String supplierName;

  /// The day these prices are from.
  final DateTime day;
  final RateMemory memory;

  /// The shop shows GST on its bills.
  final bool onBills;

  /// For things without a rate of their own.
  final double usualRate;

  /// Whether GST is in the prices of this list, and in the buying prices of the
  /// shop. Null while nobody has said.
  bool? inList;
  bool? inCosts;

  /// The prices of this list become the buying prices.
  bool usesAsCosts = true;

  /// The things of the shop that are in the list.
  final List<RateLine> lines = [];

  /// What is nearly called like something of the shop: the same one?
  final List<ListLine> alike = [];

  /// What the shop does not sell.
  final List<RateOther> others = [];

  /// Things of the shop that are in the list without a price.
  final List<ProductModel> priceless = [];

  /// Names somebody has said are none of ours.
  final Set<String> _notOurs = {};

  late final bool _hasPrices = list.goods.any((g) => (g.cost ?? 0) > 0);

  // ------------------------------------------------------------------------- GST

  GoodsTax get tax => GoodsTax(
    onBills: onBills,
    usualRate: usualRate,
    // As long as nobody has said it, both are written in the same way.
    onPaper: inList ?? (onBills ? inCosts ?? false : true),
    inCosts: inCosts,
  );

  bool get _hasRates =>
      lines.any((l) => l.rate > 0) || list.goods.any((g) => (g.gst ?? 0) > 0);

  /// Is GST in the prices of this list? Asked once for each supplier.
  bool get asksList => inList == null && _hasRates;

  /// And in what the shop writes down as its buying prices? Without it a price
  /// with GST is held against one without. Asked once in the life of a shop.
  bool get asksCosts =>
      !asksList && onBills && inCosts == null && exampleOfCosts != null;

  /// A thing to ask with, one with a price in both.
  RateLine? get exampleOfCosts => lines
      .where((l) => l.rate > 0 && l.isTheirs && l.product.costPrice > 0)
      .firstOrNull;

  /// The thing to ask about the list with: one of ours, with a rate.
  RateLine? get example =>
      exampleOfCosts ??
      lines.where((l) => l.rate > 0).firstOrNull ??
      lines.firstOrNull;

  void listHasGst(bool inside) {
    inList = inside;
    _forget();
  }

  void costsHaveGst(bool inside) {
    inCosts = inside;
    _forget();
  }

  /// Nearly all prices moved, and by just as much as the GST. Then somebody took
  /// the wrong answer.
  bool get gstLooksWrong {
    if (!_hasRates || inList == null) return false;
    var (all, byGst) = (0, 0);
    for (final line in lines) {
      if (line.was <= 0 || line.now == null || line.rate <= 0) continue;
      all++;
      final moved = line.now! / line.was;
      final whole = 1 + line.rate / 100;
      if ((moved - whole).abs() < .006 || (moved - 1 / whole).abs() < .006) {
        byGst++;
      }
    }
    return byGst >= 3 && byGst * 2 >= all;
  }

  // ---------------------------------------------------------------------- groups

  Map<RateMove, List<RateLine>>? _groups;
  void _forget() => _groups = null;

  Map<RateMove, List<RateLine>> get _byMove {
    if (_groups case final groups?) return groups;
    final groups = <RateMove, List<RateLine>>{};
    for (final line in lines) {
      if (!line.isBoughtHere || line.ask != null || line.leftOut) continue;
      (groups[line.move] ??= []).add(line);
    }
    int byName(RateLine a, RateLine b) =>
        a.product.name.toLowerCase().compareTo(b.product.name.toLowerCase());
    for (final group in groups.values) {
      group.sort((a, b) {
        // What moved most is first.
        final by = b.share.abs().compareTo(a.share.abs());
        return by != 0 ? by : byName(a, b);
      });
    }
    return _groups = groups;
  }

  List<RateLine> of(RateMove move) => _byMove[move] ?? const [];
  List<RateLine> get asking => [
    for (final line in lines)
      if (line.ask != null) line,
  ];
  List<RateLine> get leftOut => [
    for (final line in lines)
      if (line.leftOut) line,
  ];

  /// Things of the shop that are bought from somebody else.
  List<RateLine> get elsewhere => [
    for (final line in lines)
      if (!line.isBoughtHere && line.ask == null && !line.leftOut) line,
  ];

  /// How many things of this list the shop buys here.
  int get boughtHere => lines.where((l) => l.isBoughtHere).length;

  /// Things with another price than before, and those that get another selling
  /// price.
  int get newPrices => lines.where((l) => l.changes && l.isBoughtHere).length;
  int get newSelling => lines.where((l) => l.sellNext != null).length;

  Iterable<RateLine> get goingIn => lines.where((l) => l.goesIn);
  List<RateLine> get oldPacks => [
    for (final line in lines)
      if (line.hasOldPacks) line,
  ];
  List<RateOther> get chosen => [
    for (final other in others)
      if (other.chosen) other,
  ];

  // --------------------------------------------------------------------- answers

  void useAsCosts(bool yes) {
    usesAsCosts = yes;
    _forget();
  }

  /// [line] is [product].
  void isSame(ListLine line, ProductModel product) {
    alike.remove(line);
    _meet(line.rows, product);
    _forget();
  }

  /// [line] is another thing, and none of the shop's.
  void isOther(ListLine line) {
    alike.remove(line);
    for (final row in line.rows) {
      _notOurs.add(calledKey(row));
    }
    others.insert(0, RateOther._(this, line.goods));
    _forget();
  }

  /// The app had taken [line] for one of the shop's, and it is not.
  void isAnother(RateLine line) {
    lines.remove(line);
    for (final row in line.rows) {
      _notOurs.add(calledKey(row));
    }
    others.insert(0, RateOther._(this, line.row));
    _forget();
  }

  void _meet(List<ListGoods> rows, ProductModel product) {
    final before = lines.where((l) => l.product.id == product.id).firstOrNull;
    final all = [...?before?.rows, ...rows];
    final priced = [
      for (final row in all)
        if ((row.cost ?? 0) > 0) row,
    ];
    // A list of nothing but new MRPs has something to say as well.
    final telling = priced.isNotEmpty || _hasPrices
        ? priced
        : [
            for (final row in all)
              if ((row.mrp ?? 0) > 0) row,
          ];
    if (telling.isEmpty) {
      priceless.add(product);
      return;
    }
    final said = memory.names[calledKey(telling.last)]?.per ?? 1;
    final line = RateLine._(
      this,
      telling,
      product,
      per: said > 0 && said != 1 ? said : null,
    );
    final at = before == null ? -1 : lines.indexOf(before);
    at < 0 ? lines.add(line) : lines[at] = line;
  }

  // --------------------------------------------------------------- what is saved

  /// What was said about names, with what earlier lists had taught.
  Map<String, CalledName> get names => {
    ...memory.names,
    for (final key in _notOurs) key: (productId: '', per: 1.0),
    for (final line in lines)
      if (line.ask == null)
        for (final row in line.rows)
          calledKey(row): (productId: line.product.id, per: line.per),
  };

  /// The chosen things as new goods, with nothing in stock.
  ListPlan? get newGoods {
    final some = chosen;
    if (some.isEmpty) return null;
    final plan = planList(
      ReadList(
        kind: ListKind.goods,
        kindSure: true,
        columns: const [],
        typed: true,
        goods: [for (final other in some) other._asOwn],
      ),
      ListShop(
        places: shop.places,
        mainPlace: shop.mainPlace,
        units: shop.units,
        lowDefault: shop.lowDefault,
        categories: shop.categories,
        suppliers: {
          ...shop.suppliers,
          supplierName.trim().toLowerCase(): (
            id: supplierId,
            name: supplierName,
          ),
        },
        packRules: shop.packRules,
        seesCosts: shop.seesCosts,
      ),
      way: StockWay.none,
    );
    return plan;
  }
}

/// Holds [list] against [shop].
RatePlan planRates(
  ReadList list,
  ListShop shop, {
  required String supplierId,
  required String supplierName,
  required DateTime day,
  RateMemory memory = const RateMemory(),
  bool onBills = false,
  double usualRate = 0,
  bool? inCosts,
}) {
  final plan = RatePlan._(
    list: list,
    shop: shop,
    supplierId: supplierId,
    supplierName: supplierName,
    day: day,
    memory: memory,
    onBills: onBills,
    usualRate: onBills ? usualRate : 0,
    inCosts: inCosts,
  );
  final met = planList(
    list,
    shop,
    way: StockWay.none,
    called: {
      for (final MapEntry(:key, :value) in memory.names.entries)
        if (value.productId.isNotEmpty) key: value.productId,
    },
  );
  final ours = <String>{};
  for (final line in met.lines) {
    final product = line.known;
    if (product == null) continue;
    // "Parle G" for ₹5 and "Parle G" for ₹10 are two packs. The shop has the one
    // whose MRP it wrote down.
    final own = [
      for (final row in line.rows)
        if (product.mrp <= 0 || row.mrp == null || row.mrp == product.mrp) row,
    ];
    final split =
        own.any((r) => r.mrp != null) && own.length < line.rows.length;
    plan._meet(split ? own : line.rows, product);
    if (split) {
      for (final row in line.rows) {
        if (!own.contains(row)) plan.others.add(RateOther._(plan, row));
      }
    }
    ours.add(product.id);
  }
  for (final line in met.lines) {
    if (!line.isNew) continue;
    // What stands in the list under its own name is not this one as well.
    line.alike = [
      if (memory.names[calledKey(line.rows.first)] == null)
        for (final product in line.alike)
          if (!ours.contains(product.id)) product,
    ];
    if (line.alike.isNotEmpty) {
      plan.alike.add(line);
    } else if ((line.goods.cost ?? line.goods.mrp ?? 0) > 0) {
      // Without a price it is "Thank you, call before 5".
      plan.others.add(RateOther._(plan, line.goods));
    }
  }
  return plan;
}

/// Who of [suppliers] is named in [texts]: the name of the file, a line above the
/// list, or the sender in a chat. Null when nobody is, or two could be meant.
({String id, String name})? supplierIn(
  Iterable<String> texts,
  Iterable<({String id, String name})> suppliers,
) {
  List<String> wordsOf(String text) => [
    for (final word in text.toLowerCase().split(
      RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true),
    ))
      if (word.isNotEmpty) word,
  ];
  final said = {for (final text in texts) ...wordsOf(text)};
  final all = suppliers.toList();
  final named = [
    for (final s in all)
      if (wordsOf(s.name) case final words
          when words.isNotEmpty && words.every(said.contains))
        s,
  ];
  if (named.length == 1) return named.single;
  if (named.length > 1) {
    // "Gupta" and "Gupta Traders" are both in "Gupta Traders": the longer one.
    named.sort((a, b) => b.name.length - a.name.length);
    return named[0].name.length > named[1].name.length ? named[0] : null;
  }
  // "Gupta rate list Dec.xlsx", from Gupta Traders.
  final byFirst = [
    for (final s in all)
      if (wordsOf(s.name).firstOrNull case final first?
          when first.length > 3 && said.contains(first))
        s,
  ];
  return byFirst.length == 1 ? byFirst.single : null;
}
