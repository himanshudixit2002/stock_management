import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../models/billing_settings_model.dart';
import '../../models/invoice_model.dart';
import '../../models/product_model.dart';
import '../../providers/price_list_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/bill_words.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../utils/product_search.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/khata/khata_data.dart' show askOwner;
import '../../widgets/khata/khata_paper.dart' show KhataPaint;
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../goods_in/widgets/goods_rows.dart' show FoundRow, GoodsRows;
import '../pos/widgets/pos_ui.dart';
import '../stock/widgets/slips_here.dart' show slipWaits;
import 'bill_form.dart';
import 'bill_keys.dart';
import 'new_bill_page.dart';
import 'widgets/bill_goods.dart';
import 'widgets/bill_leaf.dart';
import 'widgets/bill_line_pad.dart';
import 'widgets/bill_more.dart';
import 'widgets/bill_pay.dart';
import 'widgets/bill_tray.dart';
import 'widgets/bill_who.dart';

/// A new bill on a phone: the paper above, and under it the answers to one
/// question after the other. Who buys, what they take, is it paid.
class NewBillPhone extends StatefulWidget {
  const NewBillPhone({super.key, required this.page});

  final NewBillPageState page;

  @override
  State<NewBillPhone> createState() => _NewBillPhoneState();
}

class _NewBillPhoneState extends State<NewBillPhone> {
  NewBillPageState get page => widget.page;
  BillForm get form => page.form;

  final _words = TextEditingController();
  final _wordsFocus = FocusNode();
  final _scroll = ScrollController();

  /// The line whose numbers are being typed.
  BillKeys? _keys;

  /// The last question is open. With goods and prices agreed on before, it is the
  /// only one, and the page begins with it.
  late bool _pays =
      page.widget.start.isAgreed &&
      form.isSale &&
      form.lines.isNotEmpty &&
      form.goodsProblem == null &&
      page.tooFew == null;

  /// So many lines were on the paper when it was drawn the last time.
  int _lines = 0;

  @override
  void dispose() {
    page.closePanel = null;
    _words.dispose();
    _wordsFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _isPlainPaper => !form.isSale;

  void _type(BillLine line, {BillSlot? slot}) {
    _wordsFocus.unfocus();
    setState(() {
      _words.clear();
      _pays = false;
      _keys = BillKeys(
        line,
        slot:
            slot ??
            (line.asksPrice && line.productId.isEmpty
                ? BillSlot.price
                : BillSlot.packs),
      );
    });
  }

  void _next() {
    final line = _keys?.line;
    if (line == null) return;
    // Without a price it is nothing yet: that comes next, before the next thing.
    if (line.asksPrice && _keys!.slot != BillSlot.price) {
      setState(() => _keys!.goTo(BillSlot.price));
      return;
    }
    if (line.pieces <= 0) return _remove(line);
    page.sounds.scanned();
    setState(() => _keys = null);
  }

  void _closePad() {
    final line = _keys?.line;
    setState(() => _keys = null);
    if (line != null && line.pieces <= 0) _remove(line);
  }

  void _remove(BillLine line) {
    setState(() => _keys = null);
    takeOffBill(context, form, line);
  }

  void _pick(ProductModel product) {
    final (line, _) = form.add(product);
    _type(line);
  }

  void _submit(String text) {
    final words = text.trim();
    if (words.isEmpty) return;
    if (page.withCode(words).isNotEmpty) {
      // A scanner typed it.
      setState(_words.clear);
      page.scanned(words);
      return;
    }
    final found = _find(words);
    found.isEmpty ? _writeOther(words) : _pick(found.first);
  }

  /// Something that is in no list: its name goes on the paper, and the pad asks
  /// what it costs.
  void _writeOther(String name) =>
      _type(form.addOther(name: name, price: 0), slot: BillSlot.price);

  List<ProductModel> _find(String words) => [
    for (final hit in searchProductsRanked(
      context.read<ProductProvider>().analyticsProducts,
      words,
      limit: 12,
    ))
      hit.product,
  ];

  void _ask() {
    _wordsFocus.unfocus();
    if (form.goodsProblem != null || page.tooFew != null) {
      return page.say(form.goodsProblem ?? page.tooFew!);
    }
    if (_isPlainPaper) {
      unawaited(page.save());
      return;
    }
    setState(() => _pays = true);
  }

  Future<void> _more() => showPosPanel<void>(
    context,
    builder: (_) => ListenableBuilder(
      listenable: form,
      builder: (context, _) => PosPanel(
        title: 'More about this bill',
        footer: FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
        child: BillMore(form: form, settings: page.settings),
      ),
    ),
  );

  Future<void> _askPlace() async {
    final place = await askBillPlace(
      context,
      places: page.places,
      now: form.place,
      title: 'Where do the goods leave from?',
    );
    if (place != null) form.place = place;
  }

  /// What was written last is in view: the paper grows at its foot.
  void _follow() {
    final many = form.lines.length;
    if (many > _lines) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        final end = _scroll.position.maxScrollExtent;
        reduceMotion(context)
            ? _scroll.jumpTo(end)
            : unawaited(
                _scroll.animateTo(
                  end,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                ),
              );
      });
    }
    _lines = many;
  }

  // --- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final keys = _keys;
    final panel = keys != null || _pays;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final words = _words.text.trim();
    _follow();
    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: AppBarTitleRow(
          icon: Icons.receipt_long_rounded,
          color: AppTheme.primary(context),
          title: _title,
        ),
        actions: [_menu()],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: words.isEmpty
                    ? _paper(context, typing: typing)
                    : _found(context, words),
              ),
              _foot(context, typing: typing || words.isNotEmpty),
            ],
          ),
          if (panel)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: page.saving
                    ? null
                    : _pays
                    ? () => setState(() => _pays = false)
                    : _closePad,
                child: ColoredBox(
                  color: AppTheme.toyInk.withValues(alpha: .28),
                ),
              ),
            ),
          Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: AnimatedSwitcher(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, run) => SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 1),
                    end: Offset.zero,
                  ).animate(run),
                  child: child,
                ),
                child: _pays
                    ? _payPanel(context)
                    : keys != null
                    ? BillLinePad(
                        key: ObjectKey(keys.line),
                        form: form,
                        keys: keys,
                        settings: page.settings,
                        places: page.places,
                        onChanged: () => setState(() {}),
                        onNext: _next,
                        onClose: _closePad,
                        onRemove: () => _remove(keys.line),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String get _title => form.draft != null
      ? 'Finish the bill'
      : form.isSale
      ? 'New bill'
      : paperNameOf(form.kind);

  Widget _menu() => PopupMenuButton<VoidCallback>(
    tooltip: 'More',
    onSelected: (go) => go(),
    itemBuilder: (context) => [
      PopupMenuItem(
        value: _more,
        child: const Text('Discount, day, note, transport'),
      ),
      if (form.lines.isNotEmpty)
        PopupMenuItem(
          value: page.finishLater,
          child: const Text('Finish it later'),
        ),
      if (form.draft == null && !page.widget.start.hasPurpose)
        PopupMenuItem(
          value: page.chooseKind,
          child: const Text('Another kind of paper'),
        ),
    ],
  );

  Widget _paper(BuildContext context, {required bool typing}) {
    final settings = page.settings;
    final shorts = form.shorts;
    final bill = form.written();
    final several = page.places.isNotEmpty;
    String money(double value) => Money.withSymbol(page.symbol, value);
    final customer = form.customer;
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...newBillNotices(context, page),
                BillLeaf(
                  title: paperNameOf(form.kind),
                  end: AppDates.shortDay.format(form.date),
                  children: [
                    BillWhoLine(
                      name: form.partyName,
                      asks: !form.knowsWho && form.lines.isEmpty,
                      line: customer == null
                          ? form.buyerPhone
                          : page.lineOf(customer),
                      onTap: page.chooseCustomer,
                    ),
                    const LeafRule(strong: true),
                    for (final (i, line) in form.lines.indexed) ...[
                      if (i > 0) const LeafRule(),
                      LeafRow(
                        key: ObjectKey(line),
                        name: line.name,
                        line: billLineWords(line, page.symbol),
                        asks: line.asksPrice ? 'Write a price' : '',
                        amount: money(line.amount),
                        isNew: i >= _drawn,
                        onTap: () => _type(line),
                        under: switch (shorts[line]) {
                          null => null,
                          final short => BillShortNote(
                            form: form,
                            line: line,
                            short: short,
                            severalPlaces: several,
                            isAllowed: settings.allowSaleBeyondStock,
                            onPaper: true,
                          ),
                        },
                      ),
                    ],
                    if (form.lines.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 16, 16, 22),
                        child: Text(
                          'Nothing on it yet.',
                          style: TextStyle(
                            fontSize: 14.5,
                            color: KhataPaint.quiet,
                          ),
                        ),
                      )
                    else ...[
                      const LeafRule(strong: true),
                      ...billSums(bill, settings, page.symbol),
                    ],
                  ],
                ),
                if (form.lines.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  BillMoreRow(
                    words: billMoreWords(form, page.symbol),
                    onTap: _more,
                  ),
                ],
                if (several && form.movesGoods && form.lines.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('bill-place'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                      ),
                      onPressed: _askPlace,
                      icon: const Icon(Icons.place_rounded, size: 19),
                      label: Text('Goods leave from ${form.place}'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Lines that were there when the page opened are not written anew.
  int get _drawn => _known;
  int _known = 0;

  @override
  void didUpdateWidget(NewBillPhone old) {
    super.didUpdateWidget(old);
    _known = _lines;
  }

  @override
  void initState() {
    super.initState();
    _lines = _known = form.lines.length;
    page.closePanel = _back;
  }

  /// Back closes the pad, or the last question, before it leaves the bill.
  bool _back() {
    if (_pays) {
      setState(() => _pays = false);
    } else if (_keys != null) {
      _closePad();
    } else if (_words.text.isNotEmpty) {
      setState(_words.clear);
    } else {
      return false;
    }
    return true;
  }

  /// What was found stands right above the field, where the thumb is.
  Widget _found(BuildContext context, String words) {
    final found = _find(words);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          children: [
            GoodsRows(
              key: GuidePart.found,
              children: [
                for (final product in found)
                  FoundRow(
                    key: ValueKey('found-${product.id}'),
                    product: product,
                    onTap: () => _pick(product),
                  ),
                if (found.length < 4)
                  _OtherRow(name: words, onTap: () => _writeOther(words)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _foot(BuildContext context, {required bool typing}) {
    final customer = form.customer;
    // People come first, until there is an answer or the first thing is on it.
    final asksWho = !form.knowsWho && (form.lines.isEmpty || _isPlainPaper);
    final goods = asksWho ? const <ProductModel>[] : page.offers(most: 24);
    final rows =
        MediaQuery.sizeOf(context).height >= 740 &&
            MediaQuery.textScalerOf(context).scale(10) <= 11.5
        ? 2
        : 1;
    final tray = typing
        ? null
        : asksWho
        ? BillTray(
            key: GuidePart.whoBuys,
            title: 'Who buys?',
            rows: rows,
            children: peopleTiles(
              people: page.buyers(context),
              lineOf: page.lineOf,
              onPick: form.setCustomer,
              onOther: page.chooseCustomer,
              onWalkIn: _isPlainPaper ? null : () => form.setCustomer(null),
            ),
          )
        : goods.isEmpty
        ? null
        : BillTray(
            key: GuidePart.oftenTaken,
            rows: rows,
            title: customer == null || form.habits.last == null
                ? 'Sold most here'
                : '${customer.name} often takes',
            children: goodsTiles(
              form: form,
              goods: goods,
              onOpen: _type,
              onSame: page.sameAgain,
            ),
          );
    return Material(
      color: AppTheme.surface(context),
      shape: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 10),
                if (tray != null) ...[tray, const SizedBox(height: 6)],
                Padding(
                  // It keeps its cursor while things come and go around it.
                  key: const ValueKey('search'),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _search(context),
                ),
                if (!typing && page.said != null && !_pays)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: BillSaid(page: page),
                  ),
                if (!typing && form.lines.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: _mainButton(),
                  ),
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _search(BuildContext context) => Row(
    children: [
      Expanded(
        child: TextField(
          key: const Key('bill-words'),
          controller: _words,
          focusNode: _wordsFocus,
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: form.lines.isEmpty
                ? 'What do they take? Type its name'
                : 'Something else? Type its name',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _words.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Empty',
                    onPressed: () => setState(_words.clear),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
            isDense: true,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: _submit,
        ),
      ),
      const SizedBox(width: 8),
      IconButton.filledTonal(
        key: const Key('bill-scan'),
        tooltip: 'Scan with the camera',
        style: IconButton.styleFrom(
          minimumSize: const Size(50, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          ),
        ),
        onPressed: page.scan,
        icon: const Icon(Icons.qr_code_scanner_rounded),
      ),
    ],
  );

  Widget _mainButton() => page.mayMoveGoods
      ? ShimmerButton(
          key: const Key('bill-next'),
          label: page.saving
              ? 'One moment'
              : _isPlainPaper
              ? form.saveWords(page.money)
              : '${page.money(form.total)}, is it paid?',
          height: 50,
          onPressed: page.saving ? null : _ask,
        )
      : ShimmerButton(
          key: const Key('bill-next'),
          label: page.saving ? 'One moment' : 'Leave it for the owner',
          height: 50,
          onPressed: page.saving ? null : page.finishLater,
        );

  Widget _payPanel(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Material(
      key: const ValueKey('pay'),
      color: AppTheme.surface(context),
      elevation: 12,
      shadowColor: AppTheme.toyInk.withValues(alpha: .4),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppTheme.radiusLG),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * .86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        container: true,
                        header: true,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: Money.withSymbol(
                                    page.symbol,
                                    form.total,
                                  ),
                                  style: AppTheme.display(
                                    26,
                                    color: AppTheme.textPri(context),
                                  ),
                                ),
                                TextSpan(
                                  text: '  Is it paid?',
                                  style: AppTheme.display(
                                    18,
                                    color: AppTheme.textSec(context),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Back to the goods',
                      onPressed: page.saving
                          ? null
                          : () => setState(() => _pays = false),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
                  child: AbsorbPointer(
                    absorbing: page.saving,
                    child: BillPay(
                      form: form,
                      settings: page.settings,
                      sentBefore: page.sentBefore,
                      onChooseCustomer: page.chooseCustomer,
                      onChangeLimit: page.changeLimit,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (page.said != null) ...[
                      BillSaid(page: page),
                      const SizedBox(height: 10),
                    ],
                    ShimmerButton(
                      key: const Key('bill-save'),
                      label: page.saving
                          ? 'One moment'
                          : form.saveWords(page.money),
                      onPressed: page.saving || form.mustPayNow
                          ? null
                          : page.save,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A name that is in no list, written on the bill as it is.
class _OtherRow extends StatelessWidget {
  const _OtherRow({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    key: const Key('bill-other'),
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
      child: Row(
        children: [
          ProductAvatar(look: ProductLook.named(name), size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Write "$name" on the bill',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  'It is not in your list. Next, its price',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.edit_rounded, color: AppTheme.primaryText(context)),
        ],
      ),
    ),
  );
}

/// Why it was not saved, and what can be done.
class BillSaid extends StatelessWidget {
  const BillSaid({super.key, required this.page});

  final NewBillPageState page;

  @override
  Widget build(BuildContext context) => PosNotice(
    page.said!,
    tone: PosTone.danger,
    actionLabel: page.saidAction?.$1,
    onAction: page.saidAction?.$2,
  );
}

/// What has to be known before anything is typed.
List<Widget> newBillNotices(BuildContext context, NewBillPageState page) {
  final prices = context.watch<PriceListProvider>();
  Widget notice(PosNotice what) =>
      Padding(padding: const EdgeInsets.only(bottom: 10), child: what);
  return [
    if (!page.mayMoveGoods)
      notice(
        PosNotice(
          'You may not take goods out of the stock. Write the bill and leave it, '
          'or ${_small(askOwner(context))} to let you.',
          tone: PosTone.warning,
        ),
      ),
    if (page.theirSlip(context) case final slip?)
      notice(
        PosNotice(
          slipWaits(slip),
          actionLabel: 'Put it on the bill',
          onAction: () => page.takeSlip(slip),
        ),
      ),
    // Without them every price is the usual one, also for somebody who was
    // promised less.
    if (prices.loadFailed && page.form.customer != null)
      notice(
        PosNotice(
          'The special prices did not load. These are the usual prices: look if '
          'they are right for ${page.form.partyName}.',
          tone: PosTone.warning,
        ),
      ),
  ];
}

String _small(String words) =>
    words.isEmpty ? words : words[0].toLowerCase() + words.substring(1);

/// "2 box at ₹96 a box, 10% off".
String billLineWords(BillLine line, String symbol) => [
  '${line.wordsOf(line.pieces)} at ${Money.short(symbol, line.shownPrice)}'
      '${line.hasPacks ? ' ${line.priceWords}' : ''}',
  if (line.discountPercent > 0) '${plainNumber(line.discountPercent)}% off',
  if (line.place.isNotEmpty) 'from ${line.place}',
].join(', ');

/// The sums at the foot: only what this bill has, and then the total.
List<Widget> billSums(
  InvoiceModel bill,
  BillingSettings settings,
  String symbol,
) {
  String money(double value) => Money.withSymbol(symbol, value);
  final tax = settings.taxLabel.isEmpty ? 'Tax' : settings.taxLabel;
  return [
    if (bill.totalDiscount > 0)
      LeafSum(label: 'Off', amount: '- ${money(bill.totalDiscount)}'),
    if (bill.taxEnabled && bill.totalTax > 0)
      LeafSum(
        label: bill.taxInclusive ? '$tax in it' : tax,
        amount: money(bill.totalTax),
      ),
    if (bill.roundOff.abs() >= 0.005)
      LeafSum(
        label: 'To the full rupee',
        amount:
            '${bill.roundOff > 0 ? '+' : '-'} ${money(bill.roundOff.abs())}',
      ),
    LeafSum(label: 'Total', amount: money(bill.grandTotal), strong: true),
  ];
}
