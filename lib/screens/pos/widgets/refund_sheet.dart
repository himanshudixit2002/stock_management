import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/invoice_model.dart';
import '../../../utils/error_helpers.dart';
import '../../../utils/sale_refund.dart';
import '../pos_payment.dart';
import 'pos_ui.dart';

typedef PosRefundCall =
    Future<InvoiceModel> Function({
      required RefundQuote quote,
      required String method,
      required bool restock,
      required String reason,
    });

/// Chooses what came back and hands the money over. Pops with the credit note.
class PosRefundSheet extends StatefulWidget {
  const PosRefundSheet({
    super.key,
    required this.invoice,
    required this.creditNotes,
    required this.symbol,
    required this.onRefund,
  });

  final InvoiceModel invoice;
  final List<InvoiceModel> creditNotes;
  final String symbol;
  final PosRefundCall onRefund;

  @override
  State<PosRefundSheet> createState() => _PosRefundSheetState();
}

class _PosRefundSheetState extends State<PosRefundSheet> {
  late final _lines = refundableLines(widget.invoice, widget.creditNotes);
  final _chosen = <int, int>{};
  final _reason = TextEditingController();
  late PosPayMode _method = PosPayMode.single.firstWhere(
    (m) => m.method == widget.invoice.payments.lastOrNull?.method,
    orElse: () => PosPayMode.cash,
  );
  bool _restock = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  RefundQuote get _quote =>
      quoteRefund(source: widget.invoice, lines: _lines, quantities: _chosen);

  Future<void> _refund() async {
    if (_saving) return;
    final quote = _quote;
    if (quote.isEmpty) {
      setState(() => _error = 'Choose what is coming back.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final note = await widget.onRefund(
        quote: quote,
        method: _method.method,
        restock: _restock,
        reason: _reason.text.trim(),
      );
      if (mounted) Navigator.pop(context, note);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(
          error,
          fallback: 'The refund was not saved. Try again.',
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _quote;
    final open = _lines.where((l) => l.left > 0).toList();
    final all = open.every((l) => _chosen[l.index] == l.left);
    return PopScope(
      canPop: !_saving,
      child: PosPanel(
        title: 'Refund ${widget.invoice.invoiceNumber}',
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              PosNotice(_error!, tone: PosTone.danger),
              const SizedBox(height: 12),
            ],
            if (quote.offBalance > 0)
              PosAmountRow(
                label: 'Comes off what they owe',
                value: fullMoney(widget.symbol, quote.offBalance),
              ),
            PosAmountRow(
              label: 'Give back',
              value: fullMoney(widget.symbol, quote.moneyBack),
              strong: true,
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('pos-refund-confirm'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 54)),
              onPressed: _saving ? null : _refund,
              child: Text(
                _saving
                    ? 'Saving the refund'
                    : 'Refund ${fullMoney(widget.symbol, quote.total)}',
              ),
            ),
          ],
        ),
        child: AbsorbPointer(
          absorbing: _saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (open.isEmpty)
                const PosNotice('Everything on this bill has been refunded.')
              else ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'What is coming back?',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                    TextButton(
                      key: const Key('pos-refund-all'),
                      onPressed: () => setState(() {
                        _chosen.clear();
                        if (!all) {
                          for (final line in open) {
                            _chosen[line.index] = line.left;
                          }
                        }
                      }),
                      child: Text(all ? 'None' : 'Everything'),
                    ),
                  ],
                ),
                for (final line in _lines) _row(context, line),
                const SizedBox(height: 10),
                if (quote.moneyBack > 0) ...[
                  Text(
                    'Give the money back by',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in PosPayMode.single)
                        PosChoice(
                          label: mode.label,
                          selected: _method == mode,
                          onTap: () => setState(() => _method = mode),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                SwitchListTile(
                  key: const Key('pos-refund-restock'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Put back in stock',
                    style: TextStyle(fontSize: 14.5),
                  ),
                  subtitle: const Text('Turn off for damaged goods'),
                  value: _restock,
                  onChanged: (value) => setState(() => _restock = value),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _reason,
                  maxLength: 120,
                  decoration: const InputDecoration(
                    labelText: 'Reason, optional',
                    counterText: '',
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, RefundableLine line) {
    final chosen = _chosen[line.index] ?? 0;
    final item = line.item;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: line.left > 0
                        ? AppTheme.textPri(context)
                        : AppTheme.textTer(context),
                  ),
                ),
                Text(
                  line.left == 0
                      ? 'All ${item.quantity} refunded'
                      : (line.returned > 0
                            ? '${line.left} of ${item.quantity} left to refund'
                            : '${item.quantity} sold'),
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
          if (line.left > 0) ...[
            IconButton(
              tooltip: 'One less ${item.productName}',
              onPressed: chosen > 0
                  ? () => setState(() => _chosen[line.index] = chosen - 1)
                  : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            SizedBox(
              width: 34,
              child: Text(
                '$chosen',
                textAlign: TextAlign.center,
                style: posFigures.copyWith(
                  fontSize: 16,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            IconButton(
              key: Key('pos-refund-more-${line.index}'),
              tooltip: 'One more ${item.productName}',
              onPressed: chosen < line.left
                  ? () => setState(() => _chosen[line.index] = chosen + 1)
                  : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ],
      ),
    );
  }
}
