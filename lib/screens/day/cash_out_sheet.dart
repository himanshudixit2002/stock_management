import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/drawer_move_model.dart';
import '../../models/expense_model.dart';
import '../../models/invoice_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../services/shop_money.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/money_input.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_clock.dart';
import '../../utils/shop_drawer.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/show_sheet.dart';
import '../../widgets/khata/take_money_sheet.dart';
import '../billing/widgets/row_amount.dart';

/// Whether somebody may write down cash that left the drawer: whoever stands at
/// the counter, with their name on it.
bool mayWriteCashOut(UserModel? user) =>
    user?.hasAnyPermission(const [
      AppPermissions.useFastPos,
      AppPermissions.manageRegisterSessions,
      AppPermissions.manageExpenses,
    ]) ??
    false;

/// "Where did the cash go?": one tap on a block, the amount, done.
///
/// ₹50 for tea had no place where every page was right about it. As an expense
/// the drawer was short, as "taken out" the profit was too high, and as both the
/// Day book counted it twice.
Future<void> showCashOut(BuildContext context) async {
  loadDrawer(context);
  final done = await showSheet<Object>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (_) => const _CashOut(),
  );
  if (!context.mounted) return;
  switch (done) {
    case _Written(:final words, :final undo):
      final day = context.read<ShopDayProvider>();
      showUndoSnackBar(context, words, () async {
        if (!await undo() && context.mounted) {
          showErrorSnackBar(
            context,
            day.errorMessage ?? 'Could not take this back.',
          );
        }
      });
    case final InvoiceModel bill:
      // It is on a bill, so it is written on the bill. The drawer sees it there.
      await showTakeMoney(context, KhataParty.ofBill(bill), first: bill.id);
  }
}

/// What was written, and how to take it back.
class _Written {
  const _Written(this.words, this.undo);
  final String words;
  final Future<bool> Function() undo;
}

enum _Where { expense, home, bank, supplier, change }

/// What the shop spends cash on. The words are the shop's own, the kind is what
/// the reports and budgets go by.
class _Reason {
  const _Reason(this.words, [this.kind = ExpenseCategory.other]);

  factory _Reason.of(ExpenseModel e) => e.category == ExpenseCategory.other
      ? _Reason(e.categoryLabel)
      : _Reason(e.notes.isEmpty ? e.categoryLabel : e.notes, e.category);

  final String words;
  final ExpenseCategory kind;

  static const usual = [
    _Reason('Tea'),
    _Reason('Auto'),
    _Reason('Bags'),
    _Reason('Light bill', ExpenseCategory.utilities),
    _Reason('Cleaning'),
    _Reason('Repair', ExpenseCategory.repairs),
  ];

  /// What this shop paid in cash last, and then what most shops write. The rent
  /// by bank is nothing one takes out of a drawer.
  static List<_Reason> from(Iterable<ExpenseModel> expenses) {
    final last = [
      for (final e in expenses)
        if (payWayOf(e.paymentMethod) == 'cash' && e.fromDrawer != false) e,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final seen = <String>{};
    return [
      for (final e in last.take(60))
        if (_Reason.of(e) case final reason
            when reason.words.length <= 24 &&
                reason.words != 'Other' &&
                seen.add(reason.words.toLowerCase()))
          reason,
    ].take(5).toList()..addAll([
      for (final reason in usual)
        if (seen.add(reason.words.toLowerCase())) reason,
    ]);
  }
}

class _CashOut extends StatefulWidget {
  const _CashOut();

  @override
  State<_CashOut> createState() => _CashOutState();
}

class _CashOutState extends State<_CashOut> {
  final _amount = TextEditingController();
  final _words = TextEditingController();
  _Where? _where;
  _Reason? _reason;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _words.dispose();
    super.dispose();
  }

  void _go(_Where? where) {
    HapticFeedback.selectionClick();
    setState(() {
      _where = where;
      _reason = null;
      _words.clear();
    });
  }

  double get _sum => readAmount(_amount.text) ?? 0;

  /// Without the right to the shifts, or to the expenses, only small amounts.
  bool _hasLimit(UserModel? user) =>
      !(user?.hasPermission(
            _where == _Where.expense
                ? AppPermissions.manageExpenses
                : AppPermissions.manageRegisterSessions,
          ) ??
          false);

  Future<void> _save() async {
    final sum = _sum;
    if (sum <= 0 || _saving) return;
    setState(() => _saving = true);
    final day = context.read<ShopDayProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final by = user?.uid ?? '', byName = user?.name ?? '';
    final now = ShopClock.now();
    final typed = _words.text.trim();
    final money = Money.short(Money.symbolOf(context, listen: false), sum);
    final bool saved;
    final _Written written;
    if (_where == _Where.expense) {
      final reason = _reason ?? _Reason(typed);
      final own = reason.kind == ExpenseCategory.other;
      final expense = ExpenseModel(
        id: day.newExpenseId(),
        category: reason.kind,
        customCategory: own ? reason.words : '',
        amount: sum,
        status: ExpenseStatus.paid,
        paymentMethod: 'cash',
        expenseDate: now,
        paidAt: now,
        notes: own ? '' : reason.words,
        fromDrawer: true,
        createdBy: by,
        createdByName: byName,
        createdAt: now,
        updatedAt: now,
      );
      saved = await day.writeExpense(expense);
      written = _Written(
        '$money for ${expense.categoryLabel.toLowerCase()} is written.',
        () => day.takeBackExpense(expense.id),
      );
    } else {
      final (kind, words) = switch (_where!) {
        _Where.home => (DrawerMoveKind.home, '$money went home.'),
        _Where.bank => (DrawerMoveKind.bank, '$money went to the bank.'),
        _Where.change => (DrawerMoveKind.change, '$money was put in.'),
        _ => (
          DrawerMoveKind.supplier,
          '$money to ${typed.isEmpty ? 'a supplier' : typed} is written.',
        ),
      };
      final note = DrawerMove(
        id: day.newNoteId(),
        kind: kind,
        amount: kind == DrawerMoveKind.change ? sum : -sum,
        at: now,
        supplierName: kind == DrawerMoveKind.supplier ? typed : '',
        by: by,
        byName: byName,
        counter:
            context
                .read<RegisterSessionProvider>()
                .openSessionForUser(by)
                ?.id ??
            '',
      );
      saved = await day.write(note);
      written = _Written(words, () => day.takeBack(note));
    }
    if (!mounted) return;
    if (saved) {
      Navigator.pop(context, written);
    } else {
      setState(() => _saving = false);
      showErrorSnackBar(context, day.errorMessage ?? 'Could not save this.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final where = _where;
    return SlideUpSheet(
      title: switch (where) {
        null => 'Where did the cash go?',
        _Where.expense => 'Shop expense',
        _Where.home => 'Taken home',
        _Where.bank => 'To the bank',
        _Where.supplier => 'To a supplier',
        _Where.change => 'Change put in',
      },
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: where == null ? _blocks(context) : _howMuch(context, where),
      ),
    );
  }

  Widget _blocks(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final pair in const [
        [
          (_Where.expense, 'Shop expense', 'Tea, auto, bags'),
          (_Where.home, 'Home', 'You took it with you'),
        ],
        [
          (_Where.bank, 'Bank', 'Put into the account'),
          (_Where.supplier, 'Supplier', 'Paid for goods'),
        ],
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                for (final (where, name, line) in pair)
                  Expanded(
                    child: _Block(
                      icon: _iconOf(where),
                      color: _colorOf(where),
                      name: name,
                      line: line,
                      onTap: () => _go(where),
                    ),
                  ),
              ],
            ),
          ),
        ),
      TextButton.icon(
        onPressed: () => _go(_Where.change),
        icon: const Icon(Icons.add_rounded, size: 20),
        label: const Text('Change put in'),
      ),
    ],
  );

  static IconData _iconOf(_Where where) => switch (where) {
    _Where.expense => Icons.local_cafe_rounded,
    _Where.home => Icons.home_rounded,
    _Where.bank => Icons.account_balance_rounded,
    _Where.supplier => Icons.local_shipping_rounded,
    _Where.change => Icons.add_rounded,
  };

  static Color _colorOf(_Where where) => switch (where) {
    _Where.expense => AppTheme.marigoldDeep,
    _Where.home => AppTheme.leaf,
    _Where.bank => AppTheme.indigoColor,
    _Where.supplier => AppTheme.peacockLit,
    _Where.change => AppTheme.leaf,
  };

  Widget _howMuch(BuildContext context, _Where where) {
    final user = context.watch<AuthProvider>().currentUser;
    final symbol = Money.symbolOf(context);
    final sum = _sum;
    final most = DrawerMove.mostForHelpers;
    final overLimit = _hasLimit(user) && sum > most;
    final reasons = where == _Where.expense
        ? _Reason.from([
            ...context.watch<ShopDayProvider>().knownExpenses,
            ...context.watch<ExpenseProvider>().expenses,
          ])
        : const <_Reason>[];
    final bills = where == _Where.supplier && _mayPayBills(user)
        ? _openBills(context)
        : const <InvoiceModel>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bills.isNotEmpty) ...[
          for (final bill in bills)
            _BillRow(
              bill,
              symbol: symbol,
              onTap: () => Navigator.pop(context, bill),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 12),
            child: Text(
              'Or paid without a bill',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        ],
        TextField(
          key: const Key('cash-amount'),
          controller: _amount,
          autofocus: bills.isEmpty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: amountInput,
          textInputAction: TextInputAction.done,
          style: AppTheme.display(32, color: AppTheme.textPri(context)),
          decoration: InputDecoration(
            labelText: 'How much',
            prefixText: '$symbol ',
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (where == _Where.expense) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final reason in reasons.take(8))
                ChoiceChip(
                  label: Text(reason.words),
                  selected: _reason?.words == reason.words,
                  onSelected: (on) => setState(() {
                    _reason = on ? reason : null;
                    _words.clear();
                  }),
                ),
            ],
          ),
        ],
        if (where == _Where.expense || where == _Where.supplier) ...[
          const SizedBox(height: 14),
          TextField(
            key: const Key('cash-words'),
            controller: _words,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(60)],
            decoration: InputDecoration(
              labelText: where == _Where.supplier
                  ? 'Who got it'
                  : 'Something else',
            ),
            onChanged: (_) => setState(() => _reason = null),
          ),
        ],
        if (overLimit)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'Up to ${Money.short(symbol, most)} can be written here. '
              '${context.watch<AuthProvider>().askOwner} for more.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.warning(context),
              ),
            ),
          ),
        const SizedBox(height: 18),
        ShimmerButton(
          key: const Key('cash-save'),
          label: _label(where, symbol, sum),
          onPressed: sum > 0 && !overLimit && !_saving ? _save : null,
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: _saving ? null : () => _go(null),
          child: const Text('Back'),
        ),
      ],
    );
  }

  String _label(_Where where, String symbol, double sum) {
    if (sum <= 0) return where == _Where.change ? 'Put in' : 'Take out';
    final money = Money.short(symbol, sum);
    final typed = _words.text.trim();
    return switch (where) {
      _Where.expense => switch (_reason?.words ?? typed) {
        '' => 'Take out $money',
        final words => 'Take out $money for ${words.toLowerCase()}',
      },
      _Where.home => 'Take $money home',
      _Where.bank => '$money to the bank',
      _Where.supplier => typed.isEmpty ? 'Take out $money' : '$money to $typed',
      _Where.change => 'Put in $money',
    };
  }

  static bool _mayPayBills(UserModel? user) =>
      user != null &&
      user.hasPermission(AppPermissions.viewInvoices) &&
      user.hasPermission(AppPermissions.recordPayments);

  /// What there is to pay to suppliers, the oldest day first.
  List<InvoiceModel> _openBills(BuildContext context) => ([
    for (final bill in context.watch<BillingProvider>().invoices)
      if (bill.isPurchase && bill.outstanding > 0) bill,
  ]..sort((a, b) => a.dueDate.compareTo(b.dueDate))).take(5).toList();
}

/// One of the places cash goes to, as a painted block.
class _Block extends StatelessWidget {
  const _Block({
    required this.icon,
    required this.color,
    required this.name,
    required this.line,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String name;
  final String line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    borderRadius: BorderRadius.circular(AppTheme.radiusLG),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ToyBlock(icon: icon, color: color, size: 48),
            const SizedBox(height: 10),
            Text(
              name,
              style: AppTheme.display(
                17,
                weight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              line,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _BillRow extends StatelessWidget {
  const _BillRow(this.bill, {required this.symbol, required this.onTap});

  final InvoiceModel bill;
  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name = bill.vendorName.trim().isEmpty
        ? bill.invoiceNumber
        : bill.vendorName.trim();
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            LetterBlock(name, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    '${bill.invoiceNumber}, ${bill.ageWords()}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            RowAmount(
              Money.short(symbol, bill.outstanding),
              style: AppTheme.display(
                16,
                weight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppTheme.textTer(context),
            ),
          ],
        ),
      ),
    );
  }
}
