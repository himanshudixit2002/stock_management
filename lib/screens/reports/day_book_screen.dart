import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/day_closing_model.dart';
import '../../models/drawer_move_model.dart';
import '../../models/invoice_model.dart';
import '../../models/money_move_model.dart';
import '../../models/register_session_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../services/day_book_service.dart';
import '../../services/day_end.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_bills.dart';
import '../../utils/shop_clock.dart';
import '../../utils/shop_drawer.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart';
import '../day/widgets/diary_card.dart';
import '../day/widgets/open_money.dart';
import '../pos/widgets/pos_ui.dart';
import 'widgets/report_kit.dart';

/// One day of the shop: what it sold, every rupee in and out, whether the cash was
/// right, and the one line somebody wrote about it.
///
/// Nobody has to keep this diary. The bills write it, for old days too.
class DayBookScreen extends StatefulWidget {
  const DayBookScreen({super.key, this.tabs});

  /// The other ways to look into the Day book.
  final Widget? tabs;

  @override
  State<DayBookScreen> createState() => _DayBookScreenState();
}

class _DayBookScreenState extends State<DayBookScreen> {
  DateTime _today = ShopClock.today;
  late DateTime _date = _today;

  static DateTime _dayOf(DateTime d) => ShopClock.dayOf(d);

  /// The page that was left open on today shows the new day in the morning, and
  /// not yesterday under the name of today.
  void _newDay() {
    final now = ShopClock.today;
    if (now == _today || !mounted) return;
    setState(() {
      if (_date == _today) _date = now;
      _today = now;
    });
  }

  @override
  void dispose() {
    ShopClock.instance.removeListener(_newDay);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    ShopClock.instance.addListener(_newDay);
    // Opened straight from the menu, nothing else had loaded these, and the
    // day's rent was simply not in the book.
    loadDrawer(context);
  }

  bool get _isToday => _date == _today;

  /// Old days that were asked for: their paper, and their notes about cash.
  final Map<DateTime, (DayClosing?, List<DrawerMove>)?> _older = {};

  /// What there is about [day]. Asked for once when it is older than what is
  /// loaded.
  (DayClosing?, List<DrawerMove>) _about(ShopDayProvider? days, DateTime day) {
    if (days == null || !days.hasLoaded || days.knows(day)) {
      return (days?.closingOf(day), days?.notes ?? const []);
    }
    if (!_older.containsKey(day)) {
      _older[day] = null;
      days.olderDay(day).then((found) {
        if (mounted) setState(() => _older[day] = found);
      });
    }
    return _older[day] ?? (null, const []);
  }

  Future<void> _write(String before) async {
    final day = _date;
    final said = await askDayNote(context, before);
    if (said == null || !mounted) return;
    final days = context.read<ShopDayProvider>();
    final ok = await days.writeDayNote(day, said);
    if (!mounted) return;
    if (ok) {
      // An old day is not among those that are listened to.
      setState(() => _older.remove(day));
    } else {
      showErrorSnackBar(context, days.errorMessage ?? 'Could not save this.');
    }
  }

  void _shift(int days) {
    HapticFeedback.selectionClick();
    // By the calendar: adding 24 hours can land on the same day twice when the
    // clocks change.
    setState(() => _date = DateTime(_date.year, _date.month, _date.day + days));
  }

  Future<void> _pick() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: _today,
    );
    if (picked != null && mounted) setState(() => _date = _dayOf(picked));
  }

  Future<void> _file(DayBookReport report) async {
    String esc(String s) => '"${s.replaceAll('"', '""')}"';
    final text = StringBuffer()
      ..writeln('Time,What,Who,How,Money in,Money out,Only moved');
    for (final e in report.entries) {
      text.writeln(
        [
          esc(AppDates.time.format(e.timestamp)),
          esc(e.title),
          esc(e.subtitle),
          esc(DayBookService.accountLabel(e.account)),
          e.inflow.toStringAsFixed(2),
          e.outflow.toStringAsFixed(2),
          e.isMoved ? e.move.amount.abs().toStringAsFixed(2) : '',
        ].join(','),
      );
    }
    try {
      await file_helper.saveAndShareFile(
        'day_book_${AppDates.isoDay.format(report.date)}.csv',
        // The mark makes Excel read the names as they were written.
        [0xEF, 0xBB, 0xBF, ...utf8.encode(text.toString())],
      );
    } catch (_) {
      if (mounted) {
        showErrorSnackBar(context, 'Could not make the file. Try again.');
      }
    }
  }

  Future<void> _send(DayBookReport report, String symbol) async {
    final bills = context.read<BillingSettingsProvider>().settings.businessName;
    final shop = bills.trim().isNotEmpty
        ? bills.trim()
        : context.read<AuthProvider>().currentUser?.companyName ?? '';
    final message = DayBookService.message(report, shop: shop, symbol: symbol);
    final ok = await WhatsAppShare.shareText(phone: '', message: message);
    if (!ok && mounted) showErrorSnackBar(context, 'Could not open WhatsApp.');
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    featureName: 'Day book',
    child: ReportScope(builder: _page),
  );

  Widget _page(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final bills = watchShopBills(context);
    final slips = watchSlips(context);
    final days = context.watch<ShopDayProvider?>();
    final shifts = context.watch<RegisterSessionProvider>().sessions;
    final expenses = context.watch<ExpenseProvider>().expenses;
    final (paper, notes) = _about(days, _date);
    final report = DayBookService.build(
      date: _date,
      invoices: bills,
      expenses: expenses,
      sessions: shifts,
      notes: notes,
      slips: slips,
      closings: [?paper],
    );
    final diary = _diary(context, report, paper, bills, shifts, days, symbol);
    final left = report.netFlow;
    final accounts = [
      for (final a in report.accounts)
        if (a.inflow > 0 || a.outflow > 0) a,
    ];
    final desk = ReportPage.onDesk(context);
    final door = MoneyDoor.of(context);
    void open(int i, DayBookEntry entry) =>
        door.open(context, entry.move, id: '$i', expenses: expenses);
    final sums = TileGrid(
      minWidth: 104,
      tiles: [
        FigureTile(
          icon: Icons.south_west_rounded,
          label: 'In',
          value: reportMoney(symbol, report.totalInflow),
          color: AppTheme.success(context),
        ),
        FigureTile(
          icon: Icons.north_east_rounded,
          label: 'Out',
          value: reportMoney(symbol, report.totalOutflow),
          color: report.totalOutflow > 0 ? AppTheme.danger(context) : null,
        ),
        FigureTile(
          icon: Icons.account_balance_wallet_rounded,
          label: 'Left',
          value: reportMoney(symbol, left),
        ),
      ],
    );
    final paid = [
      if (missingMoney(context) case final words?) PosNotice(words),
      if (accounts.isNotEmpty)
        ReportCard(
          title: 'By how it was paid',
          child: Column(
            children: [
              for (final a in accounts) _Account(account: a, symbol: symbol),
            ],
          ),
        ),
    ];
    final empty = ReportCard(
      child: NothingHere(
        icon: Icons.menu_book_rounded,
        text: _isToday
            ? 'No money in or out yet today.\nPayments and expenses show '
                  'here by themselves.'
            : 'No money in or out on this day.',
        actionLabel: _isToday ? 'See yesterday' : 'Back to today',
        onAction: _isToday
            ? () => _shift(-1)
            : () => setState(() => _date = _today),
      ),
    );
    final page = ReportPage(
      title: 'Day book',
      showDays: false,
      maxWidth: desk ? ReportPage.widest : 860,
      side: [
        diary,
        ...paid,
        ?_movedCard(context, report, symbol),
        _calendar(context),
      ],
      table: desk
          ? (context, foot) =>
                _table(context, report, door, open, symbol, sums, empty, foot)
          : null,
      tools: widget.tabs == null
          ? null
          : Padding(
              padding: EdgeInsets.fromLTRB(
                Responsive.horizontalPadding(context),
                0,
                Responsive.horizontalPadding(context),
                10,
              ),
              child: widget.tabs,
            ),
      actions: [
        const HideAmountsButton(),
        if (report.entries.isNotEmpty) ...[
          IconButton(
            tooltip: 'Save as a file',
            icon: const Icon(Icons.download_rounded),
            onPressed: () => _file(report),
          ),
          IconButton(
            tooltip: 'Send on WhatsApp',
            icon: const Icon(Icons.ios_share_rounded, size: 21),
            onPressed: () => _send(report, symbol),
          ),
        ],
      ],
      children: [
        ?widget.tabs,
        _day(context),
        diary,
        sums,
        ?_movedCard(context, report, symbol),
        ...paid,
        if (report.entries.isEmpty)
          empty
        else
          ReportCard(
            title: report.entries.length == 1
                ? '1 entry'
                : '${report.entries.length} entries',
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Column(
              children: [
                for (final (i, e) in report.entries.indexed) ...[
                  if (i > 0)
                    Divider(height: 1, color: AppTheme.dividerC(context)),
                  _Entry(
                    entry: e,
                    symbol: symbol,
                    onTap: door.opens(e.move) ? () => open(i, e) : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
    if (desk) return page;
    // Turned like a page: to the right is the day before.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (drag) {
        final speed = drag.primaryVelocity ?? 0;
        if (speed > 250) _shift(-1);
        if (speed < -250 && !_isToday) _shift(1);
      },
      child: page,
    );
  }

  /// The day as a page of the diary, with what its bills say now.
  Widget _diary(
    BuildContext context,
    DayBookReport report,
    DayClosing? paper,
    List<InvoiceModel> bills,
    List<RegisterSessionModel> shifts,
    ShopDayProvider? days,
    String symbol,
  ) {
    final vis = FeatureVisibility.watch(context);
    final facts = DayFacts.of(
      _date,
      bills: bills,
      money: [for (final e in report.entries) e.move],
    );
    final next = DateTime(_date.year, _date.month, _date.day + 1);
    final before = DateTime(_date.year - 1, _date.month, _date.day);
    final lastYear = DayFacts.of(before, bills: bills, money: const []);
    final mayWrite =
        days != null && vis.has(AppPermissions.manageRegisterSessions);
    return DiaryCard(
      paper: (paper ?? DayClosing(day: _date)).withFacts(
        sold: facts.sold,
        bills: facts.bills,
        onCredit: facts.onCredit,
        creditPeople: facts.creditPeople,
        ways: facts.ways,
      ),
      symbol: symbol,
      isToday: _isToday,
      hide: HiddenAmounts.instance.value,
      shifts: [
        for (final s in shifts)
          if (s.isOpen
              ? _isToday
              : !(s.closedAt ?? s.openedAt).isBefore(_date) &&
                    (s.closedAt ?? s.openedAt).isBefore(next))
            s,
      ],
      lastYear: lastYear.sold,
      lastYearNote: lastYear.sold > .5
          ? _about(days, before).$1?.note ?? ''
          : '',
      onWrite: mayWrite ? () => _write(paper?.note ?? '') : null,
      onClose: _isToday && vis.allowsId('closeDay')
          ? () => Navigator.pushNamed(context, AppRoutes.closeDay)
          : null,
    );
  }

  /// What was carried home or to the bank. The shop has as much as before, so it
  /// is not in "Out".
  Widget? _movedCard(
    BuildContext context,
    DayBookReport report,
    String symbol,
  ) {
    final moved = report.moved;
    if (moved.isEmpty) return null;
    return ReportCard(
      title: 'Only moved',
      child: Column(
        children: [
          for (final MapEntry(key: what, value: sum) in moved.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      switch (what) {
                        MoneyFor.home => 'Taken home',
                        MoneyFor.bank => 'To the bank',
                        _ => 'Change put in the drawer',
                      },
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  Text(
                    exactMoney(symbol, sum),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The entries in columns, under what came in, went out and is left.
  Widget _table(
    BuildContext context,
    DayBookReport report,
    MoneyDoor door,
    void Function(int i, DayBookEntry entry) open,
    String symbol,
    Widget sums,
    Widget empty,
    Widget? foot,
  ) {
    final head = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [_day(context), sums],
    );
    if (report.entries.isEmpty) {
      final room = Responsive.horizontalPadding(context);
      return ListView(
        padding: EdgeInsets.fromLTRB(room, 4, room, 24),
        children: [head, const SizedBox(height: 12), empty, ?foot],
      );
    }
    final opens = report.entries.any((e) => door.opens(e.move));
    return Records<(int, DayBookEntry)>(
      records: [...report.entries.indexed],
      idOf: (r) => '${r.$1}',
      onOpen: opens ? (r) => open(r.$1, r.$2) : null,
      head: head,
      foot: foot,
      top: 4,
      card: (_, r) => ReportCard(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _Entry(entry: r.$2, symbol: symbol),
      ),
      columns: [
        RecordColumn(
          'What',
          flex: 3,
          by: (r) => r.$2.title.toLowerCase(),
          cell: (context, r) => NameCell(
            r.$2.title,
            line: [
              if (!Records.roomFor(context, 640))
                DayBookService.accountLabel(r.$2.account),
              r.$2.subtitle.trim(),
            ].where((w) => w.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'Time',
          width: 72,
          by: (r) => r.$2.timestamp,
          cell: (_, r) => TextCell(AppDates.time.format(r.$2.timestamp)),
        ),
        RecordColumn(
          'How',
          width: 92,
          from: 640,
          by: (r) => DayBookService.accountLabel(r.$2.account),
          cell: (context, r) {
            final name = paymentName(r.$2.account);
            return Row(
              spacing: 8,
              children: [
                Icon(
                  paymentIcon(name),
                  size: 18,
                  color: paymentColor(context, name),
                ),
                Expanded(
                  child: TextCell(DayBookService.accountLabel(r.$2.account)),
                ),
              ],
            );
          },
        ),
        RecordColumn(
          'In',
          width: 96,
          end: true,
          by: (r) => r.$2.inflow > 0 ? r.$2.inflow : null,
          cell: (context, r) => FigureCell(
            r.$2.inflow > 0 ? exactMoney(symbol, r.$2.inflow) : null,
            color: AppTheme.success(context),
          ),
        ),
        RecordColumn(
          'Out',
          width: 96,
          end: true,
          by: (r) => r.$2.outflow > 0 ? r.$2.outflow : null,
          cell: (context, r) => FigureCell(
            r.$2.outflow > 0 ? exactMoney(symbol, r.$2.outflow) : null,
            color: AppTheme.danger(context),
          ),
        ),
        // Only on a day when something was carried somewhere.
        if (report.moved.isNotEmpty)
          RecordColumn(
            'Moved',
            width: 96,
            end: true,
            from: 700,
            by: (r) => r.$2.isMoved ? r.$2.move.amount.abs() : null,
            cell: (context, r) => FigureCell(
              r.$2.isMoved ? exactMoney(symbol, r.$2.move.amount.abs()) : null,
              strong: false,
            ),
          ),
        if (opens)
          RecordColumn(
            '',
            width: 20,
            cell: (context, r) => !door.opens(r.$2.move)
                ? const SizedBox.shrink()
                : Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: AppTheme.textTer(context),
                  ),
          ),
      ],
    );
  }

  /// Any day with one click. On a phone it opens over the page.
  Widget _calendar(BuildContext context) => ReportCard(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Theme(
      data: Theme.of(context).copyWith(
        datePickerTheme: DatePickerTheme.of(context).copyWith(
          // The app's colour for today is the one of the chosen day's ground, so
          // today could not be read while it was chosen.
          todayForegroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Theme.of(context).colorScheme.onPrimary
                : AppTheme.primary(context),
          ),
        ),
      ),
      child: CalendarDatePicker(
        // It only looks at the day it is given once.
        key: ValueKey(_date),
        initialDate: _date,
        firstDate: DateTime(2020),
        lastDate: _today,
        onDateChanged: (day) => setState(() => _date = _dayOf(day)),
      ),
    ),
  );

  Widget _day(BuildContext context) => ReportCard(
    padding: const EdgeInsets.all(4),
    child: Row(
      children: [
        IconButton(
          tooltip: 'The day before',
          icon: const Icon(Icons.chevron_left_rounded, size: 28),
          onPressed: () => _shift(-1),
        ),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            onTap: _pick,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '${_isToday ? 'Today, ' : ''}'
                '${AppDates.of('EEE, d MMM yyyy').format(_date)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'The next day',
          icon: const Icon(Icons.chevron_right_rounded, size: 28),
          onPressed: _isToday ? null : () => _shift(1),
        ),
      ],
    ),
  );
}

class _Account extends StatelessWidget {
  const _Account({required this.account, required this.symbol});

  final AccountBalance account;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final name = DayBookService.accountLabel(account.account);
    Widget amount(String sign, double v, Color color) => Padding(
      padding: const EdgeInsets.only(left: 14),
      child: Text(
        '$sign ${exactMoney(symbol, v)}',
        textAlign: TextAlign.right,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          fontFeatures: AppTheme.tabular,
          color: color,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(
            paymentIcon(paymentName(account.account)),
            size: 18,
            color: paymentColor(context, paymentName(account.account)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
            ),
          ),
          if (account.inflow > 0)
            amount('+', account.inflow, AppTheme.success(context)),
          if (account.outflow > 0)
            amount('−', account.outflow, AppTheme.danger(context)),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.symbol, this.onTap});

  final DayBookEntry entry;
  final String symbol;

  /// Opens the bill that was paid.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isIn = entry.move.amount > 0;
    final color = entry.isMoved
        ? AppTheme.textSec(context)
        : isIn
        ? AppTheme.success(context)
        : AppTheme.danger(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(
            entry.isMoved
                ? Icons.swap_horiz_rounded
                : isIn
                ? Icons.south_west_rounded
                : Icons.north_east_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  [
                    AppDates.time.format(entry.timestamp),
                    DayBookService.accountLabel(entry.account),
                    if (entry.subtitle.trim().isNotEmpty) entry.subtitle.trim(),
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '${entry.isMoved
                ? ''
                : isIn
                ? '+ '
                : '− '}'
            '${exactMoney(symbol, entry.move.amount.abs())}',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTheme.tabular,
              color: color,
            ),
          ),
        ],
      ),
    );
    return onTap == null ? row : InkWell(onTap: onTap, child: row);
  }
}
