import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/register_session_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/day_book_service.dart';
import '../../services/register_tally_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/sheet_fields.dart';
import '../billing/widgets/row_amount.dart';

/// One shift: its cash movements, and the blind close.
class RegisterSessionDetailScreen extends StatefulWidget {
  const RegisterSessionDetailScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<RegisterSessionDetailScreen> createState() =>
      _RegisterSessionDetailScreenState();
}

class _RegisterSessionDetailScreenState
    extends State<RegisterSessionDetailScreen> {
  /// Set once the operator has entered their count on an open shift. Until
  /// then the expected figure is deliberately hidden: a count taken with the
  /// answer on screen is a confirmation, not a count.
  double? _counted;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<RegisterSessionProvider>().initialize(
          companyId: companyId,
        );
      }
    });
  }

  Future<void> _recordMovement(RegisterSessionModel session) async {
    final amountController = TextEditingController();
    final reasonController = TextEditingController();
    var isPayout = true;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheetCtx) => SheetFields(
        controllers: [amountController, reasonController],
        child: StatefulBuilder(
          builder: (sheetCtx, setSheet) => SlideUpSheet(
            title: 'Cash in or out',
            subtitle: 'For cash that moves without a sale.',
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                20,
                10,
                20,
                MediaQuery.viewInsetsOf(sheetCtx).bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (label, payout) in const [
                        ('Taken out', true),
                        ('Put in', false),
                      ])
                        ChoiceChip(
                          label: Text(label),
                          selected: isPayout == payout,
                          onSelected: (_) => setSheet(() => isPayout = payout),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: amountController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Amount',
                      prefixText: '${Money.symbolOf(context, listen: false)} ',
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: reasonController,
                    decoration: const InputDecoration(
                      labelText: 'What for',
                      hintText: 'Tea, more change, money to the bank…',
                    ),
                  ),
                  const SizedBox(height: 18),
                  ShimmerButton(
                    label: 'Save',
                    onPressed: () => Navigator.pop(sheetCtx, true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final amount = double.tryParse(amountController.text.trim()) ?? 0;
    final reason = reasonController.text.trim();
    if (confirmed != true || !mounted || amount <= 0) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<RegisterSessionProvider>();
    final ok = await provider.recordCashMovement(
      session: session,
      amount: isPayout ? -amount : amount,
      reason: reason,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Saved.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not record.');
    }
  }

  Future<void> _close(RegisterSessionModel session, RegisterTally tally) async {
    final counted = _counted;
    if (counted == null) return;

    final variance = tally.varianceFor(counted);
    final confirmed = await showConfirmDialog(
      context,
      title: 'Close this shift?',
      message: variance.abs() < 0.01
          ? 'The cash is right. Close the shift to start the next one.'
          : 'The cash is ${variance > 0 ? 'over' : 'short'} by ${Money.of(context, variance.abs(), listen: false)}. If you close now, this difference is '
                'saved forever.',
      confirmLabel: 'Close shift',
      icon: Icons.lock_rounded,
      iconColor: variance.abs() < 0.01
          ? AppTheme.successColor
          : AppTheme.warningColor,
      confirmColor: AppTheme.peacock,
    );
    if (!confirmed || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<RegisterSessionProvider>();
    final ok = await provider.closeSession(
      session: session,
      countedCash: counted,
      tally: tally,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Shift closed.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not close.');
    }
  }

  Future<void> _askCount() async {
    final controller = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => SheetFields(
        controllers: [controller],
        child: AlertDialog(
          scrollable: true,
          constraints: const BoxConstraints(maxWidth: 440),
          title: const Text('Count the drawer'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Count the money in the drawer, notes and coins, and write it. '
                'After that you will see how much there should be.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                scrollPadding: const EdgeInsets.only(bottom: 100),
                onSubmitted: (_) => Navigator.pop(ctx, controller.text),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Money in the drawer',
                  prefixText: '${Money.symbolOf(context, listen: false)} ',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: const Text('Check'),
            ),
          ],
        ),
      ),
    );
    final value = double.tryParse((entered ?? '').trim());
    if (value == null || !mounted) return;
    setState(() => _counted = value);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewRegisterSessions,
      featureName: 'Register Shifts',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RegisterSessionProvider>();
    final session = provider.byId(widget.sessionId);
    final symbol = Money.symbolOf(context);

    if (session == null) {
      return AppScreenScaffold(
        icon: Icons.savings_rounded,
        title: 'Shift',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.savings_rounded,
          title: 'Shift not found',
          message: 'Someone may have deleted it.',
        ),
      );
    }

    final invoices = context.watch<BillingProvider>().invoices;
    final tally = provider.tallyFor(session, invoices);
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageRegisterSessions) ??
          false,
    );
    // A closed shift shows what it counted; an open one hides the expected
    // figure until the operator has entered theirs.
    final revealed = !session.isOpen || _counted != null;
    final counted = session.isOpen ? _counted : session.countedCash;
    final expected = session.isOpen ? tally.expectedCash : session.expectedCash;
    final variance = (counted ?? 0) - expected;

    return AppScreenScaffold(
      icon: Icons.savings_rounded,
      title: session.registerName,
      subtitle: session.isOpen
          ? switch (session.duration.inHours) {
              0 => 'Open for less than an hour',
              1 => 'Open for 1 hour',
              final hours => 'Open for $hours hours',
            }
          : 'Closed',
      body: ResponsiveCenter(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const ToyBlock(
                        icon: Icons.point_of_sale_rounded,
                        color: AppTheme.peacock,
                        size: 48,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${session.isOpen ? 'Sales so far' : 'Sales'}, '
                              '${_bills(session.isOpen ? tally.invoiceCount : session.invoiceCount)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                Money.withSymbol(
                                  symbol,
                                  session.isOpen
                                      ? tally.salesTotal
                                      : session.salesTotal,
                                ),
                                style: AppTheme.display(
                                  28,
                                  color: AppTheme.textPri(context),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 29),
                  _Line(
                    label: 'Cash at the start',
                    value: Money.withSymbol(symbol, session.openingFloat),
                  ),
                  _Line(
                    label: 'Paid in cash',
                    value: Money.withSymbol(symbol, tally.cashTakings),
                  ),
                  _Line(
                    label: 'Paid in other ways',
                    value: Money.withSymbol(symbol, tally.otherTakings),
                    caption: [
                      for (final MapEntry(key: method, value: amount)
                          in tally.takingsByMethod.entries)
                        if (!RegisterTallyService.isCashMethod(method))
                          '${DayBookService.accountLabel(method)} '
                              '${Money.withSymbol(symbol, amount)}',
                    ].join(', '),
                  ),
                  if (tally.creditSales > 0)
                    _Line(
                      label: 'Not paid yet',
                      value: Money.withSymbol(symbol, tally.creditSales),
                      caption: 'Sold on credit, so not in the drawer',
                    ),
                  if (tally.refundTotal > 0)
                    _Line(
                      label: 'Given back',
                      value: '-${Money.withSymbol(symbol, tally.refundTotal)}',
                    ),
                  _Line(
                    label: 'Cash put in or taken out',
                    value: Money.withSymbol(symbol, tally.movementTotal),
                  ),
                  const Divider(height: 25),
                  if (revealed) ...[
                    _Line(
                      label: 'There should be',
                      value: Money.withSymbol(symbol, expected),
                      emphasise: true,
                    ),
                    _Line(
                      label: 'You counted',
                      value: Money.withSymbol(symbol, counted ?? 0),
                      emphasise: true,
                    ),
                    _Line(
                      label: variance.abs() < 0.01
                          ? 'The cash is right'
                          : (variance > 0 ? 'Too much' : 'Short'),
                      value: Money.withSymbol(symbol, variance.abs()),
                      emphasise: true,
                      color: variance.abs() < 0.01
                          ? AppTheme.success(context)
                          : AppTheme.danger(context),
                    ),
                  ] else
                    Text(
                      'You will see how much there should be after you write your count.',
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                ],
              ),
            ),
            if (session.movements.isNotEmpty) ...[
              const SizedBox(height: 12),
              _Movements(movements: session.movements, symbol: symbol),
            ],
            const SizedBox(height: 16),
            if (canManage && session.isOpen) ...[
              ShimmerButton(
                label: _counted == null
                    ? 'Count the drawer'
                    : 'Close the shift',
                icon: _counted == null
                    ? Icons.calculate_rounded
                    : Icons.lock_rounded,
                onPressed: provider.isBusy
                    ? null
                    : (_counted == null
                          ? _askCount
                          : () => _close(session, tally)),
              ),
              const SizedBox(height: 10),
              if (_counted != null)
                TextButton(
                  onPressed: () => setState(() => _counted = null),
                  child: const Text('Count again'),
                ),
              OutlinedButton.icon(
                onPressed: provider.isBusy
                    ? null
                    : () => _recordMovement(session),
                icon: const Icon(Icons.swap_vert_rounded),
                label: const Text('Put cash in or take it out'),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              [
                'Opened ${_dayTime(session.openedAt)}'
                    '${session.openedByName.isEmpty ? '' : ' by ${session.openedByName}'}.',
                if (!session.isOpen && session.closedAt != null)
                  'Closed ${_dayTime(session.closedAt!)}'
                      '${session.closedByName.isEmpty ? '' : ' by ${session.closedByName}'}.',
              ].join('\n'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.5,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _bills(int count) => count == 1 ? '1 bill' : '$count bills';
}

String _dayTime(DateTime at) => AppDates.of('dd MMM, h:mm a').format(at);

/// Cash that moved without a sale.
class _Movements extends StatelessWidget {
  const _Movements({required this.movements, required this.symbol});

  final List<CashMovement> movements;
  final String symbol;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cash put in or taken out',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        for (final (i, movement) in movements.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 52),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                ToyBlock(
                  icon: movement.isPayout
                      ? Icons.north_east_rounded
                      : Icons.south_west_rounded,
                  color: movement.isPayout ? AppTheme.rani : AppTheme.leaf,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        movement.reason.isEmpty
                            ? (movement.isPayout ? 'Taken out' : 'Put in')
                            : movement.reason,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          _dayTime(movement.at),
                          if (movement.userName.isNotEmpty) movement.userName,
                        ].join(', '),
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
                  '${movement.isPayout ? '-' : '+'} '
                  '${Money.withSymbol(symbol, movement.amount.abs())}',
                  style: AppTheme.display(
                    15,
                    weight: FontWeight.w700,
                    color: movement.isPayout
                        ? AppTheme.danger(context)
                        : AppTheme.success(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.value,
    this.caption = '',
    this.emphasise = false,
    this.color,
  });

  final String label;
  final String value;
  final String caption;
  final bool emphasise;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: emphasise ? 15 : 14,
                    fontWeight: emphasise ? FontWeight.w700 : FontWeight.w400,
                    color:
                        color ??
                        (emphasise
                            ? AppTheme.textPri(context)
                            : AppTheme.textSec(context)),
                  ),
                ),
                if (caption.isNotEmpty)
                  Text(
                    caption,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.35,
                      color: AppTheme.textTer(context),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          RowAmount(
            value,
            share: .5,
            style: emphasise
                ? AppTheme.display(
                    16,
                    weight: FontWeight.w700,
                    height: 1.25,
                    color: color ?? AppTheme.textPri(context),
                  )
                : TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: color ?? AppTheme.textPri(context),
                  ),
          ),
        ],
      ),
    );
  }
}
