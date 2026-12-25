import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_take_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_take_provider.dart';
import '../../services/count_sheet.dart';
import '../../services/stock_count_service.dart';
import '../../utils/debouncer.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/invoice_barcode_scan.dart';
import '../../utils/product_search.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/burst.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import '../stock/widgets/slips_here.dart' show whoKeeps;
import 'widgets/count_done.dart';
import 'widgets/count_line.dart';
import 'widgets/count_table.dart';
import 'widgets/panel_table.dart';

/// Whether [user] may put a count into the stock. The database asks for one of
/// these; whoever has none counts, and somebody else saves it.
bool maySaveCount(UserModel? user) =>
    user?.hasAnyPermission(const [
      AppPermissions.adjustStock,
      AppPermissions.stockIn,
      AppPermissions.stockOut,
      AppPermissions.damage,
      AppPermissions.transfer,
      AppPermissions.bulkStockIn,
      AppPermissions.holdStock,
      AppPermissions.releaseStock,
      AppPermissions.confirmSalesOrders,
      AppPermissions.dispatchSalesOrders,
      AppPermissions.cancelSalesOrders,
    ]) ??
    false;

enum _Shown { all, left, wrong }

/// Counting: a number for each product, kept as it is typed. Leaving is no
/// matter, it goes on from here, also on another phone.
class StockTakeCountScreen extends StatefulWidget {
  final StockTakeModel stockTake;

  const StockTakeCountScreen({super.key, required this.stockTake});

  @override
  State<StockTakeCountScreen> createState() => _StockTakeCountScreenState();
}

class _StockTakeCountScreenState extends State<StockTakeCountScreen>
    with WidgetsBindingObserver {
  late final StockTakeProvider _counts = context.read<StockTakeProvider>();
  late final CountSheet _sheet;
  StreamSubscription<ShelfNow>? _shelf;
  StockTakeModel? _last;

  final _texts = <String, TextEditingController>{};
  final _fields = <String, FocusNode>{};
  final _keepSoon = Debouncer(delay: const Duration(milliseconds: 700));
  bool _told = false;

  bool _saving = false;
  (int, int)? _step;

  /// Why a number could not be saved, by product.
  Map<String, String> _stuck = const {};

  // On a phone.
  final _search = TextEditingController();
  _Shown _shown = _Shown.all;

  /// Counted since the list was narrowed. They stay in it until the next tap, or
  /// the row under the finger would be another one.
  final _stay = <String>{};
  String? _open;
  final _openKey = GlobalKey();

  final _scroll = ScrollController();

  static bool get _hasCamera =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.iOS,
      }.contains(defaultTargetPlatform);

  String get _id => widget.stockTake.id;
  List<StockTakeItem> get _items => _sheet.items;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final user = context.read<AuthProvider>().currentUser;
    _sheet = CountSheet(
      _counts.byId(_id) ?? widget.stockTake,
      by: user?.name ?? '',
      usualPlace: mainStockLocation(context.read<SettingsProvider>()),
    )..addListener(_changed);
    _counts.addListener(_fromDatabase);
    if (!_sheet.take.isDone) _follow();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Also the finished ones: somebody else may save this one.
      _counts.open(user?.companyId ?? '');
      // Ready to type. On a phone the keyboard would jump up over the list.
      if (_inTable) _typeIn(_nextOpen(-1) ?? 0);
    });
  }

  /// The stock of these products while the shop goes on selling.
  void _follow() {
    _shelf?.cancel();
    _shelf = _counts.counting
        .watch(_items.map((i) => i.productId))
        .listen(_sheet.shelfIs, onError: (Object _) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _counts.removeListener(_fromDatabase);
    _sheet.removeListener(_changed);
    _leave();
    _keepSoon.dispose();
    unawaited(_shelf?.cancel());
    _sheet.dispose();
    _search.dispose();
    _scroll.dispose();
    for (final text in _texts.values) {
      text.dispose();
    }
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _keep();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// What the database has now: numbers somebody else wrote, or that they saved
  /// the count.
  void _fromDatabase() {
    final fresh = _counts.byId(_id);
    if (!mounted || fresh == null || identical(fresh, _last) || _saving) return;
    _last = fresh;
    final wasDone = _sheet.take.isDone;
    _sheet.merge(fresh);
    if (wasDone && !fresh.isDone) _follow();
    for (final item in _items) {
      final text = _texts[item.productId];
      if (text == null || (_fields[item.productId]?.hasFocus ?? false)) {
        continue;
      }
      final now = item.counted ? item.countedQty : null;
      if (int.tryParse(text.text) != now) text.text = now?.toString() ?? '';
    }
  }

  // -- Keeping ----------------------------------------------------------------

  void _typed(StockTakeItem item) {
    final count = int.tryParse(_textOf(item).text);
    _stay.add(item.productId);
    if (_stuck.containsKey(item.productId)) {
      _stuck = {..._stuck}..remove(item.productId);
    }
    _sheet.write(item.productId, count);
    _keepSoon.run(_keep);
  }

  /// Sends what is not sent yet. It is on this device at once, and goes out by
  /// itself when the internet is back.
  Future<void> _keep() async {
    final lines = _sheet.unsent;
    if (lines.isEmpty || _sheet.take.isDone) return;
    try {
      await _counts.counting.keep(
        _id,
        lines,
        begins: _sheet.take.status == StockTakeStatus.draft,
      );
      if (mounted) _sheet.kept(lines);
    } catch (_) {
      if (!mounted || _told) return;
      _told = true;
      showErrorSnackBar(context, 'Could not keep these numbers. Try again.');
    }
  }

  void _leave() {
    if (_sheet.take.isDone) return;
    final counting = _counts.counting;
    final wrote = _sheet.counted > 0;
    unawaited(
      _keep()
          .then((_) => wrote ? counting.fold(_id) : null)
          .catchError((Object _) {}),
    );
  }

  // -- The fields -------------------------------------------------------------

  TextEditingController _textOf(StockTakeItem item) => _texts.putIfAbsent(
    item.productId,
    () => TextEditingController(text: item.counted ? '${item.countedQty}' : ''),
  );

  FocusNode _fieldOf(StockTakeItem item) => _fields.putIfAbsent(
    item.productId,
    () => FocusNode(debugLabel: 'counted ${item.productName}'),
  );

  ProductModel? _productOf(StockTakeItem item) =>
      _sheet.productOf(item) ??
      context.read<ProductProvider>().productById(item.productId);

  /// The next one nobody has counted after [line], or the first at all.
  int? _nextOpen(int line, [List<StockTakeItem>? among]) {
    final items = among ?? _items;
    for (var i = 1; i <= items.length; i++) {
      final at = (line + i) % items.length;
      if (at != line && !items[at].counted) return at;
    }
    return null;
  }

  // -- Saving -----------------------------------------------------------------

  Future<void> _save() async {
    if (_saving || _sheet.counted == 0) return;
    if (context.read<ConnectivityProvider?>()?.isOffline ?? false) {
      showInfoSnackBar(
        context,
        'No internet. Your numbers are kept. Save them when it is back.',
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _keepSoon.cancel();
    final user = context.read<AuthProvider>().currentUser;
    final mine = _sheet.unsent;
    setState(() {
      _saving = true;
      _step = null;
    });
    final outcome = await _counts.finish(
      _sheet.take,
      mine: mine,
      usualPlace: _sheet.usualPlace,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      keptFor: whoKeeps(context),
      onStep: (done, all) {
        if (mounted) setState(() => _step = (done, all));
      },
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (outcome == null) {
      showErrorSnackBar(
        context,
        _counts.errorMessage ?? 'Could not save the count.',
      );
      return;
    }
    context.read<ProductProvider>().applyStock(outcome.stock);
    _sheet
      ..kept(mine)
      ..merge(outcome.take);
    setState(() {
      _stuck = {for (final (item, why) in outcome.stuck) item.productId: why};
      if (_stuck.isNotEmpty) {
        _shown = _Shown.wrong;
        _stay
          ..clear()
          ..addAll(_stuck.keys);
      }
      _open = null;
    });
    if (outcome.isDone) {
      showBurst(context);
    } else if (outcome.interrupted != null) {
      showErrorSnackBar(
        context,
        'The internet went away. ${outcome.take.items.where((i) => i.applied).length} '
        'numbers are saved. Try again for the rest.',
      );
    } else {
      showErrorSnackBar(
        context,
        outcome.stuck.length == 1
            ? '${outcome.stuck.single.$1.productName} could not be saved. '
                  'The rest is.'
            : '${outcome.stuck.length} could not be saved. The rest is.',
      );
    }
  }

  Future<void> _takeBack() async {
    if (_saving) return;
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _saving = true);
    final outcome = await _counts.takeBack(
      _sheet.take,
      usualPlace: _sheet.usualPlace,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      keptFor: whoKeeps(context),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (outcome == null) {
      showErrorSnackBar(
        context,
        _counts.errorMessage ?? 'Could not take the count back.',
      );
      return;
    }
    context.read<ProductProvider>().applyStock(outcome.stock);
    _sheet.merge(outcome.take);
    _show(_Shown.all);
    _follow();
    showInfoSnackBar(
      context,
      'The stock is as before. Your numbers are still here.',
    );
  }

  /// The ones left out, as a count of their own.
  Future<void> _countRest() async {
    final take = _sheet.take;
    final user = context.read<AuthProvider>().currentUser;
    final next = await _counts.start(
      StockTakeModel(
        id: '',
        name: '${take.name}, the rest',
        status: StockTakeStatus.inProgress,
        locationFilter: take.locationFilter,
        categoryFilter: take.categoryFilter,
        createdBy: user?.uid ?? '',
        createdByName: user?.name ?? '',
        startedAt: DateTime.now(),
        items: [
          for (final item in take.items)
            if (!item.counted) item.withoutCount(),
        ],
      ),
    );
    if (!mounted) return;
    if (next == null) {
      showErrorSnackBar(
        context,
        _counts.errorMessage ?? 'Could not start the count.',
      );
      return;
    }
    unawaited(
      Navigator.of(
        context,
      ).pushReplacementNamed(AppRoutes.stockTakeCount, arguments: next),
    );
  }

  // -- On a computer ----------------------------------------------------------

  /// Whether the lines stand in the table of a computer, ready to be typed.
  bool get _inTable =>
      FormSides.fitsIn(context) && _items.isNotEmpty && !_sheet.take.isDone;

  /// Brings the cursor into [line], also when that is not in view.
  void _typeIn(int line) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final height = CountTable.rowHeight(context);
    // One line more than the one wanted, so that one sees what comes next.
    final last = (line + 2) * height - position.viewportDimension;
    final first = (line - 1) * height;
    final to = position.pixels > first
        ? first
        : position.pixels < last
        ? last
        : null;
    if (to != null) {
      _scroll.jumpTo(
        to.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fieldOf(_items[line]).requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Enter goes down, and from the end back to the first one left out.
  void _after(int line) {
    if (line + 1 < _items.length) {
      _typeIn(line + 1);
    } else if (_nextOpen(line) case final open?) {
      _typeIn(open);
    } else {
      _fieldOf(_items[line]).unfocus();
    }
  }

  /// A product that is not on the list, found on the shelf all the same.
  void _add(ProductModel product) {
    _sheet.add(product);
    _follow();
    _keepSoon.run(_keep);
  }

  List<ProductModel> _others(List<ProductModel> all) {
    final here = {for (final item in _items) item.productId};
    return [
      for (final p in all)
        if (!here.contains(p.id)) p,
    ];
  }

  void _goToProduct(ProductModel product) {
    if (!_items.any((i) => i.productId == product.id)) {
      _add(product);
      showInfoSnackBar(context, '${product.name} is on the list now.');
    }
    final at = _items.indexWhere((i) => i.productId == product.id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _typeIn(at);
    });
  }

  /// The table, and beside it how far the count is, the buttons, and what does
  /// not match: that is what one goes back to the shelf for.
  Widget _buildTable(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final all = context.watch<ProductProvider>().analyticsProducts;
    final wrong = [
      for (final (i, item) in _items.indexed)
        if (item.isWrong) i,
    ];
    final next = _nextOpen(-1);
    final place = [
      _sheet.take.locationFilter,
      _sheet.take.categoryFilter,
    ].where((w) => w.isNotEmpty).join(', ');
    return DeskBody(
      maxWidth: FormSides.widest,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 4, 10, 24),
              child: Column(
                children: [
                  if (all.isNotEmpty) ...[
                    GoodsSearch(
                      products: all,
                      showPrice: false,
                      staysAfterScan: false,
                      hint: 'Go to a product: type its name, or scan it',
                      onPicked: _goToProduct,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Expanded(
                    child: AbsorbPointer(
                      absorbing: _saving,
                      child: CountTable(
                        sheet: _sheet,
                        items: _items,
                        textOf: _textOf,
                        focusOf: _fieldOf,
                        productOf: _productOf,
                        stuck: _stuck,
                        scroll: _scroll,
                        onTyped: _typed,
                        onDone: _after,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 330 + side,
            child: ListView(
              primary: false,
              padding: EdgeInsets.fromLTRB(10, 4, side, 24),
              children: [
                GlassPanel(
                  useContentVariant: true,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${_sheet.counted} of ${_items.length} counted',
                        style: AppTheme.display(
                          22,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      const SizedBox(height: 10),
                      _Progress(
                        _sheet.counted / math.max(1, _items.length),
                        height: 8,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        [_whatHappens, if (place.isNotEmpty) place].join('\n'),
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.45,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                _saveButton(),
                const SizedBox(height: 10),
                _laterButton(),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: next == null ? null : () => _typeIn(next),
                  child: const Text('Go to the next one not counted'),
                ),
                if (wrong.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _wrongPanel(context, wrong),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _wrongPanel(BuildContext context, List<int> wrong) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          wrong.length == 1
              ? '1 does not match'
              : '${wrong.length} do not match',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        for (final i in wrong.take(8))
          InkWell(
            onTap: () => _typeIn(i),
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 7, 8, 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _items[i].productName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FigureCell(
                    differenceOf(context, _items[i].difference).$1,
                    color: differenceOf(context, _items[i].difference).$2,
                  ),
                ],
              ),
            ),
          ),
        if (wrong.length > 8)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 4),
            child: Text(
              'and ${wrong.length - 8} more',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ),
      ],
    ),
  );

  // -- On a phone -------------------------------------------------------------

  void _openLine(StockTakeItem item) {
    setState(() => _open = item.productId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fieldOf(item).requestFocus();
      final line = _openKey.currentContext;
      if (line == null) return;
      Scrollable.ensureVisible(
        line,
        alignment: .25,
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// On to the next one nobody has counted, among those in view.
  void _nextLine(StockTakeItem item) {
    final shown = _visible();
    final at = shown.indexWhere((i) => i.productId == item.productId);
    final next = shown.isEmpty ? null : _nextOpen(at, shown);
    if (next == null) {
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => _open = null);
      return;
    }
    // Far away it is not built yet, and cannot be scrolled to by itself.
    if (_scroll.hasClients && (next - at).abs() > 6) {
      final all = _scroll.position;
      _scroll.jumpTo(
        ((all.maxScrollExtent + all.viewportDimension) * next / shown.length)
            .clamp(0.0, all.maxScrollExtent),
      );
    }
    _openLine(shown[next]);
  }

  /// A code from the camera or a scanner.
  void _found(String code) {
    final all = context.read<ProductProvider>().analyticsProducts;
    final matches = productsWithBarcode(all, code);
    if (matches.isEmpty) {
      showInfoSnackBar(context, 'No product has this code.');
      return;
    }
    if (matches.length > 1) {
      setState(() => _search.text = code);
      return;
    }
    final product = matches.single;
    if (!_items.any((i) => i.productId == product.id)) _add(product);
    _search.clear();
    _show(_Shown.all);
    final at = _items.indexWhere((i) => i.productId == product.id);
    if (_scroll.hasClients) {
      final position = _scroll.position;
      _scroll.jumpTo(
        ((position.maxScrollExtent + position.viewportDimension) *
                at /
                _items.length)
            .clamp(0.0, position.maxScrollExtent),
      );
    }
    _openLine(_items[at]);
  }

  Future<void> _scan() async {
    final code = await context.pushAppRoute<String?>(
      AppRoutes.barcodeScanner,
      extra: const BarcodeScannerArgs(captureOnly: true),
    );
    if (mounted && code != null && code.trim().isNotEmpty) _found(code);
  }

  void _show(_Shown shown) => setState(() {
    _shown = shown;
    _stay.clear();
    _open = null;
  });

  /// The lines the search and the choice above the list let through.
  List<StockTakeItem> _visible() {
    final words = _search.text.trim();
    if (words.isEmpty) {
      return [
        for (final item in _items)
          if (switch (_shown) {
            _Shown.all => true,
            _Shown.left => !item.counted || _stay.contains(item.productId),
            _Shown.wrong => item.isWrong || _stay.contains(item.productId),
          })
            item,
      ];
    }
    final byId = {for (final item in _items) item.productId: item};
    final products = [for (final item in _items) ?_productOf(item)];
    final found = rankedProductsByBarcodeOrName(products, words);
    final low = words.toLowerCase();
    return [
      for (final p in found) ?byId.remove(p.id),
      // Deleted since, so only its name is left.
      for (final item in byId.values)
        if (_productOf(item) == null &&
            item.productName.toLowerCase().contains(low))
          item,
    ];
  }

  Widget _buildLines(BuildContext context, double side) {
    final shown = _visible();
    final words = _search.text.trim();
    final others = words.length < 2
        ? const <ProductModel>[]
        : rankedProductsByBarcodeOrName(
            _others(context.watch<ProductProvider>().analyticsProducts),
            words,
            limit: 5,
          );
    final open = _open;
    return Column(
      children: [
        _Progress(_sheet.counted / math.max(1, _items.length), height: 4),
        Expanded(
          child: AbsorbPointer(
            absorbing: _saving,
            child: CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverFloatingHeader(
                  child: ColoredBox(
                    color: AppTheme.bg(context),
                    child: _tools(context, side),
                  ),
                ),
                if (_sheet.counted == 0 && words.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 0, side, 10),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        'Tap the tick when the number is right. If not, tap the '
                        'product and write how many are there.',
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.4,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ),
                if (shown.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 12, side, 12),
                    sliver: SliverToBoxAdapter(
                      child: Text(
                        words.isNotEmpty
                            ? 'Nothing like this on the list.'
                            : _shown == _Shown.left
                            ? 'Everything is counted.'
                            : 'Everything matches so far.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  sliver: SliverList.separated(
                    itemCount: shown.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final item = shown[i];
                      final isOpen = open == item.productId;
                      return KeyedSubtree(
                        key: isOpen ? _openKey : ValueKey((i, item.productId)),
                        child: CountLine(
                          sheet: _sheet,
                          item: item,
                          product: _productOf(item),
                          open: isOpen,
                          controller: _textOf(item),
                          focus: _fieldOf(item),
                          stuck: _stuck[item.productId],
                          onOpen: () => _openLine(item),
                          onTyped: () => _typed(item),
                          onNext: () => _nextLine(item),
                          onCode: _found,
                        ),
                      );
                    },
                  ),
                ),
                if (others.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 18, side, 0),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Text(
                            'Not on this list',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          RowPanel(
                            children: [
                              for (final p in others)
                                _Other(
                                  p,
                                  onAdd: () {
                                    _add(p);
                                    _search.clear();
                                    _show(_Shown.all);
                                    _openLine(_items.last);
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _tools(BuildContext context, double side) {
    final barcodes = context.watch<SettingsProvider>().barcodeEnabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 4),
          child: TextField(
            key: const Key('count-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() => _open = null),
            onSubmitted: (words) {
              final code = words.trim();
              if (RegExp(r'^\d{6,}$').hasMatch(code)) return _found(code);
              final first = _visible().firstOrNull;
              if (code.isNotEmpty && first != null) _openLine(first);
            },
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Find a product',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isNotEmpty
                  ? IconButton(
                      tooltip: 'Clear search',
                      onPressed: () => setState(_search.clear),
                      icon: const Icon(Icons.close_rounded),
                    )
                  : _hasCamera && barcodes
                  ? IconButton(
                      tooltip: 'Scan a barcode',
                      onPressed: _scan,
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                    )
                  : null,
            ),
          ),
        ),
        if (_search.text.trim().isEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.fromLTRB(side, 4, side, 8),
            child: Row(
              spacing: 8,
              children: [
                for (final (words, shown) in [
                  ('All ${_items.length}', _Shown.all),
                  ('Not counted ${_sheet.left}', _Shown.left),
                  ('Do not match ${_sheet.wrong}', _Shown.wrong),
                ])
                  ChoiceChip(
                    label: Text(words),
                    selected: _shown == shown,
                    onSelected: (_) => _show(shown),
                  ),
              ],
            ),
          )
        else
          const SizedBox(height: 8),
      ],
    );
  }

  // -- The buttons ------------------------------------------------------------

  /// What pressing the button does, and what it leaves alone.
  String get _whatHappens {
    final left = _sheet.left;
    final wrong = _sheet.wrong;
    if (_sheet.counted == 0) return 'Every number is kept as you write it.';
    return [
      if (wrong > 0) '$wrong will be put right.',
      if (left > 0)
        '$left not counted ${left == 1 ? 'stays as it is' : 'stay as they are'}.'
      else if (wrong == 0)
        'All counted, and everything matches.',
    ].join(' ');
  }

  Widget _saveButton() {
    final n = _sheet.counted;
    final all = _items.length;
    final may = maySaveCount(context.watch<AuthProvider>().currentUser);
    final (top, below) = _saving
        ? (
            'Saving...',
            switch (_step) {
              (final done, final of) => '$done of $of',
              null => 'One moment',
            },
          )
        : !may
        ? ('I am done counting', 'Somebody else saves it')
        : n == 0
        ? ('Save what I counted', 'Nothing yet')
        : n < all
        ? ('Save what I counted', '$n of $all')
        : ('Save the count', all == 1 ? '1 product' : 'All $all products');
    return ShimmerButton.child(
      onPressed: _saving || n == 0
          ? null
          : may
          ? _save
          : _done,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(top),
            Text(
              below,
              style: const TextStyle(
                fontFamily: AppTheme.fontFamily,
                fontSize: 12.5,
                height: 1.25,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// For whoever counts but may not change the stock.
  void _done() {
    _keep();
    showSuccessSnackBar(
      context,
      'Kept. Ask the owner to look at it and save it.',
    );
    Navigator.of(context).maybePop();
  }

  Widget _laterButton() => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 54),
      padding: const EdgeInsets.symmetric(horizontal: 10),
    ),
    onPressed: _saving
        ? null
        : () {
            showInfoSnackBar(
              context,
              _sheet.counted == 0
                  ? 'The list waits for you in Count stock.'
                  : 'Kept. Go on any time in Count stock.',
            );
            Navigator.of(context).maybePop();
          },
    child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Go on later')),
  );

  Widget _bar(double side) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(side, 10, side, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _whatHappens,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSec(context),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: _laterButton()),
              const SizedBox(width: 10),
              Expanded(flex: 4, child: _saveButton()),
            ],
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final take = _sheet.take;
    final done = take.isDone;
    final desk = FormSides.fitsIn(context);
    final side = math.max(
      Responsive.horizontalPadding(context),
      (MediaQuery.sizeOf(context).width - 760) / 2,
    );
    final late = _sheet.tooLate.length;
    final user = context.watch<AuthProvider>().currentUser;

    return PopScope(
      canPop: !_saving,
      child: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: PageScaffold(
          maxWidth: FormSides.widest,
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: AppBarTitleRow(
              icon: Icons.fact_check_rounded,
              color: AppTheme.indigoColor,
              title: take.name,
              // On a computer it stands beside the table.
              subtitle: _items.isEmpty || desk || done
                  ? null
                  : '${_sheet.counted} of ${_items.length} counted',
            ),
          ),
          bottomNavigationBar: done || desk || _items.isEmpty
              ? null
              : _bar(side),
          body: _items.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.inventory_2_rounded,
                  title: 'Nothing to count',
                  subtitle: 'This count has no items.',
                )
              : done
              ? DeskBody(
                  maxWidth: FormSides.widest,
                  child: Stack(
                    children: [
                      CountDone(
                        take: take,
                        productOf: _productOf,
                        costs:
                            (user?.seesCosts ?? false) &&
                            context.watch<SettingsProvider>().pricingEnabled,
                        note: late == 0
                            ? null
                            : '${take.completedByName.isEmpty ? 'Somebody' : take.completedByName} '
                                  'saved this count before '
                                  '${late == 1 ? 'your last number' : 'your last $late numbers'} '
                                  'came in. Count ${late == 1 ? 'it' : 'them'} again.',
                        onTakeBack:
                            maySaveCount(user) &&
                                take.items.any((i) => i.written != 0)
                            ? _takeBack
                            : null,
                        onCountRest: take.countedItems < take.items.length
                            ? _countRest
                            : null,
                      ),
                      if (_saving)
                        const Positioned.fill(
                          child: AbsorbPointer(
                            child: Center(child: CircularProgressIndicator()),
                          ),
                        ),
                    ],
                  ),
                )
              : desk
              ? _buildTable(context)
              : _buildLines(context, side),
        ),
      ),
    );
  }
}

/// How far the count is. The bar moves with every number.
class _Progress extends StatelessWidget {
  const _Progress(this.share, {required this.height});

  final double share;
  final double height;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: share),
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 320),
    curve: Curves.easeOutCubic,
    builder: (context, value, _) => LinearProgressIndicator(
      value: value,
      minHeight: height,
      borderRadius: height > 4 ? BorderRadius.circular(height) : null,
      backgroundColor: AppTheme.well(context),
    ),
  );
}

/// A product the shop has, but this count has not.
class _Other extends StatelessWidget {
  const _Other(this.product, {required this.onAdd});

  final ProductModel product;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
    child: Row(
      children: [
        ProductAvatar.of(product, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            product.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14.5,
              height: 1.25,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: onAdd,
          child: const Text('Add'),
        ),
      ],
    ),
  );
}
