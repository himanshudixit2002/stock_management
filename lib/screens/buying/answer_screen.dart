import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../services/buy_list_service.dart';
import '../../services/supplier_answer.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/needs_internet.dart';
import '../../utils/responsive.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/buying/chat_bubble.dart';
import '../../widgets/buying/slip_paper.dart';
import '../../widgets/buying/supplier_slip.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import 'order_words.dart';
import 'widgets/answer_line.dart';

/// "What they wrote back": the answer of a supplier is pasted, and the list says
/// line by line what it means, with their own words beside it. Nothing changes
/// before somebody has looked and says so.
class AnswerScreen extends StatefulWidget {
  const AnswerScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<AnswerScreen> createState() => _AnswerScreenState();
}

class _AnswerScreenState extends State<AnswerScreen> {
  /// More than anybody writes about a list.
  static const _most = 6000;

  final _text = TextEditingController();
  final _field = FocusNode();
  Timer? _pause;

  /// The words are being typed or changed. Otherwise they stand in a bubble.
  bool _writes = true;
  SupplierAnswer _answer = const SupplierAnswer(lines: []);

  /// What each line means, by its number: as it was read, or as somebody said.
  final Map<int, Told> _told = {};

  /// The line that is being put right.
  int? _open;
  bool _showsAll = false;
  bool _takesDay = true;
  bool _saving = false;

  @override
  void dispose() {
    _pause?.cancel();
    _text.dispose();
    _field.dispose();
    super.dispose();
  }

  PurchaseOrderModel? get _order =>
      context.read<PurchaseOrderProvider>().getOrderById(widget.orderId);

  // --- Reading ---------------------------------------------------------------

  List<AskedThing> _things(PurchaseOrderModel order) {
    final products = context.read<ProductProvider>();
    return [
      for (final (number, line) in order.numbered)
        if (number != null)
          AskedThing(
            number: number,
            product:
                products.productById(line.productId) ??
                ProductModel(
                  id: line.productId,
                  name: line.productName,
                  categoryId: '',
                  quantity: 0,
                  createdAt: order.createdAt,
                  updatedAt: order.createdAt,
                ),
            asked: line.asked,
            lastPrice: lastPriceOf(
              line,
              products.productById(line.productId),
              order.vendorId,
            ),
          ),
    ];
  }

  void _read() {
    final order = _order;
    if (order == null) return;
    final text = _text.text;
    final answer = SupplierAnswer.read(
      text.substring(0, math.min(text.length, _most)),
      _things(order),
      seesPrices: BuyRights.of(context, listen: false).seesCosts,
    );
    setState(() {
      _answer = answer;
      _open = null;
      _takesDay = true;
      _told
        ..clear()
        ..addAll({
          for (final line in answer.said) line.thing.number: Told.of(line),
        });
    });
  }

  Future<void> _paste() async {
    String? copied;
    try {
      copied = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {
      // A browser may keep it to itself.
    }
    if (!mounted) return;
    if ((copied ?? '').trim().isEmpty) {
      _field.requestFocus();
      showInfoSnackBar(
        context,
        Desk.of(context)
            ? 'Copy their message first. If it is copied, press Ctrl and V here.'
            : 'Nothing is copied yet. In the chat, press long on their message '
                  'and tap Copy. Then press long here and tap Paste.',
        duration: const Duration(seconds: 7),
      );
      return;
    }
    _text.text = copied!.trim();
    _writes = false;
    _read();
  }

  void _typed(String _) {
    _pause?.cancel();
    _pause = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _read();
    });
  }

  // --- Writing it down -------------------------------------------------------

  /// What the button writes: only lines that somebody can stand by.
  List<ToldLine> _changes(PurchaseOrderModel order) => [
    for (final (index, (number, line)) in order.numbered.indexed)
      if (_told[number] case final told? when told.counts)
        if (told.changes(line))
          ToldLine(
            index: index,
            productId: line.productId,
            quantity: told.quantityFor(line),
            price: told.price,
          ),
  ];

  Future<void> _save(PurchaseOrderModel order) async {
    if (_saving || isWithoutInternet(context)) return;
    setState(() => _saving = true);
    final orders = context.read<PurchaseOrderProvider>();
    final before = await orders.writeAnswer(
      order,
      _changes(order),
      expected: _takesDay ? _answer.comesOn : null,
    );
    if (!mounted) return;
    if (before == null) {
      setState(() => _saving = false);
      showErrorSnackBar(
        context,
        orders.errorMessage ?? 'Could not write this down.',
      );
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    showUndoSnackBar(
      context,
      'What they wrote is on the list',
      () => unawaited(orders.takeAnswerBack(before)),
    );
    Navigator.of(context).pop();
  }

  // --- The page --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final order = context.watch<PurchaseOrderProvider>().getOrderById(
      widget.orderId,
    );
    final rights = BuyRights.of(context);
    final waits =
        order != null &&
        (order.status == POStatus.sent || order.status == POStatus.partial);
    if (!waits || !rights.changeOrders) {
      return PageScaffold(
        appBar: AppBar(title: const Text('What they wrote back')),
        body: NotFoundState(
          icon: Icons.chat_rounded,
          title: waits ? 'This is not for you' : 'Nothing is on the way',
          message: waits
              ? '${context.watch<AuthProvider>().askOwner} to write this down.'
              : 'This list came already, or was called off.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }
    final twoSides = FormSides.fitsIn(context);
    final side = Responsive.horizontalPadding(context);
    final button = _button(order);
    final words = _words(order);
    final list = _text.text.trim().isEmpty && _told.isEmpty
        ? const <Widget>[]
        : [_slip(order)];
    final rest = _rest(order);
    return AppScreenScaffold(
      icon: Icons.chat_rounded,
      title: 'What they wrote back',
      maxWidth: twoSides ? FormSides.widest : 760,
      body: FormSides(
        padding: EdgeInsets.fromLTRB(side, 10, side, 28),
        main: twoSides && list.isEmpty ? [_slip(order)] : list,
        side: [...words, ...rest, const SizedBox(height: 16), ?button],
        narrow: [
          ...words,
          if (list.isNotEmpty) const SizedBox(height: 18),
          ...list,
          ...rest,
        ],
      ),
      bottomNavigationBar: twoSides || button == null
          ? null
          : BottomActionBar(
              maxWidth: 760 - side * 2,
              minimum: EdgeInsets.fromLTRB(side, 8, side, 12),
              child: button,
            ),
    );
  }

  Widget? _button(PurchaseOrderModel order) {
    if (_text.text.trim().isEmpty && _told.isEmpty) {
      return ShimmerButton(
        label: 'Paste their answer',
        icon: Icons.content_paste_rounded,
        onPressed: _paste,
      );
    }
    final changes = _changes(order).length;
    final saysSomething =
        changes > 0 ||
        _told.values.any((told) => told.counts) ||
        _answer.yesToRest ||
        _takesDay && _answer.comesOn != null;
    return ShimmerButton(
      label: changes > 1
          ? 'Write down $changes changes'
          : changes == 1
          ? 'Write down 1 change'
          : 'Write it down',
      icon: Icons.check_rounded,
      onPressed: saysSomething && !_saving ? () => _save(order) : null,
    );
  }

  /// Their message: a field to paste it in, and then a bubble as in the chat.
  List<Widget> _words(PurchaseOrderModel order) {
    if (!_writes) {
      return [
        ChatBubble(_text.text, lines: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: AppTheme.flushText,
            onPressed: () => setState(() {
              _writes = true;
              _field.requestFocus();
            }),
            icon: const Icon(Icons.edit_rounded, size: 18),
            label: const Text('Change the words'),
          ),
        ),
      ];
    }
    return [
      TextField(
        controller: _text,
        focusNode: _field,
        // On a computer they press Ctrl and V, and it has to go somewhere.
        autofocus: Desk.of(context),
        minLines: 3,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        textCapitalization: TextCapitalization.sentences,
        onChanged: _typed,
        decoration: InputDecoration(
          labelText: 'What did ${nameOf(order)} write?',
          alignLabelWithHint: true,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          hintText: '3 nahi, 5 ka rate 110, 2 sirf 4 box',
        ),
      ),
      if (_text.text.trim().isEmpty) ...[
        const SizedBox(height: 12),
        Text(
          Desk.of(context)
              ? 'Copy their message in WhatsApp and paste it here. Numbers or '
                    'names, English, Hinglish or Hindi: all of it is read.'
              : 'In WhatsApp, press long on their message and tap Copy. Numbers '
                    'or names, English, Hinglish or Hindi: all of it is read.',
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppTheme.textSec(context),
          ),
        ),
      ],
    ];
  }

  Widget _slip(PurchaseOrderModel order) {
    final symbol = Money.symbolOf(context);
    final seesCosts = BuyRights.of(context).seesCosts;
    final products = context.watch<ProductProvider>();
    final lines = [
      for (final (number, line) in order.numbered)
        if (number != null) (number, line),
    ];
    final said = [
      for (final one in lines)
        if (_told.containsKey(one.$1)) one,
    ];
    final others = [
      for (final one in lines)
        if (!_told.containsKey(one.$1)) one,
    ];
    Widget row((int, POItem) one) {
      final (number, line) = one;
      final product = products.productById(line.productId);
      return AnswerRow(
        key: ValueKey(number),
        number: number,
        line: line,
        product: product,
        told: _told[number],
        lastPrice: seesCosts
            ? lastPriceOf(line, product, order.vendorId)
            : null,
        seesCosts: seesCosts,
        symbol: symbol,
        isOpen: _open == number,
        askOwner: context.read<AuthProvider>().askOwner,
        onTap: () => setState(() => _open = _open == number ? null : number),
        onTold: (told) => setState(() {
          told == null ? _told.remove(number) : _told[number] = told;
        }),
      );
    }

    final isAll = said.length == lines.length;
    final showsOthers = _showsAll || said.isEmpty || isAll;
    return SlipPaper(
      seed: order.id.hashCode,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SlipHead(
            name: nameOf(order),
            under: [
              Text(
                said.isEmpty
                    ? _answer.yesToRest
                          ? 'They have everything'
                          : thingsOf(lines.length)
                    : isAll
                    ? 'They wrote about everything'
                    : 'They wrote about ${said.length} of '
                          '${thingsOf(lines.length)}',
              ),
            ],
          ),
          const Divider(height: 1, thickness: 1, color: SlipPaint.rule),
          SlipLines(children: [for (final one in said) row(one)]),
          if (others.isNotEmpty && said.isNotEmpty)
            SlipLine(
              height: 52,
              onTap: () => setState(() => _showsAll = !_showsAll),
              child: Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        _answer.yesToRest
                            ? 'They have the other ${others.length}'
                            : others.length == 1
                            ? 'Nothing about the other one, so it should come'
                            : 'Nothing about the other ${others.length}, so '
                                  'they should come',
                        style: const TextStyle(
                          fontSize: 14,
                          height: 1.35,
                          color: SlipPaint.quiet,
                        ),
                      ),
                    ),
                  ),
                  Icon(
                    _showsAll
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: SlipPaint.quiet,
                  ),
                ],
              ),
            ),
          if (showsOthers)
            SlipLines(children: [for (final one in others) row(one)]),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  /// The day, what was not understood, and what it comes to.
  List<Widget> _rest(PurchaseOrderModel order) {
    final day = _answer.comesOn;
    final after = _after(order);
    return [
      if (day != null) ...[
        const SizedBox(height: 12),
        GlassCard(
          child: Material(
            type: MaterialType.transparency,
            child: SwitchListTile(
              value: _takesDay,
              onChanged: (on) => setState(() => _takesDay = on),
              title: Text(
                'They come ${switch (AppDates.daysUntil(day)) {
                  0 => 'today',
                  1 => 'tomorrow',
                  _ => 'on ${AppDates.of('EEE, d MMM').format(day)}',
                }}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text('Then the app tells you when it is late'),
            ),
          ),
        ),
      ],
      if (_answer.rest.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text(
          'This was not understood: '
          '${[for (final words in _answer.rest.take(6)) '“$words”'].join(', ')}. '
          'If it is about something on the list, tap that line.',
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppTheme.textSec(context),
          ),
        ),
      ],
      if (after != null) ...[
        const SizedBox(height: 14),
        Text(
          after,
          style: TextStyle(
            fontSize: 14,
            height: 1.45,
            fontWeight: FontWeight.w600,
            color: AppTheme.warning(context),
          ),
        ),
      ],
    ];
  }

  /// What the list is afterwards, where that is not what somebody expects.
  String? _after(PurchaseOrderModel order) {
    final changes = {
      for (final change in _changes(order))
        if (change.quantity != null) change.index: change.quantity!,
    };
    if (changes.isEmpty) return null;
    final came = order.items.any((line) => line.receivedQuantity > 0);
    final comes = order.items.indexed.any(
      (one) => (changes[one.$1] ?? one.$2.quantity) > one.$2.receivedQuantity,
    );
    return comes
        ? null
        : came
        ? 'Then nothing more comes from them, and the list is finished.'
        : 'Then nothing comes from them, and the list is called off.';
  }
}
