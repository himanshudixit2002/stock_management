import 'khata.dart';

/// The khata of somebody from one day to another: its lines, and what was left
/// when the first day began.
///
/// The statement used to add up only the bills of the chosen days and called the
/// sum "left to pay". Whoever owed 3,000 from August and 200 from last week was
/// told 200. Made of the lines of the khata, it says what the khata says.
class StatementDays {
  const StatementDays._(this.lines, this.before);

  /// [all] are the lines of the whole khata, the oldest first.
  factory StatementDays.of(
    List<KhataLine> all, {
    required DateTime from,
    required DateTime to,
  }) {
    final first = DateTime(from.year, from.month, from.day);
    final after = DateTime(to.year, to.month, to.day + 1);
    var before = 0;
    final lines = <KhataLine>[];
    for (final line in all) {
      if (line.at.isBefore(first)) {
        before = line.left;
      } else if (line.at.isBefore(after)) {
        lines.add(line);
      }
    }
    return StatementDays._(lines, before);
  }

  /// Those of these days. What was struck through is among them.
  final List<KhataLine> lines;

  /// Left when the first day began, in paise. Below nought the shop held money of
  /// theirs.
  final int before;

  /// What went out in these days: goods, and money handed back.
  int get gave => lines.fold(0, (all, l) => all + (l.struck ? 0 : l.gave));

  /// What came in for it. Worked out from the rest, so that the three always add
  /// up: a slip can hold a few paise more than it paid.
  int get got => before + gave - left;
  int get left => lines.lastOrNull?.left ?? before;
}
