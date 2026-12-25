import 'dart:math' as math;

import '../models/goods_in.dart';
import 'goods_sums.dart';

/// One line of a delivery, with what is known about it beside what was typed.
class LineToCheck {
  const LineToCheck(
    this.line, {
    this.inBox = 1,
    this.countedInBoxes = false,
    this.pricedPer = PriceFor.piece,
    this.lastPrice,
    this.asked,
  });

  final GoodsLine line;

  /// Pieces in a box, 1 when there is none.
  final int inBox;

  /// The number that was typed were boxes.
  final bool countedInBoxes;

  /// What the typed price was for.
  final PriceFor pricedPer;

  /// What this supplier charged for a piece the last time, as on a paper.
  final double? lastPrice;

  /// How many were asked for, when there is an order.
  final int? asked;
}

/// Something this supplier usually brings and that is not on the list.
typedef UsualThing = ({String productId, String name, int pieces, double each});

/// What may be wrong when the paper and the list do not come to the same. Each
/// one says exactly what to change, so that one tap does it.
sealed class Hunch {
  const Hunch(this.strength);

  /// How much speaks for it. Only to put them in order.
  final int strength;
}

/// Why a number was probably meant to be another one.
enum Slip {
  boxes,
  swapped,
  point,
  zero,
  digit,
  asked,
  lastTime,
  changed,
  other,
}

/// Another number of pieces of [index] would make it right.
class WrongCount extends Hunch {
  const WrongCount(super.strength, this.index, this.paid, this.slip);

  final int index;

  /// Pieces on the paper.
  final int paid;
  final Slip slip;
}

/// Another price of [index] would make it right.
class WrongPrice extends Hunch {
  const WrongPrice(super.strength, this.index, this.amount, this.slip);

  final int index;

  /// What the whole line comes to then.
  final double amount;
  final Slip slip;
}

/// [index] is one line too many: it stands on the list twice, or not on the
/// paper.
class TooMany extends Hunch {
  const TooMany(super.strength, this.index, {required this.twice});

  final int index;
  final bool twice;
}

/// Something usual is missing on the list, and it would make it right.
class LeftOut extends Hunch {
  const LeftOut(super.strength, this.thing);

  final UsualThing thing;
}

/// They took something off at the foot.
class Discount extends Hunch {
  const Discount(super.strength, this.amount, {this.percent});

  final double amount;
  final double? percent;
}

/// They added something at the foot, for the van or the loading.
class OtherCharge extends Hunch {
  const OtherCharge(super.strength, this.amount);

  final double amount;
}

/// GST is treated the other way round on this paper.
class OtherGst extends Hunch {
  const OtherGst(super.strength, {required this.inside, this.rate});

  /// It is inside of the prices already. If not, it is added at the foot.
  final bool inside;

  /// One rate for all, where the products have none of their own.
  final double? rate;
}

enum TotalState {
  /// It comes to the same, give or take the rounding to a rupee.
  right,

  /// It does not.
  off,

  /// Too many things have no price to say anything.
  unknown,
}

/// What the total on the paper says about the list.
class TotalCheck {
  const TotalCheck({
    required this.state,
    required this.gap,
    this.hunches = const [],
    this.newPrices = const [],
    this.assumed = const {},
    this.onePrice,
    this.withoutPrice = 0,
  });

  final TotalState state;

  /// What the paper says more than the list, or less when below 0.
  final double gap;

  /// The likeliest reasons, at most two.
  final List<Hunch> hunches;

  /// Things on which nobody wrote a price and that may cost something else now,
  /// at most five. With forty things one new price fits several of them, so they
  /// are all named, to look at on the paper.
  final List<WrongPrice> newPrices;

  /// What each line comes to at the price of the last time, by its place on the
  /// list, for lines on which nobody wrote a price. When the total is right they
  /// were bought at that price again, and nobody has to type it.
  final Map<int, double> assumed;

  /// The one line without any price, and what is left for it.
  final ({int index, double amount})? onePrice;
  final int withoutPrice;
}

/// Compares the total on a supplier's paper with the lines that were typed.
///
/// One number checks forty: nobody reads forty lines against a paper, but the
/// total at its foot is off when one of them is. The gap is worth more than a red
/// mark. It is a whole number of pieces of one thing, or the price of another at
/// the box instead of the piece, so it mostly says which line it was.
TotalCheck checkTotal(
  double total,
  List<LineToCheck> lines,
  GoodsTax tax, {
  List<UsualThing> usual = const [],
}) {
  final assumed = <int, double>{};
  final open = <int>[];
  final rows = <_Row>[];
  for (final (i, l) in lines.indexed) {
    if (l.line.paid <= 0) continue;
    final last = l.lastPrice;
    var amount = l.line.amount;
    if (amount == null && last != null && last > 0) {
      amount = GoodsSums.paise(last * l.line.paid);
      assumed[i] = amount;
    }
    if (amount == null) {
      open.add(i);
      continue;
    }
    rows.add(
      _Row(
        i,
        l,
        amount,
        withGst: tax.onPaper ? 1 : 1 + tax.rateOf(l.line) / 100,
        isAssumed: assumed.containsKey(i),
      ),
    );
  }
  final gap = GoodsSums.paise(
    total - rows.fold(0.0, (sum, row) => sum + row.comesTo),
  );
  TotalCheck answer(
    TotalState state, {
    List<Hunch> hunches = const [],
    ({int index, double amount})? onePrice,
  }) => TotalCheck(
    state: state,
    gap: gap,
    hunches: _bestTwo(hunches),
    newPrices: [
      for (final hunch in hunches)
        if (hunch is WrongPrice &&
            hunch.slip == Slip.changed &&
            assumed.containsKey(hunch.index))
          hunch,
    ].take(5).toList(),
    assumed: assumed,
    onePrice: onePrice,
    withoutPrice: open.length,
  );

  if (open.length == 1 && gap > 0) {
    final index = open.single;
    final gst = tax.onPaper ? 1 : 1 + tax.rateOf(lines[index].line) / 100;
    return answer(
      TotalState.unknown,
      onePrice: (index: index, amount: GoodsSums.paise(gap / gst)),
    );
  }
  if (open.isNotEmpty) return answer(TotalState.unknown);
  // Papers are rounded to the rupee.
  if (gap.abs() <= 1) return answer(TotalState.right);
  if (rows.isEmpty) return answer(TotalState.off);

  // What a guess may be off by: the rounding of the paper, and a little for GST
  // that was rounded line by line.
  final near = total == total.roundToDouble()
      ? 0.51
      : 0.011 + (tax.onPaper ? 0 : math.min(0.2, rows.length * 0.005));
  final all = <Hunch>[
    ..._gst(total, rows, tax),
    for (final row in rows) ...[
      ?_count(row, gap, near),
      ?_price(row, gap, near),
    ],
    ..._tooMany(rows, gap, near),
    ..._leftOut(usual, rows, gap, near, tax),
    ..._foot(rows, gap, near),
  ]..sort((a, b) => b.strength.compareTo(a.strength));
  return answer(TotalState.off, hunches: all);
}

/// The two likeliest, never two about the same line: one line is wrong in one
/// way. A guess that is far behind the first one only distracts from it.
List<Hunch> _bestTwo(List<Hunch> all) {
  final result = <Hunch>[];
  final seen = <int>{};
  for (final hunch in all) {
    final index = switch (hunch) {
      WrongCount(:final index) ||
      WrongPrice(:final index) ||
      TooMany(:final index) => index,
      _ => null,
    };
    if (index != null && !seen.add(index)) continue;
    if (result.isNotEmpty && hunch.strength < all.first.strength - 45) break;
    result.add(hunch);
    if (result.length == 2) break;
  }
  return result;
}

class _Row {
  _Row(
    this.index,
    this.said,
    this.amount, {
    required this.withGst,
    required this.isAssumed,
  });

  final int index;
  final LineToCheck said;
  final double amount;
  final double withGst;

  /// Nobody typed this price: it is the one of the last time.
  final bool isAssumed;

  int get paid => said.line.paid;
  int get inBox => math.max(1, said.inBox);
  double get comesTo => amount * withGst;

  /// How the typed price of a piece compares to the one of the last time. The
  /// same price twice is no slip, so then the number is wrong. A price that is
  /// far off is the slip itself.
  late final double? toLast = switch (said.lastPrice) {
    final last? when last > 0 && !isAssumed => amount / paid / last,
    _ => null,
  };
  bool get priceIsKnown => toLast != null && (toLast! - 1).abs() < 0.005;
  bool get priceIsOdd => toLast != null && (toLast! > 1.6 || toLast! < 0.6);
}

Hunch? _count(_Row row, double gap, double near) {
  final one = row.comesTo / row.paid;
  if (one <= 0) return null;
  final more = (gap / one).round();
  final meant = row.paid + more;
  if (more == 0 || meant <= 0 || (gap - more * one).abs() > near) return null;
  WrongCount guess(int strength, Slip slip) => WrongCount(
    row.priceIsOdd ? strength - 40 : strength,
    row.index,
    meant,
    slip,
  );

  // Boxes for pieces, or the other way round.
  final inBox = row.inBox;
  if (inBox > 1) {
    if (!row.said.countedInBoxes && meant == row.paid * inBox ||
        row.said.countedInBoxes && meant * inBox == row.paid) {
      return guess(96, Slip.boxes);
    }
  }
  if (meant == row.said.asked) return guess(88, Slip.asked);
  final unit = row.said.countedInBoxes ? inBox : 1;
  if (row.paid % unit != 0 || meant % unit != 0) return guess(18, Slip.other);
  final (slip, strength) = _slip('${row.paid ~/ unit}', '${meant ~/ unit}');
  final close = (more ~/ unit).abs() <= 2 ? 40 : 22;
  return guess(math.max(strength, close), strength > close ? slip : Slip.other);
}

Hunch? _price(_Row row, double gap, double near) {
  // How many times the typed price stands in the line: twelve pieces, or half a
  // box.
  final times = switch (row.said.pricedPer) {
    PriceFor.piece => row.paid.toDouble(),
    PriceFor.box => row.paid / row.inBox,
    PriceFor.all => 1.0,
  };
  final was = row.amount / times;
  // The paper is rounded, so the gap says the price only to within a little. A
  // price is asked whether it fits, and not worked out.
  bool fits(double price) =>
      price > 0.004 &&
      ((price * times - row.amount) * row.withGst - gap).abs() <= near;
  WrongPrice guess(double price, int strength, Slip slip) => WrongPrice(
    row.priceIsKnown ? strength - 45 : strength,
    row.index,
    GoodsSums.paise(price * times),
    slip,
  );

  if (!row.isAssumed) {
    final last = row.said.lastPrice;
    for (final (price, strength, slip) in [
      if (row.inBox > 1) ...[
        (was / row.inBox, 94, Slip.boxes),
        (was * row.inBox, 94, Slip.boxes),
      ],
      (was / 100, 91, Slip.point),
      (was / 10, 91, Slip.point),
      (was * 10, 88, Slip.point),
      (was * 100, 88, Slip.point),
      if (last != null && last > 0)
        (last * row.paid / times, 95, Slip.lastTime),
      ..._mistyped(was),
    ]) {
      if ((price - was).abs() > 0.004 && fits(price)) {
        return guess(price, strength, slip);
      }
    }
  }

  // Nothing a finger does: then it is a new price.
  final middle = (row.amount + gap / row.withGst) / times;
  final room = near / row.withGst / times;
  final now = _roundest(middle, room);
  if (now == null || !fits(now) || (now - was).abs() < 0.005) return null;
  final change = (now / was - 1).abs();
  if (change > 0.3) {
    final last = row.isAssumed ? null : row.said.lastPrice;
    if (last == null || last <= 0) return guess(now, 8, Slip.other);
    final next = now * times / row.paid / last;
    // Typed far off, and the paper leads back to about what it always costs.
    if (row.priceIsOdd && next > 0.8 && next < 1.25) {
      return guess(now, 82, Slip.other);
    }
    // Typed as it always was: then it is not this one.
    return row.priceIsOdd ? guess(now, 8, Slip.other) : null;
  }
  // Most prices go up by a few rupees in the hundred, and to a round number.
  final step = was < 20
      ? 0.25
      : was < 100
      ? 0.5
      : 1.0;
  final strength =
      // Where a price was typed off the paper, it is mostly right.
      (row.isAssumed ? 40 : 14) +
      (_isRound(now, step)
          ? 14
          : _isRound(now, 0.05)
          ? 5
          : 0) +
      (change < 0.01
          ? 0
          : change < 0.02
          ? 5
          : change <= 0.09
          ? 12
          : change <= 0.16
          ? 8
          : 2) +
      (now > was ? 6 : 0);
  return guess(now, strength, Slip.changed);
}

/// What was meant when a finger slipped on [price]: two figures swapped, or one
/// of them another one.
Iterable<(double, int, Slip)> _mistyped(double price) sync* {
  final text = price.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  final at = [
    for (var i = 0; i < text.length; i++)
      if (text[i] != '.') i,
  ];
  for (var i = 0; i + 1 < at.length; i++) {
    final (a, b) = (text[at[i]], text[at[i + 1]]);
    if (a == b) continue;
    final other = text.split('');
    other[at[i]] = b;
    other[at[i + 1]] = a;
    yield (double.parse(other.join()), 86, Slip.swapped);
  }
  for (final near in [true, false]) {
    for (final i in at) {
      for (var figure = 0; figure < 10; figure++) {
        if ('$figure' == text[i]) continue;
        if (_areNeighbours('$figure', text[i]) != near) continue;
        final other = text.replaceRange(i, i + 1, '$figure');
        yield (double.parse(other), near ? 70 : 60, Slip.digit);
      }
    }
  }
}

/// The roundest price that is no more than [room] away from [middle].
double? _roundest(double middle, double room) {
  for (final step in const [1.0, 0.5, 0.25, 0.1, 0.05, 0.01]) {
    final price = (middle / step).round() * step;
    if ((price - middle).abs() <= math.max(room, 0.0051)) {
      if (price <= 0) return null;
      return GoodsSums.paise(price);
    }
  }
  return null;
}

List<Hunch> _tooMany(List<_Row> rows, double gap, double near) => [
  for (final row in rows)
    if ((row.comesTo + gap).abs() <= near)
      if (rows.any(
        (other) =>
            other.index < row.index &&
            row.said.line.productId.isNotEmpty &&
            other.said.line.productId == row.said.line.productId,
      ))
        TooMany(97, row.index, twice: true)
      else
        TooMany(50, row.index, twice: false),
];

List<Hunch> _leftOut(
  List<UsualThing> usual,
  List<_Row> rows,
  double gap,
  double near,
  GoodsTax tax,
) {
  if (gap <= 0) return const [];
  final listed = {for (final row in rows) row.said.line.productId};
  return [
    for (final thing in usual)
      if (!listed.contains(thing.productId) &&
          thing.each > 0 &&
          (thing.each *
                          thing.pieces *
                          (tax.onPaper ? 1 : 1 + tax.usualRate / 100) -
                      gap)
                  .abs() <=
              near)
        LeftOut(78, thing),
  ];
}

List<Hunch> _gst(double total, List<_Row> rows, GoodsTax tax) {
  final plain = rows.fold(0.0, (sum, row) => sum + row.amount);
  final rated = rows.any((row) => tax.rateOf(row.said.line) > 0);
  if (rated) {
    final other = tax.onPaper
        ? rows.fold(
            0.0,
            (sum, row) =>
                sum + row.amount * (1 + tax.rateOf(row.said.line) / 100),
          )
        : plain;
    return [if ((total - other).abs() <= 1) OtherGst(99, inside: !tax.onPaper)];
  }
  return [
    // The rates there are, the common ones first.
    for (final (rate, strength) in const [
      (5.0, 92),
      (18.0, 92),
      (12.0, 86),
      (28.0, 86),
      (40.0, 80),
      (3.0, 80),
    ])
      if ((total - plain * (1 + rate / 100)).abs() <= 1)
        OtherGst(strength, inside: false, rate: rate),
  ];
}

List<Hunch> _foot(List<_Row> rows, double gap, double near) {
  final sum = rows.fold(0.0, (sum, row) => sum + row.comesTo);
  if (gap > 0) {
    // For the van, or for carrying it in.
    final strength = _isRound(gap, 50)
        ? 44
        : _isRound(gap, 10) && gap <= 500
        ? 30
        : 0;
    return [if (strength > 0) OtherCharge(strength, gap)];
  }
  final off = -gap;
  if (off >= sum / 2) return const [];
  for (final percent in const [
    1.0,
    2.0,
    3.0,
    5.0,
    10.0,
    1.5,
    2.5,
    4.0,
    6.0,
    7.5,
    8.0,
    12.0,
    15.0,
    20.0,
  ]) {
    if ((sum * percent / 100 - off).abs() <= near) {
      return [Discount(72, off, percent: percent)];
    }
  }
  final strength = _isRound(off, 100)
      ? 62
      : _isRound(off, 50)
      ? 56
      : _isRound(off, 10)
      ? 38
      : 0;
  return [if (strength > 0) Discount(strength, off)];
}

/// What a finger does to a number: [typed] stands there, and [meant] was meant.
(Slip, int) _slip(String typed, String meant) {
  if (typed == meant) return (Slip.other, 0);
  if (meant == '${typed}0' || typed == '${meant}0') return (Slip.zero, 84);
  if (typed.length == meant.length) {
    final wrong = [
      for (var i = 0; i < typed.length; i++)
        if (typed[i] != meant[i]) i,
    ];
    if (wrong.length == 2 &&
        wrong[1] == wrong[0] + 1 &&
        typed[wrong[0]] == meant[wrong[1]] &&
        typed[wrong[1]] == meant[wrong[0]]) {
      return (Slip.swapped, 90);
    }
    if (wrong.length == 1) {
      final beside = _areNeighbours(typed[wrong[0]], meant[wrong[0]]);
      // Of a number with one figure every other one is "one figure off".
      if (typed.length == 1) return (Slip.digit, beside ? 46 : 32);
      return (Slip.digit, beside ? 68 : 58);
    }
    return (Slip.other, 0);
  }
  // One figure too few or too many: 24 for 240 is above, 24 for 124 is here.
  final (short, long) = typed.length < meant.length
      ? (typed, meant)
      : (meant, typed);
  if (long.length == short.length + 1) {
    for (var i = 0; i < long.length; i++) {
      if (long.substring(0, i) + long.substring(i + 1) == short) {
        return (Slip.digit, short.length == 1 ? 44 : 62);
      }
    }
  }
  return (Slip.other, 0);
}

/// Whether two figures lie beside each other on a number pad.
bool _areNeighbours(String a, String b) {
  const pad = {
    '1': (0, 0), '2': (1, 0), '3': (2, 0), //
    '4': (0, 1), '5': (1, 1), '6': (2, 1), //
    '7': (0, 2), '8': (1, 2), '9': (2, 2), '0': (1, 3),
  };
  final (p, q) = (pad[a], pad[b]);
  return p != null &&
      q != null &&
      (p.$1 - q.$1).abs() + (p.$2 - q.$2).abs() == 1;
}

bool _isRound(double value, double step) {
  final rest = (value / step - (value / step).round()).abs() * step;
  return rest < 0.005;
}
