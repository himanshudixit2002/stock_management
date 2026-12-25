import 'dart:math';

import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/services/goods_sums.dart';
import 'package:stock_management/services/total_check.dart';

/// What a kirana shop buys: name, what a piece costs, pieces in a box, GST.
const shelf = <(String, double, int, double)>[
  ('Parle-G 70g', 4.17, 24, 5),
  ('Maggi 70g', 12, 48, 5),
  ('Oil 1 L', 142, 12, 5),
  ('Salt 1 kg', 22, 25, 0),
  ('Lux 100g', 28, 72, 5),
  ('Vim bar', 9.25, 60, 18),
  ('Surf 500g', 61.5, 24, 18),
  ('Tea 250g', 118, 20, 5),
  ('Sugar 1 kg', 41.5, 1, 0),
  ('Dal 1 kg', 104, 1, 0),
  ('Rice 5 kg', 268, 1, 0),
  ('Colgate 100g', 52.4, 72, 5),
  ('Good Day', 8.5, 48, 5),
  ('Kurkure', 17.2, 40, 5),
  ('Lays 20', 17.2, 40, 5),
  ('Coke 750', 36.5, 12, 40),
  ('Dettol 75g', 33.6, 48, 5),
  ('Atta 5 kg', 215, 1, 0),
  ('Besan 500g', 46, 20, 0),
  ('Haldi 100g', 26.75, 40, 5),
  ('Mirchi 100g', 34.5, 40, 5),
  ('Matches', 0.92, 600, 5),
  ('Agarbatti', 11.4, 72, 5),
  ('Bournvita 500g', 212, 24, 5),
  ('Ghee 500 ml', 298, 12, 5),
  ('Ketchup 1 kg', 104.5, 12, 5),
  ('Jam 200g', 62, 24, 5),
  ('Clinic Plus 6 ml', 0.83, 960, 5),
  ('Harpic 500', 92.6, 12, 18),
  ('Odonil', 41.2, 48, 18),
  ('Candles', 23.5, 24, 5),
  ('Pen blue', 4.1, 100, 18),
  ('Notebook 172', 27.5, 60, 0),
  ('Batteries AA', 13.2, 40, 18),
  ('Milk powder', 178, 20, 5),
  ('Soya 200g', 38.4, 30, 5),
  ('Papad', 47.3, 40, 0),
  ('Pickle 300g', 71.8, 24, 5),
  ('Poha 500g', 29.9, 20, 0),
  ('Vermicelli', 21.6, 30, 5),
  ('Handwash', 78.4, 24, 5),
  ('Sanitary pads', 31.5, 48, 0),
  ('Diapers 4s', 38, 24, 5),
  ('Toffee jar', 86, 12, 5),
  ('Chewing gum', 0.71, 200, 5),
];

enum Mistake {
  boxes,
  swappedCount,
  figure,
  zero,
  twice,
  swappedPrice,
  point,
  dearer,
  leftOut,
  discount,
  gst,
}

class Case {
  Case(this.lines, this.total, this.tax, this.usual, this.isRight);

  final List<LineToCheck> lines;
  final double total;
  final GoodsTax tax;
  final List<UsualThing> usual;
  final bool Function(Hunch) isRight;
}

String? swapped(String s) {
  for (var i = 0; i + 1 < s.length; i++) {
    if (s[i] != s[i + 1] && !(i == 0 && s[1] == '0')) {
      return s.substring(0, i) + s[i + 1] + s[i] + s.substring(i + 2);
    }
  }
  return null;
}

/// One delivery of [n] things in which somebody made [mistake], or null when the
/// dice gave nothing to make it with.
Case? makeCase(Random r, int n, Mistake mistake, {required bool prices}) {
  final tax = GoodsTax(onBills: true, onPaper: r.nextBool());
  final things = [...shelf]..shuffle(r);
  final chosen = things.take(n).toList();
  LineToCheck truth((String, double, int, double) t) {
    final (name, each, box, rate) = t;
    final inBoxes = box > 1 && box <= 100 && r.nextInt(3) > 0;
    final paid = inBoxes
        ? (1 + r.nextInt(r.nextInt(4) == 0 ? 24 : 6)) * box
        : box >= 200
        ? box
        : 1 + r.nextInt(36);
    // Somebody types what the paper says: the rate of a piece.
    return LineToCheck(
      GoodsLine(
        productId: name,
        name: name,
        paid: paid,
        amount: GoodsSums.paise(each * paid),
        taxRate: rate,
      ),
      inBox: box,
      countedInBoxes: inBoxes,
      lastPrice: each,
    );
  }

  final paper = chosen.map(truth).toList();
  double sum(List<LineToCheck> lines, {bool gst = true}) => lines.fold(
    0,
    (s, l) =>
        s +
        l.line.amount! *
            (tax.onPaper || !gst ? 1 : 1 + tax.rateOf(l.line) / 100),
  );
  var total = sum(paper).roundToDouble();
  final typed = [...paper];
  final at = r.nextInt(n);
  final t = paper[at];
  final each = t.lastPrice!;
  final unit = t.countedInBoxes ? t.inBox : 1;
  LineToCheck withCount(int paid) => LineToCheck(
    t.line.copyWith(paid: paid, amount: GoodsSums.paise(each * paid)),
    inBox: t.inBox,
    countedInBoxes: t.countedInBoxes,
    lastPrice: t.lastPrice,
  );
  LineToCheck withPrice(double price) => LineToCheck(
    t.line.copyWith(amount: GoodsSums.paise(price * t.line.paid)),
    inBox: t.inBox,
    countedInBoxes: t.countedInBoxes,
    lastPrice: t.lastPrice,
  );
  bool rightCount(Hunch h) =>
      h is WrongCount && h.index == at && h.paid == t.line.paid;
  bool rightPrice(Hunch h) =>
      h is WrongPrice &&
      h.index == at &&
      (h.amount - t.line.amount!).abs() <= 0.01 * t.line.paid + 0.01;
  var isRight = rightCount;
  var usual = <UsualThing>[];
  var taxNow = tax;

  switch (mistake) {
    case Mistake.boxes:
      if (!t.countedInBoxes) return null;
      final packs = t.line.paid ~/ t.inBox;
      final wrong = LineToCheck(
        t.line.copyWith(paid: packs, amount: GoodsSums.paise(each * packs)),
        inBox: t.inBox,
        lastPrice: each,
      );
      typed[at] = wrong;
    case Mistake.swappedCount:
      final s = swapped('${t.line.paid ~/ unit}');
      if (s == null) return null;
      typed[at] = withCount(int.parse(s) * unit);
    case Mistake.figure:
      final count = '${t.line.paid ~/ unit}';
      final i = r.nextInt(count.length);
      final d = '${(int.parse(count[i]) + 1 + r.nextInt(8)) % 10}';
      final wrong = int.parse(count.replaceRange(i, i + 1, d));
      if (wrong == 0) return null;
      typed[at] = withCount(wrong * unit);
    case Mistake.zero:
      typed[at] = withCount(t.line.paid * 10);
    case Mistake.twice:
      typed.add(t);
      isRight = (h) => h is TooMany && h.index == n;
    case Mistake.swappedPrice:
      final digits = (each * 100).round().toString();
      final s = swapped(digits);
      if (s == null) return null;
      typed[at] = withPrice(int.parse(s) / 100);
      isRight = rightPrice;
    case Mistake.point:
      typed[at] = withPrice(each * 100);
      isRight = rightPrice;
    case Mistake.dearer:
      // Nobody typed prices; the paper has a new one for one thing.
      final up = each * (1.02 + r.nextDouble() * 0.13);
      final now = each < 20
          ? (up * 4).round() / 4
          : each < 100
          ? (up * 2).round() / 2
          : up.roundToDouble();
      if ((now - each).abs() < 0.01) return null;
      total =
          (sum(paper) +
                  (now - each) *
                      t.line.paid *
                      (tax.onPaper ? 1 : 1 + tax.rateOf(t.line) / 100))
              .roundToDouble();
      isRight = (h) =>
          h is WrongPrice &&
          h.index == at &&
          (h.amount / t.line.paid - now).abs() < 0.011;
    case Mistake.leftOut:
      typed.removeAt(at);
      usual = [
        for (final l in paper)
          (
            productId: l.line.productId,
            name: l.line.name,
            pieces: l.line.paid,
            each: l.lastPrice!,
          ),
      ];
      isRight = (h) => h is LeftOut && h.thing.productId == t.line.productId;
      if (!tax.onPaper && tax.rateOf(t.line) != 0) return null;
    case Mistake.discount:
      total = (sum(paper) * (r.nextBool() ? .98 : .95)).roundToDouble();
      isRight = (h) => h is Discount;
    case Mistake.gst:
      taxNow = tax.copyWith(onPaper: !tax.onPaper);
      isRight = (h) => h is OtherGst;
  }
  // A slip so small that it is within the rounding is no slip.
  final lines = [
    for (final l in typed)
      if (prices && mistake != Mistake.dearer)
        l
      else
        LineToCheck(
          l.line.copyWith(withoutAmount: true),
          inBox: l.inBox,
          countedInBoxes: l.countedInBoxes,
          lastPrice: l.lastPrice,
        ),
  ];
  if (checkTotal(total, lines, taxNow).state == TotalState.right) return null;
  return Case(lines, total, taxNow, usual, isRight);
}

/// How often the culprit is the first one named, one of the two, and anywhere on
/// the page, in percent.
({int first, int both, int named, int cases}) score(
  Mistake mistake, {
  required int things,
  required bool prices,
  int cases = 400,
}) {
  final r = Random(7);
  var first = 0;
  var both = 0;
  var named = 0;
  var done = 0;
  for (var tries = 0; done < cases && tries < cases * 20; tries++) {
    final c = makeCase(r, things, mistake, prices: prices);
    if (c == null) continue;
    done++;
    final check = checkTotal(c.total, c.lines, c.tax, usual: c.usual);
    final hunches = check.hunches;
    if (hunches.isNotEmpty && c.isRight(hunches.first)) first++;
    if (hunches.any(c.isRight) || check.newPrices.any(c.isRight)) named++;
    if (hunches.any(c.isRight)) both++;
  }
  return (
    first: (first * 100 / done).round(),
    both: (both * 100 / done).round(),
    named: (named * 100 / done).round(),
    cases: done,
  );
}
