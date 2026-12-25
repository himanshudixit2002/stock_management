import 'dart:async';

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
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/desk.dart';
import '../../utils/debouncer.dart';
import '../../utils/product_tidy.dart';
import '../../utils/shop_plan.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/floating_nav_padding.dart';
import '../../widgets/page_scaffold.dart' show PageHead;
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/shimmer_loading.dart';
import 'product_actions.dart';
import 'product_page_view.dart';
import 'widgets/add_products_ways.dart';
import 'widgets/change_prices_sheet.dart';
import 'widgets/list_header.dart';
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
  const ProductListScreen({super.key});

  @override
  State<ProductListScreen> createState() => _ProductListScreenState();
}

class _ProductListScreenState extends State<ProductListScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _scroll = ScrollController();
  final _tableFocus = FocusNode(debugLabel: 'product table');
  final _debounce = Debouncer();
  Timer? _slowTimer;
  bool _slow = false;
  bool _typing = false;
  bool _showTop = false;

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
  }

  @override
  void dispose() {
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
    final show = _scroll.offset > 400;
    if (show != _showTop) setState(() => _showTop = show);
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

  Future<void> _refresh() async {
    _debounce.cancel();
    final products = context.read<ProductProvider>();
    await products.refreshProducts();
    // Loading again forgets the search, but the words are still in the box.
    if (mounted && _search.text.isNotEmpty) {
      await products.search(_search.text);
    }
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

  void _pick(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      _picking = true;
      if (!_picked.remove(id)) _picked.add(id);
      if (_picked.isEmpty) _picking = false;
    });
  }

  void _stopPicking() => setState(() {
    _picking = false;
    _picked.clear();
  });

  void _pickAll(List<ProductModel> shown) => setState(() {
    final all = shown.every((p) => _picked.contains(p.id));
    if (all) {
      _picked.clear();
      _picking = false;
    } else {
      _picked.addAll([for (final p in shown) p.id]);
      _picking = true;
    }
  });

  /// Up and down go through the table while a product is open beside it.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _openId == null) return KeyEventResult.ignored;
    final key = event.logicalKey;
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
    final open = layout == ProductListLayout.tableAndPage && _openId != null
        ? products.productById(_openId!)
        : null;
    final list = _list(context, layout, products, open);
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      floatingActionButton: _showTop
          ? Padding(
              padding: EdgeInsets.only(
                bottom: floatingNavContentInset(context),
              ),
              child: FloatingActionButton.small(
                heroTag: 'products-to-top',
                tooltip: 'Go to the top',
                onPressed: () => _scroll.animateTo(
                  0,
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOutCubic,
                ),
                backgroundColor: AppTheme.surface(context),
                foregroundColor: AppTheme.primary(context),
                child: const Icon(Icons.arrow_upward_rounded),
              ),
            )
          : null,
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: SizedBox(
            width: width,
            child: open == null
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
  }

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
    final modes = QuickStockMode.allowed(
      context.watch<AuthProvider>().currentUser,
    );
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
              child: SizedBox(height: floatingNavContentInset(context) + 16),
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
    final shortcuts = FeatureVisibility.watch(context).entriesIn(
      FeatureCategory.inventory,
      placement: FeaturePlacement.tabShortcut,
    );
    final wide = layout != ProductListLayout.rows;
    final desk = Desk.hasMenu(context);
    final title = AppTheme.display(
      desk ? 24 : 20,
      color: AppTheme.textPri(context),
    );
    return SliverAppBar(
      pinned: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: desk ? PageHead.height : kToolbarHeight,
      backgroundColor: desk ? AppTheme.bg(context) : AppTheme.surface(context),
      surfaceTintColor: Colors.transparent,
      titleSpacing: Navigator.canPop(context) || _picking ? 0 : pad,
      leading: _picking
          ? IconButton(
              tooltip: 'Stop picking',
              onPressed: _stopPicking,
              icon: const Icon(Icons.close_rounded),
            )
          : null,
      title: Text(
        _picking ? '${_picked.length} picked' : 'Products',
        style: title,
      ),
      actions: _picking
          ? null
          : [
              if (rights.add)
                wide
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: FilledButton.icon(
                          // Marigold, as the round button of every other list.
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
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
                  if (rights.canPick)
                    _menuLine(
                      Icons.check_box_rounded,
                      'Pick many',
                      () => setState(() => _picking = true),
                    ),
                  for (final entry in shortcuts)
                    _menuLine(
                      entry.icon,
                      entry.label,
                      () => Navigator.pushNamed(this.context, entry.route),
                    ),
                ],
              ),
              SizedBox(width: desk ? 24 : (wide ? 12 : 0)),
            ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(62),
        child: Padding(
          padding: EdgeInsets.fromLTRB(pad, 0, pad, 10),
          child: SizedBox(
            height: 52,
            child: _picking
                ? _pickActions(context, products, rights)
                : _searchRow(context, products),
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

  Widget _searchRow(BuildContext context, ProductProvider products) {
    final busy = _typing || products.isSearching;
    // Category and stock have their own place on the screen.
    final more =
        products.activeFilterCount -
        (products.selectedCategoryId != null ? 1 : 0) -
        (products.selectedStockStatus != null ? 1 : 0);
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
              hintText: 'Search name, brand or barcode',
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              prefixIcon: busy
                  ? const Padding(
                      padding: EdgeInsets.all(15),
                      child: SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      ),
                    )
                  : const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isNotEmpty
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
                    ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Badge(
          isLabelVisible: more > 0,
          label: Text('$more'),
          child: IconButton.outlined(
            tooltip: 'More filters',
            style: IconButton.styleFrom(
              minimumSize: const Size(50, 50),
              backgroundColor: more > 0 ? AppTheme.primaryTint(context) : null,
              side: BorderSide(
                color: more > 0
                    ? AppTheme.primary(context)
                    : AppTheme.inputBorder(context),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
            ),
            onPressed: () => showProductFilters(context),
            icon: const Icon(Icons.tune_rounded),
          ),
        ),
      ],
    );
  }

  Widget _pickActions(
    BuildContext context,
    ProductProvider products,
    ProductRights rights,
  ) {
    final picked = [
      for (final p in products.analyticsProducts)
        if (_picked.contains(p.id)) p,
    ];
    final shown = products.products;
    final all = shown.isNotEmpty && shown.every((p) => _picked.contains(p.id));
    final none = picked.isEmpty;
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(vertical: 4),
      children: [
        _pickButton(
          all ? Icons.deselect_rounded : Icons.select_all_rounded,
          all ? 'None' : 'All ${shown.length}',
          () => _pickAll(shown),
        ),
        if (rights.edit && rights.prices)
          _pickButton(
            Icons.sell_rounded,
            'Change prices',
            none
                ? null
                : () async {
                    final changed = await showChangePrices(context, picked);
                    if (changed && mounted) _stopPicking();
                  },
          ),
        if (rights.bulk)
          _pickButton(
            Icons.edit_note_rounded,
            'Edit together',
            none
                ? null
                : () async {
                    await context.pushAppRoute(
                      AppRoutes.bulkEdit,
                      extra: {..._picked},
                    );
                    if (mounted) _stopPicking();
                  },
          ),
        if (rights.prices)
          _pickButton(
            Icons.share_rounded,
            'Share prices',
            none ? null : () => sharePrices(context, picked),
          ),
      ],
    );
  }

  Widget _pickButton(IconData icon, String label, VoidCallback? onTap) =>
      Padding(
        padding: const EdgeInsets.only(right: 8),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            backgroundColor: AppTheme.card(context),
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 19),
          label: Text(label),
        ),
      );

  /// Tiles, the "fix your list" card, categories, and how it is sorted.
  Widget _top(
    BuildContext context,
    ProductListLayout layout,
    ProductProvider products,
    ProductRights rights,
    double pad,
  ) {
    final tidy = !_tidyHidden && rights.edit && !_picking && !products.isLoading
        ? ProductTidy.of(products.analyticsProducts, pricing: rights.prices)
        : null;
    final card = tidy == null || tidy.isDone
        ? null
        : TidyCard(
            tidy: tidy,
            onStart: () => Navigator.pushNamed(context, AppRoutes.productTidy),
            onHide: _hideTidy,
          );
    final rows = layout == ProductListLayout.rows;
    final searching = _search.text.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // While searching, results matter and everything else is in the way.
        if (!searching) ...[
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
        Padding(
          padding: EdgeInsets.fromLTRB(pad, 4, pad - 8, 2),
          child: _countAndSort(context, products),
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

  Widget _countAndSort(BuildContext context, ProductProvider products) {
    final n = products.products.length;
    final count = products.hasMoreProducts && !products.isInSearchMode
        ? '$n+ products'
        : n == 1
        ? '1 product'
        : '$n products';
    final prices = context.watch<SettingsProvider>().pricingEnabled;
    final sort = _sorts
        .where((s) => s.$1 == products.sortBy)
        .map((s) => s.$2)
        .firstOrNull;
    return Row(
      children: [
        Expanded(
          child: Text(
            products.isLoading ? '' : count,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppTheme.textTer(context),
            ),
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
                      fontSize: 13.5,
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
                    onPick: rights.canPick ? () => _pick(p.id) : null,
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
