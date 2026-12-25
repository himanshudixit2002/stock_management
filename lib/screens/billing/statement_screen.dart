import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/responsive.dart';
import '../../utils/statement_days.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/khata/khata_paper.dart';
import '../../widgets/khata/khata_sheets.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart';
import '../../widgets/searchable_picker.dart';
import 'widgets/desk_tools.dart';
import 'widgets/row_amount.dart';

/// Somebody a statement can be made for, and how much is left between us.
typedef StatementParty = ({String id, String name, String phone, double owes});

/// The khata of somebody from one day to another, to read and to print for an
/// accountant. The same for a customer and for a supplier.
class StatementScreen extends StatefulWidget {
  const StatementScreen({super.key, required this.side, this.partyId});

  final KhataSide side;

  /// Whose, when it is known already.
  final String? partyId;

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  late String? _chosen = widget.partyId;
  DateTime _from = DateTime.now().subtract(const Duration(days: 30));
  DateTime _to = DateTime.now();
  bool _printing = false;

  /// Null is the last page of these days.
  int? _page;

  /// In a window at least so wide the people stand beside the statement.
  static const double _peopleFrom = 900;

  bool get _customer => widget.side == KhataSide.customer;
  String get _title => _customer ? 'Customer Statement' : 'Supplier Statement';

  void _choose(String id) => setState(() {
    _chosen = id;
    _page = null;
  });

  void _days(DateTime from, DateTime to) => setState(() {
    _from = from;
    _to = to;
    _page = null;
  });

  Future<void> _pick(List<StatementParty> people) async {
    final value = await showSearchablePicker(
      context: context,
      items: [
        for (final p in people)
          PickerItem(
            value: p.id,
            label: p.name,
            subtitle: p.phone,
            leading: LetterBlock(p.name, size: 36),
          ),
      ],
      selectedValue: _chosen,
      title: _customer ? 'For which customer?' : 'For which supplier?',
    );
    if (value != null && mounted) _choose(value);
  }

  Future<void> _print(String name, StatementDays days) async {
    setState(() => _printing = true);
    try {
      final paper = await BillingPdfService().generateStatement(
        side: widget.side,
        name: name,
        days: days,
        from: _from,
        to: _to,
        bs: context.read<BillingSettingsProvider>().settings,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => Uint8List.fromList(paper.bytes),
      );
    } catch (_) {
      if (mounted) showErrorSnackBar(context, 'Could not make the PDF.');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  void _openLine(KhataLine line) {
    if (line.receipt case final slip?) {
      showSlip(context, slip);
    } else if (line.bill case final bill? when !bill.hasTemporaryNumber) {
      openRecord(
        context,
        AppRoutes.invoiceDetail,
        arguments: bill.id,
        id: bill.id,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!KhataRights.of(context).seeSide(widget.side)) {
      return PageScaffold(
        appBar: AppBar(title: Text(_title)),
        body: EmptyStateWidget(
          icon: Icons.lock_rounded,
          title: 'You may not see this',
          subtitle: '${askOwner(context)} to let you see it.',
        ),
      );
    }
    final book = oweBook(context, side: widget.side);
    final people = <StatementParty>[
      if (_customer)
        for (final c in context.watch<CustomerProvider>().customers)
          if (c.isActive || book.of(c.id).abs() >= 0.005 || c.id == _chosen)
            (id: c.id, name: c.name, phone: c.phone, owes: book.of(c.id)),
      if (!_customer)
        for (final v in context.watch<VendorProvider>().vendors)
          if (v.isActive || book.of(v.id).abs() >= 0.005 || v.id == _chosen)
            (id: v.id, name: v.name, phone: v.phone, owes: book.of(v.id)),
    ];
    final who = people.where((p) => p.id == _chosen).firstOrNull;
    final desk = Desk.of(context);
    final beside =
        desk &&
        people.isNotEmpty &&
        MediaQuery.sizeOf(context).width >= _peopleFrom;
    final view = who == null
        ? null
        : khataView(context, who.id, side: widget.side);
    final days = StatementDays.of(
      view?.lines ?? const [],
      from: _from,
      to: _to,
    );
    final side = Responsive.horizontalPadding(context);

    final ask = EmptyStateWidget(
      icon: _customer ? Icons.people_alt_rounded : Icons.store_rounded,
      title: people.isEmpty
          ? (_customer ? 'No customers yet' : 'No suppliers yet')
          : (_customer ? 'For which customer?' : 'For which supplier?'),
      subtitle: people.isEmpty
          ? (_customer
                ? 'Add a customer first. Then you can make their statement here.'
                : 'Add a supplier first. Then you can make their statement '
                      'here.')
          : 'You see their khata of the days you choose, and can print it.',
      buttonText: people.isEmpty || beside
          ? null
          : (_customer ? 'Choose customer' : 'Choose supplier'),
      onButtonPressed: people.isEmpty || beside ? null : () => _pick(people),
    );

    Widget statement() => ListView(
      padding: EdgeInsets.fromLTRB(side, desk ? 4 : 12, side, 96),
      children: [
        _who(context, who!, people, beside: beside),
        const SizedBox(height: 12),
        if (days.lines.isEmpty && days.before == 0)
          const EmptyStateWidget(
            icon: Icons.receipt_long_rounded,
            title: 'Nothing in these days',
            subtitle: 'Choose an earlier date above.',
          )
        else ...[
          _paper(context, days, view!.khata),
          const SizedBox(height: 12),
          _sums(context, days),
        ],
      ],
    );

    return PageScaffold(
      appBar: AppBar(title: Text(_title)),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: desk
                ? Responsive.contentMaxWidth(context)
                : Responsive.formMaxWidth(context),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (beside)
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 4, 0, 24),
                  child: SizedBox(
                    width: 280,
                    child: _People(
                      people: people,
                      chosenId: _chosen,
                      symbol: Money.symbolOf(context),
                      onPick: _choose,
                    ),
                  ),
                ),
              Expanded(child: who == null ? ask : statement()),
            ],
          ),
        ),
      ),
      floatingActionButton: who == null || days.lines.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _printing ? null : () => _print(who.name, days),
              icon: _printing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.toyInk,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded),
              label: const Text('Make PDF'),
            ),
    );
  }

  Widget _paper(BuildContext context, StatementDays days, KhataModel? khata) {
    // A year can be hundreds of lines. They are turned, as in the khata.
    final pages = khataPages(
      days.lines,
      perPage: Desk.of(context) ? 24 : 16,
      before: days.before,
    );
    final number = (_page ?? pages.length).clamp(1, pages.length);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: KhataBook(
          child: KhataPaper(
            page: pages[number - 1],
            words: KhataWords(widget.side, Money.symbolOf(context)),
            khata: khata,
            number: number,
            pages: pages.length,
            leastRows: 4,
            onLine: _openLine,
            onTurn: (by) => setState(() => _page = number + by),
          ),
        ),
      ),
    );
  }

  Widget _who(
    BuildContext context,
    StatementParty who,
    List<StatementParty> people, {
    required bool beside,
  }) {
    final name = Row(
      children: [
        LetterBlock(who.name, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            who.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (!beside)
          TextButton(
            onPressed: () => _pick(people),
            child: const Text('Change'),
          ),
        if (Desk.of(context)) _DayChoice(_from, _to, _days),
      ],
    );
    if (Desk.of(context)) return name;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          name,
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _DayChoice(_from, _to, _days),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sums(BuildContext context, StatementDays days) {
    final words = KhataWords(widget.side, Money.symbolOf(context));
    Widget row(String label, String amount) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          ),
          const SizedBox(width: 12),
          RowAmount(
            amount,
            share: .55,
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
    // With big letters and a big sum the amount goes under its words.
    final last = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      children: [
        Text(
          words.balanceLabel(days.left),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            words.money(days.left.abs()),
            style: AppTheme.display(20, color: AppTheme.textPri(context)),
          ),
        ),
      ],
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Without it the sum looks like an arithmetic error.
              if (days.before != 0)
                row('From before', words.money(days.before)),
              row(words.gave, words.money(days.gave)),
              row(words.got, words.money(days.got)),
              Divider(height: 14, color: AppTheme.dividerC(context)),
              last,
            ],
          ),
        ),
      ),
    );
  }
}

/// The usual times by their name, and any two days.
class _DayChoice extends StatelessWidget {
  const _DayChoice(this.from, this.to, this.onDays);

  final DateTime from;
  final DateTime to;
  final void Function(DateTime from, DateTime to) onDays;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final choices = <(String, DateTime, DateTime)>[
      ('This month', DateTime(now.year, now.month), today),
      (
        'Last month',
        DateTime(now.year, now.month - 1),
        DateTime(now.year, now.month, 0),
      ),
      ('Last 3 months', DateTime(now.year, now.month - 3, now.day), today),
      (
        'Since 1 April',
        DateTime(now.month < 4 ? now.year - 1 : now.year, 4),
        today,
      ),
      ('From the beginning', DateTime(2000), today),
    ];
    bool chosen((String, DateTime, DateTime) choice) =>
        choice.$2 == from && choice.$3 == to;
    return PopupMenuButton<int>(
      tooltip: 'Which days',
      onSelected: (i) async {
        if (i < choices.length) {
          onDays(choices[i].$2, choices[i].$3);
          return;
        }
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2000),
          lastDate: DateTime.now(),
          initialDateRange: DateTimeRange(start: from, end: to),
        );
        if (picked == null || !context.mounted) return;
        onDays(picked.start, picked.end);
      },
      itemBuilder: (_) => [
        for (final (i, choice) in choices.indexed)
          CheckedPopupMenuItem(
            value: i,
            checked: chosen(choice),
            child: Text(choice.$1),
          ),
        CheckedPopupMenuItem(
          value: choices.length,
          checked: !choices.any(chosen),
          child: const Text('Choose the days'),
        ),
      ],
      child: MenuChoice(
        chosen(choices.last)
            ? choices.last.$1
            : '${AppDates.shortDay.format(from)} to ${AppDates.day.format(to)}',
        icon: Icons.date_range_rounded,
      ),
    );
  }
}

/// Everybody beside the statement on a computer: with whom something is open comes
/// first, the biggest amount on top.
class _People extends StatefulWidget {
  const _People({
    required this.people,
    required this.chosenId,
    required this.symbol,
    required this.onPick,
  });

  final List<StatementParty> people;
  final String? chosenId;
  final String symbol;
  final ValueChanged<String> onPick;

  @override
  State<_People> createState() => _PeopleState();
}

class _PeopleState extends State<_People> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final shown =
        [
          for (final p in widget.people)
            if (_search.isEmpty || deskFinds(_search, [p.name, p.phone])) p,
        ]..sort((a, b) {
          final byAmount = b.owes.compareTo(a.owes);
          return byAmount != 0
              ? byAmount
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskSearch(
          hint: 'Search name or phone',
          onChanged: (words) => setState(() => _search = words),
        ),
        const SizedBox(height: 10),
        Flexible(
          child: GlassPanel(
            useContentVariant: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Nobody found',
                        style: TextStyle(color: AppTheme.textSec(context)),
                      ),
                    )
                  : ListView.builder(
                      primary: false,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: shown.length,
                      itemBuilder: (context, i) => _row(context, shown[i]),
                    ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, StatementParty party) {
    final chosen = party.id == widget.chosenId;
    return Material(
      color: chosen ? AppTheme.primaryTint(context) : Colors.transparent,
      child: InkWell(
        hoverColor: AppTheme.hoverTint(context),
        onTap: () => widget.onPick(party.id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              LetterBlock(party.name, size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  party.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
              if (party.owes.abs() >= 0.005) ...[
                const SizedBox(width: 8),
                Text(
                  Money.short(widget.symbol, party.owes),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: party.owes > 0
                        ? AppTheme.danger(context)
                        : AppTheme.success(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
