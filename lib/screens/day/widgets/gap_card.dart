import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/drawer_move_model.dart';
import '../../../models/expense_model.dart';
import '../../../models/invoice_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/shop_day_provider.dart';
import '../../../services/cash_drawer.dart';
import '../../../services/cash_gap.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/shop_clock.dart';
import '../../../utils/shop_drawer.dart' show seesExpenses;
import '../../../widgets/glass_panel.dart';
import 'cash_count.dart';
import 'drawer_paper.dart';

/// "What could it be?": the few things that would explain the whole difference,
/// each with one button that puts it right.
///
/// And always "I don't know", which is a good answer. A drawer is counted by
/// tired people in the evening. Nobody is asked to account for anything.
class GapCard extends StatefulWidget {
  const GapCard({
    super.key,
    required this.reasons,
    required this.gap,
    required this.draft,
    required this.drawer,
    required this.symbol,
  });

  final List<GapReason> reasons;
  final double gap;
  final CountDraft draft;
  final CashDrawer drawer;
  final String symbol;

  @override
  State<GapCard> createState() => _GapCardState();
}

class _GapCardState extends State<GapCard> {
  bool _busy = false;

  bool _may(String right) =>
      context.read<AuthProvider>().currentUser?.hasPermission(right) ?? false;

  /// Whether this person may put [reason] right. The question is shown either
  /// way: knowing is worth something too.
  bool _mayFix(GapReason reason) => switch (reason.kind) {
    GapKind.way ||
    GapKind.customerPaid ||
    GapKind.supplierPaid => _may(AppPermissions.recordPayments),
    _ => true,
  };

  Future<void> _fix(GapReason reason) async {
    if (!_mayFix(reason)) {
      widget.draft.say(reason.answer);
      return;
    }
    setState(() => _busy = true);
    final problem = await _put(reason);
    if (!mounted) return;
    setState(() => _busy = false);
    if (problem != null) showErrorSnackBar(context, problem);
  }

  /// Null when it is done, else why it could not be.
  Future<String?> _put(GapReason reason) async {
    final day = context.read<ShopDayProvider>();
    final billing = context.read<BillingProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final by = user?.uid ?? '', byName = user?.name ?? '';
    final now = ShopClock.now();
    String? said(bool ok, String? why) =>
        ok ? null : why ?? 'Could not save this. Try again.';

    switch (reason.kind) {
      case GapKind.digits:
        widget.draft.count(widget.drawer.shouldBe!, const {});
        return null;
      case GapKind.way:
        final move = reason.move!;
        final ok = await day.changeWay(
          billId: move.billId,
          paymentId: move.id,
          way: reason.way,
          by: by,
          byName: byName,
        );
        return said(ok, day.errorMessage);
      case GapKind.otherPocket:
        widget.draft.tell(reason.move!.id, isHere: false);
        return null;
      case GapKind.customerPaid || GapKind.supplierPaid:
        final bill = reason.bill!;
        final ok = await billing.recordPayment(
          bill.id,
          PaymentRecord(
            id: 'drawer-${bill.id}-${now.millisecondsSinceEpoch}',
            amount: bill.outstanding,
            date: now,
          ),
        );
        return said(ok, billing.errorMessage);
      case GapKind.usualExpense:
        final before = reason.expense!;
        final ok = await day.writeExpense(
          ExpenseModel(
            id: day.newExpenseId(),
            category: before.category,
            customCategory: before.customCategory,
            vendorId: before.vendorId,
            vendorName: before.vendorName,
            amount: widget.gap.abs(),
            status: ExpenseStatus.paid,
            paymentMethod: 'cash',
            expenseDate: now,
            paidAt: now,
            fromDrawer: true,
            createdBy: by,
            createdByName: byName,
            createdAt: now,
            updatedAt: now,
          ),
        );
        return said(ok, day.errorMessage);
      case GapKind.takenHome:
        final on = reason.on!;
        final ok = await day.write(
          DrawerMove(
            id: day.newNoteId(),
            kind: DrawerMoveKind.home,
            amount: -widget.gap.abs(),
            // Behind the count it follows, or it would be part of that one.
            at: on.isAfter(widget.drawer.since)
                ? on
                : widget.drawer.since.add(const Duration(minutes: 1)),
            by: by,
            byName: byName,
          ),
        );
        return said(ok, day.errorMessage);
      case GapKind.cancelled || GapKind.note:
        widget.draft.say(reason.question);
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final why = widget.draft.why;
    final text = TextStyle(
      fontSize: 14.5,
      height: 1.4,
      color: AppTheme.textPri(context),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: why.isNotEmpty
            ? Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  'That happens. It is written down: '
                  '${gapWords(widget.symbol, widget.gap)}.',
                  style: text,
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'What could it be?',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  for (final reason in widget.reasons) ...[
                    const SizedBox(height: 10),
                    Text(reason.question, style: text),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(72, 44),
                        ),
                        onPressed: _busy ? null : () => _fix(reason),
                        child: Text(reason.answer),
                      ),
                    ),
                    Divider(height: 12, color: AppTheme.dividerC(context)),
                  ],
                  if (widget.reasons.isEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Nothing of today has exactly this amount '
                      '(${Money.short(widget.symbol, widget.gap.abs())}).',
                      style: text.copyWith(color: AppTheme.textSec(context)),
                    ),
                  ],
                  // Written under Expenses, and nobody said that the cash came
                  // from here.
                  if (widget.gap < 0 &&
                      !seesExpenses(FeatureVisibility.watch(context))) ...[
                    const SizedBox(height: 6),
                    Text(
                      'You do not see every shop expense. '
                      '${context.watch<AuthProvider>().askOwner} if one was '
                      'paid from here.',
                      style: text.copyWith(color: AppTheme.textSec(context)),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                      ),
                      onPressed: _busy
                          ? null
                          : () => widget.draft.say('Nobody knows'),
                      child: const Text('I don\'t know'),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
