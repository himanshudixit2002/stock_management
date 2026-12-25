import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../models/product_model.dart';
import '../../utils/buyer_habits.dart';
import '../../utils/unit_conversion.dart';

/// One line of a bill while it is typed.
class BillLine {
  BillLine({
    required this.productId,
    required this.name,
    this.hsnCode = '',
    this.baseUnit = 'pcs',
    this.packUnit = '',
    this.unitsPerPack = 1,
    this.costPrice = 0,
  }) : _perBox = unitsPerPack >= _weighed;

  factory BillLine.of(ProductModel product) => BillLine(
    productId: product.id,
    name: product.name,
    hsnCode: product.hsnCode,
    baseUnit: product.baseUnit,
    packUnit: product.hasPackUnit ? product.packUnit : product.baseUnit,
    unitsPerPack: product.unitsPerPack,
    costPrice: product.costPrice,
  );

  /// What is counted in grams is sold by the kilo: nobody knows the price of a
  /// gram.
  static const int _weighed = 100;

  /// Empty for something that is not in the product list.
  final String productId;
  final String name;
  final String hsnCode;
  final String baseUnit;
  final String packUnit;
  final int unitsPerPack;
  final double costPrice;

  /// Whole boxes, or pieces of what comes in no box.
  final packs = TextEditingController(text: '1');
  final loose = TextEditingController();
  final price = TextEditingController();
  final discount = TextEditingController();
  final tax = TextEditingController();

  /// Where the cursor goes when the product has been picked.
  final manyFocus = FocusNode(debugLabel: 'how many');

  /// What one costs when nobody types another price: from the list of prices of
  /// this customer, or what it costs everybody.
  double usual = 0;

  /// What this customer paid the last time.
  LastPrice? last;

  /// Agreed on before, in an order, on a name slip or in a quotation. Another
  /// customer does not change it.
  bool isAgreed = false;

  /// Tied up for the customer of this bill.
  bool isTied = false;

  /// Where these leave from, when that is not where the rest of the bill does.
  String place = '';

  /// What it cost when the bill was begun.
  double? costAtSale;

  bool get hasPacks => unitsPerPack > 1;

  // --- How many --------------------------------------------------------------

  int get pieces => toBaseQuantity(
    packs: int.tryParse(packs.text) ?? 0,
    pieces: hasPacks ? int.tryParse(loose.text) ?? 0 : 0,
    unitsPerPack: unitsPerPack,
  );

  set pieces(int many) {
    if (!hasPacks) {
      packs.text = '$many';
      return;
    }
    final split = splitBaseQuantity(
      baseQuantity: many,
      unitsPerPack: unitsPerPack,
    );
    packs.text = '${split.packs}';
    loose.text = split.pieces == 0 ? '' : '${split.pieces}';
  }

  String wordsOf(int pieces) => formatQuantityWithUnits(
    baseQuantity: pieces,
    baseUnit: baseUnit,
    packUnit: packUnit,
    unitsPerPack: unitsPerPack,
  );

  // --- What it costs ---------------------------------------------------------

  /// Whether [price] is the one of a whole box.
  bool get perBox => _perBox;
  bool _perBox;
  int get _per => _perBox ? unitsPerPack : 1;

  /// What the price is for: "each", "a box", "a kg".
  String get priceWords => forOne(_perBox ? packUnit : baseUnit);
  static String forOne(String unit) =>
      unit == 'pcs' || unit == 'pc' || unit.isEmpty ? 'each' : 'a $unit';

  /// The price as it stands on the paper: in whole paise.
  double get shownPrice => double.parse(
    (unitPrice * _per).toStringAsFixed(unitPrice * _per < 1 ? 4 : 2),
  );

  /// The price of one piece behind the figures on the screen. A box of 12 for 100
  /// is 8.33 a piece, and still 100 on the bill, and not 99.96.
  (String, double)? _exact;

  double get unitPrice {
    final text = price.text.trim();
    if (_exact case (final shown, final each) when shown == text) return each;
    return math.max(0, double.tryParse(text) ?? 0) / _per;
  }

  double get discountPercent =>
      (double.tryParse(discount.text.trim()) ?? 0).clamp(0, 100).toDouble();
  double get taxRate => math.max(0, double.tryParse(tax.text.trim()) ?? 0);

  /// What one comes to, less its discount.
  double get net => unitPrice * (1 - discountPercent / 100);
  double get amount => pieces * net;

  /// Nobody said yet what it costs.
  bool get asksPrice => price.text.trim().isEmpty;

  /// What the app wrote in by itself, for one piece after the discount.
  double get offered => _offered.$1 * (1 - _offered.$2 / 100);
  (double, double) _offered = (0, 0);

  /// Whether somebody typed another price, or another discount.
  bool get isTyped =>
      (unitPrice - _offered.$1).abs() > 0.004 / _per ||
      (discountPercent - _offered.$2).abs() > 0.004;

  /// Writes [each] in as the price of one piece.
  void offer(double each, {double discount = 0}) {
    _offered = (each, discount);
    show(each);
    this.discount.text = figure(discount);
  }

  /// Has the same price written in as [other], and what somebody typed there.
  void offerAs(BillLine other) {
    _offered = other._offered;
    show(other.unitPrice);
    discount.text = other.discount.text;
  }

  void show(double each) {
    final text = figure(each * _per);
    price.text = text;
    _exact = (text, each);
  }

  /// The price of a box from now on, or of a piece. It stays the same price.
  void pricePer({required bool box}) {
    if (!hasPacks || box == _perBox) return;
    final each = unitPrice;
    final none = asksPrice;
    _perBox = box;
    if (!none) show(each);
  }

  /// `118`, `52.37`, `0.125`: as somebody would type it. Nothing for nought.
  static String figure(double value) {
    if (value == 0) return '';
    final text = value.toStringAsFixed(value.abs() < 1 ? 4 : 2);
    return text.contains('.') ? text.replaceFirst(RegExp(r'\.?0+$'), '') : text;
  }

  void dispose() {
    packs.dispose();
    loose.dispose();
    price.dispose();
    discount.dispose();
    tax.dispose();
    manyFocus.dispose();
  }
}

enum ShortFix { otherPlace, allPlaces, whatIsThere }

/// Not so many are there as a line needs.
class LineShort {
  const LineShort({
    required this.place,
    required this.needed,
    required this.here,
    required this.elsewhere,
  });

  final String place;
  final int needed;
  final int here;

  /// Free at other places, the most first.
  final Map<String, int> elsewhere;

  /// A place that has all of them.
  String? get better =>
      elsewhere.entries.where((e) => e.value >= needed).firstOrNull?.key;

  int get inAll => here + elsewhere.values.fold(0, (all, many) => all + many);

  /// The same when no more are wanted than there are.
  LineShort get all =>
      LineShort(place: place, needed: inAll, here: here, elsewhere: elsewhere);

  /// What can be done about it, the best first.
  List<ShortFix> get fixes => [
    if (better != null)
      ShortFix.otherPlace
    else if (inAll >= needed)
      ShortFix.allPlaces,
    if (inAll < needed && inAll > 0) ShortFix.whatIsThere,
  ];

  /// "Only 2 in Shop. 40 in Godown." In a shop with one place nobody has to be
  /// told where.
  String words(
    String Function(int pieces) many, {
    required bool severalPlaces,
  }) {
    final first = !severalPlaces
        ? (here > 0 ? 'Only ${many(here)} left.' : 'None left.')
        : here > 0
        ? 'Only ${many(here)} in $place.'
        : 'None in $place.';
    final others = [
      for (final MapEntry(key: where, value: free) in elsewhere.entries.take(3))
        '${many(free)} in $where',
    ].join(', ');
    return others.isEmpty
        ? (severalPlaces ? '$first None anywhere else.' : first)
        : '$first $others.';
  }

  /// What the button says that does [fix].
  String button(ShortFix fix, String Function(int pieces) many) =>
      switch (fix) {
        ShortFix.otherPlace => 'Take from $better',
        ShortFix.allPlaces =>
          elsewhere.length + (here > 0 ? 1 : 0) > 2
              ? 'Take from all places'
              : 'Take from both',
        ShortFix.whatIsThere => 'Make it ${many(inAll)}',
      };
}
