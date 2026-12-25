import '../../models/goods_draft.dart';
import '../../services/goods_sums.dart';
import '../../services/total_check.dart';
import '../../utils/currency.dart';
import 'goods_in_controller.dart';
import 'line_keys.dart';

/// A hunch in words: what it asks, and what the buttons under it do.
class HunchWords {
  const HunchWords(this.asks, this.does, {this.other});

  final String asks;

  /// The label of the button that follows it.
  final String does;

  /// A second way to put it right, for a number that is higher on the paper.
  final String? other;
}

HunchWords wordsOfHunch(Hunch hunch, GoodsInController c, String symbol) {
  String money(double value) => Money.short(symbol, GoodsSums.paise(value));
  String count(DraftLine line, int pieces) =>
      LineKeys.wordsOf(line, Count.of(pieces, inBox: line.inBox));
  switch (hunch) {
    case WrongCount(:final index, :final paid, :final slip):
      final line = c.lineAt(index);
      final now = LineKeys.wordsOf(line, line.paid);
      // "2 box" and "2 pcs" say it better than 48 and 2.
      final meant = slip == Slip.boxes && line.paid.boxes > 0
          ? '$paid ${line.unit}'
          : count(line, paid);
      if (slip == Slip.asked && paid > line.pieces) {
        return HunchWords(
          '${line.name}: you asked for $meant, and $now are on the list. Are all '
              '$meant on the bill?',
          '${count(line, paid - line.pieces)} did not come',
          other: '$meant came',
        );
      }
      return HunchWords('${line.name}: $meant, not $now?', 'Make it $meant');
    case WrongPrice(:final index, :final amount):
      final line = c.lineAt(index);
      final next = line.comingTo(amount);
      final price = switch (next.per) {
        PriceFor.piece => '${money(next.price!)} each',
        PriceFor.box => '${money(next.price!)} a ${line.boxUnit}',
        PriceFor.all => '${money(amount)} for all',
      };
      final last = c.lastPriceOf(line);
      final before = line.each ?? last;
      return HunchWords(
        before == null
            ? '${line.name}: $price?'
            : '${line.name}: $price, not ${money(before)}?',
        'Yes, $price',
      );
    case TooMany(:final index, :final twice):
      final line = c.lineAt(index);
      return twice
          ? HunchWords('${line.name} is on the list twice?', 'Take one off')
          : HunchWords(
              'Is ${line.name} on the bill at all?',
              'No, take it off',
            );
    case LeftOut(:final thing):
      final product = c.productById(thing.productId);
      final amount = product == null
          ? '${thing.pieces}'
          : product.formatQuantity(thing.pieces);
      return HunchWords(
        '${thing.name} is not on the list. The last time it was $amount.',
        'Add $amount',
      );
    case Discount(:final amount, :final percent):
      return HunchWords(
        percent == null
            ? 'Did they give ${money(amount)} off?'
            : 'Did they give ${_percent(percent)} off?',
        'Yes, ${money(amount)} off',
      );
    case OtherCharge(:final amount):
      return HunchWords(
        'Is ${money(amount)} on it for the van or for carrying?',
        'Yes',
      );
    case OtherGst(:final inside, :final rate):
      return inside
          ? const HunchWords(
              'Is GST inside of these prices already?',
              'Yes, it is inside',
            )
          : HunchWords(
              rate == null
                  ? 'Was GST added at the end of the bill?'
                  : 'Was ${_percent(rate)} GST added at the end of the bill?',
              'Yes, it was added',
            );
  }
}

String _percent(double value) =>
    '${value.toStringAsFixed(1).replaceFirst('.0', '')}%';

/// What the check says in one line.
String wordsOfCheck(TotalCheck check, GoodsInController c, String symbol) {
  String money(double value) => Money.short(symbol, value.abs());
  switch (check.state) {
    case TotalState.right:
      final untyped = check.assumed.length;
      if (untyped == 0) return 'It matches your list.';
      return untyped == c.draft.counted.length
          ? 'It matches. Everything costs what it did the last time.'
          : 'It matches. The rest costs what it did the last time.';
    case TotalState.unknown:
      final only = check.onePrice;
      if (only != null) {
        final line = c.lineAt(only.index);
        final each = GoodsSums.paise(only.amount / line.pieces);
        return 'That leaves ${money(only.amount)} for ${line.name}, '
            '${money(each)} each.';
      }
      return '${check.withoutPrice} things have no price yet, so this cannot be '
          'checked.';
    case TotalState.off:
      return check.gap > 0
          ? '${money(check.gap)} more on the bill than on your list.'
          : '${money(check.gap)} less on the bill than on your list.';
  }
}
