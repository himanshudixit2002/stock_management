import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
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
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/product_search.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/desk/desk_menu_bar.dart' show KeyHint;
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../stock/widgets/stock_desk.dart' show DeskPanel;
import '../returns/widgets/back_with_van.dart';
import 'goods_in_controller.dart';
import 'goods_in_screen.dart';
import 'line_keys.dart';
import 'widgets/bill_photos.dart';
import 'widgets/desk_panels.dart';
import 'widgets/figure_field.dart';
import 'widgets/goods_rows.dart';
import 'widgets/paste_list.dart';
import 'widgets/paying.dart';
import 'widgets/their_bill_panel.dart' show BillSays;
import 'widgets/van_and_shelf.dart';
import 'widgets/what_came_field.dart';
import 'widgets/who_came.dart';

/// The delivery on a computer: a table that is filled from top to bottom without
/// the mouse, and beside it their bill and what they usually bring.
class GoodsInDesk extends StatefulWidget {
  const GoodsInDesk({super.key, required this.page});

  final GoodsInPageState page;

  @override
  State<GoodsInDesk> createState() => _GoodsInDeskState();
}

/// The fields of a line that the cursor goes through.
enum _At { boxes, pieces, free, price }

class _GoodsInDeskState extends State<GoodsInDesk> {
  GoodsInPageState get page => widget.page;
  GoodsInController get c => page.c;

  final _search = FocusNode(debugLabel: 'what came');
  final _total = FocusNode(debugLabel: 'their total');
  final _part = FocusNode(debugLabel: 'what they were given');
  final _fields = <(String, _At), FocusNode>{};
  bool _paysPart = false;

  @override
  void initState() {
    super.initState();
    c.mark();
    final paid = c.draft.paid ?? 0;
    _paysPart = paid > 0 && paid < (c.draft.total ?? 0);
    // One product was handed in: the cursor is on how many at once.
    final line = page.isAlone
        ? c.draft.lines.firstOrNull
        : c.finishes
        ? c.nextWithoutPrice('')
        : null;
    if (line != null) {
      _toCount(line);
    } else if (c.finishes) {
      _cursorTo(() => _total);
    }
  }

  @override
  void dispose() {
    for (final field in [_search, _total, _part, ..._fields.values]) {
      field.dispose();
    }
    super.dispose();
  }

  FocusNode _field(String line, _At at) => _fields.putIfAbsent((
    line,
    at,
  ), () => FocusNode(debugLabel: '${at.name} of $line'));

  /// At once, where the field is there already: who types fast has the next figure
  /// down before another picture is drawn. A line that is only just coming gets the
  /// cursor with it.
  void _cursorTo(FocusNode Function() field) {
    final node = field();
    if (node.context != null) return node.requestFocus();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) field().requestFocus();
      })
      ..ensureVisualUpdate();
  }

  void _toSearch() => _cursorTo(() => _search);

  // --- Taking ----------------------------------------------------------------

  bool _startsInBoxes(DraftLine line) {
    if (!line.hasBox) return false;
    if (!line.paid.isZero) return line.paid.boxes > 0;
    final last = c.known
        .where((one) => one.product.id == line.productId)
        .firstOrNull;
    return last != null && last.pieces > 0 && last.pieces % line.inBox == 0;
  }

  void _toCount(DraftLine line) {
    final at = c.finishes
        ? _At.price
        : _startsInBoxes(line)
        ? _At.boxes
        : _At.pieces;
    _cursorTo(() => _field(line.id, at));
  }

  void _pick(ProductModel product) => _toCount(c.take(product));

  /// A code from the scanner: one of it, marked, so that a typed number takes its
  /// place. The same code again is one more.
  bool _code(String code) {
    final found = page.withCode(code);
    if (found.length != 1) return false;
    page.sounds.scanned();
    final line = page.takeScanned(code, found.single);
    _cursorTo(
      () => _field(line.id, line.paid.boxes > 0 ? _At.boxes : _At.pieces),
    );
    return true;
  }

  /// A code that landed in a number.
  void _strayCode(String code) {
    if (_code(code)) return;
    page.sounds.rejected();
    unawaited(_new(barcode: code));
  }

  bool _words(String text) {
    final lines = page.takeWords(text);
    if (lines == 0) return false;
    if (lines > 1) page.tell('$lines lines are on the list.');
    _toSearch();
    return true;
  }

  Future<void> _new({String name = '', String barcode = ''}) async {
    final line = await page.newThing(name: name, barcode: barcode);
    if (!mounted) return;
    c.mark();
    line == null || line.counts ? _toSearch() : _toCount(line);
  }

  Future<void> _paste() async {
    final text = await askList(context);
    if (text == null || !mounted || _words(text)) return;
    page.tell('Nothing in it looks like goods with a number.');
  }

  void _openQuestion(DraftLine line) =>
      line.isNote ? _whatWasIt(line) : _toCount(line);

  Future<void> _whatWasIt(DraftLine line) async {
    final next = await page.whatWasIt(line);
    if (next != null && mounted) _toCount(next);
  }

  // --- The way through a line ------------------------------------------------

  /// From how many to what it costs, and from there to the next thing.
  void _onEnter(DraftLine line, _At at) {
    if (at != _At.price && c.shop.seesPrices) {
      _cursorTo(() => _field(line.id, _At.price));
      return;
    }
    if (_now(line).counts) page.sounds.scanned();
    c
      ..looked(_now(line))
      ..mark();
    final next = c.finishes ? c.nextWithoutPrice(line.id) : null;
    if (next != null && next.isNote) {
      unawaited(_whatWasIt(next));
      return;
    }
    _cursorTo(
      () => !c.finishes
          ? _search
          : next == null
          ? _total
          : _field(next.id, _At.price),
    );
  }

  void _onMove(DraftLine line, _At at, int by) {
    final lines = c.draft.lines;
    final next = lines.indexWhere((l) => l.id == line.id) + by;
    if (next < 0) return;
    if (next >= lines.length) {
      if (!c.finishes) _toSearch();
      return;
    }
    final to = lines[next];
    _cursorTo(
      () => _field(to.id, at == _At.boxes && !to.hasBox ? _At.pieces : at),
    );
  }

  /// [line] as it is on the list now. The fields keep the one they were drawn for.
  DraftLine _now(DraftLine line) =>
      c.draft.lines.firstWhere((l) => l.id == line.id, orElse: () => line);

  void _setCount(DraftLine line, _At at, String text) {
    final n = (int.tryParse(text) ?? 0).clamp(0, LineKeys.most);
    final now = _now(line);
    c.change(switch (at) {
      _At.boxes => now.copyWith(
        paid: Count(boxes: n, loose: now.paid.loose),
        came: true,
      ),
      _At.free => now.copyWith(
        free: _freeInBoxes(now) ? Count(boxes: n) : Count(loose: n),
      ),
      _ => now.copyWith(
        paid: Count(boxes: now.paid.boxes, loose: n),
        came: true,
      ),
    });
  }

  /// "10+1" of something that came in boxes is ten boxes and a box.
  static bool _freeInBoxes(DraftLine line) => line.free.isZero
      ? line.paid.boxes > 0 && line.paid.loose == 0
      : line.free.boxes > 0;

  void _setPrice(DraftLine line, String text) {
    final price = double.tryParse(text);
    c.change(
      price == null || price <= 0
          ? _now(line).copyWith(withoutPrice: true)
          : _now(line).copyWith(price: price),
    );
  }

  void _remove(DraftLine line) {
    final undo = c.remove(line.id);
    c.mark();
    showUndoSnackBar(
      context,
      '${line.name} is off the list',
      undo,
      foot: page.footHeight,
    );
    _toSearch();
  }

  // --- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      for (final meta in [true, false])
        SingleActivator(
          LogicalKeyboardKey.enter,
          control: !meta,
          meta: meta,
          includeRepeats: false,
        ): page.putIn,
    },
    child: PageScaffold(
      backgroundColor: AppTheme.bg(context),
      maxWidth: _widest,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: AppBarTitleRow(
          icon: Icons.local_shipping_rounded,
          color: AppTheme.successColor,
          title: c.finishes ? page.finishing.title : 'Goods came in',
        ),
        actions: c.finishes ? null : _actions(context),
      ),
      body: AbsorbPointer(
        absorbing: page.saving,
        // As wide as the title above it. Wider, a name and its number would be a
        // long way apart.
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _widest),
            child: LayoutBuilder(
              builder: (context, box) => box.maxWidth >= _besideFrom
                  ? _beside(context, box)
                  : _below(context, box),
            ),
          ),
        ),
      ),
    ),
  );

  static const double _widest = PageWidths.list;

  /// With less room the table would cut its prices: a "123" that reads "23" is
  /// worse than their bill standing under the list.
  static const double _besideFrom = 1100;

  static double _sideWidth(double page) => (page * .29).clamp(326, 420);

  Widget _beside(BuildContext context, BoxConstraints box) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            8,
            10,
            24,
          ),
          children: _table(context, box.maxWidth - _sideWidth(box.maxWidth)),
        ),
      ),
      SizedBox(
        width: _sideWidth(box.maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  10,
                  8,
                  Responsive.horizontalPadding(context),
                  14,
                ),
                children: _side(context),
              ),
            ),
            if (_hasButton)
              Padding(
                key: page.foot,
                padding: EdgeInsets.fromLTRB(
                  10,
                  4,
                  Responsive.horizontalPadding(context),
                  18,
                ),
                child: _button(context),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _below(BuildContext context, BoxConstraints box) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            8,
            Responsive.horizontalPadding(context),
            24,
          ),
          children: [
            ..._table(context, box.maxWidth),
            const SizedBox(height: 14),
            ..._side(context),
          ],
        ),
      ),
      if (_hasButton)
        Padding(
          key: page.foot,
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            8,
            Responsive.horizontalPadding(context),
            14,
          ),
          child: Center(
            heightFactor: 1,
            child: SizedBox(width: 420, child: _button(context)),
          ),
        ),
    ],
  );

  List<Widget> _actions(BuildContext context) => [
    if (page.readsBills)
      TextButton(onPressed: page.readBill, child: const Text('Read a bill')),
    TextButton(onPressed: _paste, child: const Text('Paste a list')),
    if (page.user.hasPermission(AppPermissions.useFastPos) &&
        pageIsOpen(context, AppRoutes.fastPos))
      TextButton(
        onPressed: page.billACustomer,
        child: const Text('Bill a customer'),
      ),
    if (pageIsOpen(context, AppRoutes.goodsCame))
      TextButton(
        onPressed: page.earlier,
        child: const Text('What came earlier'),
      ),
    if (c.draft.things > 0)
      PopupMenuButton<VoidCallback>(
        tooltip: 'More',
        onSelected: (go) => go(),
        itemBuilder: (context) => [
          PopupMenuItem(
            value: c.beginAnother,
            child: const Text('Another van came'),
          ),
          PopupMenuItem(
            value: page.clearList,
            child: const Text('Empty this list'),
          ),
        ],
      ),
  ];

  /// With nothing on the list there is nothing to put in, and the one yellow thing
  /// on the page would be the wrong one.
  bool get _hasButton => c.finishes || c.draft.things > 0;

  Widget _button(BuildContext context) {
    final things = c.draft.things;
    return ShimmerButton.child(
      onPressed: page.saving ? null : page.putIn,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              page.saving
                  ? 'One moment'
                  : c.finishes
                  ? page.finishing.save
                  : things == 1
                  ? 'Put 1 thing in stock'
                  : 'Put $things things in stock',
            ),
            const SizedBox(width: 10),
            KeyHint(
              'Ctrl Enter',
              color: AppTheme.toyInk,
              ground: AppTheme.toyInk.withValues(alpha: .12),
            ),
          ],
        ),
      ),
    );
  }

  // --- The table -------------------------------------------------------------

  List<Widget> _table(BuildContext context, double width) {
    final draft = c.draft;
    final sees = c.shop.seesPrices;
    final several = context.watch<SettingsProvider>().locations.length > 1;
    return [
      VanAndShelf(
        things: [
          for (final line in draft.counted.toList().reversed)
            onShelf(line, c.productById(line.productId)),
        ],
        letter: draft.vendorName,
        load: draft.orderId.isEmpty
            ? (draft.counted.isEmpty ? 2 : 1)
            : draft.lines.where((l) => l.asked != null && !l.came).length,
        height: 96,
      ),
      const SizedBox(height: 14),
      for (final other in c.others)
        OtherVan(draft: other, onOpen: () => c.open(other)),
      ListNotes(
        open: c.finishes ? 0 : draft.open.length,
        sameBill: page.sameBill,
        onForgetSame: page.forgetSameBill,
        onSeeSame: page.seeSameBill,
        onNextOpen: () => _openQuestion(draft.open.first),
      ),
      if (draft.vendorName.isEmpty) ...[
        WhoCame(
          key: GuidePart.whoCame,
          suppliers: c.suppliers,
          most: 5,
          onPick: (vendor) {
            c.chooseSupplier(vendor.id, vendor.name);
            _toSearch();
          },
          onOther: () async {
            await page.chooseSupplier();
            if (mounted) _toSearch();
          },
          beside: several
              ? ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: WhoAndWhere(controller: c, onWhere: page.choosePlace),
                )
              : null,
        ),
      ] else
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
          padding: const EdgeInsets.only(top: 12),
        ),
      const SizedBox(height: 14),
      DeskPanel(
        children: [
          GoodsTable(
            count: draft.lines.length,
            keyOf: (i) => ValueKey(draft.lines[i].id),
            onRemove: c.finishes || draft.orderId.isNotEmpty
                ? null
                : (i) => _remove(draft.lines[i]),
            empty: 'Nothing on the list yet.',
            columns: [
              const GoodsColumn('What came'),
              const GoodsColumn('How many', width: 158),
              const GoodsColumn('Free', width: 66),
              if (sees) ...const [
                GoodsColumn('Price', width: 146),
                GoodsColumn('Comes to', width: 84, end: true),
              ],
            ],
            cells: (context, i) => _cells(context, draft.lines[i]),
            foot: c.finishes ? null : _foot(context),
          ),
        ],
      ),
    ];
  }

  Widget _foot(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      WhatCameField(
        focusNode: _search,
        find: (words) => [
          for (final hit in searchProductsRanked(
            context.read<ProductProvider>().analyticsProducts,
            words,
            limit: 7,
          ))
            hit.product,
        ],
        onPicked: _pick,
        onCode: _code,
        onWords: _words,
        onNew: (words) => RegExp(r'^\d{8,14}$').hasMatch(words)
            ? _new(barcode: words)
            : _new(name: words),
        nameIn: c.nameIn,
        mayAdd: page.mayMakeNew,
        lookedForAgain: page.someAreMissing,
        onUndo: () {
          if (c.undoLast()) _toSearch();
        },
        onUp: () {
          final last = c.draft.lines.lastOrNull;
          if (last != null) _toCount(last);
        },
        // Nothing more came: what does their bill say?
        onEmptyEnter: () {
          if (c.shop.seesPrices && c.draft.things > 0) _cursorTo(() => _total);
        },
      ),
      if (c.draft.lines.isNotEmpty) const KeysOfTheTable(),
    ],
  );

  /// What a line was drawn from, with its fields. A list of a hundred lines has
  /// five hundred fields, and only those of the line that changed are made again.
  final _drawn = <String, (List<Object?>, List<Widget>)>{};

  List<Widget> _cells(BuildContext context, DraftLine line) {
    final product = c.productById(line.productId);
    final amount = c.amountOf(line);
    final last = c.lastPriceOf(line);
    final from = [line, product, amount, last, AppTheme.isDark(context)];
    if (_drawn[line.id] case (
      final before,
      final cells,
    ) when Iterable.generate(from.length).every((i) => before[i] == from[i])) {
      return cells;
    }
    final cells = _draw(context, line, product, amount, last);
    _drawn[line.id] = (from, cells);
    return cells;
  }

  static String _plain(double? value) => value == null
      ? ''
      : value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  List<Widget> _draw(
    BuildContext context,
    DraftLine line,
    ProductModel? product,
    ({double amount, bool isTyped})? amount,
    double? last,
  ) {
    final symbol = Money.symbolOf(context);
    Widget count(_At at, int value, String unit) => FigureField(
      key: ValueKey((line.id, at)),
      text: value == 0 ? '' : '$value',
      unit: unit,
      label: '${line.name}, ${at == _At.free ? 'free' : 'how many'} $unit',
      focusNode: _field(line.id, at),
      enabled: !c.finishes,
      color: at == _At.free ? AppTheme.success(context) : null,
      onChanged: (text) => _setCount(line, at, text),
      onEnter: () => _onEnter(line, at),
      onPlus: at == _At.free
          ? null
          : () => _cursorTo(() => _field(line.id, _At.free)),
      onMove: (by) => _onMove(line, at, by),
      onCode: _strayCode,
    );
    final freeInBoxes = line.hasBox && _freeInBoxes(line);
    return [
      _name(context, line, product, last, symbol),
      Row(
        spacing: 6,
        children: [
          if (line.hasBox)
            Expanded(child: count(_At.boxes, line.paid.boxes, line.boxUnit)),
          Expanded(child: count(_At.pieces, line.paid.loose, line.unit)),
        ],
      ),
      count(
        _At.free,
        freeInBoxes ? line.free.boxes : line.free.loose,
        freeInBoxes ? line.boxUnit : '',
      ),
      if (c.shop.seesPrices) ...[
        Row(
          spacing: 4,
          children: [
            Expanded(
              child: FigureField(
                key: ValueKey((line.id, _At.price)),
                text: _plain(line.price),
                hint: last == null
                    ? ''
                    : _plain(
                        GoodsSums.paise(switch (line.per) {
                          PriceFor.piece => last,
                          PriceFor.box => last * line.inBox,
                          PriceFor.all => last * line.pieces,
                        }),
                      ),
                decimal: true,
                label: '${line.name}, price',
                focusNode: _field(line.id, _At.price),
                onChanged: (text) => _setPrice(line, text),
                onEnter: () => _onEnter(line, _At.price),
                onMove: (by) => _onMove(line, _At.price, by),
                onCode: _strayCode,
              ),
            ),
            PerButton(
              line: line,
              onPer: (per) => c.change(_now(line).copyWith(per: per)),
            ),
          ],
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            amount == null ? '–' : Money.short(symbol, amount.amount),
            style: TextStyle(
              fontSize: 14,
              fontFeatures: AppTheme.tabular,
              fontWeight: amount?.isTyped ?? false
                  ? FontWeight.w600
                  : FontWeight.w400,
              // Grey while it is only the price of the last time.
              color: amount?.isTyped ?? false
                  ? AppTheme.textPri(context)
                  : AppTheme.textMute(context),
            ),
          ),
        ),
      ],
    ];
  }

  /// The name, with whatever is worth a word under it.
  Widget _name(
    BuildContext context,
    DraftLine line,
    ProductModel? product,
    double? last,
    String symbol,
  ) {
    final draft = c.draft;
    final facts = lineFacts(
      context,
      line: line,
      lastPrice: last,
      symbol: symbol,
      withFree: false,
      isTold: c.isPriceTold(line),
    );
    return Row(
      children: [
        if (line.asked != null)
          Checkbox(
            value: line.came,
            semanticLabel: '${line.name} came',
            onChanged: (value) =>
                c.change(_now(line).copyWith(came: value ?? false)),
          ),
        Expanded(
          child: InkWell(
            // What was read off a bill can be another thing after all.
            onTap: line.isNote || draft.isRead
                ? () => _whatWasIt(line)
                : () => _toCount(line),
            // Tab goes from number to number.
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: Opacity(
              opacity: line.came ? 1 : .5,
              child: Row(
                children: [
                  ProductAvatar(
                    look: product == null
                        ? ProductLook.named(line.name)
                        : ProductLook.of(product),
                    size: 40,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        if (facts.isNotEmpty)
                          Text.rich(
                            TextSpan(children: facts),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.textTer(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!c.finishes && !line.isNote)
          NotAllOk(
            line: line,
            onChanged: (next) => c.change(
              _now(line).copyWith(broken: next.broken, missing: next.missing),
            ),
          ),
      ],
    );
  }

  // --- Beside it -------------------------------------------------------------

  List<Widget> _side(BuildContext context) {
    final draft = c.draft;
    final usual = c.finishes || draft.orderId.isNotEmpty
        ? const <BroughtBefore>[]
        : c.usual.take(24).toList();
    final short = draft.lines.any((l) => l.pieces < (l.asked ?? 0));
    final parts = [
      if (short && !c.finishes)
        DeskPanel(
          title: 'Some of it did not come',
          children: [
            RestOfIt(
              isComing: draft.restIsComing,
              onChanged: c.setRestIsComing,
            ),
          ],
        ),
      if (c.shop.seesPrices) _bill(context),
      if (page.photos.any((photo) => !photo.isPdf))
        DeskPanel(
          title: 'Their bill',
          children: [
            Tooltip(
              message: 'Look at it larger',
              child: InkWell(
                onTap: page.lookAtPhotos,
                child: BillPhotos(page.photos),
              ),
            ),
          ],
        ),
      if (usual.isNotEmpty)
        DeskPanel(
          title: '${draft.vendorName} usually brings',
          children: [
            GoodsRows(
              children: [
                for (final one in usual)
                  UsualRow(
                    key: ValueKey('usual-${one.product.id}'),
                    one: one,
                    onAsLast: () {
                      if (one.pieces <= 0) return _pick(one.product);
                      page.sounds.scanned();
                      c
                        ..takeAsLastTime(one)
                        ..mark();
                    },
                    onTap: () => _pick(one.product),
                  ),
              ],
            ),
          ],
        ),
    ];
    return [
      for (final (i, part) in parts.indexed) ...[
        if (i > 0) const SizedBox(height: 14),
        part,
      ],
    ];
  }

  void _setTotal(String text) {
    final all = !_paysPart && (c.draft.paid ?? 0) > 0;
    final typed = double.tryParse(text) ?? 0;
    c.setTotal(typed <= 0 ? null : typed);
    // "All of it" stays all of it.
    if (all) c.setPaid(typed);
  }

  Widget _bill(BuildContext context) {
    final draft = c.draft;
    final symbol = Money.symbolOf(context);
    final list = c.comesTo;
    return DeskPanel(
      title: 'What does their bill say?',
      gap: 12,
      children: [
        Row(
          children: [
            Expanded(
              child: FigureField(
                key: const Key('their-total'),
                text: _plain(draft.total),
                hint: 'To pay',
                label: 'To pay, on the bill',
                decimal: true,
                large: true,
                focusNode: _total,
                onChanged: _setTotal,
                onEnter: _toSearch,
              ),
            ),
            const SizedBox(width: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      list.gst > 0 ? 'Your list, with GST' : 'Your list',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                    Text(
                      list.sum <= 0 ? '–' : Money.short(symbol, list.sum),
                      style: AppTheme.display(
                        17,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        BillSays(
          controller: c,
          symbol: symbol,
          onFollow: (hunch, {bool notHere = false}) => c
            ..follow(hunch, notHere: notHere)
            ..mark(),
        ),
        if (draft.total != null && c.shop.makesBills) ...[
          PayingChoices(
            controller: c,
            isPart: _paysPart,
            partLabel: 'A part',
            onPart: () {
              setState(() => _paysPart = true);
              _cursorTo(() => _part);
            },
            onWhole: (all) {
              setState(() => _paysPart = false);
              c.setPaid(all ? draft.total : 0);
            },
          ),
          if (_paysPart)
            FigureField(
              text: (draft.paid ?? 0) <= 0 ? '' : _plain(draft.paid),
              hint: 'How much',
              label: 'What they were given',
              unit: symbol,
              decimal: true,
              focusNode: _part,
              onChanged: (text) => c.setPaid(double.tryParse(text) ?? 0),
              onEnter: _toSearch,
            ),
          TheirNumber(controller: c),
        ],
      ],
    );
  }
}
