import 'package:flutter/material.dart';

import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/invoice_model.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/empty_state_widget.dart';
import '../../../widgets/glass_panel.dart';
import 'row_amount.dart';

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
  });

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

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final asking = partyName.isEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: asking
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
        onTap: () => Navigator.pushNamed(
          context,
          AppRoutes.invoiceDetail,
          arguments: invoice.id,
        ),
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
