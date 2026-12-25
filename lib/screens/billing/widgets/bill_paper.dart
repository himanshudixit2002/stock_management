import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/invoice_model.dart';
import '../../../models/khata_model.dart' show MoneyWay;
import '../../../utils/bill_words.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/gst_helpers.dart';
import '../../../utils/sale_refund.dart';
import '../../../widgets/khata/khata_paper.dart' show KhataPaint;
import 'bill_leaf.dart';

/// A whole bill as it lies on the counter: who, how much, the stamp that says
/// whether it is paid, the goods, and below them what became of it since.
class BillPaper extends StatelessWidget {
  const BillPaper({
    super.key,
    required this.bill,
    required this.settings,
    this.notes = const [],
    this.onOpenNote,
    this.onParty,
    this.billMade = false,
    this.stamp,
    this.until,
    this.gaveBack,
  });

  final InvoiceModel bill;
  final BillingSettings settings;

  /// What came back of it, the newest first.
  final List<InvoiceModel> notes;
  final ValueChanged<InvoiceModel>? onOpenNote;

  /// Opens the customer, or the supplier.
  final VoidCallback? onParty;

  /// A delivery slip or a bill before the sale has become a bill.
  final bool billMade;

  /// In place of the one about money: how a quotation stands.
  final PaidStamp? stamp;

  /// The last day of the prices, under the day of the paper.
  final DateTime? until;

  /// How a supplier gave the money on a note for goods that went back. Empty when it
  /// stays with them for their next bill, null as long as nobody can say.
  final String? Function(InvoiceModel note)? gaveBack;

  String get _symbol => Money.symbolOrFallback(settings.currencySymbol);
  String _money(double value) => Money.withSymbol(_symbol, value);

  /// Nobody pays a delivery slip, and some shops write no payments down at all.
  bool get _tracksMoney =>
      settings.enablePaymentTracking && (bill.isSales || bill.isPurchase);

  @override
  Widget build(BuildContext context) {
    final went = bill.isPurchase ? 'went' : 'came';
    final returned = notes.isNotEmpty
        ? refundableLines(bill, notes)
        : const <RefundableLine>[];
    return BillLeaf(
      torn: true,
      children: [
        _head(context),
        const LeafRule(strong: true),
        _figure(),
        const LeafRule(strong: true),
        for (final (i, item) in bill.items.indexed) ...[
          if (i > 0) const LeafRule(),
          LeafRow(
            name: item.productName,
            line: _lineOf(item),
            amount: _money(bill.amountOf(item)),
            under: switch (returned.elementAtOrNull(i)?.returned ?? 0) {
              0 => null,
              final back => Text(
                back == item.quantity
                    ? 'All of it $went back'
                    : '$back ${item.unit} $went back',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: KhataPaint.cross,
                ),
              ),
            },
          ),
        ],
        const LeafRule(strong: true),
        const SizedBox(height: 4),
        ..._sums(),
        ..._since(context),
        ..._foot(),
        const SizedBox(height: 4),
      ],
    );
  }

  // --- Who, and the stamp --------------------------------------------------------

  Widget _head(BuildContext context) {
    final gstin = bill.partyGstin.trim();
    final facts = [
      if (!bill.isVendorSide && bill.customerPhone.isNotEmpty)
        bill.customerPhone,
      if (!bill.isVendorSide && bill.customerAddress.trim().isNotEmpty)
        bill.customerAddress.trim(),
      if (gstin.isNotEmpty) 'GST number $gstin',
      if (gstin.isNotEmpty && bill.placeOfSupply.isNotEmpty)
        GstHelpers.stateLabel(bill.placeOfSupply),
      if (bill.supplierBillNumber.isNotEmpty)
        'Their number ${bill.supplierBillNumber}',
    ];
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  billNameOf(bill),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(
                    20,
                    color: KhataPaint.pen,
                    height: 1.2,
                  ),
                ),
                for (final fact in facts)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      fact,
                      style: const TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        color: KhataPaint.quiet,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 132),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (bill.invoiceNumber.isNotEmpty)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      bill.invoiceNumber,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: KhataPaint.ink,
                      ),
                    ),
                  ),
                Text(
                  AppDates.day.format(bill.invoiceDate),
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: KhataPaint.quiet,
                  ),
                ),
                if (until case final until?)
                  Text(
                    'until ${AppDates.shortDay.format(until)}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 13.5,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                      color: KhataPaint.ink,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return onParty == null
        ? head
        : Semantics(
            button: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: onParty, child: head),
            ),
          );
  }

  /// What it comes to, and the stamp beside it: the two things one looks for.
  Widget _figure() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 14, 10),
    child: Row(
      children: [
        Expanded(
          flex: 6,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              _money(bill.grandTotal),
              style: AppTheme.display(
                32,
                color: bill.isCancelled ? KhataPaint.quiet : KhataPaint.pen,
              ),
            ),
          ),
        ),
        if (stamp ?? _stamp case final stamp?) ...[
          const SizedBox(width: 10),
          Flexible(
            flex: 5,
            child: Align(
              alignment: Alignment.centerRight,
              child: FittedBox(fit: BoxFit.scaleDown, child: stamp),
            ),
          ),
        ],
      ],
    ),
  );

  PaidStamp? get _stamp {
    const quiet = KhataPaint.stamp;
    if (bill.isDraft) {
      return const PaidStamp(words: 'NOT FINISHED', isPaid: false, ink: quiet);
    }
    if (bill.isCancelled) {
      return const PaidStamp(words: 'CANCELLED', isPaid: false);
    }
    if (bill.isCreditNote || bill.isDebitNote) {
      final paid = bill.payments.firstOrNull;
      return PaidStamp(
        words: bill.isDebitNote
            ? 'WENT BACK'
            : bill.stockDeducted ||
                  bill.items.any((item) => item.productId.isNotEmpty)
            ? 'CAME BACK'
            : 'MONEY OFF',
        line: switch (paid?.method) {
          null => 'off the bill',
          MoneyWay.advance when bill.isCreditNote => 'kept for them',
          _ when bill.isCreditNote => 'paid out ${paidByWords(bill)}',
          _ => switch (gaveBack?.call(bill)) {
            null => '',
            '' => 'stays with them',
            final way => 'paid ${wayWords(way)}',
          },
        },
        isPaid: false,
        ink: quiet,
      );
    }
    if (bill.isNonTaxDocument) {
      return billMade
          ? const PaidStamp(words: 'BILL MADE', isPaid: true)
          : null;
    }
    if (!_tracksMoney) return null;
    return switch (billStateOf(bill)) {
      BillState.paid => PaidStamp(
        words: 'PAID',
        line: paidByWords(bill),
        isPaid: true,
      ),
      final state => PaidStamp(
        words: bill.outstanding < bill.grandTotal - 0.01
            ? '${Money.short(_symbol, bill.outstanding)} LEFT'
            : 'NOT PAID',
        line: state == BillState.late
            ? bill.ageWords()
            : bill.hasPayDay
            ? 'by ${AppDates.shortDay.format(bill.dueDate)}'
            : '',
        isPaid: false,
      ),
    };
  }

  // --- The goods -------------------------------------------------------------------

  /// 18, not 18.0.
  static String _rate(double rate) =>
      rate == rate.roundToDouble() ? '${rate.round()}' : '$rate';

  String _lineOf(InvoiceItem item) => [
    '${item.quantity} ${item.unit} at ${_money(item.unitPrice)}',
    if (item.discountPercent > 0) '${item.discountLabel} off',
    if (item.taxRate > 0 && bill.taxEnabled && bill.totalTax > 0)
      '${_rate(item.taxRate)}% ${bill.taxLabel}'
          '${bill.taxInclusive ? ' in it' : ''}',
  ].join(', ');

  /// From the prices of the goods to the total.
  List<Widget> _sums() {
    final lines = bill.totalDiscount - bill.invoiceDiscount;
    return [
      if (bill.totalDiscount > 0 || bill.totalTax > 0)
        LeafSum(label: 'Goods', amount: _money(bill.subtotal)),
      if (bill.invoiceDiscount > 0 && lines > 0.005) ...[
        LeafSum(label: 'Off on the goods', amount: '- ${_money(lines)}'),
        LeafSum(
          label: 'Off on the bill',
          amount: '- ${_money(bill.invoiceDiscount)}',
        ),
      ] else if (bill.totalDiscount > 0)
        LeafSum(label: 'Off', amount: '- ${_money(bill.totalDiscount)}'),
      if (bill.totalTax > 0)
        for (final (label, amount) in [
          if (bill.igstTotal > 0)
            ('IGST', bill.igstTotal)
          else if (bill.cgstTotal > 0 || bill.sgstTotal > 0) ...[
            ('CGST', bill.cgstTotal),
            ('SGST', bill.sgstTotal),
          ] else
            (bill.taxLabel, bill.totalTax),
        ])
          LeafSum(
            label: bill.taxInclusive ? '$label in it' : label,
            amount: _money(amount),
          ),
      if (bill.roundOff.abs() >= 0.005)
        LeafSum(
          label: 'To the full rupee',
          amount:
              '${bill.roundOff > 0 ? '+' : '-'} ${_money(bill.roundOff.abs())}',
        ),
      LeafSum(label: 'Total', amount: _money(bill.grandTotal), strong: true),
    ];
  }

  // --- What became of it -------------------------------------------------------------

  /// Money that came, goods that came back, and what is left to pay.
  List<Widget> _since(BuildContext context) {
    if (bill.isDraft) return const [];
    final noted = notes.fold(0.0, (sum, note) => sum + note.grandTotal);
    // Bills from before, or notes this device has not got.
    final other = bill.creditedAmount - bill.letGoAmount - noted;
    final rows = [
      if (_tracksMoney || bill.payments.isNotEmpty)
        for (final payment in bill.payments) _payment(payment),
      for (final note in notes.reversed) _note(note),
      if (_tracksMoney) ...[
        if (other >= 0.01)
          LeafSum(
            label: 'Taken off',
            amount: '- ${_money(other)}',
            ink: KhataPaint.cross,
          ),
        if (bill.letGoAmount > 0)
          LeafSum(label: 'Let go', amount: '- ${_money(bill.letGoAmount)}'),
        if (!bill.isCancelled && bill.outstanding > 0) ...[
          const SizedBox(height: 4),
          LeafSum(
            label: 'Left to pay',
            amount: _money(bill.outstanding),
            strong: true,
            ink: KhataPaint.cross,
          ),
        ],
      ],
    ];
    return rows.isEmpty
        ? const []
        : [
            const SizedBox(height: 8),
            const LeafRule(),
            const SizedBox(height: 6),
            ...rows,
          ];
  }

  Widget _payment(PaymentRecord payment) {
    final day = AppDates.shortDay.format(payment.date);
    final way = wayWords(payment.method);
    final kept = payment.method == MoneyWay.advance;
    final words = switch (bill.invoiceType) {
      InvoiceType.creditNote =>
        kept ? 'Kept for their next bill' : 'Given back $way',
      InvoiceType.debitNote => switch (gaveBack?.call(bill)) {
        null => 'More than was left to pay',
        '' => 'Stays with them for the next bill',
        final way => 'They gave it back ${wayWords(way)}',
      },
      InvoiceType.purchase when kept => 'Paid with money they held',
      _ => kept ? 'Paid with money you held' : 'Paid $way',
    };
    return LeafSum(
      label: [
        '$words, $day',
        if (payment.referenceNumber.isNotEmpty) payment.referenceNumber,
      ].join(', '),
      amount: _money(payment.amount),
      ink: bill.isCreditNote ? KhataPaint.cross : KhataPaint.got,
    );
  }

  /// What became of the money that was paid for goods on [note].
  String _whereItWent(InvoiceModel note, PaymentRecord paid) {
    final sum = _money(paid.amount);
    if (note.isDebitNote) {
      return switch (gaveBack?.call(note)) {
        null => '$sum was more than was left to pay',
        '' => '$sum stays with them for the next bill',
        final way => 'They gave $sum back ${wayWords(way)}',
      };
    }
    return paid.method == MoneyWay.advance
        ? '$sum kept for their next bill'
        : '$sum given back ${wayWords(paid.method)}';
  }

  Widget _note(InvoiceModel note) {
    final paid = note.payments.firstOrNull;
    final row = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LeafSum(
          label:
              '${paperTitleOf(note)}, '
              '${AppDates.shortDay.format(note.invoiceDate)}, '
              '${note.invoiceNumber}',
          amount: '- ${_money(note.grandTotal)}',
          ink: KhataPaint.cross,
        ),
        if (paid != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              _whereItWent(note, paid),
              style: const TextStyle(fontSize: 13, color: KhataPaint.quiet),
            ),
          ),
      ],
    );
    final open = onOpenNote;
    return open == null
        ? row
        : Semantics(
            button: true,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(onTap: () => open(note), child: row),
            ),
          );
  }

  List<Widget> _foot() => [
    if (bill.createdByName.isNotEmpty || bill.collectedBy.isNotEmpty)
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 2),
        child: Text(
          [
            if (bill.createdByName.isNotEmpty)
              'Made by ${bill.createdByName}, '
                  '${AppDates.dayTime.format(bill.createdAt)}',
            if (bill.collectedBy.isNotEmpty) 'Taken by ${bill.collectedBy}',
          ].join('. '),
          style: const TextStyle(
            fontSize: 12.5,
            height: 1.4,
            color: KhataPaint.quiet,
          ),
        ),
      ),
  ];
}
