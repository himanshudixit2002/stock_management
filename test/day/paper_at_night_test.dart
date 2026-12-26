import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/day/widgets/drawer_paper.dart';
import 'package:stock_management/models/money_move_model.dart';

import '../helpers/readable.dart';

void main() {
  // "Paid in cash" and "You counted" took the pale letters of the night with
  // them on to the cream paper: 1.4 to 1.
  for (final night in [false, true]) {
    testWidgets('a slip of the drawer can be read, night: $night', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: night ? AppTheme.darkTheme : AppTheme.lightTheme,
          home: const Scaffold(
            body: DrawerPaper(
              symbol: '₹',
              start: 2000,
              lines: [
                DrawerLine(MoneyFor.bill, 4500, 12),
                DrawerLine(MoneyFor.expense, -300, 2),
              ],
              shouldBe: 6200,
              counted: 6180,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('You counted'), findsOneWidget);
      expectReadable(tester, find.byType(DrawerPaper), SlipPaint.paper);
    });
  }

  // "₹20 short" stood 28 pixels further out than the amounts over it.
  for (final opens in [false, true]) {
    testWidgets('all amounts end on one line, with arrows: $opens', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: DrawerPaper(
              symbol: '₹',
              start: 2000,
              lines: [
                DrawerLine(MoneyFor.bill, 4500, 2, [
                  for (final id in ['a', 'b'])
                    MoneyMove(
                      id: id,
                      what: MoneyFor.bill,
                      amount: 2250,
                      way: 'cash',
                      at: DateTime(2026, 12, 26, 11),
                      who: 'Asha',
                    ),
                ]),
              ],
              shouldBe: 6500,
              counted: 6480,
              onLine: opens ? (_) {} : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final ends = {
        for (final amount in ['₹2,000', '+₹4,500', '₹6,500', '₹20 short'])
          amount: tester.getRect(find.text(amount)).right,
      };
      for (final end in ends.values) {
        expect(end, closeTo(ends.values.first, 1), reason: '$ends');
      }
    });
  }
}
