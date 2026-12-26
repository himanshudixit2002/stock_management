import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/invoice_model.dart';
import '../../../models/khata_model.dart' show MoneyWay;
import '../../../providers/billing_provider.dart';
import '../../../services/billing_pdf_service.dart';
import '../../../utils/bill_words.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/invoice_print_format.dart';
import '../../../utils/unit_conversion.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/app_bar_title_row.dart';
import '../../../widgets/burst.dart';
import '../../../widgets/invoice_print_format_sheet.dart';
import '../../../widgets/khata/khata_data.dart' show withOldDues;
import '../../../widgets/khata/khata_paper.dart' show KhataPaint;
import '../../../widgets/page_scaffold.dart';
import '../../../widgets/sale_joy.dart';
import '../../pos/widgets/pos_ui.dart';

import 'bill_leaf.dart';

/// The bill is made: the leaf comes off the book, with its number and its stamp.
/// Sending, printing and the next one are one tap away.
class BillMadeView extends StatefulWidget {
  const BillMadeView({
    super.key,
    required this.bill,
    required this.settings,
    required this.onNext,
    this.onDone,
    this.onOpen,
    this.isWaiting = false,
    this.wasThere = false,
    this.took,
    this.rest,
  });

  final InvoiceModel bill;
  final BillingSettings settings;

  /// An empty leaf for the next one.
  final VoidCallback onNext;

  /// Back to where somebody came from: an order, a customer. Null when the page
  /// was opened by itself.
  final VoidCallback? onDone;

  /// Null for somebody who may not look at bills.
  final VoidCallback? onOpen;

  /// It lies on this device until the internet is back.
  final bool isWaiting;

  /// It had been saved by an earlier press.
  final bool wasThere;

  /// From the first thing on it to the end. Null when nobody knows.
  final Duration? took;

  /// What is left of the name slip it was made of.
  final Widget? rest;

  @override
  State<BillMadeView> createState() => _BillMadeViewState();
}

class _BillMadeViewState extends State<BillMadeView> {
  late final _phone = TextEditingController();
  bool _busy = false;

  InvoiceModel get bill => widget.bill;
  String get _symbol => Money.symbolOrFallback(widget.settings.currencySymbol);

  @override
  void initState() {
    super.initState();
    unawaited(HapticFeedback.mediumImpact());
    final shop = context.read<BillingProvider>();
    // The very first one, and only when it is sure there was none before.
    _isFirst =
        bill.isSales &&
        shop.hasLoaded &&
        !shop.invoices.any((i) => i.isSales && i.id != bill.id);
    if (_isFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showBurst(context);
      });
    }
  }

  bool _isFirst = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() what, String failure) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await what();
    } catch (_) {
      if (mounted) showErrorSnackBar(context, failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _run(
    () => shareInvoiceOnWhatsApp(
      context,
      bill.customerPhone.isEmpty
          ? bill.copyWith(customerPhone: _phone.text.trim())
          : bill,
      settings: widget.settings,
    ),
    'The bill is saved, but WhatsApp did not open.',
  );

  Future<void> _print() => _run(() async {
    final before = await InvoicePrintPrefs.loadInvoiceFormat();
    if (!mounted) return;
    final format = await showInvoicePrintFormatSheet(context, selected: before);
    if (format == null || !mounted) return;
    await InvoicePrintPrefs.saveInvoiceFormat(format);
    if (!mounted) return;
    await BillingPdfService().printByFormat(
      withOldDues(context, bill),
      widget.settings,
      format,
    );
  }, 'The bill is saved, but it did not print. Look at the printer.');

  @override
  Widget build(BuildContext context) {
    final done = widget.onDone;
    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      maxWidth: 560,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: AppBarTitleRow(
          icon: Icons.receipt_long_rounded,
          color: AppTheme.successColor,
          title: widget.isWaiting
              ? 'Kept on this device'
              : bill.isNonTaxDocument
              ? '${paperNameOf(bill.invoiceType)} is made'
              : _isFirst
              ? 'Your first bill!'
              : 'The bill is made',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                    children: [
                      if (bill.isSales) ...[
                        SoldScene(
                          amount: Money.withSymbol(_symbol, bill.grandTotal),
                          took: widget.took,
                          goods: [for (final i in bill.items) i.productName],
                        ),
                        DaySoFar(
                          bill: bill,
                          symbol: _symbol,
                          isFirstEver: _isFirst,
                          gap: 12,
                        ),
                        const SizedBox(height: 16),
                      ],
                      _TornOff(child: _paper()),
                      if (widget.isWaiting) ...[
                        const SizedBox(height: 14),
                        const PosNotice(
                          'There is no internet. The bill goes by itself when it '
                          'is back, and gets its final number then.',
                          tone: PosTone.warning,
                        ),
                      ],
                      if (widget.wasThere) ...[
                        const SizedBox(height: 14),
                        const PosNotice(
                          'This bill was saved already. It is there once.',
                        ),
                      ],
                      if (widget.rest case final rest?) ...[
                        const SizedBox(height: 18),
                        rest,
                      ],
                      const SizedBox(height: 18),
                      if (bill.customerPhone.isEmpty && bill.isSales) ...[
                        TextField(
                          key: const Key('bill-made-phone'),
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          onSubmitted: (_) => _send(),
                          decoration: const InputDecoration(
                            labelText: 'Their WhatsApp number, to send it',
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        spacing: 10,
                        children: [
                          Expanded(
                            child: _action(
                              const Key('bill-made-send'),
                              Icons.send_rounded,
                              'WhatsApp',
                              _send,
                            ),
                          ),
                          Expanded(
                            child: _action(
                              const Key('bill-made-print'),
                              Icons.print_rounded,
                              'Print',
                              _print,
                            ),
                          ),
                        ],
                      ),
                      if (widget.onOpen case final open?
                          when !widget.isWaiting) ...[
                        const SizedBox(height: 4),
                        TextButton(
                          key: const Key('bill-made-open'),
                          onPressed: open,
                          child: Text(
                            bill.isNonTaxDocument
                                ? 'Look at it'
                                : 'Look at the bill',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (done != null) ...[
                        ShimmerButton(
                          key: const Key('bill-made-done'),
                          label: 'Done',
                          onPressed: done,
                        ),
                        TextButton(
                          key: const Key('bill-made-next'),
                          onPressed: widget.onNext,
                          child: const Text('Another bill'),
                        ),
                      ] else
                        ShimmerButton(
                          key: const Key('bill-made-next'),
                          label: 'Next bill',
                          onPressed: widget.onNext,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _action(Key key, IconData icon, String label, VoidCallback onTap) =>
      OutlinedButton.icon(
        key: key,
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
        onPressed: _busy ? null : onTap,
        icon: Icon(icon, size: 20),
        label: Text(label),
      );

  Widget _paper() {
    String money(double value) => Money.withSymbol(_symbol, value);
    final kept = bill.payments
        .where((p) => p.method == MoneyWay.advance)
        .fold(0.0, (sum, p) => sum + p.amount);
    const most = 4;
    final more = bill.items.length - most;
    final state = billStateOf(bill);
    return Semantics(
      liveRegion: true,
      child: BillLeaf(
        torn: true,
        stamp: bill.isSales
            ? PaidStamp(
                pressed: true,
                isPaid: state == BillState.paid,
                words: switch (state) {
                  BillState.paid => 'PAID',
                  BillState.partly =>
                    '${Money.short(_symbol, bill.outstanding)} LEFT',
                  _ => 'NOT PAID',
                },
                line: switch (state) {
                  BillState.paid => paidByWords(bill),
                  _ when bill.hasPayDay =>
                    'by ${AppDates.shortDay.format(bill.dueDate)}',
                  _ => '',
                },
              )
            : null,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    billNameOf(bill),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(
                      20,
                      color: KhataPaint.pen,
                      height: 1.2,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      bill.invoiceNumber,
                      key: const Key('bill-made-number'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: KhataPaint.ink,
                      ),
                    ),
                    Text(
                      AppDates.shortDay.format(bill.invoiceDate),
                      style: const TextStyle(
                        fontSize: 13,
                        color: KhataPaint.quiet,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          for (final item in bill.items.take(most)) ...[
            const LeafRule(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${formatQuantityWithUnits(baseQuantity: item.quantity, baseUnit: item.unit, packUnit: item.unit, unitsPerPack: 1)}  '
                      '${item.productName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        color: KhataPaint.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    money(item.lineTaxable),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppTheme.tabular,
                      color: KhataPaint.ink,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (more > 0) ...[
            const LeafRule(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 7),
              child: Text(
                'and $more more',
                style: const TextStyle(fontSize: 14, color: KhataPaint.quiet),
              ),
            ),
          ],
          const LeafRule(strong: true),
          LeafSum(label: 'Total', amount: money(bill.grandTotal), strong: true),
          if (kept > 0)
            LeafSum(label: 'Paid with money you held', amount: money(kept)),
          // Room for the stamp, so that it covers no figure.
          SizedBox(height: bill.isSales ? 62 : 8),
        ],
      ),
    );
  }
}

/// The leaf comes up from the book and lies a little crooked for a moment.
class _TornOff extends StatelessWidget {
  const _TornOff({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 1, end: 0),
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          builder: (context, left, child) => Transform.translate(
            offset: Offset(0, 46 * left),
            child: Transform.rotate(angle: .05 * left, child: child),
          ),
          child: child,
        );
}
