import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/desk.dart';
import '../../utils/debouncer.dart';
import '../../utils/dialogs.dart';
import '../../utils/old_packs.dart';
import '../../utils/product_tidy.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/desk/desk_nav.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/floating_nav_padding.dart';
import '../../widgets/guide/guide_face.dart';
import '../../widgets/page_scaffold.dart' show PageHead;
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/scroll_to_top_button.dart';
import '../../widgets/shimmer_loading.dart';
import '../shelves/lost_goods_card.dart';
import 'product_actions.dart';
import 'product_page_view.dart';
import 'widgets/add_products_ways.dart';
import 'widgets/list_header.dart';
import 'widgets/pick_bar.dart';
import 'widgets/product_filters.dart';
import 'widgets/product_row.dart';
import 'widgets/product_table.dart';
import 'widgets/quick_stock_sheet.dart';

/// How the list is laid out, by the room it really has. The menu on the left of
/// a laptop takes some of the screen, so the screen's own width would lie.
enum ProductListLayout {
  /// One row under the other, for a thumb.
  rows,

  /// The same rows, two across.
  pairs,

  /// A table with headings.
  table,

  /// A table with the product open beside it.
  tableAndPage;

  static ProductListLayout forWidth(double width) => switch (width) {
    >= 1080 => tableAndPage,
    >= 880 => table,
    >= 600 => pairs,
    _ => rows,
  };

  bool get isTable => this == table || this == tableAndPage;
}

class ProductListScreen extends StatefulWidget {
  const ProductListScreen({super.key, this.picking = false});

  /// Opened to pick some, not to look one up.
  final bool picking;

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen>
    implements OpenPane {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _tableFocus = FocusNode(debugLabel: 'product table');
  final _debounce = Debouncer();
  Timer? _slowTimer;
  bool _slow = false;
  bool _typing = false;

  /// Hidden until proven otherwise, so the card never flashes and goes.
  bool _tidyHidden = true;
  final Set<String> _picked = {};
  bool _picking = false;
  String? _openId;
  ProductProvider? _products;

  static const _tidyKey = 'products_tidy_hidden_until';

  /// Wide enough for a table and a page side by side on a big screen.
  static const _maxWidth = 1880.0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadTidyHidden();
    DeskNav.instance.addPane(this);
    if (widget.picking) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startPicking();
      });
    }
  }

  @override
  void dispose() {
    DeskNav.instance.removePane(this);
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    _tableFocus.dispose();
    _debounce.dispose();
    _slowTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadTidyHidden() async {
    final prefs = await SharedPreferences.getInstance();
    final until = prefs.getInt(_tidyKey) ?? 0;
    if (!mounted) return;
    setState(() => _tidyHidden = DateTime.now().millisecondsSinceEpoch < until);
  }

  /// "Not now" means a few days, not for ever.
  Future<void> _hideTidy() async {
    setState(() => _tidyHidden = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _tidyKey,
      DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch,
    );
  }

  void _onScroll() {
    final products = _products;
    if (products == null ||
        !products.hasMoreProducts ||
        products.isLoadingMore) {
      return;
    }
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300) {
      products.loadMoreProducts();
    }
  }

  void _watchLoading(bool loading) {
    if (!loading) {
      _slowTimer?.cancel();
      _slowTimer = null;
      _slow = false;
    } else {
      _slowTimer ??= Timer(const Duration(seconds: 12), () {
        if (mounted) setState(() => _slow = true);
      });
    }
  }

  // -- Search ---------------------------------------------------------------

  void _onSearch(String text) {
    setState(() => _typing = text.isNotEmpty);
    _debounce.run(() {
      if (!mounted) return;
      setState(() => _typing = false);
      context.read<ProductProvider>().search(text);
    });
  }

  void _clearSearch() {
    _debounce.cancel();
    _search.clear();
    setState(() => _typing = false);
    context.read<ProductProvider>().search('');
  }

  Future<void> _scan() async {
    final code = await context.pushAppRoute<String?>(
      AppRoutes.barcodeScanner,
      extra: const BarcodeScannerArgs(captureOnly: true),
    );
    if (!mounted || code == null || code.isEmpty) return;
    _search.text = code;
    _onSearch(code);
  }

  /// The box says what the list was searched for, also when that was done on
  /// another page: six jars under an empty box look like the whole shop.
  void _sameWords(ProductProvider products) {
    bool differs() =>
        !_typing && !products.isLoading && _search.text != products.searchQuery;
    if (!differs()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && differs()) {
        setState(() => _search.text = products.searchQuery);
      }
    });
  }

  Future<void> _refresh() async {
    _debounce.cancel();
    setState(() => _typing = false);
    await context.read<ProductProvider>().refreshProducts();
  }

  // -- Opening and picking --------------------------------------------------

  void _open(ProductModel product, ProductListLayout layout) {
    if (layout == ProductListLayout.tableAndPage) {
      _tableFocus.requestFocus();
      setState(() => _openId = _openId == product.id ? null : product.id);
      return;
    }
    Navigator.pushNamed(context, AppRoutes.productDetail, arguments: product);
  }

  /// All of them have to be here: "Pick all" would mean the first page.
  void _startPicking() {
    setState(() => _picking = true);
    final products = context.read<ProductProvider>();
    if (!products.isFullCatalogLoaded) unawaited(products.loadAnalytics());
  }

  /// The box that was ticked last. With Shift, all from there to the next one.
  String? _lastTicked;

  void _pick(String id, {bool table = false}) {
    HapticFeedback.selectionClick();
    final shown = _products?.products ?? const <ProductModel>[];
    final from = table && HardwareKeyboard.instance.isShiftPressed
        ? shown.indexWhere((p) => p.id == _lastTicked)
        : -1;
    final to = from < 0 ? -1 : shown.indexWhere((p) => p.id == id);
    if (!_picking) _startPicking();
    setState(() {
      _lastTicked = id;
      if (to >= 0) {
        for (var i = math.min(from, to); i <= math.max(from, to); i++) {
          _picked.add(shown[i].id);
        }
      } else if (!_picked.remove(id)) {
        _picked.add(id);
      }
      // In a table the boxes are always there. On a phone the last tick taken
      // away does not end it: mostly another one follows.
      if (table && _picked.isEmpty) _picking = false;
    });
  }

  void _stopPicking() => setState(() {
    _picking = false;
    _picked.clear();
  });

  /// By the cross or by "back". A slip of the thumb costs no twenty ticks.
  void _letGo() {
    final had = {..._picked};
    _stopPicking();
    if (had.length < 3) return;
    showUndoSnackBar(context, '${had.length} are not picked any more', () {
      if (!mounted) return;
      setState(() {
        _picking = true;
        _picked.addAll(had);
      });
    });
  }

  /// Everything that is shown now. What was picked before with other words in
  /// the search stays picked.
  void _pickAll(List<ProductModel> shown) {
    final ids = [for (final p in shown) p.id];
    final all = ids.every(_picked.contains);
    HapticFeedback.selectionClick();
    if (!_picking) _startPicking();
    setState(() => all ? _picked.removeAll(ids) : _picked.addAll(ids));
  }

  Future<void> _run(PickAction action) async {
    final products = context.read<ProductProvider>();
    final done = await action.run(context, [
      for (final id in _picked) ?products.productById(id),
    ]);
    if (done && mounted) _stopPicking();
  }

  /// What there is to do with a single one.
  Future<void> _runForOne(ProductModel product, ProductAction action) async {
    await doProductAction(context, product, action);
    if (mounted) _stopPicking();
  }

  // On a tab, "back" asks the tabs and the page alike. While picking it is for
  // the ticks.
  @override
  bool get takesBack => mounted && _picking && Visibility.of(context);

  /// Going to another page does not lose them.
  @override
  bool get stays => true;

  @override
  Future<bool> closePane() async => true;

  /// Up and down go through the table while a product is open beside it.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (_openId == null) {
      if (!_picking || key != LogicalKeyboardKey.escape) {
        return KeyEventResult.ignored;
      }
      _letGo();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _openId = null);
      return KeyEventResult.handled;
    }
    final by = key == LogicalKeyboardKey.arrowDown
        ? 1
        : key == LogicalKeyboardKey.arrowUp
        ? -1
        : 0;
    if (by == 0) return KeyEventResult.ignored;
    final shown = _products?.products ?? const <ProductModel>[];
    final at = shown.indexWhere((p) => p.id == _openId);
    if (at < 0) return KeyEventResult.ignored;
    final next = (at + by).clamp(0, shown.length - 1);
    if (next != at) {
      setState(() => _openId = shown[next].id);
      if (_scroll.hasClients) {
        _scroll.animateTo(
          (_scroll.offset + by * ProductTableRow.height).clamp(
            0,
            _scroll.position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
        );
      }
    }
    return KeyEventResult.handled;
  }

  // -- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewProducts,
    featureName: 'Products',
    child: LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.clamp(0.0, _maxWidth);
        return _screen(context, ProductListLayout.forWidth(width), width);
      },
    ),
  );

  Widget _screen(BuildContext context, ProductListLayout layout, double width) {
    final products = context.watch<ProductProvider>();
    _products = products;
    _watchLoading(products.isLoading);
    _sameWords(products);
    final open = layout == ProductListLayout.tableAndPage && _openId != null
        ? products.productById(_openId!)
        : null;
    final list = _list(context, layout, products, open);
    final thumb = _picking && !layout.isTable;
    final page = Scaffold(
      backgroundColor: AppTheme.bg(context),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(
          bottom:
              floatingNavContentInset(context) +
              (thumb ? PickBar.heightOf(context) : 0),
        ),
        child: ScrollToTopButton(
          controller: _scroll,
          heroTag: 'products-to-top',
        ),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: SizedBox(
            width: width,
            child: thumb
                ? Stack(
                    children: [
                      Positioned.fill(child: list),
                      Positioned(
                        left: 12,
                        right: 12,
                        // Clear of the tabs, and of Nova in the middle of them.
                        // A page of its own has none.
                        bottom: math.max(
                          Navigator.canPop(context)
                              ? 0
                              : floatingNavContentInset(context) - 10,
                          MediaQuery.viewPaddingOf(context).bottom + 12,
                        ),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: FadeSlideIn(
                              child: PickBar(
                                actions: _actions(context),
                                picked: _picked.length,
                                one: _picked.length == 1
                                    ? products.productById(_picked.first)
                                    : null,
                                onRun: _run,
                                onOne: _runForOne,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : open == null
                ? list
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: list),
                      Container(
                        width: (width * 0.36).clamp(380, 480),
                        decoration: BoxDecoration(
                          color: AppTheme.surface(context),
                          border: Border(
                            left: BorderSide(color: AppTheme.dividerC(context)),
                          ),
                        ),
                        child: ProductPageView(
                          key: ValueKey('page-${open.id}'),
                          product: open,
                          onClose: () => setState(() => _openId = null),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
    return PopScope(
      canPop: !_picking,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && takesBack) _letGo();
      },
      child: page,
    );
  }

  List<PickAction> _actions(BuildContext context) => PickAction.allowed(
    context,
    ProductRights.watch(context),
    QuickStockMode.allowed(context),
  );

  Widget _list(
    BuildContext context,
    ProductListLayout layout,
    ProductProvider products,
    ProductModel? open,
  ) {
    final rights = ProductRights.watch(context);
    // On a computer in line with every other page.
    final pad = Desk.hasMenu(context)
        ? 32.0
        : layout == ProductListLayout.rows
        ? 16.0
        : 24.0;
    final modes = QuickStockMode.allowed(context);
    // Gone from the list means gone from the selection.
    if (_picked.isNotEmpty && products.isFullCatalogLoaded) {
      _picked.removeWhere((id) => products.productById(id) == null);
    }
    return Focus(
      focusNode: _tableFocus,
      onKeyEvent: _onKey,
      child: RefreshIndicator(
        color: AppTheme.primary(context),
        onRefresh: _refresh,
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            _appBar(context, layout, products, rights, pad),
            if (products.errorMessage != null && products.products.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(pad, 8, pad, 0),
                sliver: SliverToBoxAdapter(
                  child: ProviderErrorBanner(
                    message: products.errorMessage!,
                    onDismiss: products.clearError,
                    onRetry: _refresh,
                  ),
                ),
              ),
            if (products.totalProducts > 0 || products.isLoading)
              SliverToBoxAdapter(
                child: _top(context, layout, products, rights, pad),
              ),
            ..._content(context, layout, products, rights, modes, open, pad),
            SliverToBoxAdapter(
              child: SizedBox(
                height:
                    floatingNavContentInset(context) +
                    16 +
                    (_picking && !layout.isTable
                        ? PickBar.heightOf(context)
                        : 0),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _appBar(
    BuildContext context,
    ProductListLayout layout,
    ProductProvider products,
    ProductRights rights,
    double pad,
  ) {
    final shortcuts = FeatureVisibility.watch(
      context,
    ).entriesIn(FeatureCategory.stock, placement: FeaturePlacement.tabShortcut);
    final wide = layout != ProductListLayout.rows;
    final desk = Desk.hasMenu(context);
    final title = AppTheme.display(
      desk ? 24 : 20,
      color: AppTheme.textPri(context),
    );
    // Opened from the menu of a computer it needs no arrow back: the menu is
    // still there. On a tablet the arrow leans out as on every other page.
    final fromMenu =
        desk && DeskNav.instance.isFirstPage(ModalRoute.of(context));
    final tablet = !desk && Responsive.isWide(context);
    final arrow = Navigator.canPop(context) && !fromMenu;
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: desk ? PageHead.height : kToolbarHeight,
      backgroundColor: desk ? AppTheme.bg(context) : AppTheme.surface(context),
      surfaceTintColor: Colors.transparent,
      titleSpacing: arrow || _picking ? 0 : pad,
      leadingWidth: tablet ? pad + 40 : null,
      leading: _picking
          ? IconButton(
              tooltip: 'Stop picking',
              onPressed: _letGo,
              icon: const Icon(Icons.close_rounded),
            )
          : arrow
          ? Padding(
              padding: EdgeInsets.only(left: tablet ? pad - 12 : 0),
              child: const BackButton(),
            )
          : null,
      title: !_picking
          ? Text('Products', style: title)
          : Row(
              children: [
                Text(
                  _picked.isEmpty ? 'Tap to pick' : '${_picked.length} picked',
                  style: title,
                ),
                if (layout.isTable) ...[
                  const SizedBox(width: 20),
                  Expanded(
                    child: PickButtons(
                      actions: _actions(context),
                      picked: _picked.length,
                      onRun: _run,
                    ),
                  ),
                  SizedBox(width: pad),
                ],
              ],
            ),
      actions: _picking
          ? null
          : [
              if (pageIsOpen(context, AppRoutes.categories))
                IconButton(
                  key: const Key('open-shelves'),
                  tooltip: 'Your shelves',
                  onPressed: () =>
                      Navigator.pushNamed(context, AppRoutes.categories),
                  icon: const Icon(Icons.shelves),
                ),
              if (rights.add)
                wide
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: FilledButton.icon(
                          // Marigold, as the round button of every other list.
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 50),
                            backgroundColor: AppTheme.marigold,
                            foregroundColor: AppTheme.toyInk,
                          ),
                          onPressed: () => showAddProductsSheet(context),
                          icon: const Icon(Icons.add_rounded, size: 20),
                          label: const Text('Add products'),
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: IconButton.filled(
                          tooltip: 'Add products',
                          style: IconButton.styleFrom(
                            backgroundColor: AppTheme.marigold,
                          ),
                          onPressed: () => showAddProductsSheet(context),
                          icon: const Icon(
                            Icons.add_rounded,
                            color: AppTheme.toyInk,
                          ),
                        ),
                      ),
              PopupMenuButton<VoidCallback>(
                tooltip: 'More',
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (run) => run(),
                itemBuilder: (context) => [
                  for (final entry in shortcuts)
                    _menuLine(
                      entry.icon,
                      entry.label,
                      () => Navigator.pushNamed(this.context, entry.route),
                    ),
                  if ((rights.edit || rights.bulk) &&
                      pageIsOpen(
                        this.context,
                        AppRoutes.priceHistory,
                        listen: false,
                      ))
                    _menuLine(
                      Icons.history_rounded,
                      'What was changed',
                      () => Navigator.pushNamed(
                        this.context,
                        AppRoutes.priceHistory,
                      ),
                    ),
                ],
              ),
              if (desk) const SizedBox(width: 24) else const GuideFace(),
            ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(62),
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, 10),
          child: SizedBox(
            height: 52,
            child: _searchRow(context, products, joined: !wide),
          ),
        ),
      ),
    );
  }

  PopupMenuItem<VoidCallback> _menuLine(
    IconData icon,
    String label,
    VoidCallback run,
  ) => PopupMenuItem(
    value: run,
    child: Row(
      children: [
        Icon(icon, size: 20, color: AppTheme.textSec(context)),
        const SizedBox(width: 12),
        Flexible(child: Text(label)),
      ],
    ),
  );

  /// With the filters in the same box on a phone ([joined]): two boxes beside each
  /// other left no room for the words in the first one.
  Widget _searchRow(
    BuildContext context,
    ProductProvider products, {
    required bool joined,
  }) {
    final busy = _typing || products.isSearching;
    // Category and stock have their own place on the screen.
    final more =
        products.activeFilterCount -
        (products.selectedCategoryId != null ? 1 : 0) -
        (products.selectedStockStatus != null ? 1 : 0);
    final inBox = _search.text.isNotEmpty
        ? IconButton(
            tooltip: 'Clear search',
            onPressed: _clearSearch,
            icon: const Icon(Icons.close_rounded),
          )
        : kIsWeb || !context.watch<SettingsProvider>().barcodeEnabled
        ? null
        : IconButton(
            tooltip: 'Scan a barcode',
            onPressed: _scan,
            icon: const Icon(Icons.qr_code_scanner_rounded),
          );
    Widget filters(Widget button) => Badge(
      isLabelVisible: more > 0,
      label: Text('$more'),
      offset: joined ? const Offset(-4, 4) : null,
      child: button,
    );
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('product-search'),
            controller: _search,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            onChanged: _onSearch,
            decoration: InputDecoration(
              hintText: 'Name, company or barcode',
              prefixIcon: busy
                  ? const Padding(
                      padding: EdgeInsets.all(15),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    )
                  : const Icon(Icons.search_rounded),
              suffixIcon: !joined
                  ? inBox
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ?inBox,
                        filters(
                          IconButton(
                            tooltip: 'More filters',
                            color: more > 0 ? AppTheme.primary(context) : null,
                            onPressed: () => showProductFilters(context),
                            icon: const Icon(Icons.tune_rounded),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
        if (!joined) ...[
          const SizedBox(width: 8),
          filters(
            Tooltip(
              message: 'More filters',
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 52),
                  backgroundColor: more > 0
                      ? AppTheme.primaryTint(context)
                      : null,
                  side: BorderSide(
                    color: more > 0
                        ? AppTheme.primary(context)
                        : AppTheme.inputBorder(context),
                  ),
                ),
                onPressed: () => showProductFilters(context),
                icon: const Icon(Icons.tune_rounded, size: 20),
                label: const Text('Filter'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Tiles, the "fix your list" card, categories, and how it is sorted.
  Widget _top(
    BuildContext context,
    ProductListLayout layout,
    ProductProvider products,
    ProductRights rights,
    double pad,
  ) {
    final rows = layout == ProductListLayout.rows;
    final tidy =
        !_tidyHidden &&
            rights.edit &&
            !products.isLoading &&
            pageIsOpen(context, AppRoutes.productTidy)
        ? ProductTidy.of(
            products.analyticsProducts,
            pricing: rights.prices,
            costs: rights.costs,
            categories: context.watch<CategoryProvider>().idsIfLoaded,
            oldPacksGone: OldPacks.gone(
              products.analyticsProducts,
              context.watch<StockProvider>().allTransactions,
            ),
          )
        : null;
    final card = tidy == null || tidy.isDone
        ? null
        : TidyCard(
            tidy: tidy,
            slim: rows,
            // Whoever had a look knows it. Then the products come first again.
            onStart: () async {
              await Navigator.pushNamed(context, AppRoutes.productTidy);
              if (mounted) await _hideTidy();
            },
            onHide: _hideTidy,
          );
    final searching = _search.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // While searching, results matter and everything else is in the way.
        if (!searching) ...[
          LostGoodsCard(padding: EdgeInsets.fromLTRB(pad, 12, pad, 0)),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 12, pad, 0),
            child: rows || card == null
                ? const StockTiles()
                : Row(
                    children: [
                      const Expanded(flex: 5, child: StockTiles()),
                      const SizedBox(width: 12),
                      Expanded(flex: 4, child: card),
                    ],
                  ),
          ),
          if (rows && card != null)
            Padding(padding: EdgeInsets.fromLTRB(pad, 8, pad, 0), child: card),
          Padding(
            padding: EdgeInsets.fromLTRB(rows ? 0 : pad, 10, rows ? 0 : pad, 0),
            child: const CategoryChips(),
          ),
        ],
        Padding(
          padding: EdgeInsets.symmetric(horizontal: rows ? 0 : pad),
          child: const ActiveFilters(),
        ),
        if (products.isOnlyPart)
          Padding(
            padding: EdgeInsets.fromLTRB(pad, 10, pad, 0),
            child: _OnlyPart(
              here: products.allProducts.length,
              busy: products.isLoadingAnalytics,
              onRest: () => products.loadAnalytics(force: true),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 4, pad - 8, 2),
          child: _countAndSort(context, products, rights),
        ),
      ],
    );
  }

  static const _sorts = [
    (ProductSort.name, 'Name'),
    (ProductSort.stockLow, 'Least stock'),
    (ProductSort.stockHigh, 'Most stock'),
    (ProductSort.sellsMost, 'Sells most'),
    (ProductSort.newest, 'Newest'),
    (ProductSort.priceLow, 'Lowest price'),
    (ProductSort.priceHigh, 'Highest price'),
  ];

  void _sort(String by) {
    final products = context.read<ProductProvider>();
    final bySales = by == ProductSort.sellsMost;
    products.sortProducts(
      by,
      perDay: {
        if (bySales)
          for (final line in shopPlan(context, listen: false).lines)
            line.product.id: line.perDay,
      },
    );
    if (!bySales || products.isFullCatalogLoaded) return;
    // The plan knows only the products that are here, and the rest would stay
    // at the end of the list. So it is asked again when they have come.
    products.loadAnalytics().then((_) {
      if (mounted && products.isFullCatalogLoaded && products.sortBy == by) {
        _sort(by);
      }
    });
  }

  Widget _countAndSort(
    BuildContext context,
    ProductProvider products,
    ProductRights rights,
  ) {
    final n = products.products.length;
    final part = products.isOnlyPart;
    final count = products.hasMoreProducts && !products.isInSearchMode
        ? '$n+ products'
        : n == 1
        ? '1 product'
        : '$n products';
    final all = n > 0 && products.products.every((p) => _picked.contains(p.id));
    final some = products.hasActiveFilters;
    final prices = context.watch<SettingsProvider>().pricingEnabled;
    final sort = _sorts
        .where((s) => s.$1 == products.sortBy)
        .map((s) => s.$2)
        .firstOrNull;
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              if (_picking && n > 0 && products.isFullCatalogLoaded && !part)
                Flexible(
                  child: _wordButton(
                    key: const Key('pick-all'),
                    // It says what "all" is: with words in the search it is not the
                    // whole shop.
                    all
                        ? some
                              ? 'Untick these $n'
                              : 'Untick all'
                        : some
                        ? 'Pick these $n'
                        : 'Pick all $n',
                    () => _pickAll(products.products),
                  ),
                )
              else ...[
                Flexible(
                  child: Text(
                    products.isLoading ? '' : count,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ),
                if (!_picking && n > 1 && rights.canPick && !products.isLoading)
                  _wordButton(
                    key: const Key('pick-many'),
                    'Pick',
                    _startPicking,
                    icon: Icons.check_box_outlined,
                  ),
              ],
            ],
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Change the order',
          initialValue: products.sortBy,
          onSelected: _sort,
          itemBuilder: (context) => [
            for (final (id, label) in _sorts)
              if (prices ||
                  (id != ProductSort.priceLow && id != ProductSort.priceHigh))
                PopupMenuItem(
                  value: id,
                  child: Row(
                    children: [
                      Expanded(child: Text(label)),
                      if (id == products.sortBy)
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppTheme.primary(context),
                        ),
                    ],
                  ),
                ),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.swap_vert_rounded,
                    size: 18,
                    color: AppTheme.primaryText(context),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    sort ?? 'Name',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _wordButton(
    String label,
    VoidCallback onTap, {
    Key? key,
    IconData? icon,
  }) => TextButton.icon(
    key: key,
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      textStyle: const TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
    ),
    onPressed: onTap,
    icon: icon == null ? null : Icon(icon, size: 18),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );

  List<Widget> _content(
    BuildContext context,
    ProductListLayout layout,
    ProductProvider products,
    ProductRights rights,
    List<QuickStockMode> modes,
    ProductModel? open,
    double pad,
  ) {
    if (products.isLoading) {
      return [
        SliverFillRemaining(
          child: _slow
              ? _Waiting(
                  text: 'This is taking longer than usual',
                  onRetry: () {
                    _watchLoading(false);
                    _refresh();
                  },
                )
              : const ShimmerLoading(itemCount: 6, layout: ShimmerLayout.card),
        ),
      ];
    }
    final shown = products.products;
    if (shown.isEmpty) {
      return [
        SliverToBoxAdapter(child: _empty(context, products, rights, pad)),
      ];
    }
    final more = products.hasMoreProducts && !products.isInSearchMode
        ? SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: products.isLoadingMore
                    ? const SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : TextButton(
                        onPressed: products.loadMoreProducts,
                        child: const Text('Show more'),
                      ),
              ),
            ),
          )
        : null;
    return [
      if (layout.isTable)
        _table(context, shown, products, rights, modes, open, pad)
      else
        _rows(context, layout, shown, rights, modes, pad),
      ?more,
    ];
  }

  Widget _rows(
    BuildContext context,
    ProductListLayout layout,
    List<ProductModel> shown,
    ProductRights rights,
    List<QuickStockMode> modes,
    double pad,
  ) {
    Widget row(BuildContext context, int i) {
      final p = shown[i];
      final row = ProductRow(
        key: ValueKey(p.id),
        product: p,
        rights: rights,
        stockModes: modes,
        picking: _picking,
        picked: _picked.contains(p.id),
        onPick: rights.canPick ? () => _pick(p.id) : null,
        onTap: () => _open(p, layout),
      );
      return i > AnimatedListItem.maxAnimatedIndex
          ? row
          : AnimatedListItem(index: i, child: row);
    }

    final scale = MediaQuery.textScalerOf(context).scale(1);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: pad),
      sliver: layout == ProductListLayout.pairs
          ? SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 8,
                mainAxisExtent: 84 * (scale < 1 ? 1 : scale),
              ),
              itemCount: shown.length,
              itemBuilder: row,
            )
          : SliverList.separated(
              itemCount: shown.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: row,
            ),
    );
  }

  Widget _table(
    BuildContext context,
    List<ProductModel> shown,
    ProductProvider products,
    ProductRights rights,
    List<QuickStockMode> modes,
    ProductModel? open,
    double pad,
  ) => SliverLayoutBuilder(
    builder: (context, box) {
      final columns = ProductColumns.fit(
        box.crossAxisExtent - pad * 2,
        prices: rights.prices,
        costs: rights.costs,
      );
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        sliver: DecoratedSliver(
          decoration: BoxDecoration(
            border: Border.all(color: AppTheme.glassBorderCont(context)),
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              PinnedHeaderSliver(
                child: ProductTableHead(
                  columns: columns,
                  sortBy: products.sortBy,
                  onSort: _sort,
                  picking: _picking && _picked.isNotEmpty,
                  allPicked: shown.every((p) => _picked.contains(p.id)),
                  onPickAll: rights.canPick ? () => _pickAll(shown) : null,
                ),
              ),
              SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final p = shown[i];
                  return ProductTableRow(
                    key: ValueKey(p.id),
                    product: p,
                    columns: columns,
                    rights: rights,
                    stockModes: modes,
                    selected: open?.id == p.id,
                    picking: _picking,
                    picked: _picked.contains(p.id),
                    onPick: rights.canPick
                        ? () => _pick(p.id, table: true)
                        : null,
                    onTap: () =>
                        _open(p, ProductListLayout.forWidth(_fullWidth)),
                  );
                },
              ),
            ],
          ),
        ),
      );
    },
  );

  /// The width of the whole screen, not of the table when a page is beside it.
  double get _fullWidth {
    final box = context.findRenderObject() as RenderBox?;
    return (box?.size.width ?? 0).clamp(0, _maxWidth);
  }

  Widget _empty(
    BuildContext context,
    ProductProvider products,
    ProductRights rights,
    double pad,
  ) {
    if (products.errorMessage != null) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load products',
        subtitle: products.errorMessage!,
        buttonText: 'Try again',
        onButtonPressed: _refresh,
      );
    }
    if (products.isSearching || _typing || products.isLoadingAnalytics) {
      return const _Waiting(text: 'Looking...');
    }
    final words = _search.text.trim();
    if (words.isNotEmpty) {
      final isCode = RegExp(r'^\d{6,}$').hasMatch(words);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: EmptyStateWidget(
          icon: Icons.search_off_rounded,
          title: isCode
              ? 'No product has this code'
              : 'Nothing called "$words"',
          subtitle: products.activeFilterCount > 0
              ? 'Try without the filters, or other words'
              : 'Try other words, or add it now',
          buttonText: products.activeFilterCount > 0
              ? 'Clear the filters'
              : rights.add
              ? 'Add it'
              : null,
          onButtonPressed: products.activeFilterCount > 0
              ? () {
                  products.clearFilters();
                  products.search(words);
                }
              : rights.add
              ? () => context.pushAppRoute(
                  AppRoutes.addProduct,
                  extra: isCode ? words : _named(words),
                )
              : null,
        ),
      );
    }
    if (products.activeFilterCount > 0) {
      final good = products.selectedStockStatus != null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: EmptyStateWidget(
          icon: good ? Icons.thumb_up_alt_rounded : Icons.filter_alt_off,
          title: switch (products.selectedStockStatus) {
            'low_stock' => 'Nothing is running low',
            'out_of_stock' => 'Nothing has run out',
            _ => 'Nothing here',
          },
          subtitle: good
              ? 'Well done. Your shelves are full'
              : 'No product fits these filters',
          buttonText: 'Show all products',
          onButtonPressed: products.clearFilters,
        ),
      );
    }
    if (rights.add) return _NoProductsYet(pad: pad);
    return const EmptyStateWidget(
      icon: Icons.inventory_2_outlined,
      title: 'No products yet',
      subtitle: 'They show here once someone adds them',
    );
  }

  /// An empty product with only a name, for the form to start from.
  static ProductModel _named(String name) {
    final now = DateTime.now();
    return ProductModel(
      id: '',
      name: name,
      categoryId: '',
      quantity: 0,
      createdAt: now,
      updatedAt: now,
    );
  }
}

/// The line was slow, and only the first products came. It used to look as if
/// they were all of them: a raise of all prices left the rest at the old one.
class _OnlyPart extends StatelessWidget {
  const _OnlyPart({
    required this.here,
    required this.busy,
    required this.onRest,
  });

  final int here;
  final bool busy;
  final VoidCallback onRest;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
    decoration: BoxDecoration(
      color: AppTheme.tint(context, AppTheme.warning(context)),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Only $here of your products are here. The internet was slow.',
            style: TextStyle(
              fontSize: 14,
              height: 1.35,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        TextButton(
          onPressed: busy ? null : onRest,
          child: Text(busy ? 'Loading...' : 'Load the rest'),
        ),
      ],
    ),
  );
}

class _Waiting extends StatelessWidget {
  const _Waiting({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(48),
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox.square(
            dimension: 30,
            child: CircularProgressIndicator(strokeWidth: 2.6),
          ),
          const SizedBox(height: 14),
          Text(text, style: TextStyle(color: AppTheme.textSec(context))),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

/// An empty list, with every way to fill it.
class _NoProductsYet extends StatelessWidget {
  const _NoProductsYet({required this.pad});

  final double pad;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(pad, 32, pad, 24),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'No products yet',
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Add them the way that is easiest for you.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.textSec(context), height: 1.4),
            ),
            const SizedBox(height: 16),
            AddProductsWays.of(context),
          ],
        ),
      ),
    ),
  );
}
