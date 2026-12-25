/// Counts goods so that they can be added up and held against each other.
///
/// A quantity is a whole number, so what is sold loose is kept in grams. Added to
/// packets, one sack of sugar was "50,000 pieces" and the best seller of the shop.
library;

const _grams = {'g', 'gm', 'gms', 'gram', 'grams', 'ग्राम'};
const _millilitres = {'ml', 'mls', 'millilitre', 'milliliter', 'मिली'};
const _kilos = {'kg', 'kgs', 'kilo', 'kilos', 'kilogram', 'किलो'};
const _litres = {'l', 'lt', 'ltr', 'ltrs', 'litre', 'litres', 'liter', 'लीटर'};
const _pieces = {'', 'pc', 'pcs', 'piece', 'pieces', 'nos', 'no', 'unit'};

String _plain(String unit) => unit.trim().toLowerCase();

/// Whether [unit] is a weight or a measure of something poured.
bool isLoose(String unit) {
  final u = _plain(unit);
  return _grams.contains(u) ||
      _millilitres.contains(u) ||
      _kilos.contains(u) ||
      _litres.contains(u);
}

/// [count] of [unit] as something to add up: a kilo or a litre counts as one.
double fairCount(String unit, num count) {
  final u = _plain(unit);
  return _grams.contains(u) || _millilitres.contains(u)
      ? count / 1000
      : count.toDouble();
}

/// `63`, `12.5 kg`, `750 ml`, `4 box`. With [pieces], `63 pieces`.
String goodsCount(String unit, num count, {bool pieces = false}) {
  final u = _plain(unit);
  String number(double v) {
    final short = v.toStringAsFixed(v.abs() < 10 ? 2 : 1);
    return short.contains('.')
        ? short.replaceFirst(RegExp(r'\.?0+$'), '')
        : short;
  }

  if (_grams.contains(u)) {
    return count.abs() < 1000 ? '$count g' : '${number(count / 1000)} kg';
  }
  if (_millilitres.contains(u)) {
    return count.abs() < 1000 ? '$count ml' : '${number(count / 1000)} litre';
  }
  if (_pieces.contains(u)) {
    if (!pieces) return '$count';
    return count == 1 ? '1 piece' : '$count pieces';
  }
  return '$count ${unit.trim()}';
}

/// A fair count rounded for reading. A little is never shown as none.
int roundCount(double fair) =>
    fair > 0 && fair < 1 ? 1 : (fair < 0 && fair > -1 ? -1 : fair.round());

/// `1 piece`, `63 pieces`.
String piecesText(double fair) {
  final n = roundCount(fair);
  return n == 1 ? '1 piece' : '$n pieces';
}
