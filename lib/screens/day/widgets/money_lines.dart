import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/money_move_model.dart';
import '../../../providers/expense_provider.dart';
import '../../../services/day_book_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/show_sheet.dart';
import '../../billing/widgets/row_amount.dart';
import 'open_money.dart';

/// What one line of the drawer is made of. Each payment opens its bill or its slip,
/// and what was paid from another pocket can be taken out of the count.
Future<void> showMoneyLine(
  BuildContext context,
  DrawerLine line, {
  required String symbol,
  void Function(MoneyMove move)? onNotHere,
}) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: Responsive.sheetConstraints(context),
  backgroundColor: Colors.transparent,
  builder: (context) => SlideUpSheet(
    title: line.label,
    subtitle: Money.short(symbol, line.amount.abs()),
    child: ListView.separated(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 24),
      itemCount: line.moves.length,
      separatorBuilder: (context, _) => Divider(
        height: 1,
        indent: 12,
        endIndent: 12,
        color: AppTheme.dividerC(context),
      ),
      itemBuilder: (context, i) => _MoneyRow(
        line.moves[i],
        symbol: symbol,
        onNotHere: onNotHere == null
            ? null
            : () {
                Navigator.pop(context);
                onNotHere(line.moves[i]);
              },
      ),
    ),
  ),
);

class _MoneyRow extends StatelessWidget {
  const _MoneyRow(this.move, {required this.symbol, this.onNotHere});

  final MoneyMove move;
  final String symbol;
  final VoidCallback? onNotHere;

  /// Only what went out can have been paid from somewhere else.
  bool get _mayBeElsewhere =>
      onNotHere != null &&
      (move.what == MoneyFor.supplier || move.what == MoneyFor.expense);

  @override
  Widget build(BuildContext context) {
    final entry = DayBookEntry(move);
    final about = entry.subtitle.trim();
    final door = MoneyDoor.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: door.opens(move)
          ? () => door.open(
              context,
              move,
              id: move.id,
              expenses: context.read<ExpenseProvider>().expenses,
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        [
                          move.isDayOnly
                              ? AppDates.of('d MMM').format(move.at)
                              : AppDates.of('d MMM, h:mm a').format(move.at),
                          if (about.isNotEmpty) about,
                        ].join(' · '),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                RowAmount(
                  Money.short(symbol, move.amount.abs()),
                  style: AppTheme.display(
                    16,
                    weight: FontWeight.w700,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ],
            ),
            if (_mayBeElsewhere)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 40),
                  ),
                  onPressed: onNotHere,
                  child: const Text('Not from this drawer'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
