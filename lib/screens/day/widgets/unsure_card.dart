import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/money_move_model.dart';
import '../../../services/day_book_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../widgets/glass_panel.dart';

/// Cash that nobody can place while two counters are open: a payment of old
/// credit, a bill from another page. Two buttons ask which drawer it went into.
class UnsureCard extends StatelessWidget {
  const UnsureCard({
    super.key,
    required this.moves,
    required this.symbol,
    required this.here,
    required this.onTold,
  });

  final List<MoneyMove> moves;
  final String symbol;

  /// The name of the counter that is being counted.
  final String here;
  final void Function(MoneyMove move, bool isHere) onTold;

  static final _small = OutlinedButton.styleFrom(
    minimumSize: const Size(72, 44),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Which drawer?', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 2),
          Text(
            'Two counters are open, and no counter is written on these.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
          for (final move in moves) ...[
            const SizedBox(height: 12),
            Text(
              [
                '${DayBookEntry(move).title}, '
                    '${Money.short(symbol, move.amount.abs())}',
                if (move.who.isNotEmpty) move.who,
                if (!move.isDayOnly) AppDates.time.format(move.at),
              ].join(' · '),
              style: TextStyle(
                fontSize: 14.5,
                height: 1.4,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                OutlinedButton(
                  style: _small,
                  onPressed: () => onTold(move, true),
                  child: Text(here),
                ),
                OutlinedButton(
                  style: _small,
                  onPressed: () => onTold(move, false),
                  child: const Text('The other one'),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}
