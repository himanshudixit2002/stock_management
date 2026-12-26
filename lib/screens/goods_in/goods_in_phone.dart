import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../models/goods_draft.dart';
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/brought_before.dart';
import '../../services/goods_sums.dart';
import '../../services/total_check.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_search.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_barcode.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/page_scaffold.dart';
import '../returns/widgets/back_with_van.dart';
import 'goods_in_controller.dart';
import 'goods_in_screen.dart';
import 'line_keys.dart';
import 'widgets/goods_rows.dart';
import 'widgets/line_panel.dart';
import 'widgets/paste_list.dart';
import 'widgets/their_bill_panel.dart';
import 'widgets/van_and_shelf.dart';
import 'widgets/who_came.dart';

/// The delivery on a phone: who came, what came, and at the bottom the search and
/// the one button. Numbers are typed on a pad that slides over the list.
class GoodsInPhone extends StatefulWidget {
  const GoodsInPhone({super.key, required this.page});

  final GoodsInPageState page;

  @override
  State<GoodsInPhone> createState() => _GoodsInPhoneState();
}

class _GoodsInPhoneState extends State<GoodsInPhone> {
  GoodsInPageState get page => widget.page;
  GoodsInController get c => page.c;

  final _words = TextEditingController();
  final _wordsFocus = FocusNode();
  final _scroll = ScrollController();

  /// The line whose numbers are being typed.
  LineKeys? _keys;
  bool _typesBill = false;

  /// The last thing came out of the camera, so the next one does too.
  bool _byCamera = false;

  @override
  void initState() {
    super.initState();
    if (page.isAlone) {
      final line = c.draft.lines.firstOrNull;
      if (line != null) _keys = _keysFor(line);
    }
    // All there is to do is to type what it says.
    _typesBill = c.onlyTheirBill && c.shop.seesPrices;
  }

  @override
  void dispose() {
    _words.dispose();
    _wordsFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  BroughtBefore? _lastOf(DraftLine line) =>
      c.known.where((one) => one.product.id == line.productId).firstOrNull;

  LineKeys _keysFor(DraftLine line) {
    final last = _lastOf(line)?.pieces ?? 0;
    return LineKeys(
      line,
      // Whole boxes the last time, so probably boxes again.
      inBoxes: line.hasBox && last > 0 && last % line.inBox == 0,
    );
  }

  void _type(DraftLine line) {
    page.hush();
    _wordsFocus.unfocus();
    _words.clear();
    // Written down by a helper, or read off a list: first which product it is.
    if (line.isNote && (c.finishes || line.said.isNotEmpty)) {
      unawaited(_whatWasIt(line));
      return;
    }
    setState(() {
      _typesBill = false;
      _keys = c.finishes
          ? LineKeys(line, slot: Slot.price).pricePer(
              line.price != null || line.paid.boxes == 0
                  ? line.per
                  : PriceFor.box,
            )
          : _keysFor(line);
    });
  }

  Future<void> _whatWasIt(DraftLine line) async {
    final next = await page.whatWasIt(line);
    if (next == null || !mounted || next.isNote) return;
    if (c.finishes || !next.counts) _type(next);
  }

  void _onKeys(LineKeys keys) {
    setState(() => _keys = keys);
    c.change(keys.line);
  }

  /// The pad goes. A line on which nothing was typed goes with it, unless it was
  /// asked for on an order.
  void _closePad({bool keepsLine = false}) {
    final line = _keys?.line;
    setState(() => _keys = null);
    if (keepsLine || line == null || line.counts || line.asked != null) return;
    c.remove(line.id);
  }

  Future<void> _next() async {
    final keys = _keys!;
    if (keys.problem != null) {
      unawaited(HapticFeedback.heavyImpact());
      return;
    }
    if (page.isAlone && c.draft.lines.length == 1) {
      if (!keys.line.counts) return;
      await page.putIn();
      return;
    }
    if (c.finishes) {
      final next = c.nextWithoutPrice(keys.line.id);
      setState(() => _keys = null);
      if (next != null) _type(next);
      return;
    }
    if (keys.line.counts) page.sounds.scanned();
    c.looked(keys.line);
    _closePad();
    if (_byCamera) await _scan();
  }

  void _pick(ProductModel product) {
    final line = c.take(product);
    _type(line);
  }

  Future<void> _scan() async {
    final code = await page.scanCode();
    if (!mounted) return;
    setState(() => _byCamera = code != null);
    if (code != null) await _code(code);
  }

  /// A code from the camera, or from a scanner that types into the search.
  Future<void> _code(String code) async {
    final found = page.withCode(code);
    if (found.length == 1) {
      page.sounds.scanned();
      // A carton counts at once. Of single packs nobody scans forty: there the
      // number is typed.
      packInCarton(code) == null
          ? _pick(found.single)
          : _type(page.takeScanned(code, found.single));
      return;
    }
    page.sounds.rejected();
    if (found.length > 1) {
      // Two products with one code: the names say which.
      _words.text = code;
      setState(() {});
      return;
    }
    final line = await page.newThing(barcode: code);
    if (line != null && mounted) _type(line);
  }

  Future<void> _new(String name) async {
    final line = await page.newThing(name: name);
    if (line == null || !mounted) return;
    line.counts ? setState(_words.clear) : _type(line);
  }

  /// More than one line came at once: a list out of WhatsApp. A new line at the end
  /// is Enter, on keyboards that have nothing else.
  void _onWords(String text) {
    if (!text.contains('\n')) {
      setState(() {});
      return;
    }
    if (text.trim().contains('\n') && _takeList(text)) return;
    _words.text = text.trim().replaceAll(RegExp(r'\s*\n\s*'), ' ');
    setState(() {});
    _submitWords(_words.text);
  }

  /// Puts a whole list on the list. False when it says nothing with a number.
  bool _takeList(String text) {
    final lines = page.takeWords(text);
    if (lines == 0) return false;
    setState(_words.clear);
    page.tell(
      lines == 1 ? 'One line is on the list.' : '$lines lines are on the list.',
    );
    return true;
  }

  Future<void> _paste() async {
    final text = await askList(context);
    if (text == null || !mounted || _takeList(text)) return;
    page.tell('Nothing in it looks like goods with a number.');
  }

  void _submitWords(String text) {
    final words = text.trim();
    if (words.isEmpty) return;
    if (page.withCode(words).isNotEmpty) {
      _words.clear();
      unawaited(_code(words));
      return;
    }
    // "maggi 24 pcs 12.50" says all of it at once.
    if (page.takeWords(words) > 0) {
      setState(_words.clear);
      return;
    }
    final found = _find(words);
    if (found.isNotEmpty) _pick(found.first);
  }

  List<ProductModel> _find(String words) => [
    for (final hit in searchProductsRanked(
      context.read<ProductProvider>().analyticsProducts,
      words,
      limit: 12,
    ))
      hit.product,
  ];

  /// The row that was ticked last, and when. The second tap of a double tap is no
  /// wish to change its number.
  (String, DateTime) _ticked = ('', DateTime(0));

  void _asLastTime(BroughtBefore one) {
    if (one.pieces <= 0) {
      _pick(one.product);
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    page.sounds.scanned();
    c.takeAsLastTime(one);
    _ticked = (one.product.id, DateTime.now());
  }

  void _openLine(DraftLine line) {
    final (id, at) = _ticked;
    if (id == line.productId &&
        DateTime.now().difference(at) < const Duration(milliseconds: 450)) {
      return;
    }
    _type(line);
  }

  /// More of what they usually bring than anybody reads.
  static const _usualAtFirst = 30;
  bool _showsAllUsual = false;

  void _remove(DraftLine line) {
    setState(() => _keys = null);
    final undo = c.remove(line.id);
    // The pad is on its way down, and the foot comes back under it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showUndoSnackBar(
        context,
        '${line.name} is off the list',
        undo,
        foot: page.footHeight,
      );
    });
  }

  // --- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final keys = _keys;
    final panel = keys != null || _typesBill;
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: !panel || page.isAlone,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        _typesBill ? setState(() => _typesBill = false) : _closePad();
      },
      child: PageScaffold(
        backgroundColor: AppTheme.bg(context),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          scrolledUnderElevation: 0,
          title: AppBarTitleRow(
            icon: Icons.local_shipping_rounded,
            color: AppTheme.successColor,
            title: c.finishes ? page.finishing.title : 'Goods came in',
          ),
          actions: [
            if (page.photos.isNotEmpty)
              IconButton(
                tooltip: 'Look at the bill',
                onPressed: page.lookAtPhotos,
                icon: const Icon(Icons.receipt_long_rounded),
              ),
            if (!c.finishes &&
                page.user.hasPermission(AppPermissions.useFastPos) &&
                pageIsOpen(context, AppRoutes.fastPos))
              IconButton(
                tooltip: 'Bill a customer. This list waits here',
                onPressed: page.billACustomer,
                icon: const Icon(Icons.point_of_sale_rounded),
              ),
            if (!c.finishes &&
                (c.draft.lines.isNotEmpty ||
                    pageIsOpen(context, AppRoutes.goodsCame)))
              PopupMenuButton<VoidCallback>(
                tooltip: 'More',
                onSelected: (go) => go(),
                itemBuilder: (context) => [
                  if (pageIsOpen(
                    this.context,
                    AppRoutes.goodsCame,
                    listen: false,
                  ))
                    PopupMenuItem(
                      value: page.earlier,
                      child: const Text('Old deliveries'),
                    ),
                  if (c.draft.lines.isNotEmpty)
                    PopupMenuItem(
                      value: () => unawaited(_paste()),
                      child: const Text('Paste a list'),
                    ),
                  if (c.draft.things > 0) ...[
                    PopupMenuItem(
                      value: c.beginAnother,
                      child: const Text('Another van came'),
                    ),
                    PopupMenuItem(
                      value: page.clearList,
                      child: const Text('Empty this list'),
                    ),
                  ],
                ],
              ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: page.saving,
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: _words.text.trim().isEmpty
                        ? _list(context, room: panel ? 380 : 16, typing: typing)
                        : _found(context, _words.text.trim()),
                  ),
                  if (!panel) _foot(context, typing: typing),
                ],
              ),
              if (panel)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: page.isAlone
                        ? null
                        : _typesBill
                        ? () => setState(() => _typesBill = false)
                        : _closePad,
                    child: ColoredBox(
                      color: AppTheme.toyInk.withValues(alpha: .28),
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.bottomCenter,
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
                  child: _typesBill
                      ? TheirBillPanel(
                          key: const ValueKey('bill'),
                          controller: c,
                          symbol: Money.symbolOf(context),
                          onClose: () => setState(() => _typesBill = false),
                        )
                      : keys != null
                      ? _pad(context, keys)
                      : const SizedBox.shrink(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pad(BuildContext context, LineKeys keys) {
    final line = keys.line;
    final alone = page.isAlone && c.draft.lines.length == 1;
    return LinePanel(
      key: ValueKey(line.id),
      keys: keys,
      onKeys: _onKeys,
      onNext: _next,
      busy: page.saving,
      onClose: alone ? () => Navigator.maybePop(context) : _closePad,
      onlyPrice: c.finishes,
      onSomethingElse: c.draft.isRead
          ? () {
              setState(() => _keys = null);
              unawaited(_whatWasIt(line));
            }
          : null,
      onRemove: alone || c.finishes || !line.counts
          ? null
          : () => _remove(line),
      nextLabel: alone
          ? line.counts
                ? 'Put ${LineKeys.wordsOf(line, line.paid)} in stock'
                : 'Put in stock'
          : _byCamera
          ? 'Next, scan again'
          : 'Next',
      // There from the beginning, or the keys would jump up under the finger.
      onOther: alone ? () => _closePad(keepsLine: true) : null,
      symbol: Money.symbolOf(context),
      product: c.productById(line.productId),
      last: _lastOf(line),
      lastPrice: c.lastPriceOf(line),
      isTold: c.isPriceTold(line),
      seesPrices: c.shop.seesPrices,
      above: alone
          ? WhoAndWhere(
              controller: c,
              onWho: page.chooseSupplier,
              onWhere: page.choosePlace,
            )
          : null,
    );
  }

  List<OnShelf> get _shelf => [
    for (final line in c.draft.counted.toList().reversed)
      onShelf(line, c.productById(line.productId)),
  ];

  Widget _list(
    BuildContext context, {
    required double room,
    required bool typing,
  }) {
    final draft = c.draft;
    final symbol = Money.symbolOf(context);
    final known = c.finishes || draft.orderId.isNotEmpty
        ? const <BroughtBefore>[]
        : c.known;
    final usual = _showsAllUsual ? known : known.take(_usualAtFirst).toList();
    final lineOf = {for (final line in draft.lines) line.productId: line};
    final theirs = {for (final one in usual) one.product.id};
    // What they usually bring keeps its place and gets a tick. When rows moved
    // with every tap, the next tap landed on another product.
    final lines = [
      for (final line in draft.lines)
        if (!theirs.contains(line.productId)) line,
    ];
    final low = MediaQuery.sizeOf(context).height < 700;
    final asked = draft.lines.where((l) => l.asked != null).toList();
    final short = asked.any((l) => l.pieces < (l.asked ?? 0));
    Widget row(DraftLine line, {bool ticked = false}) => GoodsLineRow(
      key: ValueKey(line.id),
      line: line,
      product: c.productById(line.productId),
      amount: c.amountOf(line),
      lastPrice: c.lastPriceOf(line),
      isTold: c.isPriceTold(line),
      symbol: symbol,
      ticked: ticked,
      onTap: () => _openLine(line),
      onCame: line.asked == null
          ? null
          : (came) => c.change(line.copyWith(came: came)),
    );
    return ListView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        4,
        Responsive.horizontalPadding(context),
        room,
      ),
      children: [
        if (!typing) ...[
          VanAndShelf(
            things: _shelf,
            letter: draft.vendorName,
            load: draft.orderId.isEmpty
                ? (draft.counted.isEmpty ? 2 : 1)
                : asked.where((l) => !l.came).length,
            height: low ? 88 : 112,
          ),
          const SizedBox(height: 12),
        ],
        for (final other in c.others)
          OtherVan(draft: other, onOpen: () => c.open(other)),
        ListNotes(
          open: c.finishes ? 0 : draft.open.length,
          sameBill: page.sameBill,
          onForgetSame: page.forgetSameBill,
          onSeeSame: page.seeSameBill,
          onNextOpen: () => _type(draft.open.first),
        ),
        if (draft.vendorName.isEmpty)
          WhoCame(
            key: GuidePart.whoCame,
            suppliers: c.suppliers,
            onPick: (vendor) => c.chooseSupplier(vendor.id, vendor.name),
            onOther: page.chooseSupplier,
          )
        else
          WhoAndWhere(
            controller: c,
            onWho: draft.orderId.isEmpty ? page.chooseSupplier : null,
            onWhere: c.finishes ? null : page.choosePlace,
          ),
        for (final (i, order) in c.askedOfThem.indexed)
          AskedOfThem(
            order: order,
            isNext: i == 0 && draft.things == 0,
            onCame: () => page.countAgainst(order),
          ),
        if (!c.finishes)
          BackWithVan(
            supplierId: draft.vendorId,
            padding: const EdgeInsets.only(top: 10),
          ),
        if (draft.vendorName.isEmpty && _hasPlaces(context)) ...[
          const SizedBox(height: 10),
          WhoAndWhere(controller: c, onWhere: page.choosePlace),
        ],
        if (lines.isNotEmpty) ...[
          _title(
            context,
            c.finishes
                ? 'What came'
                : draft.orderId.isEmpty
                ? 'On the list'
                : 'What you asked for',
          ),
          GoodsRows(
            children: [
              // The last one on top: it is the one they want to look at.
              for (final line
                  in draft.orderId.isEmpty && !c.finishes && !draft.isRead
                      ? lines.reversed
                      : lines)
                row(line),
            ],
          ),
          if (short) _restOfIt(context),
        ],
        if (usual.isNotEmpty) ...[
          _title(context, '${draft.vendorName} usually brings'),
          GoodsRows(
            key: GuidePart.usuallyBrings,
            children: [
              for (final one in usual)
                if (lineOf[one.product.id] case final line?)
                  row(line, ticked: line.counts)
                else
                  UsualRow(
                    key: ValueKey('usual-${one.product.id}'),
                    one: one,
                    onAsLast: () => _asLastTime(one),
                    onTap: () => _pick(one.product),
                  ),
            ],
          ),
          if (usual.length < known.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: AppTheme.flushText,
                onPressed: () => setState(() => _showsAllUsual = true),
                child: Text('Show all ${known.length}'),
              ),
            ),
        ],
        if (draft.lines.isEmpty && !c.finishes) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              if (page.readsBills)
                OutlinedButton.icon(
                  onPressed: page.readBill,
                  icon: const Icon(Icons.document_scanner_rounded, size: 20),
                  label: const Text('Take a photo of their bill'),
                ),
              OutlinedButton.icon(
                onPressed: _paste,
                icon: const Icon(Icons.content_paste_rounded, size: 20),
                label: const Text('Paste a list'),
              ),
            ],
          ),
        ],
        if (usual.isEmpty && draft.lines.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Text(
              'Type a name below, or scan it. The list stays here when a '
              'customer comes in between.',
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
      ],
    );
  }

  bool _hasPlaces(BuildContext context) =>
      context.watch<SettingsProvider>().locations.length > 1;

  Widget _title(BuildContext context, String words) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 18, 0, 8),
    child: Semantics(
      container: true,
      header: true,
      child: Text(words, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  /// Some of what was asked for is not here.
  Widget _restOfIt(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          'Some of it did not come.',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        RestOfIt(isComing: c.draft.restIsComing, onChanged: c.setRestIsComing),
      ],
    ),
  );

  /// What was found stands right above the field, where the thumb is.
  Widget _found(BuildContext context, String words) {
    final found = _find(words);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
          Responsive.horizontalPadding(context),
          8,
          Responsive.horizontalPadding(context),
          10,
        ),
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
              NewThingRow(
                name: c.nameIn(words),
                mayAdd: page.mayMakeNew,
                lookedForAgain: page.someAreMissing,
                onTap: () => _new(words),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _foot(BuildContext context, {required bool typing}) {
    final draft = c.draft;
    final things = draft.things;
    final check = c.check;
    final symbol = Money.symbolOf(context);
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final button = ShimmerButton(
      label: page.saving
          ? 'One moment'
          : c.finishes
          ? page.finishing.save
          : things == 1
          ? 'Put 1 thing in stock'
          : 'Put $things things in stock',
      onPressed: page.saving ? null : page.putIn,
    );
    final bill = c.shop.seesPrices
        ? _BillButton(
            total: draft.total,
            state: check?.state,
            symbol: symbol,
            onTap: () => setState(() {
              page.hush();
              _wordsFocus.unfocus();
              _typesBill = true;
            }),
          )
        : null;
    return Material(
      key: page.foot,
      color: AppTheme.surface(context),
      shape: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            10,
            Responsive.horizontalPadding(context),
            10,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!c.finishes)
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('goods-in-words'),
                        controller: _words,
                        focusNode: _wordsFocus,
                        textInputAction: TextInputAction.done,
                        // One line to look at, but the lines of a pasted list stay
                        // apart.
                        minLines: 1,
                        maxLines: 3,
                        keyboardType: TextInputType.multiline,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: draft.lines.isEmpty
                              ? 'What came? Type its name'
                              : 'What else came?',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _words.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Empty',
                                  onPressed: () => setState(_words.clear),
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 20,
                                  ),
                                ),
                          isDense: true,
                        ),
                        onChanged: _onWords,
                        onSubmitted: _submitWords,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      key: const Key('goods-in-scan'),
                      tooltip: 'Scan with the camera',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(50, 50),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusMD,
                          ),
                        ),
                      ),
                      onPressed: _scan,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    ),
                  ],
                ),
              if (things > 0 && !typing) ...[
                if (!c.finishes) const SizedBox(height: 10),
                if (bill == null)
                  button
                else if (large) ...[
                  bill,
                  const SizedBox(height: 8),
                  button,
                ] else
                  Row(
                    children: [
                      Expanded(flex: 4, child: bill),
                      const SizedBox(width: 10),
                      Expanded(flex: 6, child: button),
                    ],
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The total of their bill, and whether it says the same as the list.
class _BillButton extends StatelessWidget {
  const _BillButton({
    required this.total,
    required this.state,
    required this.symbol,
    required this.onTap,
  });

  final double? total;
  final TotalState? state;
  final String symbol;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final right = state == TotalState.right;
    final color = total == null
        ? AppTheme.primaryText(context)
        : right
        ? AppTheme.success(context)
        : AppTheme.warning(context);
    return OutlinedButton(
      key: const Key('goods-in-bill'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        side: BorderSide(
          color: total == null ? AppTheme.dividerStrongC(context) : color,
        ),
        foregroundColor: color,
      ),
      onPressed: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (total != null) ...[
            Icon(
              right ? Icons.check_circle_rounded : Icons.error_outline_rounded,
              size: 18,
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              total == null ? 'Their bill' : Money.short(symbol, total!),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
