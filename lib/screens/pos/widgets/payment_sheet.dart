import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/pos_cart.dart';
import '../../../providers/pos_sync_provider.dart';
import '../../../services/counter_sale_service.dart';
import '../../../services/credit_control_service.dart';
import '../../../utils/error_helpers.dart';
import '../../../utils/invoice_print_format.dart';
import '../../../utils/upi_payment_helper.dart';
import '../../../widgets/upi_qr_view.dart';
import '../pos_controller.dart';
import '../pos_payment.dart';
import 'line_editor.dart';
import 'pos_ui.dart';
import 'product_panel.dart' show PosKeyCap;

/// A finished sale and what the cashier needs to hand back.
class PosPaid {
  const PosPaid(this.outcome, this.change);

  final PosSaleOutcome outcome;
  final double change;
}

/// Takes the money and saves the sale. Pops with [PosPaid].
class PosPaymentSheet extends StatefulWidget {
  const PosPaymentSheet({
    super.key,
    required this.pos,
    required this.symbol,
    required this.settings,
    required this.onSell,
    required this.onChooseCustomer,
    required this.creditFor,
    required this.autoPrint,
    required this.printFormat,
    required this.onPrintChanged,
    this.onSetUpUpi,
    this.keyHints = false,
  });

  final PosController pos;
  final String symbol;
  final BillingSettings settings;
  final Future<PosSaleOutcome> Function(List<PosTender> tenders) onSell;
  final Future<void> Function() onChooseCustomer;

  /// How a customer's account stands with this much more owed.
  final CreditExposure? Function(double due) creditFor;
  final bool autoPrint;
  final InvoicePrintFormat printFormat;
  final void Function(bool autoPrint, InvoicePrintFormat format) onPrintChanged;

  /// Null for someone who may not change billing settings.
  final VoidCallback? onSetUpUpi;
  final bool keyHints;

  @override
  State<PosPaymentSheet> createState() => _PosPaymentSheetState();
}

class _PosPaymentSheetState extends State<PosPaymentSheet> {
  PosPayMode _mode = PosPayMode.cash;
  final _received = TextEditingController();
  final _reference = TextEditingController();
  final _parts = <(PosPayMode, TextEditingController)>[];
  late bool _autoPrint = widget.autoPrint;
  late InvoicePrintFormat _format = widget.printFormat;

  bool _saving = false;
  String? _error;
  StockShortException? _short;

  /// Holds the keyboard whenever no field does, so Enter always finishes.
  final _panel = FocusNode(debugLabel: 'payment');
  final _cashField = FocusNode(debugLabel: 'cash received');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeFocus());
  }

  /// With a keyboard, straight to typing what was handed over. On a phone the
  /// notes above are quicker and the on-screen keyboard would cover them.
  void _placeFocus() {
    if (!mounted) return;
    final typing = widget.keyHints && _mode == PosPayMode.cash;
    (typing ? _cashField : _panel).requestFocus();
  }

  @override
  void dispose() {
    _panel.dispose();
    _cashField.dispose();
    _received.dispose();
    _reference.dispose();
    for (final (_, amount) in _parts) {
      amount.dispose();
    }
    super.dispose();
  }

  double get _total => widget.pos.cart.totals(widget.settings).grandTotal;
  String _money(double value) => fullMoney(widget.symbol, value);

  PosPaymentPlan get _plan => PosPaymentPlan(
    total: _total,
    mode: _mode,
    received: _received.text.trim().isEmpty ? null : posAmountOf(_received),
    reference: _reference.text.trim(),
    parts: [
      for (final (mode, amount) in _parts)
        PosSplitPart(mode, posAmountOf(amount)),
    ],
  );

  void _choose(PosPayMode mode) {
    setState(() {
      _mode = mode;
      _error = null;
      if (mode == PosPayMode.split && _parts.isEmpty) {
        _parts
          ..add((PosPayMode.cash, TextEditingController()))
          ..add((PosPayMode.upi, TextEditingController()));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeFocus());
  }

  Future<void> _finish() async {
    // Set before the first await, so a second tap in the same frame stops
    // here. The sale's own id makes a repeat harmless in any case.
    if (_saving) return;
    final plan = _plan;
    final cart = widget.pos.cart;
    final problem =
        widget.pos.discountProblem ??
        plan.problem(hasCustomer: cart.hasCustomer, money: _money);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    if (plan.due > 0) {
      final credit = widget.creditFor(plan.due);
      if (credit != null && credit.isBlocked) {
        setState(
          () => _error =
              '${cart.customerName}: ${credit.reason} Take the money now, or '
              'clear what is owed first.',
        );
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
      _short = null;
    });
    try {
      final outcome = await widget.onSell(plan.tenders);
      if (mounted) Navigator.pop(context, PosPaid(outcome, plan.change));
    } on StockShortException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _short = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = friendlyError(
          error,
          fallback:
              'The sale was not saved and nothing was taken from stock. Try '
              'again.',
        );
      });
    }
  }

  /// Brings the bill down to what is really there.
  void _useWhatIsLeft() {
    final pos = widget.pos;
    for (final shortage in _short!.shortages) {
      var left = shortage.available;
      for (final line in [...pos.cart.lines]) {
        if (line.productId != shortage.productId ||
            line.location != shortage.location) {
          continue;
        }
        final keep = line.quantity < left ? line.quantity : left;
        left -= keep;
        if (keep != line.quantity) pos.setQuantity(line.id, keep);
      }
    }
    setState(() => _short = null);
    if (pos.cart.isEmpty) Navigator.pop(context);
  }

  /// Enter finishes from the panel or a text field, but still presses a button
  /// that has been tabbed to. Up and down walk through the ways to pay.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final focused = FocusManager.instance.primaryFocus;
    final onButton =
        !node.hasPrimaryFocus && focused?.context?.widget is! EditableText;
    if (key == LogicalKeyboardKey.f9 ||
        (!onButton &&
            (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter))) {
      _finish();
      return KeyEventResult.handled;
    }
    final step = key == LogicalKeyboardKey.arrowDown
        ? 1
        : (key == LogicalKeyboardKey.arrowUp ? -1 : 0);
    if (step == 0 || _saving) return KeyEventResult.ignored;
    const modes = PosPayMode.values;
    _choose(modes[(_mode.index + step) % modes.length]);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _panel,
    onKeyEvent: _onKey,
    child: PopScope(
      // Closing half way through a save would leave the cashier guessing.
      canPop: !_saving,
      child: ListenableBuilder(
        listenable: widget.pos,
        builder: (context, _) => _build(context),
      ),
    ),
  );

  Widget _build(BuildContext context) {
    final plan = _plan;
    final cart = widget.pos.cart;
    final credit = plan.due > 0 && cart.hasCustomer
        ? widget.creditFor(plan.due)
        : null;
    return PosPanel(
      title: 'Payment',
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_short != null) ...[
            PosNotice(
              '${_short!.message}\nNothing has been saved.',
              tone: PosTone.danger,
              actionLabel: 'Change the bill to what is left',
              onAction: _useWhatIsLeft,
            ),
            const SizedBox(height: 12),
          ] else if (_error != null) ...[
            PosNotice(_error!, tone: PosTone.danger),
            const SizedBox(height: 12),
          ],
          FilledButton(
            key: const Key('pos-finish'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 56)),
            onPressed: _saving ? null : _finish,
            child: _saving
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Text('Saving the sale'),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          plan.due > 0 &&
                                  plan.problem(
                                        hasCustomer: cart.hasCustomer,
                                        money: _money,
                                      ) ==
                                      null
                              ? 'Finish, ${_money(plan.due)} due'
                              : 'Finish sale',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16.5),
                        ),
                      ),
                      if (widget.keyHints) ...[
                        const SizedBox(width: 10),
                        ExcludeSemantics(
                          child: PosKeyCap(
                            'Enter',
                            color: Theme.of(context).colorScheme.onPrimary,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
      child: AbsorbPointer(
        absorbing: _saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              label: 'To pay ${_money(plan.total)}',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _money(plan.total),
                  style: posFigures.copyWith(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mode in PosPayMode.values)
                  PosChoice(
                    key: Key('pos-mode-${mode.name}'),
                    label: mode.label,
                    selected: _mode == mode,
                    onTap: () => _choose(mode),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            ...switch (_mode) {
              PosPayMode.cash => _cash(context, plan),
              PosPayMode.upi => _upi(context, plan),
              PosPayMode.card || PosPayMode.bank => [_referenceField()],
              PosPayMode.later => const <Widget>[],
              PosPayMode.split => _split(context, plan),
            },
            if (plan.due > 0) ...[
              const SizedBox(height: 14),
              _dueCard(context, plan, credit),
            ],
            const SizedBox(height: 14),
            _printing(context),
          ],
        ),
      ),
    );
  }

  // --- Cash ----------------------------------------------------------------

  List<Widget> _cash(BuildContext context, PosPaymentPlan plan) => [
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        PosChoice(
          label: 'Exact',
          selected: _received.text.trim().isEmpty,
          onTap: () => setState(_received.clear),
        ),
        for (final note in quickCashAmounts(plan.total))
          PosChoice(
            label: shortMoney(widget.symbol, note),
            selected:
                _received.text.isNotEmpty && posAmountOf(_received) == note,
            onTap: () => setState(() => _received.text = plainNumber(note)),
          ),
      ],
    ),
    const SizedBox(height: 12),
    TextField(
      key: const Key('pos-cash-received'),
      controller: _received,
      focusNode: _cashField,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: posDecimalInput,
      onChanged: (_) => setState(() => _error = null),
      onSubmitted: (_) => _finish(),
      decoration: InputDecoration(
        labelText: 'Cash received',
        prefixText: '${widget.symbol} ',
        hintText: plainNumber(plan.total),
      ),
    ),
    if (plan.change > 0) ...[
      const SizedBox(height: 12),
      PosChangeDue(amount: plan.change, symbol: widget.symbol),
    ],
  ];

  // --- UPI -----------------------------------------------------------------

  List<Widget> _upi(BuildContext context, PosPaymentPlan plan) {
    final uri = UpiPaymentHelper.payloadForCustomerDue(
      settings: widget.settings,
      amount: plan.total,
      transactionNote: 'Bill ${widget.pos.cart.id.characters.take(6)}',
    );
    return [
      if (uri.isEmpty)
        PosNotice(
          'Add your UPI ID in Billing settings to show a QR for the exact '
          'amount here. You can still record a UPI payment.',
          actionLabel: widget.onSetUpUpi == null
              ? null
              : 'Open Billing settings',
          onAction: widget.onSetUpUpi,
        )
      else
        Center(
          child: Column(
            children: [
              UpiQrView(data: uri, size: 188),
              const SizedBox(height: 10),
              Text(
                'Ask the customer to scan. Finish once the money shows in '
                'your UPI app.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 14),
      _referenceField(),
    ];
  }

  Widget _referenceField() => TextField(
    controller: _reference,
    maxLength: 40,
    onSubmitted: (_) => _finish(),
    decoration: const InputDecoration(
      labelText: 'Reference, optional',
      hintText: 'Last digits of the transaction',
      counterText: '',
    ),
  );

  // --- Split ---------------------------------------------------------------

  List<Widget> _split(BuildContext context, PosPaymentPlan plan) => [
    for (final (index, (mode, amount)) in _parts.indexed)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: [
            SizedBox(
              width: 112,
              child: DropdownButtonFormField<PosPayMode>(
                initialValue: mode,
                isExpanded: true,
                items: [
                  for (final option in PosPayMode.single)
                    DropdownMenuItem(value: option, child: Text(option.label)),
                ],
                onChanged: (value) =>
                    setState(() => _parts[index] = (value!, amount)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: Key('pos-split-$index'),
                controller: amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: posDecimalInput,
                onChanged: (_) => setState(() => _error = null),
                decoration: InputDecoration(prefixText: '${widget.symbol} '),
              ),
            ),
            if (plan.due > 0 && amount.text.trim().isEmpty)
              TextButton(
                onPressed: () =>
                    setState(() => amount.text = plainNumber(plan.due)),
                child: const Text('Rest'),
              )
            else if (_parts.length > 2)
              IconButton(
                tooltip: 'Remove this part',
                onPressed: () => setState(() {
                  _parts.removeAt(index).$2.dispose();
                }),
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
          ],
        ),
      ),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => setState(
          () => _parts.add((PosPayMode.card, TextEditingController())),
        ),
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Another way to pay'),
      ),
    ),
    if (plan.change > 0)
      PosChangeDue(amount: plan.change, symbol: widget.symbol),
  ];

  // --- What is left owing --------------------------------------------------

  Widget _dueCard(
    BuildContext context,
    PosPaymentPlan plan,
    CreditExposure? credit,
  ) {
    final cart = widget.pos.cart;
    if (!cart.hasCustomer) {
      return OutlinedButton.icon(
        key: const Key('pos-due-customer'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
        onPressed: widget.onChooseCustomer,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text('Choose who owes ${_money(plan.due)}'),
      );
    }
    final blocked = credit?.isBlocked ?? false;
    return PosNotice(
      [
        '${cart.customerName} will owe ${_money(plan.due)} for this bill'
            '${credit != null && credit.outstanding > plan.due + 0.01 ? ', ${_money(credit.outstanding)} in all' : ''}.',
        if (credit != null && credit.reason.isNotEmpty) credit.reason,
      ].join(' '),
      tone: blocked
          ? PosTone.danger
          : (credit?.verdict == CreditVerdict.warning
                ? PosTone.warning
                : PosTone.info),
      actionLabel: 'Change customer',
      onAction: widget.onChooseCustomer,
    );
  }

  // --- Printing ------------------------------------------------------------

  Widget _printing(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SwitchListTile(
        key: const Key('pos-auto-print'),
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Print the receipt', style: TextStyle(fontSize: 14)),
        value: _autoPrint,
        onChanged: (value) {
          setState(() => _autoPrint = value);
          widget.onPrintChanged(_autoPrint, _format);
        },
      ),
      if (_autoPrint)
        Wrap(
          key: const Key('fast-pos-print-formats'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final format in InvoicePrintFormat.values)
              PosChoice(
                key: Key('fast-pos-print-${format.storageValue}'),
                label: format.label,
                selected: _format == format,
                onTap: () {
                  setState(() => _format = format);
                  widget.onPrintChanged(_autoPrint, _format);
                },
              ),
          ],
        ),
    ],
  );
}

/// The figure a cashier reads while counting out change.
class PosChangeDue extends StatelessWidget {
  const PosChangeDue({super.key, required this.amount, required this.symbol});

  final double amount;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final green = AppTheme.success(context);
    return Semantics(
      liveRegion: true,
      label: 'Give back ${fullMoney(symbol, amount)}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, green),
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        child: Row(
          children: [
            Text(
              'Give back',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: green,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  fullMoney(symbol, amount),
                  style: posFigures.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: green,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
