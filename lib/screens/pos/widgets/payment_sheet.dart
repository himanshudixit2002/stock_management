import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/invoice_model.dart';
import '../../../models/pos_cart.dart';
import '../../../providers/pos_sync_provider.dart';
import '../../../services/bill_origin.dart' show SlipIsEmptyException;
import '../../../services/counter_sale_service.dart';
import '../../../services/credit_control_service.dart';
import '../../../utils/error_helpers.dart';
import '../../../utils/invoice_print_format.dart';
import '../../../utils/upi_payment_helper.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/upi_qr_view.dart';
import '../../billing/bill_form.dart';
import '../../billing/widgets/bill_pay.dart';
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
    this.heldOf,
    this.saved,
    this.sentBefore,
    required this.printFormat,
    required this.onPrintChanged,
    this.onSetUpUpi,
    this.keyHints = false,
  });

  final PosController pos;
  final String symbol;
  final BillingSettings settings;

  /// Saves the sale. The second is how much of the customer's own money, that
  /// lies here, pays for it.
  final Future<PosSaleOutcome> Function(List<PosTender> tenders, double held)
  onSell;
  final Future<void> Function() onChooseCustomer;

  /// How a customer's account stands with this much more owed.
  final CreditExposure? Function(double due) creditFor;

  /// Money the shop holds for a customer, for any bill.
  final double Function(String customerId)? heldOf;

  /// This very bill among those of the shop, once it is there.
  final InvoiceModel? saved;

  /// Whom the customer sent before, the last one first.
  final List<String> Function(String customerId)? sentBefore;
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
  /// Most people at a counter pay all of it, in cash: then Enter is enough.
  BillPaid _paid = BillPaid.full;
  PosPayMode _way = PosPayMode.cash;
  PosPayMode get _mode => _paid == BillPaid.later ? PosPayMode.later : _way;

  final _received = TextEditingController();
  final _given = TextEditingController();
  final _reference = TextEditingController();
  final _parts = <(PosPayMode, TextEditingController)>[];
  late bool _autoPrint = widget.autoPrint;
  late InvoicePrintFormat _format = widget.printFormat;

  /// Money of theirs that lies here pays first, unless somebody says no.
  bool _usesHeld = true;

  bool _saving = false;
  String? _error;
  StockShortException? _short;

  /// Nothing is tied up on the slip any more: somebody else was quicker.
  bool _slipGone = false;

  /// Holds the keyboard whenever no field does, so Enter always finishes.
  final _panel = FocusNode(debugLabel: 'payment');
  final _cashField = FocusNode(debugLabel: 'cash received');
  final _partField = FocusNode(debugLabel: 'a part');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeFocus());
  }

  /// With a keyboard, straight to typing what was handed over. On a phone the
  /// notes above are quicker and the on-screen keyboard would cover them.
  void _placeFocus() {
    if (!mounted) return;
    // How much they give has to be typed on a phone too.
    if (_paid == BillPaid.part && _way != PosPayMode.split) {
      return _partField.requestFocus();
    }
    final typing = widget.keyHints && _mode == PosPayMode.cash;
    (typing ? _cashField : _panel).requestFocus();
  }

  @override
  void dispose() {
    _panel.dispose();
    _cashField.dispose();
    _partField.dispose();
    _received.dispose();
    _given.dispose();
    _reference.dispose();
    for (final (_, amount) in _parts) {
      amount.dispose();
    }
    super.dispose();
  }

  double get _total => widget.pos.cart.totals(widget.settings).grandTotal;
  String _money(double value) => fullMoney(widget.symbol, value);

  /// As it was when "Finish" was pressed, while the answer is missing: that very
  /// bill may have used it up by now.
  double? _heldThen;
  double get _held =>
      _heldThen ?? widget.heldOf?.call(widget.pos.cart.customerId) ?? 0;

  @override
  void didUpdateWidget(PosPaymentSheet old) {
    super.didUpdateWidget(old);
    _closeIfSaved();
  }

  /// The answer did not come, and the bill did: here it is, among the bills of
  /// the shop.
  void _closeIfSaved() {
    final saved = widget.saved;
    if (saved == null || _heldThen == null || _saving) return;
    final paid = PosPaid(PosSaleOutcome(invoice: saved), _plan.change);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context, paid);
    });
  }

  PosPaymentPlan get _plan {
    final total = _total;
    final held = _usesHeld ? _held : 0.0;
    // Nothing is left to pay: whatever was typed before does not count.
    if (held > 0 && held >= total) {
      return PosPaymentPlan(total: total, held: held, mode: PosPayMode.cash);
    }
    return PosPaymentPlan(
      total: total,
      held: held,
      mode: _mode,
      received: _received.text.trim().isEmpty ? null : posAmountOf(_received),
      // Several ways have a field for each, and what is missing is seen there.
      given: _paid == BillPaid.part && _way != PosPayMode.split
          ? posAmountOf(_given)
          : null,
      reference: _reference.text.trim(),
      parts: [
        for (final (mode, amount) in _parts)
          PosSplitPart(mode, posAmountOf(amount)),
      ],
    );
  }

  /// How they pay. [PosPayMode.later] is one of the answers above it.
  void _choose(PosPayMode mode) {
    if (mode == PosPayMode.later) return _answer(BillPaid.later);
    setState(() {
      if (_paid == BillPaid.later) _paid = BillPaid.full;
      _way = mode;
      _error = null;
      if (mode == PosPayMode.split && _parts.isEmpty) {
        _parts
          ..add((PosPayMode.cash, TextEditingController()))
          ..add((PosPayMode.upi, TextEditingController()));
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _placeFocus());
  }

  /// "Is it paid?"
  void _answer(BillPaid paid) {
    setState(() {
      _paid = paid;
      _error = null;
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
      final credit = _creditFor(plan);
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
      _slipGone = false;
      _heldThen = _held;
    });
    try {
      final outcome = await widget.onSell(plan.tenders, plan.usedHeld);
      if (mounted) Navigator.pop(context, PosPaid(outcome, plan.change));
    } on StockShortException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _heldThen = null;
        _short = error;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (error is! UnsureSaleException) _heldThen = null;
        _slipGone = error is SlipIsEmptyException;
        _error = friendlyError(
          error,
          fallback:
              'The sale was not saved, and stock did not change. Try again.',
        );
      });
      _closeIfSaved();
    }
  }

  /// How they stand after this bill. Their money that it uses up was taken off
  /// what they owe before.
  CreditExposure? _creditFor(PosPaymentPlan plan) =>
      widget.creditFor(roundMoney(plan.due + plan.usedHeld));

  /// Goes on without the slip that is done.
  void _leaveSlip() {
    widget.pos.leaveSlip();
    setState(() {
      _error = null;
      _slipGone = false;
    });
    if (widget.pos.cart.isEmpty) Navigator.pop(context);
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
    final credit = plan.due > 0 && cart.hasCustomer ? _creditFor(plan) : null;
    final held = _held;
    return PosPanel(
      title: 'Is it paid?',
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
            PosNotice(
              _error!,
              tone: PosTone.danger,
              actionLabel: _slipGone ? 'Take its goods off this bill' : null,
              onAction: _slipGone ? _leaveSlip : null,
            ),
            const SizedBox(height: 12),
          ],
          ShimmerButton.child(
            key: const Key('pos-finish'),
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
                        ),
                      ),
                      if (widget.keyHints) ...[
                        const SizedBox(width: 10),
                        ExcludeSemantics(
                          child: PosKeyCap('Enter', color: AppTheme.toyInk),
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
              label: 'To pay ${_money(plan.toPay)}',
              excludeSemantics: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _money(plan.toPay),
                  style: AppTheme.display(44, color: AppTheme.textPri(context)),
                ),
              ),
            ),
            if (held > 0) ...[const SizedBox(height: 8), _heldCard(plan, held)],
            const SizedBox(height: 14),
            if (plan.toPay > 0 || plan.usedHeld <= 0) ...[
              PayBlocks(
                paid: _paid,
                onPaid: _answer,
                keyOf: (one) => switch (one) {
                  BillPaid.later => const Key('pos-mode-later'),
                  _ => Key('pos-paid-${one.name}'),
                },
              ),
              if (_paid == BillPaid.part && _way != PosPayMode.split) ...[
                const SizedBox(height: 14),
                _partOfIt(plan),
              ],
              if (_paid != BillPaid.later) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final way in PosPayMode.ways)
                      PosChoice(
                        key: Key('pos-mode-${way.name}'),
                        label: way.label,
                        selected: _way == way,
                        onTap: () => _choose(way),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
              ...switch (_mode) {
                PosPayMode.cash when _paid == BillPaid.part => const <Widget>[],
                PosPayMode.cash => _cash(context, plan),
                PosPayMode.upi => _upi(context, plan),
                PosPayMode.card ||
                PosPayMode.bank ||
                PosPayMode.cheque => [_referenceField()],
                PosPayMode.later => const <Widget>[],
                PosPayMode.split => _split(context, plan),
              },
              if (plan.cash >= BillForm.mostCash) ...[
                const SizedBox(height: 12),
                const TooMuchCash(),
              ],
            ],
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

  /// "Keep it for the next bill" was said when they left it. This is that bill.
  Widget _heldCard(PosPaymentPlan plan, double held) => PosNotice(
    [
      // Given for the goods of this very bill, when they were tied up.
      if (widget.pos.cart.slip case final slip?)
        '${slip.name} gave ${_money(held)} before.'
      else
        'You hold ${_money(held)} of theirs.',
      if (_usesHeld)
        plan.toPay <= 0
            ? 'It pays this bill.'
            : 'It is used first for this bill of ${_money(plan.total)}.',
    ].join(' '),
    tone: PosTone.success,
    actionLabel: _usesHeld ? 'Keep it for another time' : 'Use it now',
    onAction: () => setState(() {
      _usesHeld = !_usesHeld;
      _error = null;
    }),
  );

  /// "A part": how much of it they give now.
  Widget _partOfIt(PosPaymentPlan plan) => TextField(
    key: const Key('pos-part'),
    controller: _given,
    focusNode: _partField,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: posDecimalInput,
    onChanged: (_) => setState(() => _error = null),
    onSubmitted: (_) => _finish(),
    decoration: InputDecoration(
      labelText: 'How much do they give?',
      floatingLabelBehavior: FloatingLabelBehavior.always,
      prefixText: '${widget.symbol} ',
      hintText: 'of ${shortMoney(widget.symbol, plan.toPay)}',
    ),
  );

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
        for (final note in quickCashAmounts(plan.toPay))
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
        labelText: 'Cash they give you',
        prefixText: '${widget.symbol} ',
        hintText: plainNumber(plan.toPay),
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
      amount: plan.tenders.firstOrNull?.amount ?? plan.toPay,
      transactionNote: 'Bill ${widget.pos.cart.id.characters.take(6)}',
    );
    return [
      if (uri.isEmpty)
        PosNotice(
          'Add your UPI ID in Billing settings to show a QR code here. You '
          'can still save a UPI payment.',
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
                'Ask the customer to scan. Press finish when the money comes in '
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
    decoration: InputDecoration(
      labelText: _way == PosPayMode.cheque
          ? 'Number on the cheque (optional)'
          : 'Number of the payment (optional)',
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
                icon: const Icon(Icons.expand_more_rounded),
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
        style: AppTheme.flushText,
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
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
        onPressed: widget.onChooseCustomer,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text('Choose who owes ${_money(plan.due)}'),
      );
    }
    final blocked = credit?.isBlocked ?? false;
    final all = credit?.outstanding ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PosNotice(
          [
            '${cart.customerName} will owe ${_money(plan.due)} for this bill'
                '${credit != null && (all - plan.due).abs() > 0.01 && all > 0 ? ', ${_money(all)} in all' : ''}.',
            if (credit != null && credit.reason.isNotEmpty) credit.reason,
          ].join(' '),
          tone: blocked
              ? PosTone.danger
              : (credit?.verdict == CreditVerdict.warning
                    ? PosTone.warning
                    : PosTone.info),
          actionLabel: 'Change customer',
          onAction: widget.onChooseCustomer,
        ),
        if (!blocked) ...[const SizedBox(height: 10), _whoTook(context, cart)],
      ],
    );
  }

  /// "My son took it? I never got it." One tap now settles that quarrel.
  Widget _whoTook(BuildContext context, PosCart cart) {
    final names = {
      ...?widget.sentBefore?.call(cart.customerId).take(4),
      if (cart.collectedBy.isNotEmpty) cart.collectedBy,
    };
    void choose(String name) => setState(() => widget.pos.setCollectedBy(name));
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Who takes it?',
          style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
        ),
        PosChoice(
          label: 'Themselves',
          selected: cart.collectedBy.isEmpty,
          onTap: () => choose(''),
        ),
        for (final name in names)
          PosChoice(
            label: name,
            selected: cart.collectedBy == name,
            onTap: () => choose(name),
          ),
        PosChoice(
          key: const Key('pos-somebody-else'),
          label: names.isEmpty ? 'Somebody they sent' : 'Somebody else',
          icon: Icons.add_rounded,
          selected: false,
          onTap: () async {
            final name = await _askName();
            if (name != null && name.trim().isNotEmpty && mounted) {
              choose(name);
            }
          },
        ),
      ],
    );
  }

  Future<String?> _askName() => showPosPanel<String>(
    context,
    maxWidth: 400,
    builder: (_) => const _NameSheet(),
  );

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

class _NameSheet extends StatefulWidget {
  const _NameSheet();

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() => Navigator.pop(context, _name.text.trim());

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Who takes it?',
    footer: ShimmerButton(
      label: 'Write it on the bill',
      fullWidth: false,
      onPressed: _done,
    ),
    child: TextField(
      key: const Key('pos-took-name'),
      controller: _name,
      autofocus: true,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      onSubmitted: (_) => _done(),
      decoration: const InputDecoration(
        labelText: 'Name',
        hintText: 'Ramu, their son',
        counterText: '',
      ),
    ),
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
                  style: AppTheme.display(28, color: green),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
