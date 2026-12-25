import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../config/theme.dart';
import '../../../models/invoice_model.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/pos_sync_provider.dart';
import '../../../utils/invoice_search.dart';
import 'pos_ui.dart';

enum PosBillAction { print, whatsApp, refund, open }

/// Bills already made: the ones waiting to be sent first, then the latest.
class PosRecentBills extends StatefulWidget {
  const PosRecentBills({
    super.key,
    required this.billing,
    required this.sync,
    required this.symbol,
    required this.canRefund,
    required this.onAction,
  });

  final BillingProvider billing;
  final PosSyncProvider sync;
  final String symbol;
  final bool canRefund;
  final void Function(PosBillAction action, InvoiceModel invoice) onAction;

  @override
  State<PosRecentBills> createState() => _PosRecentBillsState();
}

class _PosRecentBillsState extends State<PosRecentBills> {
  final _search = TextEditingController();
  static final _time = DateFormat('h:mm a');
  static final _day = DateFormat('d MMM, h:mm a');

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<InvoiceModel> _found() {
    final text = _search.text.trim().toLowerCase();
    final bills = widget.billing.salesInvoices.where((i) => !i.isDraft);
    if (text.isEmpty) return bills.take(40).toList();
    final key = compactInvoiceKey(normalizeInvoiceSearchQuery(text));
    return bills
        .where(
          (i) =>
              (key.isNotEmpty &&
                  compactInvoiceKey(
                    normalizeInvoiceSearchQuery(i.invoiceNumber),
                  ).contains(key)) ||
              i.customerName.toLowerCase().contains(text) ||
              i.customerPhone.contains(text) ||
              i.notes.toLowerCase().contains(text),
        )
        .take(40)
        .toList();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_search, widget.billing, widget.sync]),
    builder: (context, _) {
      final bills = _found();
      final waiting = widget.sync.waiting;
      return PosPanel(
        title: 'Recent bills',
        scrolls: false,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextField(
                key: const Key('pos-recent-search'),
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'Bill number, customer or phone',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (waiting.isNotEmpty) _waitingCard(context, waiting),
                  for (final bill in bills) _row(context, bill),
                  if (bills.isEmpty && waiting.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        widget.billing.isLoading
                            ? 'Loading bills.'
                            : (_search.text.isEmpty
                                  ? 'No bills yet.'
                                  : 'No bill matches that.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSec(context)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _waitingCard(BuildContext context, List<WaitingSale> waiting) {
    final sync = widget.sync;
    final failed = waiting.where((s) => s.needsAttention).toList();
    final amount = waiting.fold(0.0, (t, s) => t + s.invoice.grandTotal);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
      child: PosNotice(
        [
          '${waiting.length} ${waiting.length == 1 ? 'bill' : 'bills'} on this '
              'device, ${fullMoney(widget.symbol, amount)}, not sent yet.',
          for (final sale in failed.take(4)) '${sale.reference}: ${sale.error}',
        ].join('\n'),
        tone: failed.isEmpty ? PosTone.warning : PosTone.danger,
        actionLabel: sync.isSending
            ? 'Sending'
            : (sync.isOnline ? 'Send now' : null),
        onAction: sync.isSending ? null : sync.sendWaiting,
      ),
    );
  }

  Widget _row(BuildContext context, InvoiceModel bill) {
    final now = DateTime.now();
    final when = DateUtils.isSameDay(bill.invoiceDate, now)
        ? _time.format(bill.invoiceDate)
        : _day.format(bill.invoiceDate);
    // A few rupees that were let go are no refund.
    final back = bill.creditedAmount - bill.letGoAmount;
    final refunded = back > 0.01;
    final whole = back >= bill.grandTotal - 0.01;
    final (status, color) = bill.isCancelled
        ? ('Cancelled', AppTheme.textTer(context))
        : refunded
        ? (
            whole ? 'All came back' : 'Some came back',
            AppTheme.warning(context),
          )
        : bill.outstanding > 0
        ? (
            '${shortMoney(widget.symbol, bill.outstanding)} due',
            AppTheme.warning(context),
          )
        : ('Paid', AppTheme.success(context));
    return ListTile(
      key: ValueKey('recent-${bill.id}'),
      contentPadding: const EdgeInsets.only(left: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      title: Text(
        '${bill.invoiceNumber}, ${bill.customerName}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: '$when, '),
            TextSpan(
              text: status,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => widget.onAction(PosBillAction.open, bill),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            shortMoney(widget.symbol, bill.grandTotal),
            style: posFigures.copyWith(
              fontSize: 14,
              color: AppTheme.textPri(context),
            ),
          ),
          PopupMenuButton<PosBillAction>(
            tooltip: 'Actions for ${bill.invoiceNumber}',
            onSelected: (action) => widget.onAction(action, bill),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: PosBillAction.print,
                child: Text('Print again'),
              ),
              const PopupMenuItem(
                value: PosBillAction.whatsApp,
                child: Text('Send on WhatsApp'),
              ),
              if (widget.canRefund && !bill.isCancelled && !whole)
                const PopupMenuItem(
                  value: PosBillAction.refund,
                  child: Text('Goods came back'),
                ),
              const PopupMenuItem(
                value: PosBillAction.open,
                child: Text('Open the bill'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
