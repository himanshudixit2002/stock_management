import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/money_move_model.dart';
import '../../models/register_session_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../services/cash_gap.dart';
import '../../services/day_book_service.dart';
import '../../services/register_tally_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/shop_bills.dart';
import '../../utils/shop_clock.dart';
import '../../utils/shop_drawer.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../billing/widgets/row_amount.dart';
import '../day/cash_out_sheet.dart';
import '../day/widgets/cash_count.dart';
import '../day/widgets/drawer_paper.dart';
import '../day/widgets/gap_card.dart';
import '../day/widgets/money_lines.dart';
import '../day/widgets/unsure_card.dart';

/// One shift: what was sold, the cash that went out, and the count at the end.
///
/// What there should be in the drawer is hidden until somebody has counted. A
/// count taken with the answer on screen is no count.
class RegisterSessionDetailScreen extends StatefulWidget {
  const RegisterSessionDetailScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  State<RegisterSessionDetailScreen> createState() =>
      _RegisterSessionDetailScreenState();
}

class _RegisterSessionDetailScreenState
    extends State<RegisterSessionDetailScreen> {
  final _draft = CountDraft();

  @override
  void initState() {
    super.initState();
    loadDrawer(context);
    _draft.addListener(_redraw);
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  Future<void> _close(RegisterSessionModel session, RegisterTally tally) async {
    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<RegisterSessionProvider>();
    final ok = await provider.closeSession(
      session: session,
      countedCash: _draft.counted!,
      tally: tally,
      pad: _draft.pad,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      notes: _draft.why,
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Shift closed.');
    } else {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not close the shift.',
      );
    }
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewRegisterSessions,
    featureName: 'Shifts',
    child: Builder(builder: _buildContent),
  );

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RegisterSessionProvider>();
    final session = provider.byId(widget.sessionId);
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

    final symbol = Money.symbolOf(context);
    final user = context.watch<AuthProvider>().currentUser;
    final canManage =
        user?.hasPermission(AppPermissions.manageRegisterSessions) ?? false;
    final tally = watchTally(context, session, told: _draft.told);
    final sold = _sold(context, session, tally, symbol);
    final counting = session.isOpen
        ? _counting(context, session, tally, symbol, canManage)
        : [_closed(context, session, symbol)];
    final buttons = [
      if (session.isOpen && canManage && _draft.counted != null) ...[
        ShimmerButton(
          label: 'Close the shift',
          icon: Icons.lock_rounded,
          onPressed: provider.isBusy ? null : () => _close(session, tally),
        ),
        const SizedBox(height: 10),
      ],
      if (session.isOpen && mayWriteCashOut(user))
        OutlinedButton.icon(
          key: const Key('cash-out'),
          onPressed: provider.isBusy ? null : () => showCashOut(context),
          icon: const Icon(Icons.north_east_rounded, size: 20),
          label: const Text('Cash out'),
        ),
    ];
    final went = _went(context, session, tally, symbol);
    final when = Text(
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
    );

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
      maxWidth: FormSides.widest,
      body: FormSides(
        main: [sold, ?went],
        side: [
          ...counting,
          if (buttons.isNotEmpty) const SizedBox(height: 14),
          ...buttons,
          const SizedBox(height: 14),
          when,
        ],
        // On a phone the count comes first after what was sold: it is what one
        // opens the page for.
        narrow: [
          sold,
          const SizedBox(height: 12),
          ...counting,
          if (buttons.isNotEmpty) const SizedBox(height: 14),
          ...buttons,
          if (went != null) ...[const SizedBox(height: 14), went],
          const SizedBox(height: 14),
          when,
        ],
      ),
    );
  }

  Widget _sold(
    BuildContext context,
    RegisterSessionModel session,
    RegisterTally tally,
    String symbol,
  ) {
    // A closed shift is told as it was closed. Worked out again from the bills,
    // which can change later, its lines did not add up to its own sum any more.
    final ways = session.isOpen
        ? tally.takingsByMethod
        : session.takingsByMethod;
    final other = ways.entries.fold(
      0.0,
      (sum, e) =>
          RegisterTallyService.isCashMethod(e.key) ? sum : sum + e.value,
    );
    final waiting = session.isOpen ? watchWaitingBills(context) : 0;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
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
                        Money.short(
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
          const Divider(height: 27),
          _Line(
            label: 'Paid in other ways',
            value: Money.short(symbol, other),
            caption: [
              for (final MapEntry(key: method, value: amount) in ways.entries)
                if (!RegisterTallyService.isCashMethod(method))
                  '${DayBookService.accountLabel(method)} '
                      '${Money.short(symbol, amount)}',
            ].join(', '),
          ),
          if (session.isOpen && tally.creditSales > 0)
            _Line(
              label: 'Not paid yet',
              value: Money.short(symbol, tally.creditSales),
              caption: 'Sold on credit, so not in the drawer',
            ),
          if (waiting > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                waiting == 1
                    ? '1 bill is still to be sent. It is counted already.'
                    : '$waiting bills are still to be sent. They are counted '
                          'already.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.warning(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _counting(
    BuildContext context,
    RegisterSessionModel session,
    RegisterTally tally,
    String symbol,
    bool canManage,
  ) {
    if (!canManage) {
      return [
        Text(
          '${context.watch<AuthProvider>().askOwner} to count the drawer and '
          'close the shift.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: AppTheme.textSec(context),
          ),
        ),
      ];
    }
    final drawer = tally.drawer!;
    final counted = _draft.counted;
    final gap = counted == null ? 0.0 : tally.varianceFor(counted);
    return [
      CashCount(
        draft: _draft,
        drawer: drawer,
        symbol: symbol,
        onLine: (line) => showMoneyLine(
          context,
          line,
          symbol: symbol,
          onNotHere: (move) => _draft.tell(move.id, isHere: false),
        ),
        below: GapCard(
          gap: gap,
          draft: _draft,
          drawer: drawer,
          symbol: symbol,
          reasons: counted == null
              ? const []
              : gapReasons(
                  gap: gap,
                  counted: counted,
                  drawer: drawer,
                  money: watchShopMoney(context, from: session.openedAt),
                  symbol: symbol,
                  now: ShopClock.now(),
                  bills: context.watch<BillingProvider>().invoices,
                  expenses: context.watch<ExpenseProvider>().expenses,
                ),
        ),
      ),
      if (counted != null && drawer.unsure.isNotEmpty)
        UnsureCard(
          moves: drawer.unsure,
          symbol: symbol,
          here: session.registerName,
          onTold: (move, isHere) => _draft.tell(move.id, isHere: isHere),
        ),
    ];
  }

  /// The paper of a shift that is over, with the numbers it was closed with.
  Widget _closed(
    BuildContext context,
    RegisterSessionModel session,
    String symbol,
  ) {
    final inCash = session.takingsByMethod.entries.fold(
      0.0,
      (sum, e) =>
          RegisterTallyService.isCashMethod(e.key) ? sum + e.value : sum,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DrawerPaper(
          symbol: symbol,
          start: session.openingFloat,
          lines: session.lines.isNotEmpty
              ? session.lines
              // From before the lines were kept with it.
              : [
                  if (inCash != 0) DrawerLine(MoneyFor.bill, inCash, 0),
                  if (session.movementTotal != 0)
                    DrawerLine(MoneyFor.unsaid, session.movementTotal, 0),
                ],
          shouldBe: session.expectedCash,
          counted: session.countedCash,
        ),
        if (session.notes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
            child: Text(
              session.notes,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
      ],
    );
  }

  /// Cash that went out or was put in without a bill, or null when none did.
  Widget? _went(
    BuildContext context,
    RegisterSessionModel session,
    RegisterTally tally,
    String symbol,
  ) {
    const kinds = {
      MoneyFor.expense,
      MoneyFor.home,
      MoneyFor.bank,
      MoneyFor.putIn,
      MoneyFor.unsaid,
    };
    final moves = [
      for (final m in tally.drawer?.moves ?? const <MoneyMove>[])
        if (kinds.contains(m.what) ||
            m.what == MoneyFor.supplier && m.billId.isEmpty)
          m,
    ];
    if (moves.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _Movements(moves: moves, symbol: symbol),
    );
  }

  static String _bills(int count) => count == 1 ? '1 bill' : '$count bills';
}

String _dayTime(DateTime at) => AppDates.of('dd MMM, h:mm a').format(at);

/// Cash that moved without a sale.
class _Movements extends StatelessWidget {
  const _Movements({required this.moves, required this.symbol});

  final List<MoneyMove> moves;
  final String symbol;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Cash out, and change put in',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        for (final (i, move) in moves.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 52),
          _row(context, move),
        ],
      ],
    ),
  );

  Widget _row(BuildContext context, MoneyMove move) {
    final entry = DayBookEntry(move);
    final out = move.amount < 0;
    // What somebody wrote says more than "Cash taken out, Counter 1".
    final own = move.what == MoneyFor.unsaid && move.note.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          ToyBlock(
            icon: out ? Icons.north_east_rounded : Icons.south_west_rounded,
            color: out ? AppTheme.rani : AppTheme.leaf,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  own ? move.note : entry.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    _dayTime(move.at),
                    if (!own && entry.subtitle.isNotEmpty) entry.subtitle,
                    if (move.byName.isNotEmpty) move.byName,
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
            '${out ? '−' : '+'} ${Money.short(symbol, move.amount.abs())}',
            style: AppTheme.display(
              15,
              weight: FontWeight.w700,
              color: out ? AppTheme.danger(context) : AppTheme.success(context),
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.value, this.caption = ''});

  final String label;
  final String value;
  final String caption;

  @override
  Widget build(BuildContext context) => Padding(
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
                  fontSize: 14,
                  color: AppTheme.textSec(context),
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
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textPri(context),
          ),
        ),
      ],
    ),
  );
}
