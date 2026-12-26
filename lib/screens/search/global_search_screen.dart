import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../config/routes.dart';
import '../../providers/settings_provider.dart';
import '../../utils/racks.dart';
import '../../utils/responsive.dart';
import '../../utils/invoice_search.dart';
import '../../utils/product_search.dart';
import '../../models/vendor_model.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/billing_provider.dart';
import '../../widgets/guide/guide_face.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/animations.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/show_sheet.dart' show SheetInMiddle;
import '../../utils/currency.dart';
import '../../utils/debouncer.dart';
import '../../utils/date_formats.dart';
import '../products/widgets/product_row.dart' show StockPill;
import 'panel_sliver.dart';

enum _SearchCategory { all, products, customers, vendors, invoices, features }

/// What the signed-in user may search. Vendors and customers used to be listed
/// to everyone, including people whose role cannot open either list, and
/// vendors showed with the Vendors switch off.
class _SearchAccess {
  _SearchAccess(FeatureVisibility vis)
    : products = vis.has(AppPermissions.viewProducts),
      customers = vis.has(AppPermissions.viewCustomers),
      vendors = vis.gates.vendors && vis.has(AppPermissions.viewVendors),
      invoices = vis.gates.billing && vis.has(AppPermissions.viewInvoices),
      costs = vis.has(AppPermissions.viewCosts);

  final bool products;
  final bool customers;
  final bool vendors;
  final bool invoices;

  /// The bills of suppliers say what goods cost.
  final bool costs;

  bool allows(_SearchCategory c) => switch (c) {
    _SearchCategory.all || _SearchCategory.features => true,
    _SearchCategory.products => products,
    _SearchCategory.customers => customers,
    _SearchCategory.vendors => vendors,
    _SearchCategory.invoices => invoices,
  };

  /// "name, barcode, phone or bill number": what can be typed.
  String describe() {
    final parts = [
      'name',
      if (products) 'barcode',
      if (customers) 'phone',
      if (invoices) 'bill number',
    ];
    if (parts.length == 1) return parts.first;
    return '${parts.sublist(0, parts.length - 1).join(', ')} or ${parts.last}';
  }
}

class GlobalSearchScreen extends StatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final _searchController = TextEditingController();
  final _searchDebounce = Debouncer();
  String _query = '';
  final List<String> _recentSearches = [];
  _SearchCategory _selectedCategory = _SearchCategory.all;

  List<RankedProductSearchItem> _productResults = [];
  ProductProvider? _productProviderRef;
  bool _hadFullProductCatalog = false;
  List<VendorModel> _vendorResults = [];
  List<CustomerModel> _customerResults = [];
  List<InvoiceModel> _invoiceResults = [];
  List<FeatureEntry> _featureResults = [];

  static const String _recentSearchesKey = 'recent_searches';
  static const int _maxRecentSearches = 10;

  bool _hasFilteredResults() {
    switch (_selectedCategory) {
      case _SearchCategory.all:
        return _productResults.isNotEmpty ||
            _vendorResults.isNotEmpty ||
            _customerResults.isNotEmpty ||
            _invoiceResults.isNotEmpty ||
            _featureResults.isNotEmpty;
      case _SearchCategory.products:
        return _productResults.isNotEmpty;
      case _SearchCategory.vendors:
        return _vendorResults.isNotEmpty;
      case _SearchCategory.customers:
        return _customerResults.isNotEmpty;
      case _SearchCategory.invoices:
        return _invoiceResults.isNotEmpty;
      case _SearchCategory.features:
        return _featureResults.isNotEmpty;
    }
  }

  @override
  void initState() {
    super.initState();
    _loadRecentSearches();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pp = context.read<ProductProvider>();
      _productProviderRef = pp;
      pp.addListener(_onProductCatalogChanged);
      _hadFullProductCatalog = pp.isAnalyticsLoaded;
      if (!pp.isAnalyticsLoaded && !pp.isLoadingAnalytics) {
        pp.loadAnalytics();
      }
    });
  }

  void _onProductCatalogChanged() {
    if (!mounted) return;
    final pp = _productProviderRef ?? context.read<ProductProvider>();
    final full = pp.isAnalyticsLoaded;
    if (full && !_hadFullProductCatalog && _query.isNotEmpty) {
      _hadFullProductCatalog = true;
      _performSearch(_query);
    } else if (!full) {
      _hadFullProductCatalog = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final access = _SearchAccess(FeatureVisibility.read(context));
    if (!access.allows(_selectedCategory)) {
      setState(() => _selectedCategory = _SearchCategory.all);
    }
  }

  @override
  void dispose() {
    _productProviderRef?.removeListener(_onProductCatalogChanged);
    _searchController.dispose();
    _searchDebounce.dispose();
    super.dispose();
  }

  Future<void> _loadRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_recentSearchesKey);
    if (list != null && mounted) {
      setState(
        () => _recentSearches
          ..clear()
          ..addAll(list),
      );
    }
  }

  Future<void> _saveRecentSearches() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_recentSearchesKey, _recentSearches);
  }

  // -- In a window over the page, on a computer ------------------------------

  /// The result that Enter opens. Up and down choose another.
  int _at = 0;

  bool get _floating => SheetInMiddle.isHere(context);

  /// The window goes away; the page it was over does not.
  void _open(String route, [Object? arguments]) {
    final navigator = Navigator.of(context);
    if (_floating) navigator.pop();
    navigator.pushNamed(route, arguments: arguments);
  }

  /// The shown results in the order they stand in.
  List<(String, Object?)> get _inOrder {
    bool shows(_SearchCategory c) =>
        _selectedCategory == _SearchCategory.all || _selectedCategory == c;
    return [
      if (shows(_SearchCategory.features))
        for (final e in _featureResults) (e.route, null),
      if (shows(_SearchCategory.products))
        for (final p in _productResults) (AppRoutes.productDetail, p.product),
      if (shows(_SearchCategory.vendors))
        for (final v in _vendorResults) (AppRoutes.vendorDetail, v),
      if (shows(_SearchCategory.customers))
        for (final c in _customerResults) (AppRoutes.customerDetail, c.id),
      if (shows(_SearchCategory.invoices))
        for (final i in _invoiceResults) (AppRoutes.invoiceDetail, i.id),
    ];
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_floating) return KeyEventResult.ignored;
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    final many = _inOrder.length;
    if (by == 0 || many == 0) return KeyEventResult.ignored;
    setState(() => _at = (_at + by) % many);
    return KeyEventResult.handled;
  }

  void _onEnter(String _) {
    // Letters typed just before have not been looked for yet.
    final typed = _searchController.text.trim();
    if (typed != _query) _performSearch(typed);
    final found = _inOrder;
    if (!_floating || found.isEmpty) return;
    _addToRecentSearches(_query);
    final (route, arguments) = found[_at.clamp(0, found.length - 1)];
    _open(route, arguments);
  }

  void _onSearchChanged(String value) {
    _searchDebounce.run(() => _performSearch(value.trim()));
  }

  void _performSearch(String query) {
    setState(() {
      _query = query;
      _at = 0;
    });

    if (query.isEmpty) {
      setState(() {
        _productResults = [];
        _vendorResults = [];
        _customerResults = [];
        _invoiceResults = [];
        _featureResults = [];
      });
      return;
    }

    final lower = query.toLowerCase();
    final vis = FeatureVisibility.read(context);
    final access = _SearchAccess(vis);
    final productProvider = context.read<ProductProvider>();
    final catalog = productProvider.isAnalyticsLoaded
        ? productProvider.analyticsProducts
        : productProvider.allProducts;
    final productLimit = _selectedCategory == _SearchCategory.products
        ? 100
        : 24;
    final vendors = context.read<VendorProvider>().vendors;
    final customers = context.read<CustomerProvider>().customers;

    setState(() {
      _productResults = access.products
          ? searchProductsRanked(catalog, query, limit: productLimit)
          : [];

      _vendorResults = access.vendors
          ? vendors
                .where(
                  (v) =>
                      v.name.toLowerCase().contains(lower) ||
                      v.email.toLowerCase().contains(lower) ||
                      v.phone.toLowerCase().contains(lower),
                )
                .take(10)
                .toList()
          : [];

      _customerResults = access.customers
          ? customers
                .where(
                  (c) =>
                      c.name.toLowerCase().contains(lower) ||
                      c.email.toLowerCase().contains(lower) ||
                      c.phone.toLowerCase().contains(lower),
                )
                .take(10)
                .toList()
          : [];

      if (access.invoices) {
        final billing = context.read<BillingProvider>();
        _invoiceResults = billing.invoices
            .where((i) => access.costs || !i.isPurchase)
            .where((i) => invoiceMatchesSearch(i, query))
            .take(15)
            .toList();
      } else {
        _invoiceResults = [];
      }

      _featureResults = vis.searchFeatures(
        query,
        limit: _selectedCategory == _SearchCategory.features ? 30 : 4,
      );
    });
  }

  void _onRecentTap(String query) {
    _searchController.text = query;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: query.length),
    );
    _performSearch(query);
  }

  void _addToRecentSearches(String query) {
    if (query.isEmpty) return;
    setState(() {
      _recentSearches.remove(query);
      _recentSearches.insert(0, query);
      while (_recentSearches.length > _maxRecentSearches) {
        _recentSearches.removeLast();
      }
    });
    _saveRecentSearches();
  }

  @override
  Widget build(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final access = _SearchAccess(FeatureVisibility.watch(context));

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: GuideFace.inBar(
        context,
        AppBar(
          titleSpacing: 0,
          leading: _floating ? const Icon(Icons.search_rounded) : null,
          title: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.contentMaxWidth(context),
            ),
            child: Focus(
              onKeyEvent: _onKey,
              skipTraversal: true,
              canRequestFocus: false,
              child: TextField(
                controller: _searchController,
                autofocus: true,
                onSubmitted: _floating ? _onEnter : null,
                decoration: InputDecoration(
                  hintText: 'Search everything',
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                ),
                style: const TextStyle(fontSize: 16),
                onChanged: _onSearchChanged,
              ),
            ),
          ),
          actions: [
            if (_searchController.text.isNotEmpty)
              IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () {
                  _searchController.clear();
                  _performSearch('');
                },
              ),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.formMaxWidth(context),
          ),
          child: Container(
            decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_query.isNotEmpty) ...[
                  _buildCategoryTabs(access),
                  if (access.products && !productProvider.isAnalyticsLoaded)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        Responsive.horizontalPadding(context),
                        0,
                        Responsive.horizontalPadding(context),
                        8,
                      ),
                      child: Text(
                        'Your products are still loading. You will see more soon.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                ],
                Expanded(
                  child: _query.isEmpty
                      ? _buildRecentSearches(access)
                      : _buildResults(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecentSearches(_SearchAccess access) {
    if (_recentSearches.isEmpty) {
      return EmptyStateWidget(
        icon: Icons.search_rounded,
        title: 'What are you looking for?',
        subtitle: [
          'Type a ${access.describe()}.',
          if (access.products) 'Or type stock:low to see what is running low.',
        ].join(' '),
      );
    }

    return ListView(
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
        vertical: 8,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'You looked for',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() => _recentSearches.clear());
                _saveRecentSearches();
              },
              child: const Text('Clear'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          children: _recentSearches.map((q) {
            return ActionChip(label: Text(q), onPressed: () => _onRecentTap(q));
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildCategoryTabs(_SearchAccess access) {
    final categories = _SearchCategory.values.where(access.allows).toList();
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: Responsive.horizontalPadding(context),
        ),
        child: Row(
          children: categories.map((cat) {
            final isSelected = _selectedCategory == cat;
            final label = switch (cat) {
              _SearchCategory.all => 'All',
              _SearchCategory.products => 'Products',
              _SearchCategory.vendors => 'Suppliers',
              _SearchCategory.customers => 'Customers',
              _SearchCategory.invoices => 'Invoices',
              _SearchCategory.features => 'Features',
            };
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                label: Text(label),
                selected: isSelected,
                onSelected: (_) {
                  setState(() => _selectedCategory = cat);
                  if (_query.isNotEmpty) _performSearch(_query);
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildResults() {
    if (!_hasFilteredResults()) {
      return EmptyStateWidget(
        icon: Icons.search_off_rounded,
        title: 'Nothing found',
        subtitle:
            'Nothing here is called "$_query". Try other words, or a part of '
            'the name.',
      );
    }

    final showFeatures =
        _selectedCategory == _SearchCategory.all ||
        _selectedCategory == _SearchCategory.features;
    final showProducts =
        _selectedCategory == _SearchCategory.all ||
        _selectedCategory == _SearchCategory.products;
    final showVendors =
        _selectedCategory == _SearchCategory.all ||
        _selectedCategory == _SearchCategory.vendors;
    final showCustomers =
        _selectedCategory == _SearchCategory.all ||
        _selectedCategory == _SearchCategory.customers;
    final showInvoices =
        _selectedCategory == _SearchCategory.all ||
        _selectedCategory == _SearchCategory.invoices;

    final sections = [
      // Features first: there are only a few, and someone typing "ledger" or
      // "ageing" is looking for the screen, not a product.
      if (showFeatures) ('Features', _featureResults.map(_buildFeatureTile)),
      if (showProducts) ('Products', _productResults.map(_buildProductTile)),
      if (showVendors) ('Suppliers', _vendorResults.map(_buildVendorTile)),
      if (showCustomers)
        ('Customers', _customerResults.map(_buildCustomerTile)),
      if (showInvoices) ('Invoices', _invoiceResults.map(_buildInvoiceTile)),
    ].where((section) => section.$2.isNotEmpty).toList();
    // Where each section begins among all the results.
    final begins = <int>[];
    var many = 0;
    for (final (_, tiles) in sections) {
      begins.add(many);
      many += tiles.length;
    }
    final floating = _floating;

    final side = Responsive.horizontalPadding(context);

    return FadeSlideIn(
      child: CustomScrollView(
        slivers: [
          for (final (n, (title, tiles)) in sections.indexed) ...[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 12, side, 8),
              sliver: SliverToBoxAdapter(
                child: Text(
                  '$title (${tiles.length})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 0, side, 8),
              sliver: PanelSliver(
                count: tiles.length,
                indent: 66,
                row: (i) => floating
                    ? _Chosen(
                        chosen: begins[n] + i == _at,
                        child: tiles.elementAt(i),
                      )
                    : tiles.elementAt(i),
              ),
            ),
          ],
          const SliverPadding(padding: EdgeInsets.only(bottom: 16)),
        ],
      ),
    );
  }

  /// Builds a [Text.rich] that highlights every case-insensitive occurrence of
  /// [query] within [text] using [AppTheme.primaryColor]. Falls back to a plain
  /// [Text] when there is no match.
  Widget _highlightedText(
    String text,
    String query, {
    required TextStyle baseStyle,
    int? maxLines,
    TextOverflow? overflow,
  }) {
    if (query.isEmpty) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    final lowerText = text.toLowerCase();
    final lowerQuery = query.toLowerCase();
    var idx = lowerText.indexOf(lowerQuery);
    if (idx < 0) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: overflow,
      );
    }
    final highlightStyle = baseStyle.copyWith(
      color: AppTheme.primaryText(context),
      fontWeight: FontWeight.w700,
    );
    final spans = <TextSpan>[];
    var start = 0;
    while (idx >= 0) {
      if (idx > start) {
        spans.add(TextSpan(text: text.substring(start, idx), style: baseStyle));
      }
      spans.add(
        TextSpan(
          text: text.substring(idx, idx + lowerQuery.length),
          style: highlightStyle,
        ),
      );
      start = idx + lowerQuery.length;
      idx = lowerText.indexOf(lowerQuery, start);
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
    }
    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  /// One line of the results: what it is, with what was typed picked out.
  Widget _tile({
    required Widget picture,
    required String title,
    required String about,
    required VoidCallback onOpen,
    Widget? end,
  }) {
    return InkWell(
      onTap: () {
        _addToRecentSearches(_query);
        onOpen();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            picture,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _highlightedText(
                    title,
                    _query,
                    baseStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                      height: 1.25,
                      color: AppTheme.textPri(context),
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (about.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    _highlightedText(
                      about,
                      _query,
                      baseStyle: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppTheme.textSec(context),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (end != null) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: end,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProductTile(RankedProductSearchItem item) {
    final product = item.product;
    return _tile(
      picture: ProductAvatar.of(product, size: 40),
      title: product.name,
      about: [
        if (product.rackAt(context.read<SettingsProvider>().startPlace)
            case final rack when rack.isNotEmpty)
          rackSaid(rack),
        product.kindLabel,
        ?item.matchHint,
      ].join(' · '),
      // As in the product list: a sign says "low" to those who miss the colour.
      end: FittedBox(
        fit: BoxFit.scaleDown,
        child: StockPill(product: product),
      ),
      onOpen: () => _open(AppRoutes.productDetail, product),
    );
  }

  Widget _buildFeatureTile(FeatureEntry entry) => _tile(
    picture: ToyBlock(
      icon: entry.icon,
      color: FeatureMap.categoryColor(entry.category, context),
    ),
    title: entry.label,
    about: entry.subtitle,
    onOpen: () => _open(entry.route),
  );

  Widget _buildVendorTile(VendorModel vendor) => _tile(
    picture: LetterBlock(vendor.name, size: 40),
    title: vendor.name,
    about: vendor.phone.isNotEmpty ? vendor.phone : vendor.email,
    onOpen: () => _open(AppRoutes.vendorDetail, vendor),
  );

  Widget _buildInvoiceTile(InvoiceModel invoice) {
    final symbol = Money.symbolOf(context, listen: false);
    final day = AppDates.day.format(invoice.invoiceDate);
    return _tile(
      picture: ToyBlock(
        icon: invoice.isPurchase
            ? Icons.shopping_bag_rounded
            : Icons.receipt_long_rounded,
        color: invoice.isPurchase
            ? AppTheme.indigoColor
            : AppTheme.primaryColor,
      ),
      title: invoice.invoiceNumber,
      about: invoice.partyName.isEmpty ? day : '${invoice.partyName}, $day',
      end: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          Money.short(symbol, invoice.grandTotal),
          style: AppTheme.display(
            15,
            weight: FontWeight.w700,
            color: AppTheme.textPri(context),
          ),
        ),
      ),
      onOpen: () => _open(AppRoutes.invoiceDetail, invoice.id),
    );
  }

  Widget _buildCustomerTile(CustomerModel customer) => _tile(
    picture: LetterBlock(customer.name, size: 40),
    title: customer.name,
    about: customer.phone.isNotEmpty ? customer.phone : customer.email,
    onOpen: () => _open(AppRoutes.customerDetail, customer.id),
  );
}

/// The result that Enter opens, on a ground of its own and always in view.
class _Chosen extends StatelessWidget {
  const _Chosen({required this.chosen, required this.child});

  final bool chosen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (chosen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          Scrollable.ensureVisible(
            context,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        }
      });
    }
    return ColoredBox(
      color: chosen ? AppTheme.primaryTint(context) : Colors.transparent,
      child: child,
    );
  }
}
