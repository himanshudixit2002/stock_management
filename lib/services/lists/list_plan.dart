/// What bringing a list would do to this shop, worked out before anything is
/// saved.
///
/// Rows that mean one thing are put together, things the shop has already are
/// found, counts are put into the unit of the shop. Where that needs somebody
/// who knows the goods, the line has a [ListCheck]. No widgets and no database,
/// so every rule can be tried with a table of cases.
library;

import 'dart:math' as math;

import '../../config/constants.dart';
import '../../models/product_model.dart';
import '../../models/unit_conversion_rule.dart';
import '../../utils/main_place.dart';
import '../../utils/product_search.dart' show compactProductToken;
import '../../utils/stock_places.dart';
import '../../utils/unit_conversion.dart' show sameLabel;
import '../shop_scan/scan_merge.dart' show GoodsName, PackSize;
import '../unit_conversion_planner.dart' show perUnitPrice, withRulePack;
import 'list_cells.dart';
import 'list_reader.dart';
import 'list_words.dart';
import 'list_write.dart';

export 'list_write.dart';

/// What the counts in a list mean.
enum StockWay {
  /// They came in now, on top of what is there.
  cameIn,

  /// They are all there is.
  allIHave,

  /// The list is not about stock.
  none,
}

/// Something a person should look at.
enum CheckKind {
  /// Close to a thing in the shop: the same one?
  alike(waits: true),

  /// Counted in boxes, and nobody knows how many are in one.
  boxes(waits: true),

  /// Counted in boxes, and nobody knows if the price is for one of them or for a
  /// piece.
  boxPrice(waits: true),

  /// A new stock was typed in our file, and goods were sold since it was made.
  moved(waits: true),

  /// In the list more than once.
  twice,

  /// Far from the price there is now, as if it were for a whole box.
  jump,
  noPrice,
  belowCost,
  aboveMrp,

  /// 12% and 28% are no more.
  oldGst,

  /// An old app can say -7.
  lessThanNone,

  /// 12.5 kg, where the shop counts whole ones.
  half,
  sizeGuess,
  cutCode;

  const CheckKind({this.waits = false});

  /// The line is not brought before somebody answered.
  final bool waits;

  /// Only told. There is nothing to answer.
  bool get isNews => const {lessThanNone, half, cutCode}.contains(this);
}

/// What the shop has, as far as a list touches it.
class ListShop {
  ListShop({
    this.products = const [],
    this.places = const [],
    this.mainPlace = 'Shop',
    this.units = kDefaultUnits,
    this.lowDefault = kDefaultLowStockThreshold,
    Map<String, String> categories = const {},
    Map<String, ({String id, String name})> suppliers = const {},
    this.packRules = const [],
    this.gstInPrices,
    this.gstInCosts,
    this.usualGst = 0,
    this.seesCosts = true,
  }) : categories = {...categories},
       suppliers = {...suppliers};

  final List<ProductModel> products;
  final List<String> places;

  /// Where goods go when the list does not say.
  final String mainPlace;
  final List<String> units;
  final int lowDefault;

  /// Ids by name in small letters.
  final Map<String, String> categories;
  final Map<String, ({String id, String name})> suppliers;
  final List<UnitConversionRule> packRules;

  /// Whether the prices of the shop have the GST in them. Null when its bills have
  /// no GST. [usualGst] is for goods without a rate of their own.
  final bool? gstInPrices;

  /// Whether the GST is in its buying prices. Null when nobody has said it.
  final bool? gstInCosts;
  final double usualGst;

  /// Without it buying prices are neither shown nor brought.
  final bool seesCosts;

  late final _Shelf _shelf = _Shelf(products);

  /// The name the shop has for [place]: "shop" is "Shop". Goods in a place that
  /// is spelled otherwise cannot be sold at the counter.
  ///
  /// "On the way" is no place to put goods, so those come to the main one.
  String placeNamed(String place) {
    final said = place.trim();
    return said.isEmpty || isNameOfAway(said)
        ? mainPlace
        : placeAsWritten(said, places);
  }
}

/// How rows that mean one thing are taken.
enum Twice { together, last }

/// One thing of the list: one row, or several that mean the same.
class ListLine {
  ListLine._(this.plan, this.rows, {this.known, this.alike = const []})
    : goods = _joined(rows),
      twice = _isSameLine(rows) ? Twice.last : Twice.together;

  final ListPlan plan;
  final List<ListGoods> rows;

  /// What the list says about it, with what a person has put right.
  ListGoods goods;

  /// The thing in the shop, or null when it is new.
  ProductModel? known;

  /// Things in the shop it could be.
  List<ProductModel> alike;

  bool leftOut = false;

  /// Whether several rows are added up. The very same line twice counts once,
  /// until somebody says something else.
  Twice twice;
  bool _twiceSeen = false;

  static bool _isSameLine(List<ListGoods> rows) {
    final first = rows.first;
    return rows.length > 1 &&
        rows.every(
          (r) =>
              r.name == first.name &&
              r.stock == first.stock &&
              r.unit == first.unit &&
              r.place == first.place &&
              r.places.isEmpty &&
              r.sell == first.sell &&
              r.cost == first.cost &&
              r.mrp == first.mrp,
        );
  }

  /// Its rows are the very same line.
  bool get isSameLine => _isSameLine(rows);

  /// How many pieces it is with all rows, and with the last one alone.
  ({int together, int last}) get twiceSums {
    final now = twice;
    int sum(Twice how) {
      twice = how;
      return stockSum ?? 0;
    }

    final sums = (together: sum(Twice.together), last: sum(Twice.last));
    twice = now;
    return sums;
  }

  /// More than one row says how many there are, and it matters which counts. One
  /// row for each place is no question.
  bool get _asksTwice {
    if (rows.length < 2 || _twiceSeen || _typedStock != null) return false;
    final counted = rows.where((r) => r.stock != null || r.places.isNotEmpty);
    if (counted.length < 2) return false;
    final places = {for (final r in counted) r.place};
    if (!places.contains('') && places.length == counted.length) return false;
    final (:together, :last) = twiceSums;
    return together != last;
  }

  /// How many are in a box, said by a person.
  int inBox = 0;

  /// A person has looked at the price and it is right.
  bool priceSeen = false;

  /// The price of the shop stays, whatever the list says.
  bool _keepsPrice = false;

  /// Said by a person for this one, where the rate of the list has ended.
  double? gstNow;

  bool get isNew => known == null;

  static ListGoods _joined(List<ListGoods> rows) {
    if (rows.length == 1) return rows.single;
    T? last<T extends Object>(T? Function(ListGoods) of) =>
        rows.reversed.map(of).nonNulls.firstOrNull;
    String word(String Function(ListGoods) of) =>
        rows.reversed.map(of).where((w) => w.isNotEmpty).firstOrNull ?? '';
    final first = rows.first;
    return ListGoods(
      source: first.source,
      sheet: first.sheet,
      row: first.row,
      name: first.name,
      category: word((g) => g.category),
      company: word((g) => g.company),
      size: word((g) => g.size),
      sizeGuessed: rows.any((g) => g.sizeGuessed),
      barcode: word((g) => g.barcode),
      barcodeCut: rows.every((g) => g.barcodeCut),
      hsn: word((g) => g.hsn),
      gst: last((g) => g.gst),
      gstInside: last((g) => g.gstInside),
      mrp: last((g) => g.mrp),
      sell: last((g) => g.sell),
      cost: last((g) => g.cost),
      stockBefore: first.stockBefore,
      newStock: {for (final g in rows) ...g.newStock},
      placesBefore: first.placesBefore,
      changed: rows.any((g) => g.changed == null)
          ? null
          : {for (final g in rows) ...g.changed!},
      packUnit: word((g) => g.packUnit),
      inPack: rows.map((g) => g.inPack).fold(0, math.max),
      low: last((g) => g.low),
      supplier: word((g) => g.supplier),
      note: word((g) => g.note),
      id: word((g) => g.id),
      strange: {for (final g in rows) ...g.strange},
    );
  }

  // ----------------------------------------------------------------- numbers

  /// The unit this thing is counted in.
  String get unit {
    if (known case final product?) return product.baseUnit;
    final said = rows.map((r) => r.unit).where((u) => u.isNotEmpty).firstOrNull;
    if (_inGrams) return isLooseLitre(said ?? '') ? 'ml' : 'g';
    if (said == null) {
      return plan.shop.units.contains(kDefaultUnit)
          ? kDefaultUnit
          : plan.shop.units.firstOrNull ?? kDefaultUnit;
    }
    // Boxes of so many are counted by the piece.
    if (countUnitOf(said)?.holds ?? false) {
      if (_boxOf > 1) return shopUnit('pcs', plan.shop.units);
    }
    return shopUnit(said, plan.shop.units);
  }

  static bool isLooseLitre(String unit) => countUnitOf(unit)?.name == 'ltr';

  /// Counted by the gram: only new goods, sold loose, and only when asked for.
  bool get _inGrams =>
      plan.countInGrams &&
      isNew &&
      rows.every(
        (r) => const {'kg', 'ltr'}.contains(countUnitOf(r.unit)?.name),
      );

  /// Pieces in a box, as far as anybody has said.
  int get _boxOf => inBox > 1
      ? inBox
      : goods.inPack > 1
      ? goods.inPack
      : (known?.unitsPerPack ?? 1);

  /// How many of [unit] one of what [row] counts is, or null when nobody knows.
  double? _worth(ListGoods row) {
    if (_inGrams) return 1000;
    if (row.unit.isEmpty) return 1;
    final theirs = countUnitOf(row.unit)?.name ?? row.unit.toLowerCase();
    final holds = countUnitOf(row.unit)?.holds ?? false;
    final product = known;
    if (product == null) {
      if (!holds) return 1;
      if (_boxOf > 1) return _boxOf.toDouble();
      // "2 box 5 pcs" is a number only for who knows the box.
      return row.loose > 0 ? null : 1;
    }
    final mine = countUnitOf(product.baseUnit);
    final name = mine?.name ?? product.baseUnit.toLowerCase();
    // "24 pcs" of a thing the shop counts by the dozen.
    if (mine != null && mine.times > 1 && theirs == mine.name) {
      return 1 / mine.times;
    }
    if (name == theirs) return 1;
    final small = const {'g', 'gm', 'gms', 'gram', 'grams', 'ml'};
    if (const {'kg', 'ltr'}.contains(theirs) && small.contains(name)) {
      return 1000;
    }
    if (const {'kg', 'ltr'}.contains(name) && small.contains(theirs)) {
      return 0.001;
    }
    final pack =
        countUnitOf(product.packUnit)?.name ?? product.packUnit.toLowerCase();
    if (product.hasPackUnit && pack == theirs) {
      return product.unitsPerPack.toDouble();
    }
    if (holds) return _boxOf > 1 ? _boxOf.toDouble() : null;
    // "12 pkt" of a thing the shop counts in pieces.
    return 1;
  }

  bool get _boxesUnknown =>
      plan.way != StockWay.none &&
      _typedStock == null &&
      rows.any((r) => (r.stock ?? 0) > 0 && _worth(r) == null);

  bool _half = false;
  bool _lessThanNone = false;

  /// A person has typed the count over.
  int? _typedStock;

  /// The stock the list says, by place and in [unit]. Null when it says none.
  Map<String, int>? get stock {
    _half = false;
    _lessThanNone = false;
    if (plan.way == StockWay.none) return null;
    if (_typedStock case final typed?) return {_placeOf(rows.first): typed};
    if (_keepsStock || _ownFile && !_stockTyped) return null;
    if (_ownFile || _newTyped) {
      return {
        for (final MapEntry(:key, :value) in _typedBy.entries)
          key.isEmpty ? _placeOf(rows.first) : plan.shop.placeNamed(key):
              _whole(value) +
              (_typedBefore ?? false ? _isIn(key) - _wasIn(key) : 0),
      }..updateAll((_, n) => math.max(0, n));
    }
    Map<String, int>? all;
    void put(String place, double count, double worth, [int loose = 0]) {
      var whole = 0;
      if (count < 0) {
        _lessThanNone = true;
      } else {
        final pieces = count * worth;
        whole = (pieces + 0.0005).floor();
        if (pieces - whole > 0.0005) _half = true;
      }
      (all ??= {})[place] = (all![place] ?? 0) + whole + loose;
    }

    for (final row in twice == Twice.last ? [rows.last] : rows) {
      final worth = _worth(row);
      if (worth == null) return null;
      if (row.places.isNotEmpty) {
        for (final MapEntry(key: place, value: count) in row.places.entries) {
          // What is on the way is not for a list to count.
          if (isNameOfAway(place) && known != null && isCount) continue;
          put(plan.shop.placeNamed(place), count, worth);
        }
      } else if (row.stock case final count?) {
        put(_placeOf(row), count, worth, row.loose);
      }
    }
    return all;
  }

  int _whole(double count) {
    if (count < 0) _lessThanNone = true;
    final whole = (count + 0.0005).floor();
    if (count - whole > 0.0005) _half = true;
    return math.max(0, whole);
  }

  /// Where [row] says the goods are. Empty when it does not and the thing is in
  /// more than one place, which only matters for "this is all I have".
  String _placeOf(ListGoods row) {
    if (row.place.isNotEmpty) return plan.shop.placeNamed(row.place);
    final has = [
      for (final MapEntry(:key, :value) in _shelves.entries)
        if (value > 0) key,
    ];
    if (isCount && has.length > 1) return '';
    return has.length == 1 ? has.single : plan.shop.mainPlace;
  }

  /// It comes out of a file of ours that says what the stock was then.
  bool get _ownFile =>
      known != null && plan.ownFile && goods.stockBefore != null;

  /// The counts are what there is, and not what came on top.
  bool get isCount => plan.way == StockWay.allIHave || _ownFile;

  /// In a file of ours: what stands in the column for places is another stock
  /// than the one it was made with.
  bool get _placesTyped {
    final places = goods.places;
    if (places.isEmpty) return false;
    return goods.changed?.contains(ListField.places) ??
        places.entries
                .where((e) => !isNameOfAway(e.key))
                .fold<double>(0, (a, e) => a + e.value) !=
            goods.stockBefore;
  }

  bool get _quantityTyped =>
      _ownFile &&
      !_newTyped &&
      !_placesTyped &&
      goods.stock != null &&
      goods.stock != goods.stockBefore;

  /// Something stands in the yellow column.
  bool get _newTyped => goods.newStock.isNotEmpty;
  bool get _stockTyped => _newTyped || _placesTyped || _quantityTyped;

  /// How many somebody has typed, by place. Under an empty name for all of it.
  Map<String, double> get _typedBy => _newTyped
      ? goods.newStock
      : _placesTyped
      ? {
          // A place that was taken out of the cell has none left.
          for (final place in goods.placesBefore.keys)
            if (!isNameOfAway(place)) place: 0,
          for (final MapEntry(:key, :value) in goods.places.entries)
            if (!isNameOfAway(key)) key: value,
        }
      : {'': goods.stock ?? 0};

  /// How many lay where when the file was made. Empty when nobody can tell: the
  /// cell was typed over, and the file has no copy of how it was.
  Map<String, double> get _placesThen => goods.placesBefore.isNotEmpty
      ? goods.placesBefore
      : _placesTyped
      ? const {}
      : goods.places;

  /// How many there were in [place] when the file was made, and are now.
  int _wasIn(String place) => place.isEmpty
      ? goods.stockBefore!.round()
      : (_placesThen.entries
                    .where((e) => sameLabel(e.key, place))
                    .firstOrNull
                    ?.value ??
                0)
            .round();
  int _isIn(String place) =>
      place.isEmpty ? stockNow : _shelves[plan.shop.placeNamed(place)] ?? 0;

  /// Said by a person: the number was typed before the goods moved, so what was
  /// sold since comes off it.
  bool? _typedBefore;

  /// Said by a person: the stock of the shop is right as it is.
  bool _keepsStock = false;

  /// The stock when the file was made, what there is now, and what was typed, in
  /// the places somebody typed something for.
  ({int before, int now, int typed}) get movedFrom {
    var (before, now, typed) = (0, 0, 0);
    _typedBy.forEach((place, count) {
      before += _wasIn(place);
      now += _isIn(place);
      typed += count.round();
    });
    return _placesTyped && _placesThen.isEmpty
        ? (before: _wasIn(''), now: stockNow, typed: typed)
        : (before: before, now: now, typed: typed);
  }

  /// Goods were sold or came in since our file was made, and a new number was
  /// typed. Is it from before or after?
  bool get _moved {
    if (!_ownFile || !_stockTyped || _keepsStock) return false;
    if (_typedStock != null || _typedBefore != null) return false;
    final (:before, :now, :typed) = movedFrom;
    if (_placesTyped && _placesThen.isEmpty) {
      return before != now && typed != now;
    }
    // The same file once more: what it says is there by now.
    return _typedBy.entries.any((e) {
      final isIn = _isIn(e.key);
      return _wasIn(e.key) != isIn && e.value.round() != isIn;
    });
  }

  /// What stands in the shop now, without what is on the way.
  Map<String, int> get _shelves => {
    for (final MapEntry(:key, :value)
        in (known?.locationQuantities ?? const <String, int>{}).entries)
      if (isShelf(key)) key: value,
  };

  /// How many are in the shop now.
  int get stockNow {
    final product = known;
    if (product == null) return 0;
    return product.locationQuantities.isEmpty
        ? product.quantity
        : onShelves(product.locationQuantities);
  }

  /// All the stock the list says, in [unit].
  int? get stockSum => stock?.values.fold<int>(0, (a, b) => a + b);

  /// How many will be in the shop afterwards.
  int? get stockAfter {
    final said = stock;
    if (said == null) return null;
    final sum = said.values.fold(0, (a, b) => a + b);
    if (!isCount) return stockNow + sum;
    if (said.containsKey('')) return sum;
    // "Shop: 12" says nothing about the godown.
    return sum +
        _shelves.entries
            .where((e) => !said.containsKey(e.key))
            .fold(0, (a, e) => a + math.max(0, e.value));
  }

  // ------------------------------------------------------------------ prices

  /// A price for one of [unit]. In a list by the kilo and counted by the gram
  /// it is a thousandth, and of a price for a box each piece has its part.
  double? _price(double? listed, {int paise = 100}) => listed == null
      ? null
      : _inGrams
      ? perUnitPrice(listed, 1000)
      : _ofBox ?? false
      ? (listed / _boxOf * paise).round() / paise
      : listed;

  double? get sell => _keepsPrice ? null : _asInShop(_price(goods.sell));

  /// The rate bills take for it, once it is in the shop.
  double get _onBills => gst ?? known?.taxRate ?? plan.shop.usualGst;

  /// Whether its price has the GST in it, and the shop writes prices without, or
  /// the other way round. Then the customer would pay another price than the list
  /// says.
  bool get gstDiffers {
    final inList = goods.gstInside ?? plan.list.sellHasGst;
    final inShop = plan.shop.gstInPrices;
    return inList != null &&
        inShop != null &&
        inList != inShop &&
        (goods.sell ?? 0) > 0 &&
        _onBills > 0;
  }

  /// [price] so that the customer pays what the list says. Without the GST it has
  /// four places behind the point: with two, ten for ₹100 come to ₹1,000.05.
  double? _asInShop(double? price) {
    if (price == null || !plan.keepsBillPrice || !gstDiffers) return price;
    final times = 1 + _onBills / 100;
    return plan.shop.gstInPrices!
        ? (price * times * 100).round() / 100
        : (price / times * 10000).round() / 10000;
  }

  /// What a customer would pay for one: with the price as it stands in the list,
  /// and with the price the list means.
  ({double asWritten, double asMeant}) get billPrices {
    final price = _price(goods.sell) ?? 0;
    final times = 1 + _onBills / 100;
    double paise(double v) => (v * 100).round() / 100;
    return plan.shop.gstInPrices ?? true
        ? (asWritten: price, asMeant: paise(price * times))
        : (asWritten: paise(price * times), asMeant: price);
  }

  double? get cost =>
      plan.shop.seesCosts ? _price(goods.cost, paise: 10000) : null;
  double? get mrp => _mrpOfPiece ? goods.mrp : _price(goods.mrp);

  /// The list counts it in boxes, and the shop by the piece.
  bool get _inBoxes =>
      _boxOf > 1 &&
      rows.any((r) => countUnitOf(r.unit)?.holds ?? false) &&
      !(countUnitOf(unit)?.holds ?? false);

  double get _listed => (goods.sell ?? 0) > 0 ? goods.sell! : goods.cost ?? 0;

  /// Dearer than the MRP can only be the price of more than one.
  bool get _mrpOfPiece => (goods.mrp ?? 0) > 0 && _listed > goods.mrp!;

  /// Whether the prices of the list are for a whole box. Null when nobody knows.
  bool? get _ofBox {
    if (!_inBoxes || _listed <= 0) return false;
    final product = known;
    final now = product == null
        ? 0.0
        : (goods.sell ?? 0) > 0
        ? product.sellingPrice
        : product.costPrice;
    if (now > 0) {
      // Whatever is nearer to the price there is.
      double far(double price) => math.log(price / now).abs();
      return far(_listed / _boxOf) < far(_listed);
    }
    return _mrpOfPiece ? true : plan.boxPrices;
  }

  /// "₹480, for a box of 24 or for one?"
  ({double price, int inBox}) get boxPrice => (price: _listed, inBox: _boxOf);

  /// The rate to save, or null to leave it as it is.
  double? get gst {
    if (gstNow != null) return gstNow;
    final said = goods.gst;
    if (said == null || !gstRatesOld.contains(said)) return said;
    if (_stillOld) return said;
    return plan.gstAnswers[(said, suggestedGst)];
  }

  /// Bricks kept 12% when everything else lost it.
  bool get _stillOld =>
      goods.gst == 12 &&
      const [
        '6815',
        '6901',
        '6904',
        '6905',
      ].any((code) => _hsn.startsWith(code));

  String get _hsn => goods.hsn.isNotEmpty ? goods.hsn : known?.hsnCode ?? '';

  /// What most goods of an ended rate have now: 5% for 12%, 18% for 28%, and
  /// 40% for cold drinks and tobacco.
  double get suggestedGst {
    if (goods.gst != 28) return 5;
    final biri = _hsn.startsWith('24031921') || _hsn.startsWith('24031929');
    return !biri && (_hsn.startsWith('2202') || _hsn.startsWith('24'))
        ? 40
        : 18;
  }

  // ------------------------------------------------------------------ checks

  bool get _priceJumps {
    final now = known?.sellingPrice ?? 0;
    final next = sell;
    if (next == null || next <= 0 || now <= 0) return false;
    return next > now * 3 || next < now / 3;
  }

  /// The price it will have. One that looks like the price of a box counts only
  /// once somebody has said that it is right.
  double get _sellsFor {
    final said = sell ?? 0;
    return said > 0 && (!_priceJumps || priceSeen)
        ? said
        : known?.sellingPrice ?? said;
  }

  /// What a person should look at, the most important first.
  List<CheckKind> get checks {
    if (leftOut) return const [];
    // Works out _half and _lessThanNone.
    stock;
    return [
      if (alike.isNotEmpty) CheckKind.alike,
      if (_boxesUnknown) CheckKind.boxes,
      if (_ofBox == null) CheckKind.boxPrice,
      if (_moved) CheckKind.moved,
      if (_asksTwice) CheckKind.twice,
      if (_priceJumps && !priceSeen) CheckKind.jump,
      // Something the shop has without a price is not for a file to ask about in
      // which nobody has touched it.
      if ((sell ?? 0) <= 0 &&
          (known?.sellingPrice ?? 0) <= 0 &&
          (known == null || goods.changed == null))
        CheckKind.noPrice,
      if (!priceSeen && _soldBelowCost) CheckKind.belowCost,
      if (!priceSeen && _soldAboveMrp) CheckKind.aboveMrp,
      if (_asksGst) CheckKind.oldGst,
      if (_lessThanNone) CheckKind.lessThanNone,
      if (_half) CheckKind.half,
      if (goods.sizeGuessed) CheckKind.sizeGuess,
      if (goods.barcodeCut) CheckKind.cutCode,
    ];
  }

  /// The rate of the list has ended, and the shop has no better one either.
  bool get _asksGst =>
      goods.gst != null &&
      gstRatesOld.contains(goods.gst) &&
      !_stillOld &&
      gst == null &&
      !gstRatesNow.contains(known?.taxRate);

  bool get _soldBelowCost {
    if (!plan.shop.seesCosts) return false;
    // Both without the GST, or a price where it comes on top is always too low.
    final shop = plan.shop;
    final times = shop.gstInPrices == null ? 1 : 1 + _onBills / 100;
    final sells = _sellsFor / (shop.gstInPrices ?? false ? times : 1);
    final costs =
        (cost ?? known?.costPrice ?? 0) / (shop.gstInCosts ?? true ? times : 1);
    // What was so before the list is not for the list to ask.
    return sells > 0 && costs > sells && (goods.sell ?? goods.cost) != null;
  }

  bool get _soldAboveMrp {
    final sells = _sellsFor;
    final printed = mrp ?? known?.mrp ?? 0;
    return printed > 0 && sells > printed && (goods.sell ?? goods.mrp) != null;
  }

  /// It is not brought before somebody answered.
  bool get waits => checks.any((c) => c.waits);
  bool get goesIn => !leftOut && !waits;

  // ----------------------------------------------------------------- answers

  void _changed() => plan._forget();

  /// The same thing as [product], or a new one when null.
  void isSameAs(ProductModel? product) {
    known = product;
    if (product != null) {
      for (final row in rows) {
        plan.names[calledKey(row)] = product.id;
      }
    }
    alike = const [];
    _changed();
  }

  /// [price] for one of [unit].
  void sellFor(double price) {
    goods = goods.copyWith(sell: _inGrams ? price * 1000 : price);
    priceSeen = true;
    _keepsPrice = false;
    _changed();
  }

  void keepPrice() {
    _keepsPrice = true;
    _changed();
  }

  void sizeIs(String size) {
    goods = goods.copyWith(size: size);
    _changed();
  }

  void gstIs(double rate) {
    gstNow = rate;
    _changed();
  }

  /// How many there are, when the number was typed before the goods moved.
  int get stockIfMoved {
    final (:before, :now, :typed) = movedFrom;
    return math.max(0, now + typed - before);
  }

  /// Whether the new number was typed before the goods moved, or counted since.
  void typedBefore(bool yes) {
    // Without the places of then it is said for all of them together.
    if (yes && _placesTyped && _placesThen.isEmpty) _typedStock = stockIfMoved;
    _typedBefore = yes;
    _changed();
  }

  void keepStock() {
    _keepsStock = true;
    _changed();
  }

  void countIs(int count) {
    _keepsStock = false;
    _typedStock = count;
    _changed();
  }

  void nameIs(String name) {
    if (name.trim().isEmpty) return;
    goods = goods.copyWith(name: name.trim());
    _changed();
  }

  /// The buying price stood where the selling price belongs.
  void swapPrices() {
    final (sell, cost) = (goods.sell, goods.cost);
    if (sell == null || cost == null) return;
    goods = goods.copyWith(sell: cost, cost: sell);
    _changed();
  }

  void priceIsRight() {
    priceSeen = true;
    _changed();
  }

  void boxHolds(int pieces) {
    inBox = pieces;
    _changed();
  }

  void take(Twice how) {
    twice = how;
    _twiceSeen = true;
    _changed();
  }

  void leaveOut(bool out) {
    leftOut = out;
    _changed();
  }

  // ------------------------------------------------------------- what is saved

  /// Fields that change, with what they are now, for a thing the shop has.
  List<({ListField field, Object? before, Object? after})> get changes {
    final product = known;
    if (product == null) return const [];
    final write = _writeKnown(product);
    return [
      for (final (field, key) in const [
        (ListField.name, 'name'),
        (ListField.sell, 'sellingPrice'),
        (ListField.mrp, 'mrp'),
        (ListField.cost, 'costPrice'),
        (ListField.gst, 'taxRate'),
        (ListField.hsn, 'hsnCode'),
        (ListField.barcode, 'barcode'),
        (ListField.category, 'categoryName'),
        (ListField.company, 'company'),
        (ListField.size, 'size'),
        (ListField.unit, 'baseUnit'),
        (ListField.inPack, 'unitsPerPack'),
        (ListField.low, 'lowStockThreshold'),
        (ListField.supplier, 'preferredVendorName'),
        (ListField.note, 'description'),
      ])
        if (write.set.containsKey(key) || write.fill.containsKey(key))
          (
            field: field,
            before: _now(product)[key],
            after: write.set[key] ?? write.fill[key],
          ),
    ];
  }

  static final Expando<Map<String, Object?>> _maps = Expando();
  static Map<String, Object?> _now(ProductModel product) =>
      _maps[product] ??= product.toMap();

  ListWrite get write =>
      known == null ? _writeNew() : _writeKnown(known!, withStock: true);

  static bool _same(Object? a, Object? b) =>
      a is num && b is num ? (a - b).abs() < 0.0005 : (a ?? '') == (b ?? '');

  ListWrite _writeKnown(ProductModel product, {bool withStock = false}) {
    final now = _now(product);
    final said = <String, Object?>{
      // Counted beyond doubt.
      if ((sell ?? 0) > 0 && (!_priceJumps || priceSeen)) 'sellingPrice': sell,
      if ((cost ?? 0) > 0) 'costPrice': cost,
      if ((mrp ?? 0) > 0) 'mrp': mrp,
      'taxRate': ?gst,
      'lowStockThreshold': ?goods.low,
    };
    final supplier = _supplier;
    final words = <String, Object?>{
      'hsnCode': goods.hsn,
      'barcode': goods.barcode,
      'company': goods.company,
      'size': goods.size,
      'description': goods.note,
      'categoryName': goods.category,
      if (supplier.name.isNotEmpty) 'preferredVendorName': supplier.name,
      if (goods.inPack > 1 && (plan.ownFile || !product.hasPackUnit))
        'unitsPerPack': goods.inPack,
    }..removeWhere((_, value) => value == '');
    if (plan.ownFile) {
      if (goods.changed?.contains(ListField.name) ?? true) {
        words['name'] = goods.name;
      }
      if (goods.packUnit.isNotEmpty &&
          (goods.inPack > 1 || product.hasPackUnit)) {
        words['packUnit'] = goods.packUnit;
      }
      final unit = shopUnit(goods.unit, [product.baseUnit, ...plan.shop.units]);
      if (unit.isNotEmpty && !sameLabel(unit, product.baseUnit)) {
        words['baseUnit'] = unit;
        words['unit'] = unit;
      }
    }
    final set = {
      ...said,
      // In a file of our own a person has put these right. In any other list
      // they only fill what is empty.
      if (plan.ownFile) ...words,
    }..removeWhere((key, value) => _same(value, now[key]));
    final fill = {
      if (!plan.ownFile)
        for (final MapEntry(:key, :value) in words.entries)
          if (_isEmpty(key, now[key])) key: value,
    };
    for (final part in [set, fill]) {
      if (part.containsKey('categoryName')) {
        part['categoryId'] = plan.shop.categories[_low(goods.category)] ?? '';
      }
      if (part.containsKey('preferredVendorName')) {
        part['preferredVendorId'] = supplier.id;
      }
      if (part.containsKey('unitsPerPack')) {
        part['packUnit'] = goods.packUnit.isNotEmpty
            ? goods.packUnit
            : product.packUnit;
      }
    }
    var brought = withStock ? stock : null;
    // "This is all I have", and it is what the shop says already.
    if (isCount &&
        brought != null &&
        brought.entries.every(
          (e) => e.value == (e.key.isEmpty ? stockNow : _shelves[e.key] ?? 0),
        )) {
      brought = null;
    }
    return ListWrite(
      productId: product.id,
      name: product.name,
      set: set,
      fill: fill,
      add: {
        if (!isCount && brought != null)
          for (final MapEntry(:key, :value) in brought.entries)
            if (value > 0) key: value,
      },
      count: isCount ? brought : null,
      unit: brought == null ? '' : product.baseUnit,
    );
  }

  static bool _isEmpty(String key, Object? value) =>
      value == null || value == '' || key == 'unitsPerPack' && value == 1;

  static String _low(String text) => text.trim().toLowerCase();

  ({String id, String name}) get _supplier {
    if (goods.supplier.isEmpty || !plan.shop.seesCosts) {
      return (id: '', name: '');
    }
    return plan.shop.suppliers[_low(goods.supplier)] ??
        (id: '', name: goods.supplier);
  }

  /// The thing as it will be in the shop, for its picture and its card.
  ProductModel get asProduct {
    if (known case final product?) {
      return product.copyWith(
        sellingPrice: _sellsFor,
        mrp: (mrp ?? 0) > 0 ? mrp : null,
      );
    }
    final day = DateTime.fromMillisecondsSinceEpoch(0);
    final supplier = _supplier;
    final stock = this.stock ?? const {};
    final box = _boxOf;
    final said = rows.map((r) => r.unit).where((u) => u.isNotEmpty).firstOrNull;
    final holder = said != null && (countUnitOf(said)?.holds ?? false);
    final product = ProductModel(
      id: '',
      name: goods.name,
      categoryId: plan.shop.categories[_low(goods.category)] ?? '',
      categoryName: goods.category,
      company: goods.company,
      size: goods.size,
      quantity: stock.values.fold(0, (a, b) => a + b),
      unit: unit,
      baseUnit: unit,
      packUnit: _inGrams
          ? shopUnit(said ?? 'kg', plan.shop.units)
          // "Box" and beside it "Pcs", as Vyapar writes it, is a box of pieces.
          : holder
          ? shopUnit(said, plan.shop.units)
          : goods.packUnit.isNotEmpty
          ? goods.packUnit
          : 'box',
      unitsPerPack: _inGrams
          ? 1000
          : box > 1 && !(holder && sameLabel(unit, said))
          ? box
          : 1,
      locationQuantities: {
        for (final MapEntry(:key, :value) in stock.entries)
          if (value > 0) key: value,
      },
      description: goods.note,
      lowStockThreshold: goods.low ?? plan.shop.lowDefault,
      costPrice: cost ?? 0,
      sellingPrice: sell ?? 0,
      mrp: mrp ?? 0,
      preferredVendorId: supplier.id,
      preferredVendorName: supplier.name,
      barcode: goods.barcode,
      hsnCode: goods.hsn,
      taxRate: gst,
      createdAt: day,
      updatedAt: day,
    );
    return product.hasPackUnit
        ? product
        : withRulePack(product, plan.shop.packRules);
  }

  ListWrite _writeNew() {
    final product = asProduct;
    final fields = Map<String, Object?>.of(product.toMap())
      ..removeWhere(
        (key, _) => const {
          'quantity',
          'locationQuantities',
          'heldQuantity',
          'heldLocationQuantities',
          'createdAt',
          'updatedAt',
          'createdBy',
          'createdByName',
          'updatedBy',
          'updatedByName',
          'unitsConvertedAt',
        }.contains(key),
      );
    return ListWrite(
      name: product.name,
      make: fields,
      add: product.locationQuantities,
      unit: product.baseUnit,
    );
  }
}

/// A list against the shop.
class ListPlan {
  ListPlan._(this.list, this.shop, this.way);

  final ReadList list;
  final ListShop shop;
  final List<ListLine> lines = [];

  /// The list came out of this app, so what differs was put right by a person.
  bool get ownFile => list.ours;

  StockWay way;

  /// What goods of an ended rate get, by that rate and what is suggested. One
  /// answer is for all of them.
  final Map<(double, double), double> gstAnswers = {};

  /// Prices are taken over so that a customer pays what the list says, also where
  /// list and shop do not agree if the GST is in a price.
  bool keepsBillPrice = false;

  /// Things of the shop by what they are called in the list, as far as somebody
  /// has said it, today or for a list before.
  final Map<String, String> names = {};

  /// Loose goods by the gram, so that 12.5 kg is not 12.
  bool countInGrams = false;

  /// Whether prices beside a box are for all of it. One answer is for all goods.
  bool? get boxPrices => _boxPrices;
  bool? _boxPrices;
  void pricesAreForBox(bool yes) {
    _boxPrices = yes;
    _forget();
  }

  Map<ListLine, List<CheckKind>>? _checks;
  void _forget() => _checks = null;

  /// Every line with something to look at.
  Map<ListLine, List<CheckKind>> get toCheck => _checks ??= {
    for (final line in lines)
      if (line.checks case final checks when checks.isNotEmpty) line: checks,
  };

  /// Lines with a question, without what is only told.
  int get askCount {
    final all = <Object>{};
    toCheck.forEach((line, checks) {
      for (final check in checks) {
        if (check.isNews) continue;
        // One answer is for all of them, so it is one question.
        all.add(switch (check) {
          CheckKind.boxPrice => check,
          CheckKind.oldGst => (line.goods.gst, line.suggestedGst),
          _ => line,
        });
      }
    });
    return all.length;
  }

  /// Rows with something in them and no name. They cannot come in.
  List<LeftRow> get nameless => [
    for (final row in list.left)
      if (row.why == LeftWhy.noName && row.text.trim().isNotEmpty) row,
  ];

  /// Nothing to answer, but something a person should know.
  bool get hasNews => toCheck.isNotEmpty || nameless.isNotEmpty;

  Iterable<ListLine> get goingIn => lines.where((l) => l.goesIn);
  int get newCount => goingIn.where((l) => l.isNew).length;
  int get knownCount => goingIn.where((l) => !l.isNew).length;
  int get leftOutCount => lines.where((l) => l.leftOut).length;
  int get waitingCount => lines.where((l) => !l.leftOut && l.waits).length;

  void stockIs(StockWay next) {
    way = next;
    _forget();
  }

  void gstBecomes(double old, double suggested, double now) {
    gstAnswers[(old, suggested)] = now;
    _forget();
  }

  void inGrams(bool yes) {
    countInGrams = yes;
    _forget();
  }

  /// A thing the shop has and the list counts, to explain the two ways with.
  ListLine? get example {
    if (list.ours && list.has(ListField.stockBefore)) return null;
    ListLine? best;
    for (final line in lines) {
      if (line.isNew || line.leftOut || line.stockSum == null) continue;
      if (line.stockNow > 0 && line.stockSum! > 0) {
        if (line.stockNow != line.stockSum) return line;
        best ??= line;
      }
    }
    return best;
  }

  /// What is saved, line by line. Lines that change nothing are not in it.
  List<ListWrite> get writes => [
    for (final line in goingIn)
      if (line.write case final write when !write.isEmpty) write,
  ];

  /// All of it for the saver. The new shelves and suppliers get their ids first,
  /// and the goods are worked out with them.
  ListOrder get order {
    final fresh = goingIn.where((l) => l.isNew).map((l) => l.goods).toList();
    return ListOrder(
      count: writes.length,
      categories: newCategories,
      suppliers: newSuppliers,
      companies: [for (final g in fresh) g.company],
      sizes: [for (final g in fresh) g.size],
      names: names,
      mainPlace: shop.mainPlace,
      goods: ({required categories, required suppliers}) {
        categories.forEach((id, name) {
          shop.categories[name.trim().toLowerCase()] = id;
        });
        suppliers.forEach((id, name) {
          shop.suppliers[name.trim().toLowerCase()] = (id: id, name: name);
        });
        return writes;
      },
    );
  }

  /// Shelves the list has and the shop does not, as they are written there.
  List<String> get newCategories =>
      _fresh((l) => l.goods.category, shop.categories.keys);
  List<String> get newSuppliers => shop.seesCosts
      ? _fresh((l) => l.goods.supplier, shop.suppliers.keys)
      : const [];

  List<String> _fresh(String Function(ListLine) of, Iterable<String> has) {
    final seen = {for (final name in has) name.trim().toLowerCase()};
    return [
      for (final line in goingIn)
        if (of(line).trim() case final name
            when name.isNotEmpty && seen.add(name.toLowerCase()))
          name,
    ];
  }
}

/// Works out what [list] does to [shop].
///
/// [way] is what the counts mean when somebody has said it already. Without it
/// a list of our own, or one headed "Closing stock", is all there is. [called]
/// has what a person said before about a name, by [calledKey]: the id of the
/// product that is meant.
ListPlan planList(
  ReadList list,
  ListShop shop, {
  StockWay? way,
  Map<String, String> called = const {},
  bool keepsBillPrice = false,
}) {
  final plan = ListPlan._(
    list,
    shop,
    !list.hasStock ? StockWay.none : way ?? likelyWay(list),
  )..keepsBillPrice = keepsBillPrice;
  final shelf = shop._shelf;
  // Rows that mean one thing, in the order of the list.
  final groups = <String, List<ListGoods>>{};
  final found = <String, ProductModel>{};
  final asks = <String, List<ProductModel>>{};
  for (final goods in list.goods) {
    final said = called.isEmpty ? null : shelf.byId[called[calledKey(goods)]];
    final known = said != null
        ? (product: said, maybe: const <ProductModel>[])
        : shelf.find(goods);
    if (known.product case final product?) {
      final id = 'p:${product.id}';
      if (said != null) plan.names[calledKey(goods)] = product.id;
      found[id] = product;
      (groups[id] ??= []).add(goods.onlyChanged);
      continue;
    }
    var key = [
      _keyOf(goods.name, goods.size),
      _typeOf(goods.size),
      compactGoodsName(goods.company),
    ].join('|');
    if (isPackCode(goods.barcode)) {
      key = 'b:${goods.barcode}';
    } else if (goods.mrp != null &&
        groups[key]?.first.mrp != null &&
        groups[key]!.first.mrp != goods.mrp) {
      // The same biscuit with the old and the new price printed on it.
      key = '$key:${goods.mrp}';
    }
    if (known.maybe.isNotEmpty) asks.putIfAbsent(key, () => known.maybe);
    (groups[key] ??= []).add(goods);
  }
  groups.forEach((key, rows) {
    plan.lines.add(
      ListLine._(plan, rows, known: found[key], alike: asks[key] ?? const []),
    );
  });
  return plan;
}

/// How a list calls a thing, whatever its signs and capitals are this month.
String calledKey(ListGoods goods) =>
    '${compactGoodsName(goods.name)}|${compactGoodsName(goods.size)}';

/// What the counts most likely mean.
StockWay likelyWay(ReadList list) {
  if (!list.hasStock) return StockWay.none;
  if (list.ours) return StockWay.allIHave;
  final heading = plainHeading(list.column(ListField.stock)?.heading ?? '');
  return RegExp(
        r'\b(?:closing|cl|current|balance|bal|available|hand|physical|remaining|'
        r'left)\b',
      ).hasMatch(heading)
      ? StockWay.allIHave
      : StockWay.cameIn;
}

// ------------------------------------------------------- finding what is there

/// One spelling for what is written in many: no spaces, dots or capitals, and
/// "0.1 kg" is "100g".
String _keyOf(String name, String size) {
  final pack = PackSize.find(name) ?? PackSize.find(size);
  final bare = PackSize.find(name) == null ? name : PackSize.strip(name);
  return [
    compactGoodsName(bare),
    if (pack != null) '${pack.amount.toStringAsFixed(3)}${pack.kind}',
  ].join('|');
}

/// What the size says that is no weight and no count: "XL". Many shops keep the
/// kind of a thing there, "Tea & Coffee".
String _typeOf(String size) =>
    PackSize.find(size) == null ? compactGoodsName(size) : '';

/// Letters and figures only, in any script.
String compactGoodsName(String text) => text.toLowerCase().replaceAll(
  RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true),
  '',
);

/// The goods of the shop, ready to be looked through for a long list.
class _Shelf {
  _Shelf(this.products) {
    for (final (i, p) in products.indexed) {
      byId[p.id] = p;
      if (p.barcode.trim().isNotEmpty) {
        byCode.putIfAbsent(compactProductToken(p.barcode), () => p);
      }
      (byKey[_keyOf(p.name, p.size)] ??= []).add(p);
      if (p.company.trim().isNotEmpty) {
        (byWhole[_keyOf('${p.company} ${p.name}', p.size)] ??= []).add(p);
      }
      final name = GoodsName(p.name, p.company);
      names.add(name);
      sizes.add(PackSize.find(p.name) ?? PackSize.find(p.size));
      for (final word in name.words) {
        (byWord[word] ??= []).add(i);
      }
    }
  }

  final List<ProductModel> products;
  final Map<String, ProductModel> byId = {};
  final Map<String, ProductModel> byCode = {};
  final Map<String, List<ProductModel>> byKey = {};

  /// With the company in front: "Britannia Good Day" is "Good Day" of Britannia.
  final Map<String, List<ProductModel>> byWhole = {};
  final Map<String, List<int>> byWord = {};
  final List<GoodsName> names = [];
  final List<PackSize?> sizes = [];

  ({ProductModel? product, List<ProductModel> maybe}) find(ListGoods goods) {
    final product =
        byId[goods.id] ??
        (goods.barcode.isEmpty
            ? null
            : byCode[compactProductToken(goods.barcode)]);
    if (product != null) return (product: product, maybe: const []);
    final company = compactGoodsName(goods.company);
    final type = _typeOf(goods.size);
    final same = <ProductModel>[
      for (final p in byKey[_keyOf(goods.name, goods.size)] ?? const [])
        if ((company.isEmpty ||
                p.company.trim().isEmpty ||
                compactGoodsName(p.company) == company) &&
            (type.isEmpty ||
                _typeOf(p.size).isEmpty ||
                _typeOf(p.size) == type))
          p,
    ];
    if (same.length == 1) return (product: same.single, maybe: const []);
    if (same.length > 1) {
      int worth(ProductModel p) =>
          (company.isNotEmpty && compactGoodsName(p.company) == company
              ? 8
              : 0) +
          (goods.mrp != null && p.mrp == goods.mrp ? 4 : 0) +
          (goods.sell != null && p.sellingPrice == goods.sell ? 2 : 0) +
          (goods.category.isNotEmpty &&
                  sameLabel(p.categoryName, goods.category)
              ? 1
              : 0);
      final ranked = [...same]..sort((a, b) => worth(b) - worth(a));
      return worth(ranked[0]) > worth(ranked[1])
          ? (product: ranked[0], maybe: const [])
          : (product: null, maybe: ranked.take(3).toList());
    }
    final whole = <ProductModel>{
      ...?byWhole[_keyOf(goods.name, goods.size)],
      if (company.isNotEmpty)
        for (final p
            in byKey[_keyOf('${goods.company} ${goods.name}', goods.size)] ??
                const <ProductModel>[])
          if (p.company.trim().isEmpty) p,
    };
    return whole.length == 1
        ? (product: whole.single, maybe: const [])
        : (product: null, maybe: _alike(goods));
  }

  /// Whether [listed] is what [p] sells for, before the GST or with it.
  static bool _isPriceOf(double? listed, ProductModel p) {
    if (listed == null || listed <= 0) return false;
    final now = p.sellingPrice;
    return (listed - now).abs() < .006 ||
        (listed - now * (1 + (p.taxRate ?? 0) / 100)).abs() < .02;
  }

  /// Things with nearly this name and not another size.
  List<ProductModel> _alike(ListGoods goods) {
    final name = GoodsName(goods.name, goods.company);
    // The rarest word finds it soonest. One that half the shop has finds
    // nothing.
    final lists = [for (final word in name.words) ?byWord[word]]
      ..sort((a, b) => a.length - b.length);
    final seen = <int>{
      for (final (i, list) in lists.take(3).indexed)
        if (i == 0 || list.length <= 80) ...list.take(200),
    };
    if (seen.isEmpty) return const [];
    final size = PackSize.find(goods.name) ?? PackSize.find(goods.size);
    final close = <(double, ProductModel)>[];
    for (final i in seen) {
      final p = products[i];
      final sized = size != null && sizes[i] != null;
      if (sized && !size.matches(sizes[i]!)) continue;
      // "Shirt" in L is not the one in XL.
      final (type, other) = (_typeOf(goods.size), _typeOf(p.size));
      if (type.isNotEmpty && other.isNotEmpty && type != other) continue;
      final likeness = name.likeness(
        names[i],
        backed:
            sized ||
            _isPriceOf(goods.sell, p) ||
            goods.mrp != null && goods.mrp == p.mrp,
      );
      if (likeness != null) close.add((likeness, p));
    }
    close.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, p) in close.take(3)) p];
  }
}
