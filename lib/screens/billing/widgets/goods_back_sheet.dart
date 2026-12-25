import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/invoice_model.dart';
import '../../../models/khata_model.dart' show MoneyWay;
import '../../../models/return_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../providers/pos_sync_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/billing_pdf_service.dart';
import '../../../services/counter_sale_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/default_location.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/error_helpers.dart';
import '../../../utils/back_rights.dart';
import '../../../utils/invoice_print_format.dart';
import '../../../utils/money_input.dart';
import '../../../utils/product_look.dart';
import '../../../utils/sale_refund.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/khata/khata_data.dart' show openShiftOf;
import '../../../widgets/khata/khata_paper.dart' show KhataPaint;
import '../../../widgets/product_visuals.dart';
import '../../../widgets/searchable_picker.dart';
import '../../pos/widgets/pos_ui.dart';
import '../goods_back.dart';
import 'bill_leaf.dart';
import 'bill_pay.dart' show PayBlock;

/// "What came back?" for [bill]: the goods, and then the money. The one way for it,
/// from the bill, from Fast POS and for a return that was agreed on ([asked]).
///
/// With [onlyMoney] no goods come: the price was wrong. Gives the credit note, or
/// null when nothing was written.
Future<InvoiceModel?> showGoodsBack(
  BuildContext context,
  InvoiceModel bill, {
  ReturnModel? asked,
  bool onlyMoney = false,
}) async {
  if (!context.read<PosSyncProvider>().isOnline) {
    showInfoSnackBar(
      context,
      'This needs internet. Try again when it is back.',
    );
    return null;
  }
  final billing = context.read<BillingProvider>();
  final takers = takersOf(context, {
    for (final item in bill.items) item.productId,
    for (final item in asked?.items ?? const <ReturnItem>[]) item.productId,
  });
  final toTakers = takers.isNotEmpty && await brokenGoesBack();
  if (!context.mounted) return null;
  return showPosPanel<InvoiceModel>(
    context,
    maxWidth: 540,
    builder: (_) => GoodsBackSheet(
      back: GoodsBack(
        bill,
        notes: billing.creditNotesForInvoice(bill.id),
        asked: asked,
        onlyMoney: onlyMoney,
        takers: takers,
        toTakers: toTakers,
      ),
      id: billing.newBillId(),
    ),
  );
}

class GoodsBackSheet extends StatefulWidget {
  const GoodsBackSheet({super.key, required this.back, required this.id});

  final GoodsBack back;

  /// One credit note for this sheet, however often the button is pressed.
  final String id;

  @override
  State<GoodsBackSheet> createState() => _GoodsBackSheetState();
}

class _GoodsBackSheetState extends State<GoodsBackSheet> {
  GoodsBack get back => widget.back;
  InvoiceModel get bill => back.bill;
  late final _symbol = Money.symbolOrFallback(
    context.read<BillingSettingsProvider>().settings.currencySymbol,
  );

  /// The goods are said, now the money. Only where both do not fit.
  bool _atMoney = false;

  /// Somebody who came for the money alone is not asked about goods.
  late final bool _mayTakeGoods;
  bool _saving = false;
  String? _error;
  late final _billing = context.read<BillingProvider>();
  InvoiceModel? _note;

  String _money(double value) => Money.short(_symbol, value);

  @override
  void initState() {
    super.initState();
    // What came back stands on the return. Only the money is asked about.
    _atMoney = back.asked != null;
    _mayTakeGoods = !back.onlyMoney && back.open.isNotEmpty;
    back.addListener(_look);
    _billing.addListener(_seeAgain);
  }

  @override
  void dispose() {
    _billing.removeListener(_seeAgain);
    back
      ..removeListener(_look)
      ..dispose();
    super.dispose();
  }

  void _look() {
    if (!mounted) return;
    setState(() {
      _error = null;
      // With nothing left of what was said there is no money to ask about.
      if (back.asked == null && !back.onlyMoney && back.quote.isEmpty) {
        _atMoney = false;
      }
    });
  }

  /// Two people can have the same bill open. Who was slower sees what is left and
  /// goes on, without closing and opening it.
  void _seeAgain() {
    if (_saving || _note != null) return;
    final now = _billing.getInvoiceById(bill.id);
    if (now != null) back.look(now, _billing.creditNotesForInvoice(bill.id));
  }

  Future<void> _save() async {
    if (_saving) return;
    if (back.problem(_symbol) case final problem?) {
      setState(() => _error = problem);
      return;
    }
    final quote = back.quote;
    final user = context.read<AuthProvider>().currentUser!;
    final settings = context.read<SettingsProvider>();
    final products = context.read<ProductProvider>();
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final note = await _billing
          .takeBack(
            source: bill,
            quote: quote,
            id: widget.id,
            method: back.way == MoneyBack.keep ? '' : back.way.name,
            keep: back.way == MoneyBack.keep && quote.moneyBack > 0,
            broken: back.allBroken,
            place: back.place,
            mainPlace: mainStockLocation(settings),
            reason: back.reason.text.trim(),
            userId: user.uid,
            userName: user.name,
            // Cash that is given back leaves the drawer of this shift.
            registerSessionId: openShiftOf(context),
            updateOrder: user.hasAnyPermission(const [
              AppPermissions.editSalesOrders,
              AppPermissions.dispatchSalesOrders,
              AppPermissions.cancelSalesOrders,
            ]),
            asked: back.asked,
            goesBack: back.toTakers ? back.claims : const {},
          )
          .timeout(
            const Duration(seconds: 20),
            onTimeout: () => throw const CounterSaleException(
              'The internet is slow, so this is not sure yet. Press again to '
              'look. It is written only once.',
            ),
          );
      unawaited(HapticFeedback.mediumImpact());
      unawaited(
        products.refreshProductsByIds({
          for (final item in quote.items)
            if (item.productId.isNotEmpty) item.productId,
          for (final item in back.asked?.items ?? const <ReturnItem>[])
            item.productId,
        }),
      );
      if (mounted) setState(() => _note = note);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      // What changed may be known here by now.
      _seeAgain();
      if (!back.hasChanged) {
        setState(
          () => _error = friendlyError(
            error,
            fallback: 'Nothing was written. Try again.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_note case final note?) return _Written(note: note, back: back);
    final quote = back.quote;
    final wide = MediaQuery.sizeOf(context).width >= PosLayout.twoPane;
    final asksMoney = quote.moneyBack > 0;
    final both = wide && back.asked == null || back.onlyMoney;
    final atMoney = _atMoney && !both;
    final empty = back.open.isEmpty && !back.onlyMoney && back.asked == null;
    // The next step is the money, where there is any to speak of.
    final goesOn = !both && !atMoney && asksMoney;
    return PopScope(
      canPop: !_saving && (!atMoney || back.asked != null),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) setState(() => _atMoney = false);
      },
      child: PosPanel(
        title: back.onlyMoney
            ? 'The price was wrong'
            : atMoney && back.asked == null
            ? '${_money(quote.moneyBack)} is theirs'
            : back.asked != null
            ? 'Goods of ${back.who} come back'
            : 'What came back?',
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        footer: empty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    PosNotice(_error!, tone: PosTone.danger),
                    const SizedBox(height: 10),
                  ] else if (back.hasChanged) ...[
                    const PosNotice(
                      'Somebody else has changed this bill just now. This is '
                      'what is left of it.',
                      tone: PosTone.warning,
                    ),
                    const SizedBox(height: 10),
                  ],
                  ShimmerButton.child(
                    key: const Key('back-save'),
                    onPressed: _saving || (quote.isEmpty && !back.onlyMoney)
                        ? null
                        : goesOn
                        ? () => setState(() => _atMoney = true)
                        : _save,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        _saving
                            ? 'Writing it down'
                            : quote.isEmpty
                            ? back.onlyMoney
                                  ? 'Write how much it is'
                                  : 'Say what came back'
                            : goesOn
                            ? 'Next: ${_money(quote.moneyBack)} is theirs'
                            : back.saveWords(_symbol),
                      ),
                    ),
                  ),
                ],
              ),
        child: AbsorbPointer(
          absorbing: _saving,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (empty)
                PosNotice(
                  '${back.hasChanged ? 'Somebody else was quicker. ' : ''}'
                  'Everything on this bill is back already.',
                )
              else if (back.onlyMoney)
                ..._onlyMoney(context)
              else if (back.asked != null)
                ..._agreed(context)
              else if (!atMoney)
                ..._goods(context),
              if (atMoney || both) ..._whatBecomesOfIt(context, quote),
            ],
          ),
        ),
      ),
    );
  }

  // --- The goods -----------------------------------------------------------------

  List<Widget> _goods(BuildContext context) => [
    BillLeaf(
      title: 'Bill ${bill.invoiceNumber}',
      end: AppDates.shortDay.format(bill.invoiceDate),
      children: [
        for (final (i, line) in back.lines.indexed) ...[
          if (i > 0) const LeafRule(),
          _BackRow(back: back, line: line, symbol: _symbol),
        ],
        const SizedBox(height: 4),
      ],
    ),
    const SizedBox(height: 6),
    Wrap(
      spacing: 4,
      alignment: WrapAlignment.spaceBetween,
      children: [
        if (back.open.length > 1)
          TextButton(
            key: const Key('back-all'),
            onPressed: () => back.setAll(all: !back.isAll),
            child: Text(back.isAll ? 'None of it' : 'All of it'),
          ),
        TextButton(
          key: const Key('back-only-money'),
          onPressed: () => back.setOnlyMoney(isOnlyMoney: true),
          child: const Text('No goods, the price was wrong'),
        ),
      ],
    ),
    ..._whoTakesIt(context),
    ..._where(context),
  ];

  /// What is broken can wait for the van of who brought it. One tap, and the next
  /// time it stands there as it was left.
  List<Widget> _whoTakesIt(BuildContext context) {
    final names = {for (final taker in back.claims.values) taker.name};
    if (names.isEmpty) return const [];
    return [
      const SizedBox(height: 6),
      SwitchListTile(
        key: const Key('back-to-supplier'),
        contentPadding: EdgeInsets.zero,
        title: Text(
          names.length == 1
              ? '${names.single} takes the broken ones back'
              : 'Their suppliers take the broken ones back',
          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          back.toTakers
              ? 'They wait for the next van, and are no loss'
              : 'Now they are written down as your loss',
        ),
        value: back.toTakers,
        onChanged: (on) {
          back.setToTakers(goesBack: on);
          unawaited(rememberBrokenGoesBack(on));
        },
      ),
    ];
  }

  /// Where the goods go. Nobody is asked in a shop with one place.
  List<Widget> _where(BuildContext context) {
    final places = context.watch<SettingsProvider>().locations;
    if (places.length < 2 || !back.hasGoodOnes) return const [];
    final chosen = back.place.isNotEmpty ? back.place : back.leftFrom;
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: AppTheme.flushText,
          key: const Key('back-place'),
          onPressed: () async {
            final next = await showSearchablePicker(
              context: context,
              title: 'Where do they go?',
              selectedValue: back.place,
              items: [
                const PickerItem(value: '', label: 'Where they were'),
                for (final place in places)
                  PickerItem(value: place, label: place),
              ],
            );
            if (next != null && mounted) back.setPlace(next);
          },
          icon: const Icon(Icons.place_rounded, size: 18),
          label: Text(
            chosen.isEmpty
                ? 'They go back to where they were'
                : 'They go to $chosen',
          ),
        ),
      ),
    ];
  }

  /// What was agreed on, to read. Whoever wants it otherwise changes the return.
  List<Widget> _agreed(BuildContext context) => [
    BillLeaf(
      title: 'Bill ${bill.invoiceNumber}',
      end: AppDates.shortDay.format(bill.invoiceDate),
      children: [
        for (final (i, line)
            in back.lines.where((l) => back.many(l) > 0).indexed) ...[
          if (i > 0) const LeafRule(),
          LeafRow(
            name: line.item.productName,
            line:
                '${back.many(line)} ${line.item.unit} came back'
                '${back.broken(line) == 0
                    ? ''
                    : back.good(line) == 0
                    ? ', not for sale'
                    : ', ${back.broken(line)} of them not for sale'}',
            amount: _money(back.worthOf(line)),
          ),
        ],
        const SizedBox(height: 4),
      ],
    ),
    if (back.alongside.isNotEmpty) ...[
      const SizedBox(height: 10),
      PosNotice(
        '${[for (final item in back.alongside) '${item.quantity} ${item.productName}'].join(', ')} '
        'is not on this bill. It comes in, without any money.',
      ),
    ],
    ..._whoTakesIt(context),
    ..._where(context),
    const SizedBox(height: 8),
  ];

  // --- The money -----------------------------------------------------------------

  List<Widget> _onlyMoney(BuildContext context) => [
    TextField(
      key: const Key('back-amount'),
      controller: back.amount,
      autofocus: true,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: const [AmountInput()],
      onChanged: (_) => back.changed(),
      style: AppTheme.display(24, color: AppTheme.textPri(context)),
      decoration: InputDecoration(
        labelText: 'How much too much was it?',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        prefixText: '$_symbol ',
        helperText:
            'Of ${_money(back.most)} on bill ${bill.invoiceNumber}. No goods '
            'come back.',
        helperMaxLines: 2,
      ),
    ),
    if (_mayTakeGoods) ...[
      const SizedBox(height: 4),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: AppTheme.flushText,
          key: const Key('back-goods-too'),
          onPressed: () => back.setOnlyMoney(isOnlyMoney: false),
          child: const Text('Goods came back as well'),
        ),
      ),
    ],
    const SizedBox(height: 10),
  ];

  List<Widget> _whatBecomesOfIt(BuildContext context, RefundQuote quote) {
    if (quote.isEmpty) return const [];
    final off = quote.offBalance;
    final words = TextStyle(
      fontSize: 15,
      height: 1.4,
      color: AppTheme.textPri(context),
    );
    return [
      if (off > 0) ...[
        PosNotice(
          quote.moneyBack > 0
              ? '${_money(off)} was not paid yet, so it only comes off the bill.'
              : 'They have not paid this, so nobody gets money. They owe '
                    '${_money(off)} less.',
        ),
        const SizedBox(height: 14),
      ],
      if (quote.moneyBack > 0) ...[
        Text(
          back.mayKeep
              ? 'Give it back, or keep it for their next bill?'
              : 'How do they get it?',
          style: words.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Row(
          spacing: 8,
          children: [
            for (final (way, icon) in [
              (MoneyBack.cash, Icons.payments_rounded),
              (MoneyBack.upi, Icons.qr_code_rounded),
              if (back.mayKeep) (MoneyBack.keep, Icons.savings_rounded),
            ])
              Expanded(
                child: PayBlock(
                  key: Key('back-way-${way.name}'),
                  words: way.label,
                  icon: icon,
                  isChosen: back.way == way,
                  onTap: () => back.setWay(way),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final way in const [MoneyBack.card, MoneyBack.bank])
              PosChoice(
                key: Key('back-way-${way.name}'),
                label: way.label,
                selected: back.way == way,
                onTap: () => back.setWay(way),
              ),
          ],
        ),
        if (back.way == MoneyBack.keep) ...[
          const SizedBox(height: 12),
          PosNotice(
            'It stands in the khata of ${back.who}, and pays the next bill.',
            tone: PosTone.success,
          ),
        ],
        const SizedBox(height: 14),
      ],
      TextField(
        key: const Key('back-reason'),
        controller: back.reason,
        maxLength: 120,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Why, if you want to write it down',
          counterText: '',
        ),
      ),
    ];
  }
}

/// One thing of the bill, and how much of it came back.
class _BackRow extends StatelessWidget {
  const _BackRow({
    required this.back,
    required this.line,
    required this.symbol,
  });

  final GoodsBack back;
  final RefundableLine line;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final item = line.item;
    final many = back.many(line);
    final broken = back.broken(line);
    final gone = line.left == 0;
    final quiet = gone ? KhataPaint.quiet : KhataPaint.ink;
    final head = Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
      child: Row(
        children: [
          Opacity(
            opacity: gone ? .5 : 1,
            child: ProductAvatar(
              look: ProductLook.named(item.productName),
              size: 38,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: quiet,
                  ),
                ),
                Text(
                  gone
                      ? 'All ${item.quantity} came back'
                      : line.returned > 0
                      ? '${line.left} of ${item.quantity} ${item.unit} still with '
                            'them'
                      : '${item.quantity} ${item.unit} at '
                            '${Money.withSymbol(symbol, item.unitPrice)}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    fontWeight: FontWeight.w500,
                    color: KhataPaint.quiet,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (many > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 108),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '- ${Money.short(symbol, back.worthOf(line))}',
                    style: AppTheme.display(
                      17,
                      weight: FontWeight.w700,
                      color: KhataPaint.cross,
                    ),
                  ),
                ),
              ),
            )
          else if (!gone)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                Icons.add_circle_outline_rounded,
                size: 24,
                color: KhataPaint.pen,
              ),
            ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: !gone,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: Key('back-line-${line.index}'),
              onTap: gone ? null : () => back.setMany(line, many == 0 ? 1 : 0),
              child: head,
            ),
          ),
        ),
        if (many > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Count(
                  id: 'many-${line.index}',
                  name: item.productName,
                  value: many,
                  most: line.left,
                  onChanged: (count) => back.setMany(line, count),
                ),
                if (line.left > 2 && many < line.left)
                  _InkChip(
                    label: 'All ${line.left}',
                    onTap: () => back.setMany(line, line.left),
                  ),
                _InkChip(
                  key: Key('back-broken-${line.index}'),
                  label: 'Broken',
                  icon: Icons.heart_broken_rounded,
                  isOn: broken > 0,
                  onTap: () => back.setBroken(line, broken > 0 ? 0 : 1),
                ),
                // One of four can be broken, and three go back on the shelf.
                if (broken > 0 && many > 1) ...[
                  _Count(
                    id: 'bad-${line.index}',
                    name: 'broken ${item.productName}',
                    value: broken,
                    most: many,
                    onChanged: (count) => back.setBroken(line, count),
                  ),
                  Text(
                    'of $many broken',
                    style: const TextStyle(
                      fontSize: 14,
                      color: KhataPaint.quiet,
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Something to press on the paper, which is light at night too.
class _InkChip extends StatelessWidget {
  const _InkChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.isOn = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool isOn;

  @override
  Widget build(BuildContext context) {
    final ink = isOn ? Colors.white : KhataPaint.ink;
    return Semantics(
      button: true,
      selected: isOn,
      child: Material(
        color: isOn ? KhataPaint.cross : Colors.white,
        shape: StadiumBorder(
          side: BorderSide(
            color: isOn ? KhataPaint.cross : AppTheme.dividerStrong,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 17, color: ink),
                    const SizedBox(width: 6),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Minus, the number, plus. The number can be typed: 144 pieces are no taps.
class _Count extends StatefulWidget {
  const _Count({
    required this.id,
    required this.name,
    required this.value,
    required this.most,
    required this.onChanged,
  });

  final String id;
  final String name;
  final int value;
  final int most;
  final ValueChanged<int> onChanged;

  @override
  State<_Count> createState() => _CountState();
}

class _CountState extends State<_Count> {
  late final _text = TextEditingController(text: '${widget.value}');
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) return _show();
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    });
  }

  @override
  void didUpdateWidget(_Count old) {
    super.didUpdateWidget(old);
    // Not while it is typed: 1 and then 12 must not become 11 and 12.
    if (!_focus.hasFocus) _show();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _show() {
    if (_text.text != '${widget.value}') _text.text = '${widget.value}';
  }

  void _step(int by) {
    _focus.unfocus();
    widget.onChanged(widget.value + by);
  }

  void _typed(String said) {
    final count = int.tryParse(said) ?? 0;
    // Empty for a moment, while another number is typed.
    if (count == 0) return;
    widget.onChanged(count);
    if (count <= widget.most) return;
    final most = '${widget.most}';
    _text.value = TextEditingValue(
      text: most,
      selection: TextSelection.collapsed(offset: most.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.name;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppTheme.dividerStrong),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _button(
            Icons.remove_rounded,
            'One less $name',
            () => _step(-1),
            Key('back-less-${widget.id}'),
          ),
          SizedBox(
            width: 46,
            child: TextField(
              key: Key('back-${widget.id}'),
              controller: _text,
              focusNode: _focus,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              textAlign: TextAlign.center,
              onChanged: _typed,
              onSubmitted: (_) => _focus.unfocus(),
              style: posFigures.copyWith(fontSize: 17, color: KhataPaint.ink),
              cursorColor: KhataPaint.pen,
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 10),
                semanticCounterText: 'How many $name came back',
                counterText: '',
              ),
            ),
          ),
          _button(
            Icons.add_rounded,
            'One more $name',
            widget.value < widget.most ? () => _step(1) : null,
            Key('back-more-${widget.id}'),
          ),
        ],
      ),
    );
  }

  Widget _button(IconData icon, String tooltip, VoidCallback? onTap, Key key) =>
      SizedBox.square(
        dimension: 44,
        child: IconButton(
          key: key,
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          onPressed: onTap,
          icon: Icon(
            icon,
            size: 20,
            color: onTap == null
                ? KhataPaint.quiet.withValues(alpha: .4)
                : AppTheme.primaryColor,
          ),
        ),
      );
}

/// It is written down. What has to be done with the hands now stands there large:
/// the money is still in the drawer.
class _Written extends StatefulWidget {
  const _Written({required this.note, required this.back});

  final InvoiceModel note;
  final GoodsBack back;

  @override
  State<_Written> createState() => _WrittenState();
}

class _WrittenState extends State<_Written> {
  bool _busy = false;

  InvoiceModel get note => widget.note;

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

  @override
  Widget build(BuildContext context) {
    final settings = context.read<BillingSettingsProvider>().settings;
    final symbol = Money.symbolOrFallback(settings.currencySymbol);
    final paid = note.payments.firstOrNull;
    final kept = paid?.method == MoneyWay.advance;
    final who = widget.back.who;
    final amount = Money.short(symbol, note.amountPaid);
    final goods = note.items.any((item) => item.productId.isNotEmpty);
    final (icon, words) = switch (paid) {
      null => (
        Icons.menu_book_rounded,
        '${Money.short(symbol, note.grandTotal)} less to pay for $who',
      ),
      _ when kept => (
        Icons.savings_rounded,
        '$amount is kept for $who. It pays the next bill.',
      ),
      final paid => (
        Icons.payments_rounded,
        'Give $who $amount '
            '${(MoneyBack.values.asNameMap()[paid.method] ?? MoneyBack.cash).words}',
      ),
    };
    return PopScope<InvoiceModel>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, note);
      },
      child: PosPanel(
        title: goods ? 'The goods are back' : 'It is written down',
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        footer: ShimmerButton(
          key: const Key('back-done'),
          label: 'Done',
          onPressed: () => Navigator.pop(context, note),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Icon(icon, size: 34, color: AppTheme.success(context)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      words,
                      key: const Key('back-words'),
                      style: AppTheme.display(
                        21,
                        color: AppTheme.textPri(context),
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Written down as ${note.invoiceNumber}.'
              '${!goods
                  ? ''
                  : widget.back.allBroken.isEmpty
                  ? ' The goods are in your stock again.'
                  : widget.back.hasGoodOnes
                  ? ' The good ones are in your stock again.'
                  : ''}'
              '${goods ? widget.back.brokenWords : ''}',
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _run(
                            () => shareInvoiceOnWhatsApp(
                              context,
                              note,
                              settings: settings,
                            ),
                            'It is written down, but WhatsApp did not open.',
                          ),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: const Text('WhatsApp'),
                  ),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                            await BillingPdfService().printByFormat(
                              note,
                              settings,
                              await InvoicePrintPrefs.loadInvoiceFormat(),
                            );
                          }, 'It is written down, but it did not print.'),
                    icon: const Icon(Icons.print_rounded, size: 18),
                    label: const Text('Print'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
