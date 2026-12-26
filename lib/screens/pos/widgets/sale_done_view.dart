import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/invoice_model.dart';
import '../../../providers/billing_provider.dart';
import '../../../services/billing_pdf_service.dart';
import '../../../utils/khata.dart' show isNewMoney;
import '../../../utils/invoice_print_format.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/burst.dart';
import '../../../widgets/khata/khata_data.dart' show withOldDues;
import '../../../widgets/sale_joy.dart';
import 'payment_sheet.dart';
import 'pos_ui.dart';
import 'product_panel.dart' show PosKeyCap;

/// The sale is through: what to hand back, the receipt, and the next customer.
class PosSaleDone extends StatefulWidget {
  const PosSaleDone({
    super.key,
    required this.paid,
    required this.symbol,
    required this.settings,
    required this.printNow,
    required this.format,
    required this.onKeyThrough,
    this.keyHints = false,
    this.took,
    this.goods = const [],
    this.rest,
  });

  final PosPaid paid;
  final String symbol;
  final BillingSettings settings;

  /// Send the receipt to the printer as soon as this opens.
  final bool printNow;
  final InvoicePrintFormat format;

  /// Takes the first key of the next scan. A cashier with a scanner should be
  /// able to start the next bill without touching this screen.
  final ValueChanged<String> onKeyThrough;
  final bool keyHints;

  /// From the first item to the money. Null when nobody knows.
  final Duration? took;

  /// What was sold, for the elephant to carry.
  final List<String> goods;

  /// What is left of the slip this bill was made of.
  final Widget? rest;

  @override
  State<PosSaleDone> createState() => _PosSaleDoneState();
}

class _PosSaleDoneState extends State<PosSaleDone> {
  final _phone = TextEditingController();
  String? _problem;
  bool _busy = false;
  bool _first = false;

  InvoiceModel get _invoice => widget.paid.outcome.invoice;

  @override
  void initState() {
    super.initState();
    _phone.text = _invoice.customerPhone;
    final before = context.read<BillingProvider>();
    // The very first one, and only when it is sure there was none before.
    _first =
        before.hasLoaded &&
        !before.invoices.any(
          (i) => i.isSales && i.invoiceNumber != _invoice.invoiceNumber,
        );
    if (_first) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showBurst(context);
      });
    }
    if (widget.printNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _print());
    }
  }

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) setState(() => _problem = failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _print() => _run(
    () => BillingPdfService().printByFormat(
      withOldDues(context, _invoice),
      widget.settings,
      widget.format,
    ),
    'The sale is saved, but the receipt did not print. Check the printer and '
    'try again.',
  );

  Future<void> _share() => _run(
    () => BillingPdfService().shareReceipt(
      withOldDues(context, _invoice),
      widget.settings,
      widthMm: widget.format.widthMm ?? 80,
    ),
    'The sale is saved, but the receipt could not be shared.',
  );

  Future<void> _whatsApp() => _run(
    () => shareInvoiceOnWhatsApp(
      context,
      _invoice.copyWith(customerPhone: _phone.text.trim()),
      settings: widget.settings,
    ),
    'The sale is saved, but WhatsApp did not open.',
  );

  void _next() => Navigator.pop(context);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      _next();
      return KeyEventResult.handled;
    }
    final character = event.character;
    final plain =
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !HardwareKeyboard.instance.isAltPressed;
    if (plain &&
        character != null &&
        RegExp(r'^[\x20-\x7E]$').hasMatch(character)) {
      // Handed over before closing, or the second character of a fast scan
      // would arrive ahead of the first.
      widget.onKeyThrough(character);
      _next();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final outcome = widget.paid.outcome;
    final waiting = outcome.isWaiting;
    final tone = waiting
        ? AppTheme.warning(context)
        : AppTheme.success(context);
    final due = _invoice.outstanding;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: PosPanel(
        title: waiting
            ? 'Saved on this device'
            : _first
            ? 'Your first sale!'
            : 'Sale saved',
        footer: ShimmerButton.child(
          key: const Key('pos-next'),
          onPressed: _next,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text('Next customer'),
              if (widget.keyHints) ...[
                const SizedBox(width: 10),
                const ExcludeSemantics(
                  child: PosKeyCap('Enter', color: AppTheme.toyInk),
                ),
              ],
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SoldScene(
              amount: fullMoney(widget.symbol, _invoice.grandTotal),
              took: widget.took,
              goods: widget.goods,
            ),
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(
                    waiting
                        ? Icons.cloud_upload_outlined
                        : Icons.check_circle_rounded,
                    size: 30,
                    color: tone,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _invoice.invoiceNumber,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        Text(
                          '${fullMoney(widget.symbol, _invoice.grandTotal)}, '
                          '${_howPaid(due)}',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (waiting) ...[
              const SizedBox(height: 14),
              const PosNotice(
                'No internet. This bill will go by itself when the internet is '
                'back. It gets its final number then.',
                tone: PosTone.warning,
              ),
            ],
            if (outcome.alreadySaved) ...[
              const SizedBox(height: 14),
              const PosNotice(
                'This bill was already saved, so it was not saved again.',
              ),
            ],
            if (widget.paid.change > 0) ...[
              const SizedBox(height: 16),
              PosChangeDue(amount: widget.paid.change, symbol: widget.symbol),
            ],
            if (widget.rest case final rest?) ...[
              const SizedBox(height: 16),
              rest,
            ],
            DaySoFar(
              bill: _invoice,
              symbol: widget.symbol,
              isFirstEver: _first,
              gap: 14,
            ),
            if (_problem != null) ...[
              const SizedBox(height: 14),
              PosNotice(_problem!, tone: PosTone.warning),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: _action(
                    const Key('pos-print'),
                    Icons.print_outlined,
                    'Print',
                    _print,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _action(
                    const Key('pos-share'),
                    Icons.ios_share_rounded,
                    'Share',
                    _share,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('pos-done-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              onSubmitted: (_) => _whatsApp(),
              decoration: InputDecoration(
                labelText: 'Customer\'s WhatsApp number',
                hintText: 'To send the bill',
                suffixIcon: IconButton(
                  tooltip: 'Send the bill on WhatsApp',
                  onPressed: _busy ? null : _whatsApp,
                  icon: const Icon(Icons.send_rounded),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _howPaid(double due) {
    final held = _invoice.payments
        .where((p) => !isNewMoney(p))
        .fold(0.0, (sum, p) => sum + p.amount);
    final methods = {
      for (final p in _invoice.payments)
        if (isNewMoney(p)) p.methodLabel,
    };
    final left = due > 0 ? '${fullMoney(widget.symbol, due)} still due' : '';
    if (held > 0) {
      if (methods.isEmpty && left.isEmpty) return 'all of it given before';
      return [
        '${fullMoney(widget.symbol, held)} of it given before',
        if (methods.isNotEmpty) '${methods.join(' and ')} now',
        if (left.isNotEmpty) left,
      ].join(', ');
    }
    if (methods.isEmpty) return 'to be paid later';
    final by = methods.join(' and ');
    return due > 0 ? '$by, $left' : 'paid by $by';
  }

  Widget _action(
    Key key,
    IconData icon,
    String label,
    VoidCallback onPressed,
  ) => OutlinedButton.icon(
    key: key,
    style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
    onPressed: _busy ? null : onPressed,
    icon: Icon(icon, size: 20),
    label: Text(label),
  );
}
