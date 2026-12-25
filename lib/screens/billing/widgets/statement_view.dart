import 'package:flutter/material.dart';

import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/invoice_model.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/desk/record_pane.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/page_scaffold.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import 'desk_tools.dart';
import 'row_amount.dart';

/// Somebody a statement can be made for, and how much is still to be paid of
/// all their bills.
typedef StatementParty = ({String id, String name, String phone, double owes});

/// The page of a statement: whose it is, for which days, what is left to pay
/// and the bills behind it.
///
/// A customer's and a supplier's look the same. What each adds up, and which
/// bills belong to it, stays with its own screen.
class StatementView extends StatelessWidget {
  const StatementView({
    super.key,
    required this.title,
    required this.partyName,
    required this.icon,
    required this.askTitle,
    required this.askText,
    required this.askButton,
    required this.onChoose,
    required this.from,
    required this.to,
    required this.onFrom,
    required this.onTo,
    required this.symbol,
    required this.leftToPay,
    required this.sums,
    required this.invoices,
    required this.makingPdf,
    required this.onMakePdf,
    this.people = const [],
    this.chosenId,
    this.onPick,
    this.leftOf = _outstanding,
  });

  static double _outstanding(InvoiceModel invoice) => invoice.outstanding;

  final String title;

  /// Empty until somebody is chosen. Then the page asks for whom it should be.
  final String partyName;
  final IconData icon;
  final String askTitle;
  final String askText;
  final String askButton;

  /// Null when there is nobody to choose from.
  final VoidCallback? onChoose;

  final DateTime from;
  final DateTime to;
  final ValueChanged<DateTime> onFrom;
  final ValueChanged<DateTime> onTo;

  final String symbol;
  final double leftToPay;

  /// What leads to [leftToPay], in the order it is worked out.
  final List<(String, double)> sums;
  final List<InvoiceModel> invoices;
  final bool makingPdf;
  final VoidCallback onMakePdf;

  /// Everybody to choose from. On a computer they stand beside the statement, so
  /// that at the end of the month one goes from one to the next.
  final List<StatementParty> people;
  final String? chosenId;
  final ValueChanged<String>? onPick;

  /// What is left of one bill. Together they are [leftToPay].
  final double Function(InvoiceModel invoice) leftOf;

  /// Beside the people a page narrower than this has no room for the bills.
  static const double _peopleFrom = 900;

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final asking = partyName.isEmpty;
    final desk = Desk.of(context);
    return PageScaffold(
      appBar: AppBar(title: Text(title)),
      body: desk
          ? _buildDesk(context, asking)
          : asking
          ? EmptyStateWidget(
              icon: icon,
              title: askTitle,
              subtitle: askText,
              buttonText: askButton,
              onButtonPressed: onChoose,
            )
          : Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.formMaxWidth(context),
                ),
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 12),
                      sliver: SliverList.list(
                        children: [
                          _buildWho(context),
                          const SizedBox(height: 12),
                          _buildSums(context),
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 96),
                      sliver: invoices.isEmpty
                          ? const SliverToBoxAdapter(
                              child: EmptyStateWidget(
                                icon: Icons.receipt_long_rounded,
                                title: 'No bills in these days',
                                subtitle: 'Choose an earlier date above.',
                              ),
                            )
                          : _buildBills(context),
                    ),
                  ],
                ),
              ),
            ),
      floatingActionButton: !asking && invoices.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: makingPdf ? null : onMakePdf,
              icon: makingPdf
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.toyInk,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_rounded),
              label: const Text('Make PDF'),
            )
          : null,
    );
  }

  Widget _buildDesk(BuildContext context, bool asking) {
    final beside =
        people.isNotEmpty &&
        onPick != null &&
        MediaQuery.sizeOf(context).width >= _peopleFrom;
    final side = Responsive.horizontalPadding(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: Responsive.contentMaxWidth(context),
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
                    chosenId: chosenId,
                    symbol: symbol,
                    onPick: onPick!,
                  ),
                ),
              ),
            Expanded(
              child: asking
                  ? EmptyStateWidget(
                      icon: icon,
                      title: askTitle,
                      subtitle: askText,
                      buttonText: beside ? null : askButton,
                      onButtonPressed: beside ? null : onChoose,
                    )
                  : _buildStatement(context, beside: beside),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatement(BuildContext context, {required bool beside}) {
    // The oldest bill is first, so each line says what was left up to then.
    final balance = <String, double>{};
    var sum = 0.0;
    for (final invoice in invoices) {
      balance[invoice.id] = sum += leftOf(invoice);
    }
    final side = Responsive.horizontalPadding(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, 4, side, 8),
          child: Row(
            children: [
              LetterBlock(partyName, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  partyName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (!beside)
                TextButton(onPressed: onChoose, child: const Text('Change')),
              const SizedBox(width: 12),
              _dayChoice(context),
            ],
          ),
        ),
        Expanded(
          child: Records<InvoiceModel>(
            records: invoices,
            idOf: (i) => i.id,
            onOpen: (i) => _open(context, i),
            top: 4,
            head: DeskSums([
              DeskSum(
                'Left to pay',
                Money.withSymbol(symbol, leftToPay),
                color: leftToPay > 0
                    ? AppTheme.danger(context)
                    : AppTheme.success(context),
              ),
              for (final (label, amount) in sums)
                DeskSum(label, Money.withSymbol(symbol, amount)),
            ]),
            foot: invoices.isEmpty
                ? const EmptyStateWidget(
                    icon: Icons.receipt_long_rounded,
                    title: 'No bills in these days',
                    subtitle: 'Choose an earlier date above.',
                  )
                : null,
            card: (context, i) => GlassPanel(
              useContentVariant: true,
              child: _BillRow(invoice: i, symbol: symbol, last: true),
            ),
            columns: _columns(balance),
          ),
        ),
      ],
    );
  }

  static void _open(BuildContext context, InvoiceModel invoice) => openRecord(
    context,
    AppRoutes.invoiceDetail,
    arguments: invoice.id,
    id: invoice.id,
  );

  List<RecordColumn<InvoiceModel>> _columns(Map<String, double> balance) => [
    RecordColumn(
      'Bill',
      flex: 3,
      by: (i) => i.invoiceNumber,
      cell: (context, i) => NameCell(
        i.invoiceNumber,
        line: [
          if (i.isCreditNote) i.typeLabel,
          for (final item in i.items) item.productName,
        ].join(', '),
      ),
    ),
    RecordColumn(
      'Date',
      width: 100,
      by: (i) => i.invoiceDate,
      cell: (_, i) => TextCell(AppDates.day.format(i.invoiceDate)),
    ),
    RecordColumn(
      'State',
      width: 112,
      from: 780,
      by: (i) => i.statusLabel,
      cell: (context, i) {
        final late = i.isCreditNote ? 0 : i.overdueDays;
        final left = leftOf(i) > 0;
        return StatusBadge(
          late == 1
              ? '1 day late'
              : late > 0
              ? '$late days late'
              : i.statusLabel,
          color: late > 0
              ? AppTheme.danger(context)
              : i.isCreditNote || i.isDraft
              ? AppTheme.textSec(context)
              : left
              ? AppTheme.warning(context)
              : AppTheme.success(context),
        );
      },
    ),
    RecordColumn(
      'Billed',
      width: 108,
      end: true,
      by: (i) => i.isCreditNote ? null : i.grandTotal,
      cell: (_, i) => FigureCell(
        i.isCreditNote ? null : Money.withSymbol(symbol, i.grandTotal),
      ),
    ),
    RecordColumn(
      'Paid',
      width: 108,
      end: true,
      from: 660,
      by: (i) => i.isCreditNote ? null : i.amountPaid,
      cell: (_, i) => FigureCell(
        i.isCreditNote || i.amountPaid <= 0
            ? null
            : Money.withSymbol(symbol, i.amountPaid),
        strong: false,
      ),
    ),
    // Billed less paid is not what is left when some of it was credited.
    if (invoices.any((i) => i.creditedAmount > 0))
      RecordColumn(
        'Credited',
        width: 100,
        end: true,
        from: 980,
        by: (i) => i.creditedAmount,
        cell: (_, i) => FigureCell(
          i.creditedAmount > 0
              ? Money.withSymbol(symbol, i.creditedAmount)
              : null,
          strong: false,
        ),
      ),
    RecordColumn(
      'Left',
      width: 108,
      end: true,
      from: 860,
      by: leftOf,
      cell: (context, i) => FigureCell(
        leftOf(i) > 0 ? Money.withSymbol(symbol, leftOf(i)) : null,
        color: AppTheme.danger(context),
      ),
    ),
    RecordColumn(
      'Balance',
      width: 112,
      end: true,
      cell: (_, i) => FigureCell(Money.withSymbol(symbol, balance[i.id] ?? 0)),
    ),
  ];

  /// The usual times by their name, and any two days.
  Widget _dayChoice(BuildContext context) {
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
    ];
    bool chosen((String, DateTime, DateTime) choice) =>
        choice.$2 == from && choice.$3 == to;
    return PopupMenuButton<int>(
      tooltip: 'Which days',
      onSelected: (i) async {
        if (i < choices.length) {
          onFrom(choices[i].$2);
          onTo(choices[i].$3);
          return;
        }
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2020),
          lastDate: DateTime.now(),
          initialDateRange: from.isAfter(to)
              ? null
              : DateTimeRange(start: from, end: to),
        );
        if (picked == null || !context.mounted) return;
        onFrom(picked.start);
        onTo(picked.end);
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
        '${AppDates.shortDay.format(from)} to ${AppDates.day.format(to)}',
        icon: Icons.date_range_rounded,
      ),
    );
  }

  Widget _buildWho(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
    child: Column(
      children: [
        Row(
          children: [
            LetterBlock(partyName),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                partyName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(onPressed: onChoose, child: const Text('Change')),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(child: _dateButton(context, 'From', from, onFrom)),
            const SizedBox(width: 10),
            Expanded(child: _dateButton(context, 'To', to, onTo)),
          ],
        ),
      ],
    ),
  );

  Widget _dateButton(
    BuildContext context,
    String label,
    DateTime date,
    ValueChanged<DateTime> onPicked,
  ) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10),
    ),
    onPressed: () async {
      final picked = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2020),
        lastDate: DateTime.now(),
      );
      if (picked != null && context.mounted) onPicked(picked);
    },
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text('$label ${AppDates.day.format(date)}'),
    ),
  );

  Widget _buildSums(BuildContext context) {
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Left to pay',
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
            Money.withSymbol(symbol, leftToPay),
            style: AppTheme.display(
              30,
              color: leftToPay > 0
                  ? AppTheme.danger(context)
                  : AppTheme.textPri(context),
            ),
          ),
        ),
      ],
    );
    final how = Column(
      children: [
        for (final (label, amount) in sums)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                RowAmount(
                  Money.withSymbol(symbol, amount),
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
          ),
      ],
    );
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
      child: Responsive.isMobile(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                left,
                Divider(height: 21, color: AppTheme.dividerC(context)),
                how,
              ],
            )
          : Row(
              children: [
                Expanded(child: left),
                const SizedBox(width: 32),
                Expanded(child: how),
              ],
            ),
    );
  }

  /// One panel, whose rows are built as they are scrolled to: a year of bills
  /// can be hundreds.
  Widget _buildBills(BuildContext context) => DecoratedSliver(
    decoration: BoxDecoration(
      color: AppTheme.glassContent(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      border: Border.all(color: AppTheme.glassBorderCont(context)),
      boxShadow: AppTheme.shadowFor(context),
    ),
    sliver: SliverList.separated(
      itemCount: invoices.length + 1,
      separatorBuilder: (context, i) => i == 0
          ? const SizedBox.shrink()
          : Divider(
              height: 1,
              indent: 16,
              endIndent: 16,
              color: AppTheme.dividerC(context),
            ),
      itemBuilder: (context, i) => i == 0
          ? Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
              child: Text(
                invoices.length == 1 ? '1 bill' : '${invoices.length} bills',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            )
          : _BillRow(
              invoice: invoices[i - 1],
              symbol: symbol,
              last: i == invoices.length,
            ),
    ),
  );
}

/// Everybody beside the statement on a computer: who still has to pay comes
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
              if (party.owes > 0) ...[
                const SizedBox(width: 8),
                Text(
                  Money.withSymbol(widget.symbol, party.owes, decimals: 0),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.danger(context),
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

class _BillRow extends StatelessWidget {
  const _BillRow({
    required this.invoice,
    required this.symbol,
    required this.last,
  });

  final InvoiceModel invoice;
  final String symbol;

  /// At the round foot of the panel.
  final bool last;

  @override
  Widget build(BuildContext context) {
    final due = invoice.amountDue;
    // How much of it is paid stands on the right. Only a state that says
    // something else is worth a word beside the date.
    final state = switch (invoice.status) {
      InvoiceStatus.paid ||
      InvoiceStatus.sent ||
      InvoiceStatus.partiallyPaid => null,
      _ => invoice.statusLabel,
    };
    // A Material of its own: on the page's the ripple would be under the panel.
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: last
            ? const BorderRadius.vertical(
                bottom: Radius.circular(AppTheme.radiusLG),
              )
            : null,
        onTap: () => StatementView._open(context, invoice),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invoice.invoiceNumber,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        AppDates.day.format(invoice.invoiceDate),
                        ?state,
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
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  RowAmount(
                    Money.withSymbol(symbol, invoice.grandTotal),
                    share: .42,
                    style: AppTheme.display(
                      15,
                      weight: FontWeight.w700,
                      height: 1.25,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(height: 1),
                  RowAmount(
                    invoice.isCreditNote
                        ? invoice.typeLabel
                        : due > 0
                        ? 'Due ${Money.withSymbol(symbol, due)}'
                        : 'Paid',
                    share: .42,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: invoice.isCreditNote
                          ? AppTheme.textSec(context)
                          : due > 0
                          ? AppTheme.danger(context)
                          : AppTheme.success(context),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
