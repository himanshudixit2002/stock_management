import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../models/money_move_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../services/day_book_service.dart';
import '../../services/payment_lines.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/khata.dart' show fromPaise;
import '../../utils/responsive.dart';
import '../../utils/shop_clock.dart';
import '../../utils/shop_drawer.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../day/widgets/open_money.dart';
import '../pos/widgets/pos_ui.dart' show PosNotice;
import '../reports/widgets/report_kit.dart' show HideAmountsButton, exactMoney;
import 'widgets/desk_tools.dart';
import 'widgets/row_amount.dart';

/// Every payment, whenever it was, in one list: the money side of the Day book.
///
/// It reads the same list of money as the Day book and the drawer, so a day comes
/// to the same here and there. It used to go through the payments of each bill:
/// money that paid three bills stood there three times, and the balance of the old
/// book, money given before and the rent were missing.
class PaymentsLedgerScreen extends StatefulWidget {
  const PaymentsLedgerScreen({super.key, this.tabs});

  /// The other ways to look into the Day book, of which this is one.
  final Widget? tabs;

  @override
  State<PaymentsLedgerScreen> createState() => _PaymentsLedgerScreenState();
}

class _PaymentsLedgerScreenState extends State<PaymentsLedgerScreen> {
  /// null = both; true = came in; false = went out.
  bool? _cameIn;

  /// One of the ways of paying, or empty for all.
  String _way = '';
  DateTimeRange? _range;

  /// Only a computer has a box to type it in.
  String _search = '';

  @override
  void initState() {
    super.initState();
    loadDrawer(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<ShopDayProvider?>()?.loadPaidBefore());
    });
  }

  Future<void> _chooseDates() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: ShopClock.today,
      initialDateRange: _range,
    );
    if (picked != null && mounted) setState(() => _range = picked);
  }

  /// What this person may see. The sums of the shop are for whoever sees the
  /// reports; anybody else has the single payments of the customers.
  List<MoneyMove> _seen(BuildContext context, {required bool all}) {
    final money = watchAllMoney(context);
    if (all) return money;
    final suppliers = KhataRights.of(context).seeSide(KhataSide.supplier);
    return [
      for (final m in money)
        if (m.isFromCustomer || suppliers && m.what == MoneyFor.supplier) m,
    ];
  }

  bool _isInRange(DateTime at) {
    final range = _range;
    if (range == null) return true;
    // Until the end of the last day, not its midnight.
    final end = range.end;
    return !at.isBefore(range.start) &&
        at.isBefore(DateTime(end.year, end.month, end.day + 1));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([HiddenAmounts.instance, ShopClock.instance]),
    builder: (context, _) => _page(context),
  );

  Widget _page(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final hPad = Responsive.horizontalPadding(context);
    final sums = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.viewReports);
    final slips = watchSlips(context);
    final money = _seen(context, all: sums);
    final ways = {
      for (final way in DayBookService.standardAccounts)
        if (money.any((m) => m.way == way && !m.isMoved))
          way: DayBookService.accountLabel(way),
    };

    // By way first and by slip then: of a slip that was paid in two ways, "Cash"
    // shows the part that lies in the drawer.
    final filtered = [
      for (final line in paymentLines([
        for (final m in money)
          if ((_way.isEmpty || m.way == _way) && _isInRange(m.at)) m,
      ], slips: slips))
        if ((_cameIn == null || line.isIn == _cameIn) &&
            (_search.isEmpty || deskFinds(_search, line.words)))
          line,
    ];
    final (received, paidOut) = inAndOut(filtered);
    final missing = sums ? missingMoney(context) : null;
    final range = _range;
    final symbol = Money.symbolOf(context);
    final none = !money.any((m) => !m.isMoved);
    // Until the bills have come, none does not mean that there are none.
    final waiting =
        billing.invoices.isEmpty &&
        (billing.isLoading ||
            (!billing.hasLoaded && billing.errorMessage == null));
    final desk = Desk.of(context);
    final door = MoneyDoor.of(context);
    void open(PaymentLine line) => door.open(
      context,
      line.move,
      id: line.id,
      expenses: context.read<ExpenseProvider>().expenses,
    );
    final days = _days(filtered, symbol, withSums: sums && _search.isEmpty);

    return PageScaffold(
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: Icons.payments_rounded,
          color: AppTheme.successColor,
          title: widget.tabs == null ? 'Payments' : 'Day book',
          // On a computer the choice of days says it.
          subtitle: range == null || desk
              ? null
              : '${AppDates.day.format(range.start)} to '
                    '${AppDates.day.format(range.end)}',
        ),
        actions: [
          if (!none) const HideAmountsButton(),
          if (!desk) ...[
            IconButton(
              tooltip: 'Date range',
              icon: const Icon(Icons.date_range_rounded),
              onPressed: _chooseDates,
            ),
            if (_range != null)
              IconButton(
                tooltip: 'Clear range',
                icon: const Icon(Icons.clear_rounded),
                onPressed: () => setState(() => _range = null),
              ),
          ],
        ],
      ),
      // Capped and padded like the other billing screens: it ran edge to edge
      // at a fixed 16 px on every width.
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: desk
                  ? Responsive.contentMaxWidth(context)
                  : Responsive.formMaxWidth(context),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.tabs case final tabs?)
                  Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 4),
                    child: tabs,
                  ),
                if (billing.errorMessage != null)
                  ProviderErrorBanner(message: billing.errorMessage!),
                if (missing != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 4),
                    child: PosNotice(missing),
                  ),
                if (desk && !none) _tools(ways),
                if (!desk && !none && sums)
                  Padding(
                    padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                    // One height for both, also when one amount is so long that
                    // it is drawn smaller.
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: MetricCard(
                              label: 'Received',
                              value: exactMoney(symbol, fromPaise(received)),
                              icon: Icons.south_west_rounded,
                              color: AppTheme.successColor,
                              dense: true,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: MetricCard(
                              label: 'Paid out',
                              value: exactMoney(symbol, fromPaise(paidOut)),
                              icon: Icons.north_east_rounded,
                              color: AppTheme.warningColor,
                              dense: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (!desk && !none)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: hPad,
                      vertical: 6,
                    ),
                    child: Row(spacing: 8, children: _chips(ways)),
                  ),
                Expanded(
                  child: waiting
                      ? const ShimmerLoading(itemCount: 6)
                      : filtered.isEmpty
                      ? EmptyStateWidget(
                          icon: Icons.payments_rounded,
                          title: none ? 'No payments yet' : 'No payments found',
                          subtitle: none
                              ? 'When somebody pays, or you pay somebody, it '
                                    'shows here.'
                              : 'Try All, or choose other dates.',
                        )
                      : desk
                      ? _table(
                          filtered,
                          symbol,
                          days,
                          door,
                          open,
                          sums: sums ? (received, paidOut) : null,
                        )
                      : ListView.builder(
                          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, 32),
                          itemCount: filtered.length,
                          itemBuilder: (context, i) {
                            final line = filtered[i];
                            final first =
                                i == 0 || filtered[i - 1].day != line.day;
                            return _PaymentRow(
                              line: line,
                              symbol: symbol,
                              dayName: first ? days[line.day] : null,
                              isFirst: first,
                              isLast:
                                  i == filtered.length - 1 ||
                                  filtered[i + 1].day != line.day,
                              onOpen: door.opens(line.move)
                                  ? () => open(line)
                                  : null,
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The name of each day, and what came in and went out on it: that is what one
  /// compares with the drawer and the bank. Not while somebody looks for a name.
  Map<DateTime, (String, String)> _days(
    List<PaymentLine> lines,
    String symbol, {
    required bool withSums,
  }) {
    final byDay = <DateTime, List<PaymentLine>>{};
    for (final line in lines) {
      (byDay[line.day] ??= []).add(line);
    }
    String sums(List<PaymentLine> lines) {
      final (came, went) = inAndOut(lines);
      return [
        if (came > 0) '${exactMoney(symbol, fromPaise(came))} in',
        if (went > 0) '${exactMoney(symbol, fromPaise(went))} out',
      ].join(', ');
    }

    return {
      for (final MapEntry(key: day, value: lines) in byDay.entries)
        day: (_dayName(day), withSums ? sums(lines) : ''),
    };
  }

  static String _dayName(DateTime date) {
    final today = ShopClock.today;
    if (date == today) return 'Today';
    if (date == DateTime(today.year, today.month, today.day - 1)) {
      return 'Yesterday';
    }
    return AppDates.day.format(date);
  }

  List<Widget> _chips(Map<String, String> ways) => [
    for (final (label, cameIn) in const [
      ('All', null),
      ('Received', true),
      ('Paid out', false),
    ])
      ChoiceChip(
        label: Text(label),
        selected: _cameIn == cameIn,
        onSelected: (_) => setState(() => _cameIn = cameIn),
      ),
    if (ways.isNotEmpty)
      Container(width: 1, height: 22, color: AppTheme.dividerStrongC(context)),
    for (final MapEntry(key: way, value: label) in ways.entries)
      FilterChip(
        label: Text(label),
        selected: _way == way,
        onSelected: (_) => setState(() => _way = _way == way ? '' : way),
      ),
  ];

  /// One line on a computer: a name or a reference to look for, which payments,
  /// and which days.
  Widget _tools(Map<String, String> ways) => ListTools(
    search: DeskSearch(
      hint: 'Search name, bill, reference or amount',
      onChanged: (words) => setState(() => _search = words),
    ),
    chips: _chips(ways),
    end: _dayChoice(),
  );

  Widget _dayChoice() {
    final today = ShopClock.today;
    DateTimeRange days(DateTime from, DateTime to) =>
        DateTimeRange(start: from, end: to);
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final choices = <(String, DateTimeRange?)>[
      ('All days', null),
      ('Today', days(today, today)),
      ('Yesterday', days(yesterday, yesterday)),
      ('This month', days(DateTime(today.year, today.month), today)),
      (
        'Last month',
        days(
          DateTime(today.year, today.month - 1),
          DateTime(today.year, today.month, 0),
        ),
      ),
    ];
    final range = _range;
    final chosen = choices.where((c) => c.$2 == range).firstOrNull;
    return PopupMenuButton<(String, DateTimeRange?)>(
      tooltip: 'Which days',
      // Null for the last one, which asks for the days.
      onSelected: (choice) => choice.$1.isEmpty
          ? _chooseDates()
          : setState(() => _range = choice.$2),
      itemBuilder: (_) => [
        for (final choice in choices)
          CheckedPopupMenuItem(
            value: choice,
            checked: choice == chosen,
            child: Text(choice.$1),
          ),
        CheckedPopupMenuItem(
          value: const ('', null),
          checked: chosen == null,
          child: const Text('Choose the days'),
        ),
      ],
      child: MenuChoice(
        chosen?.$1 ??
            '${AppDates.shortDay.format(range!.start)} to '
                '${AppDates.day.format(range.end)}',
        icon: Icons.date_range_rounded,
      ),
    );
  }

  Widget _table(
    List<PaymentLine> lines,
    String symbol,
    Map<DateTime, (String, String)> days,
    MoneyDoor door,
    ValueChanged<PaymentLine> open, {
    required (int, int)? sums,
  }) {
    Widget figure(BuildContext context, PaymentLine line, bool isIn) =>
        FigureCell(
          line.isIn == isIn ? exactMoney(symbol, line.amount.abs()) : null,
          color: isIn ? AppTheme.success(context) : AppTheme.warning(context),
        );
    return Records<PaymentLine>(
      records: lines,
      idOf: (line) => line.id,
      onOpen: open,
      top: 4,
      groupOf: (line) {
        final (name, sums) = days[line.day]!;
        return sums.isEmpty ? name : '$name, $sums';
      },
      head: sums == null
          ? null
          : DeskSums([
              DeskSum(
                'Received',
                exactMoney(symbol, fromPaise(sums.$1)),
                color: AppTheme.success(context),
              ),
              DeskSum(
                'Paid out',
                exactMoney(symbol, fromPaise(sums.$2)),
                color: AppTheme.warning(context),
              ),
              DeskSum('Payments', '${lines.length}'),
            ]),
      card: (context, line) => _PaymentRow(
        line: line,
        symbol: symbol,
        onOpen: door.opens(line.move) ? () => open(line) : null,
      ),
      columns: [
        RecordColumn(
          'Who',
          flex: 3,
          by: (line) => line.name.toLowerCase(),
          cell: (context, line) => NameCell(
            line.name,
            picture: LetterBlock(line.name, size: 36),
            line: [
              if (!Records.roomFor(context, 700)) line.whatFor(symbol),
              if (!Records.roomFor(context, 860)) line.ways,
              if (!Records.roomFor(context, 1000) && line.reference.isNotEmpty)
                'ref ${line.reference}',
            ].where((words) => words.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'Day',
          width: 100,
          from: 1240,
          by: (line) => line.at,
          cell: (_, line) => TextCell(AppDates.day.format(line.at)),
        ),
        RecordColumn(
          'What for',
          flex: 2,
          from: 700,
          by: (line) => line.whatFor(symbol),
          cell: (_, line) => TextCell(line.whatFor(symbol)),
        ),
        RecordColumn(
          'Paid by',
          width: 116,
          from: 860,
          by: (line) => line.ways,
          cell: (_, line) => TextCell(line.ways),
        ),
        if (lines.any((line) => line.reference.isNotEmpty))
          RecordColumn(
            'Reference',
            width: 140,
            from: 1000,
            by: (line) => line.reference.isEmpty ? null : line.reference,
            cell: (_, line) => TextCell(line.reference),
          ),
        RecordColumn(
          'In',
          width: 116,
          end: true,
          by: (line) => line.isIn ? line.paise : null,
          cell: (context, line) => figure(context, line, true),
        ),
        RecordColumn(
          'Out',
          width: 116,
          end: true,
          by: (line) => line.isIn ? null : -line.paise,
          cell: (context, line) => figure(context, line, false),
        ),
      ],
    );
  }
}

/// One payment. The payments of a day stand together as one panel under the
/// name of the day; each draws its own part of it, so a busy day is still built
/// row by row while it is scrolled.
class _PaymentRow extends StatelessWidget {
  const _PaymentRow({
    required this.line,
    required this.symbol,
    required this.onOpen,
    this.dayName,
    this.isFirst = true,
    this.isLast = true,
  });

  final PaymentLine line;
  final String symbol;

  /// Null when nothing stands behind it that this person may see.
  final VoidCallback? onOpen;

  /// The day and its sums, over the first of a day. Null where it stands over it
  /// already.
  final (String, String)? dayName;
  final bool isFirst;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    const corner = Radius.circular(AppTheme.radiusLG);
    final what = [
      line.ways,
      line.whatFor(symbol),
      if (line.reference.isNotEmpty) 'ref ${line.reference}',
    ].where((words) => words.isNotEmpty).join(', ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dayName case (final day, final sums))
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(day, style: Theme.of(context).textTheme.titleLarge),
                if (sums.isNotEmpty)
                  Text(
                    sums,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ),
        Material(
          color: AppTheme.glassContent(context),
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.vertical(
            top: isFirst ? corner : Radius.zero,
            bottom: isLast ? corner : Radius.zero,
          ),
          child: InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  LetterBlock(line.name, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          what,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  RowAmount(
                    '${line.isIn ? '+' : '-'} '
                    '${exactMoney(symbol, line.amount.abs())}',
                    style: AppTheme.display(
                      15,
                      weight: FontWeight.w700,
                      color: line.isIn
                          ? AppTheme.success(context)
                          : AppTheme.warning(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (isLast)
          const SizedBox(height: 8)
        else
          ColoredBox(
            color: AppTheme.glassContent(context),
            child: Divider(
              height: 1,
              indent: 66,
              color: AppTheme.dividerC(context),
            ),
          ),
      ],
    );
  }
}
