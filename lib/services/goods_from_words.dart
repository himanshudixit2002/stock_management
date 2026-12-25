import 'dart:math' as math;

import '../models/goods_draft.dart';
import '../models/product_model.dart';
import '../utils/product_hints.dart';
import '../utils/product_search.dart';
import 'goods_from_photo.dart' show MakeNew, tidyName;
import 'goods_message.dart';
import 'goods_sums.dart';
import 'lists/typed_list.dart';

/// A list of goods as somebody typed or pasted it, as lines of a delivery.
///
/// "Parle G 10 box 480" says a name, ten boxes, and 480 of which nobody says what
/// it is. The price of the last time does: 480 is what ten boxes come to, and not
/// what one packet costs. Where it stays open which product is meant, the line
/// keeps its name and no product, and somebody chooses. A guess that is wrong
/// would sit in the stock of two products.
List<DraftLine> goodsFromWords(
  GoodsMessage message, {
  required List<ProductModel> products,
  required String Function() newId,
  required double? Function(ProductModel product) lastPrice,
  Set<String> usual = const {},
  MakeNew? makeNew,
}) => [
  for (final said in message.list.lines)
    if (said.name.isNotEmpty)
      if (whichProduct(said.name, products, usual: usual) case final found)
        // Like nothing in the shop: new, and nobody has to be asked.
        if (found == null &&
                    makeNew != null &&
                    productsFor(said.name, products).isEmpty
                ? makeNew(tidyName(said.name), mrp: said.mrp ?? 0)
                : null
            case final made)
          _lineOf(
            said,
            product: found ?? made,
            id: newId(),
            lastPrice: lastPrice,
            free: message.free[said.number],
          ).copyWith(newProduct: made?.toMap(), said: message.saidIn(said)),
];

/// The one product [name] can mean, or null when it is none or more than one.
/// Something of [usual], what this supplier brings, goes before all others.
ProductModel? whichProduct(
  String name,
  List<ProductModel> products, {
  Set<String> usual = const {},
}) {
  final wanted = _plain(name);
  if (wanted.isEmpty) return null;
  final words = _wordsOf(name);
  final same = <ProductModel>[];
  final all = <ProductModel>[];
  for (final p in products) {
    final theirs = _plain(p.name);
    if (theirs == wanted) {
      same.add(p);
      continue;
    }
    // Every word of it: "maggi atta" is "Maggi Atta Noodles 70g".
    final names = _wordsOf('${p.name} ${p.company} ${p.size}');
    if (theirs.startsWith(wanted) && wanted.length > 3 ||
        words.every((w) => names.any((n) => n == w || _begins(n, w)))) {
      all.add(p);
    }
  }
  for (final found in [same, all]) {
    if (found.length == 1) return found.single;
    final theirs = [
      for (final p in found)
        if (usual.contains(p.id)) p,
    ];
    if (theirs.length == 1) return theirs.single;
    if (found.isNotEmpty) return null;
  }
  return null;
}

/// Products to choose from for a name that says too little, or is spelled in
/// another way.
List<ProductModel> productsFor(
  String name,
  List<ProductModel> products, {
  int limit = 6,
}) {
  final found = <String, ProductModel>{
    for (final p in productsLike(name, products, limit: limit)) p.id: p,
    for (final hit in searchProductsRanked(products, name, limit: limit))
      hit.product.id: hit.product,
  };
  return found.values.take(limit).toList();
}

bool _begins(String word, String typed) =>
    typed.length > 2 && word.startsWith(typed);

String _plain(String text) => text.toLowerCase().replaceAll(
  RegExp(r'[^\p{L}\p{M}\d]', unicode: true),
  '',
);

Set<String> _wordsOf(String text) => {
  for (final word in text.toLowerCase().split(
    RegExp(r'[^\p{L}\p{M}\d]+', unicode: true),
  ))
    if (word.isNotEmpty) word,
};

DraftLine _lineOf(
  TypedLine line, {
  required ProductModel? product,
  required String id,
  required double? Function(ProductModel product) lastPrice,
  required FreeOnes? free,
}) {
  // Two numbers and no word: how many, and then what it costs. That is how a
  // paper has them.
  final said = line.count == null && line.loose.isNotEmpty
      ? line.settled(
          line.price == null && line.loose.length > 1
              ? BareNumbers.countThenPrice
              : BareNumbers.countOnly,
        )
      : line;
  final known = product == null
      ? DraftLine(id: id, name: line.name)
      : DraftLine.of(product, id: id);
  final count = said.count;
  if (count == null || count <= 0 || count != count.roundToDouble()) {
    // "1 free" and nothing else: a present.
    return free == null ? known : known.copyWith(free: _of(free, known, false));
  }
  final n = count.round();
  final unit = said.unit.toLowerCase();
  final inBoxes =
      said.inPack == 0 &&
      (packWords.contains(unit) ||
          unit.isNotEmpty &&
              known.hasBox &&
              unit == known.boxUnit.toLowerCase() &&
              unit != known.unit.toLowerCase());
  final bare = free == null
      ? known
      : known.copyWith(free: _of(free, known, inBoxes));
  // Ten boxes, and nobody knows how many are in one: that is not ten pieces.
  if (inBoxes && !bare.hasBox && product != null) return bare;
  final counted = bare.copyWith(
    paid: inBoxes && bare.hasBox
        ? Count(boxes: n)
        : inBoxes
        ? Count(loose: n)
        : Count.of(n, inBox: said.inPack > 0 ? bare.inBox : 1),
    unit: inBoxes && !bare.hasBox ? said.unit : null,
  );
  final (amount, isAll) = said.total != null
      ? (said.total!, true)
      : (said.cost ?? said.price ?? said.loose.firstOrNull ?? 0, false);
  if (amount <= 0) return counted;
  final last = product == null ? null : lastPrice(product);
  final per = isAll
      ? PriceFor.all
      : _meant(
          amount,
          counted,
          last: last,
          isLoose: said.cost == null && said.price == null,
        );
  return counted.copyWith(price: GoodsSums.paise(amount), per: per);
}

/// The free ones are of what was paid, "2 box + 1" is a third box, unless it says
/// something else.
Count _of(FreeOnes free, DraftLine line, bool paidInBoxes) =>
    (free.inBoxes ?? paidInBoxes) && line.hasBox
    ? Count(boxes: free.count)
    : Count(loose: free.count);

/// What [amount] stands for: a piece, a box, or all of it. The price of the last
/// time knows best.
PriceFor _meant(
  double amount,
  DraftLine line, {
  required double? last,
  required bool isLoose,
}) {
  final pieces = math.max(1, line.pieces);
  final inBoxes = line.paid.boxes > 0 && line.paid.loose == 0;
  if (last != null && last > 0) {
    double off(double each) => (math.log(each / last)).abs();
    final ways = [
      (PriceFor.piece, off(amount)),
      if (line.hasBox) (PriceFor.box, off(amount / line.inBox)),
      (PriceFor.all, off(amount / pieces)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    // Within a third of what it always cost.
    if (ways.first.$2 < 0.29) return ways.first.$1;
  }
  // "10 box 480": what stands at the end of a line is what the line comes to.
  if (isLoose) return PriceFor.all;
  return inBoxes ? PriceFor.box : PriceFor.piece;
}
