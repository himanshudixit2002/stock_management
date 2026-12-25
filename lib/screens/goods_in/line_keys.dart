import 'dart:math' as math;

import '../../models/goods_draft.dart';
import '../../services/goods_sums.dart';
import '../../utils/currency.dart';

/// Which number of a line is being typed.
enum Slot { paid, free, broken, missing, price }

/// One line of a delivery while its numbers are typed.
///
/// Every key gives a new one, so what the pad does can be tested without a pad.
class LineKeys {
  const LineKeys._(
    this.line, {
    required this.slot,
    required this.inBoxes,
    required this.fresh,
    required this.priceText,
  });

  /// Opens [line] at how many came. [inBoxes] is how it came the last time. With
  /// [Slot.price] it opens at the price, for a box when boxes came.
  factory LineKeys(
    DraftLine line, {
    Slot slot = Slot.paid,
    bool inBoxes = false,
  }) => LineKeys._(
    line,
    slot: slot,
    inBoxes: line.hasBox && (line.paid.isZero ? inBoxes : line.paid.boxes > 0),
    fresh: true,
    priceText: line.price == null ? '' : _plain(line.price!),
  ).goTo(slot);

  final DraftLine line;
  final Slot slot;

  /// The figures go to the boxes, and not to the loose pieces.
  final bool inBoxes;

  /// Nothing was typed here yet, so the first figure takes the place of what
  /// stands there.
  final bool fresh;

  /// The price as typed: "12." is on its way to 12.50.
  final String priceText;

  /// Nobody counts more than this of one thing off one van.
  static const int most = 99999;

  Count get count => switch (slot) {
    Slot.paid || Slot.price => line.paid,
    Slot.free => line.free,
    Slot.broken => line.broken,
    Slot.missing => line.missing,
  };

  int get _part => inBoxes ? count.boxes : count.loose;

  LineKeys _with({
    DraftLine? line,
    Slot? slot,
    bool? inBoxes,
    bool fresh = false,
    String? priceText,
  }) => LineKeys._(
    line ?? this.line,
    slot: slot ?? this.slot,
    inBoxes: inBoxes ?? this.inBoxes,
    fresh: fresh,
    priceText: priceText ?? this.priceText,
  );

  DraftLine _lineWith(Count count) => switch (slot) {
    Slot.free => line.copyWith(free: count),
    Slot.broken => line.copyWith(broken: count),
    Slot.missing => line.copyWith(missing: count),
    Slot.paid || Slot.price => line.copyWith(paid: count, came: true),
  };

  LineKeys _typed(int part) => _with(
    line: _lineWith(
      inBoxes
          ? Count(boxes: part, loose: count.loose)
          : Count(boxes: count.boxes, loose: part),
    ),
  );

  LineKeys figure(int figure) {
    if (slot == Slot.price)
      return _price(fresh ? '$figure' : '$priceText$figure');
    final next = fresh ? figure : _part * 10 + figure;
    return next > most ? this : _typed(next);
  }

  LineKeys back() {
    if (slot == Slot.price) {
      return _price(
        fresh || priceText.isEmpty
            ? ''
            : priceText.substring(0, priceText.length - 1),
      );
    }
    // The loose pieces are gone, so the next one takes from the boxes.
    if (!inBoxes && _part == 0 && count.boxes > 0) return _with(inBoxes: true);
    return _typed(fresh ? 0 : _part ~/ 10);
  }

  LineKeys point() {
    if (slot != Slot.price || !fresh && priceText.contains('.')) return this;
    return _with(priceText: fresh || priceText.isEmpty ? '0.' : '$priceText.');
  }

  LineKeys _price(String text) {
    final clean = text.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final parts = clean.split('.');
    if (parts.first.length > 7 || parts.length > 1 && parts[1].length > 2) {
      return this;
    }
    final price = double.tryParse(clean);
    return _with(
      priceText: clean,
      line: price == null || price <= 0
          ? line.copyWith(withoutPrice: true)
          : line.copyWith(price: price),
    );
  }

  /// Boxes or pieces. What was typed goes along: whoever types 24, sees "24 box"
  /// and taps "pcs" means 24 pieces.
  LineKeys unit({required bool boxes}) {
    if (slot == Slot.price) {
      return _with(
        line: line.copyWith(per: boxes ? PriceFor.box : PriceFor.piece),
        fresh: fresh,
      );
    }
    if (boxes == inBoxes || !line.hasBox) return this;
    // Two numbers stand there already, "2 box 6 pcs": it only goes to the other.
    if (count.boxes > 0 && count.loose > 0) {
      return _with(inBoxes: boxes, fresh: true);
    }
    final n = _part;
    return _with(
      inBoxes: boxes,
      fresh: fresh,
      line: _lineWith(boxes ? Count(boxes: n) : Count(loose: n)),
    );
  }

  /// "2 box" and then some loose ones.
  LineKeys addLoose() => _with(inBoxes: false, fresh: true);
  bool get canAddLoose =>
      slot != Slot.price && line.hasBox && inBoxes && count.boxes > 0;

  LineKeys pricePer(PriceFor per) => _with(
    line: line.copyWith(per: per),
    fresh: fresh,
  );

  LineKeys goTo(Slot next) => _with(
    slot: next,
    fresh: true,
    inBoxes: switch (next) {
      Slot.price => inBoxes,
      Slot.paid => line.hasBox && (line.paid.boxes > 0 || inBoxes),
      // "10 + 1" is ten boxes and a box.
      Slot.free =>
        line.hasBox &&
            (line.free.isZero
                ? line.paid.boxes > 0 && line.paid.loose == 0
                : line.free.boxes > 0),
      // Things break one by one.
      Slot.broken => line.hasBox && line.broken.boxes > 0,
      Slot.missing => line.hasBox && line.missing.boxes > 0,
    },
  );

  LineKeys onto(DraftLine line) => _with(line: line, fresh: fresh);

  // --- To read ---------------------------------------------------------------

  /// Something about the numbers that cannot be, in words. Null when all is well.
  String? get problem {
    final paper = line.paid.pieces(line.inBox) + line.free.pieces(line.inBox);
    final away = line.missing.pieces(line.inBox);
    final bad = line.broken.pieces(line.inBox);
    if (away + bad > paper) {
      return paper == 0
          ? 'Write first how many are on the bill.'
          : 'Only $paper ${line.unit} are on the bill.';
    }
    return null;
  }

  /// A number that looks like a slip, beside [last] pieces the last time. Only
  /// to be looked at: nothing stops anybody.
  String? oddBeside(int last) {
    final now = line.paid.pieces(line.inBox);
    if (now < 1000 && (last <= 0 || now < 100)) return null;
    if (last > 0 && now < last * 10) return null;
    return last > 0
        ? '$now ${line.unit}? The last time it was ${wordsOf(line, Count.of(last, inBox: line.inBox))}.'
        : '$now ${line.unit}? Look again.';
  }

  /// "2 box 6 pcs", in the words of the product.
  static String wordsOf(DraftLine line, Count count) {
    if (count.isZero) return '0 ${line.unit}';
    return [
      if (count.boxes > 0) '${count.boxes} ${line.boxUnit}',
      if (count.loose > 0) '${count.loose} ${line.unit}',
    ].join(' ');
  }

  static String _plain(double value) {
    final text = value.toStringAsFixed(2);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}

/// The figures of an amount that is typed on the pad: the total of a bill.
class AmountKeys {
  const AmountKeys(this.text, {this.fresh = true});

  factory AmountKeys.of(double? amount) =>
      AmountKeys(amount == null ? '' : LineKeys._plain(amount));

  final String text;
  final bool fresh;

  double? get value {
    final v = double.tryParse(text);
    return v == null || v <= 0 ? null : v;
  }

  AmountKeys figure(int figure) => _to(fresh ? '$figure' : '$text$figure');
  AmountKeys back() => _to(
    fresh || text.isEmpty
        ? ''
        : text.substring(0, math.max(0, text.length - 1)),
  );
  AmountKeys point() => !fresh && text.contains('.')
      ? this
      : AmountKeys(fresh || text.isEmpty ? '0.' : '$text.', fresh: false);

  AmountKeys _to(String next) {
    final clean = next.replaceFirst(RegExp(r'^0+(?=\d)'), '');
    final parts = clean.split('.');
    return parts.first.length > 9 || parts.length > 1 && parts[1].length > 2
        ? this
        : AmountKeys(clean, fresh: false);
  }

  /// Grouped as amounts are read here: 1,24,500.
  String shown(String symbol) {
    if (text.isEmpty) return symbol;
    final parts = text.split('.');
    final whole = Money.short(symbol, double.parse(parts.first));
    return parts.length == 1 ? whole : '$whole.${parts[1]}';
  }
}
