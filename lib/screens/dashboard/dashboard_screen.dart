import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import 'stock_moves.dart';
import 'widgets/actions_menu.dart';
import 'widgets/dashboard_panel.dart';
import 'widgets/low_stock_sheet.dart';
import 'widgets/moved_panel.dart';
import 'widgets/ranked_panel.dart';
import 'widgets/recent_panel.dart';
import 'widgets/shelf_scene.dart';
import 'widgets/stock_health.dart';

/// How is my stock? First what stands on the shelves and how much of it is fine,
/// then what came in and went out.
///
/// The sale of the day is on Home, and the money is in Reports.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

/// What is known of the products so far.
enum _Goods { coming, here, none, failed }

class _DashboardScreenState extends State<DashboardScreen> {
  int _days = 7;
  late StockProvider _stock;
  late ProductProvider _products;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stock = context.read<StockProvider>();
    _products = context.read<ProductProvider>();
  }

  @override
  void dispose() {
    // The supplier chosen here went on narrowing the reports and the product
    // list, where nothing says so. Told after this frame, because the pages
    // that listen cannot be rebuilt while this one is taken down.
    if (_stock.filterVendorId.isNotEmpty) {
      final (stock, products) = (_stock, _products);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stock.setVendorFilter(null);
        products.filterByVendor(null);
      });
    }
    super.dispose();
  }

  Future<void> _refresh() async {
    final companyId = context.read<ProductProvider>().companyId;
    context.read<ProductProvider>().initialize(companyId: companyId);
    context.read<CategoryProvider>().initialize(companyId: companyId);
    context.read<StockProvider>().initialize(companyId: companyId);
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewDashboard,
    featureName: 'Dashboard',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final goods = context.select<ProductProvider, _Goods>(
      (p) => p.analyticsProducts.isNotEmpty
          ? _Goods.here
          : p.isLoading
          ? _Goods.coming
          : p.errorMessage != null
          ? _Goods.failed
          : _Goods.none,
    );
    final nothing = goods == _Goods.none || goods == _Goods.failed;
    final everMoved = context.select<StockProvider, bool>(
      (s) => s.allTransactions.isNotEmpty,
    );
    // In a single place it is all the stock, and that is written above already.
    final places = context.select<ProductProvider, bool>(
      (p) => p.quantityByLocation.length > 1,
    );
    final wide = Responsive.isDesktop(context);
    final gap = wide ? 16.0 : 12.0;
    final side = math.max(
      Responsive.horizontalPadding(context),
      (MediaQuery.sizeOf(context).width - Responsive.contentMaxWidth(context)) /
          2,
    );

    Widget column(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: gap,
      children: children,
    );
    Widget inside(int index, Widget child) => Padding(
      padding: EdgeInsets.symmetric(horizontal: side),
      child: FadeSlideIn(index: index, child: child),
    );

    final moved = _Moved(days: _days);
    final most = _MovesMost(days: _days, few: wide ? null : 5);
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        // Smaller, not cut off, on a small phone with big letters.
        title: const FittedBox(fit: BoxFit.scaleDown, child: Text('Dashboard')),
        actions: const [_LowStockButton(), StockActionsMenu()],
      ),
      body: RefreshIndicator(
        color: AppTheme.primary(context),
        onRefresh: _refresh,
        child: SingleChildScrollView(
          physics: AlwaysScrollableScrollPhysics(
            parent: Responsive.scrollPhysics(context),
          ),
          padding: EdgeInsets.only(
            top: 8,
            bottom: 28 + MediaQuery.paddingOf(context).bottom,
          ),
          child: column([
            if (nothing)
              _NoGoods(failed: goods == _Goods.failed, onRetry: _refresh)
            else ...[
              inside(0, const _Shelves()),
              inside(1, const _Health()),
            ],
            if (!nothing || everMoved) ...[
              // Under the shelves, which stay the same whatever is chosen.
              FadeSlideIn(
                index: 2,
                child: _Filters(
                  side: side,
                  days: _days,
                  onDays: (days) => setState(() => _days = days),
                ),
              ),
              if (wide)
                inside(
                  3,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: gap,
                    children: [
                      Expanded(child: column([moved, const _Recent()])),
                      Expanded(
                        child: column([most, if (places) const _Places()]),
                      ),
                    ],
                  ),
                )
              else ...[
                inside(3, moved),
                inside(4, most),
                if (places) inside(5, const _Places()),
                inside(5, const _Recent()),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}

bool _seesProducts(BuildContext context) => context.select<AuthProvider, bool>(
  (a) => a.currentUser?.hasPermission(AppPermissions.viewProducts) ?? false,
);

bool _stockIsComing(BuildContext context) =>
    context.select<StockProvider, bool>(
      (s) => s.isLoading && s.allTransactions.isEmpty,
    );

void _openProduct(BuildContext context, ProductModel product) =>
    Navigator.pushNamed(context, AppRoutes.productDetail, arguments: product);

/// Opens the product list with only what [choose] asks for. What was searched or
/// chosen there before would leave some of it out without saying why.
void _openProducts(
  BuildContext context, [
  void Function(ProductProvider products)? choose,
]) {
  final products = context.read<ProductProvider>()..clearFilters();
  choose?.call(products);
  Navigator.pushNamed(context, AppRoutes.productList);
}

/// Opens what is running low and what is finished, over this page.
class _LowStockButton extends StatelessWidget {
  const _LowStockButton();

  @override
  Widget build(BuildContext context) {
    final count = context.select<ProductProvider, int>((p) => p.lowStockCount);
    final sees = _seesProducts(context);
    return IconButton(
      tooltip: 'Low Stock',
      icon: Badge(
        isLabelVisible: count > 0,
        backgroundColor: AppTheme.danger(context),
        textColor: AppTheme.isDark(context)
            ? AppTheme.bg(context)
            : Colors.white,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(Icons.warning_amber_rounded),
      ),
      onPressed: () => showLowStock(
        context,
        onOpen: sees ? (product) => _openProduct(context, product) : null,
      ),
    );
  }
}

/// In place of the shelves when there is nothing to put on them.
class _NoGoods extends StatelessWidget {
  const _NoGoods({required this.failed, required this.onRetry});

  /// They could not be loaded, which is not the same as having none.
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final mayAdd = context.select<AuthProvider, bool>(
      (a) => a.currentUser?.hasPermission(AppPermissions.addProducts) ?? false,
    );
    if (failed) {
      return EmptyStateWidget(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load your stock',
        subtitle: context.read<ProductProvider>().errorMessage,
        buttonText: 'Try again',
        onButtonPressed: onRetry,
      );
    }
    return EmptyStateWidget(
      icon: Icons.inventory_2_rounded,
      title: 'Your shelves are empty',
      subtitle: 'Add what you sell. Then you see here how your stock is doing.',
      buttonText: mayAdd ? 'Add a product' : null,
      onButtonPressed: () => Navigator.pushNamed(context, AppRoutes.addProduct),
    );
  }
}

class _Shelves extends StatefulWidget {
  const _Shelves();

  @override
  State<_Shelves> createState() => _ShelvesState();
}

class _ShelvesState extends State<_Shelves> {
  /// What [_piles] was made from, or null before there was anything.
  List<ProductModel>? _goods;
  List<ShelfPile> _piles = const [];

  @override
  Widget build(BuildContext context) {
    final (
      goods,
      counting,
    ) = context.select<ProductProvider, (List<ProductModel>, bool)>(
      (p) =>
          (p.analyticsProducts, p.isLoadingAnalytics && !p.isAnalyticsLoaded),
    );
    final today = context.select<StockProvider, Map<TransactionType, int>>(
      (s) => s.todayTransactions,
    );
    // There are none for a moment when they are loaded again. The old ones stay
    // on the shelf until then.
    if (goods.isNotEmpty && !identical(goods, _goods)) {
      _goods = goods;
      _piles = ShelfPile.sorted(goods);
    }

    final format = countFormat(context);
    final moved = [
      for (final (type, words) in const [
        (TransactionType.stockIn, 'came in'),
        (TransactionType.stockOut, 'went out'),
        (TransactionType.transfer, 'moved'),
        (TransactionType.damage, 'damaged'),
      ])
        if (today[type] case final count? when count > 0)
          // A line never ends between a count and its words.
          '${format(count)} $words'.replaceAll(' ', '\u00A0'),
    ];
    final sees = _seesProducts(context);
    return ShelfScene(
      piles: _piles,
      pieces: _goods?.fold<int>(0, (sum, p) => sum + p.quantity),
      facts: [
        if (_goods case final goods? when !counting)
          _products(goods, format)
        else
          'Still counting',
        if (moved.isNotEmpty) 'Today ${moved.join(', ')}',
      ],
      onOpen: sees ? _open : null,
    );
  }

  /// "30 products of 6 kinds".
  static String _products(
    List<ProductModel> goods,
    String Function(int count) format,
  ) {
    final kinds = {
      for (final p in goods)
        if (p.categoryName.trim().isNotEmpty) p.categoryName,
    }.length;
    final many = goods.length == 1
        ? '1 product'
        : '${format(goods.length)} products';
    return kinds > 1 ? '$many of $kinds kinds' : many;
  }

  void _open(ShelfPile pile) {
    if (pile.categoryId case final category?) {
      _openProducts(context, (p) => p.filterByCategory(category));
    } else {
      _openProduct(context, pile.biggest);
    }
  }
}

class _Health extends StatelessWidget {
  const _Health();

  @override
  Widget build(BuildContext context) {
    final (total, low, out) = context.select<ProductProvider, (int, int, int)>(
      (p) => (p.totalProducts, p.lowStockCount, p.outOfStockCount),
    );
    final sees = _seesProducts(context);
    return StockHealth(
      total: total,
      low: low,
      out: out,
      loading: total == 0,
      onFine: sees ? () => _openProducts(context) : null,
      onLow: () => showLowStock(
        context,
        onOpen: sees ? (product) => _openProduct(context, product) : null,
      ),
      onOut: sees
          ? () => _openProducts(
              context,
              (p) => p.filterByStockStatus('out_of_stock'),
            )
          : null,
    );
  }
}

/// Which days, and which supplier, for what came in and went out.
class _Filters extends StatelessWidget {
  const _Filters({
    required this.side,
    required this.days,
    required this.onDays,
  });

  final double side;
  final int days;
  final ValueChanged<int> onDays;

  @override
  Widget build(BuildContext context) {
    final stock = context.watch<StockProvider>();
    final products = context.watch<ProductProvider>();
    final suppliers =
        context.select<SettingsProvider, bool>((s) => s.vendorsEnabled)
        ? context.watch<VendorProvider>().activeVendors
        : const <VendorModel>[];
    final chosen = stock.filterVendorId;
    void choose(String? supplier) {
      stock.setVendorFilter(supplier);
      products.filterByVendor(supplier);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: side),
      child: Row(
        spacing: 8,
        children: [
          for (final count in const [7, 30, 90])
            ChoiceChip(
              label: Text('$count days'),
              selected: days == count,
              onSelected: (_) => onDays(count),
            ),
          if (suppliers.isNotEmpty) ...[
            SizedBox(
              height: 24,
              child: VerticalDivider(
                width: 9,
                color: AppTheme.dividerStrongC(context),
              ),
            ),
            ChoiceChip(
              label: const Text('All suppliers'),
              selected: chosen.isEmpty && products.selectedVendorId == null,
              onSelected: (_) => choose(null),
            ),
            for (final supplier in suppliers)
              ChoiceChip(
                label: Text(supplier.name),
                selected: chosen == supplier.id,
                onSelected: (_) =>
                    choose(chosen == supplier.id ? null : supplier.id),
              ),
          ],
        ],
      ),
    );
  }
}

class _Moved extends StatelessWidget {
  const _Moved({required this.days});

  final int days;

  @override
  Widget build(BuildContext context) => MovedPanel(
    bars: MovedBar.of(
      context.select<StockProvider, Map<String, Map<TransactionType, int>>>(
        (s) => s.transactionsByDay,
      ),
      days: days,
      now: DateTime.now(),
    ),
    loading: _stockIsComing(context),
  );
}

class _MovesMost extends StatelessWidget {
  const _MovesMost({required this.days, required this.few});

  final int days;
  final int? few;

  @override
  Widget build(BuildContext context) {
    final changes = context.select<StockProvider, List<StockTransactionModel>>(
      (s) => s.recentTransactions,
    );
    // A sale does not say who the goods were bought from, so of one supplier
    // only what they brought can be counted.
    final brought = context.select<StockProvider, bool>(
      (s) => s.filterVendorId.isNotEmpty,
    );
    final products = context.watch<ProductProvider>();
    final sees = _seesProducts(context);
    return RankedPanel(
      title: 'Moves the most',
      hint: brought
          ? 'What came in from this supplier in the last $days days'
          : 'What went out in the last $days days',
      few: few,
      // As in the bars beside it.
      color: brought ? AppTheme.leaf : null,
      nothing: brought
          ? 'Nothing came in from this supplier in these days.'
          : 'Nothing went out in these days.',
      loading: _stockIsComing(context),
      rows: [
        for (final moved in MovedProduct.most(
          changes,
          type: brought ? TransactionType.stockIn : TransactionType.stockOut,
          days: days,
          now: DateTime.now(),
        ))
          if (products.productById(moved.productId) case final product)
            RankedRow(
              name: product?.name ?? moved.name,
              count: moved.count,
              look: product == null
                  ? ProductLook.named(moved.name)
                  : ProductLook.of(product),
              onTap: product == null || !sees
                  ? null
                  : () => _openProduct(context, product),
            ),
      ],
    );
  }
}

class _Places extends StatelessWidget {
  const _Places();

  @override
  Widget build(BuildContext context) {
    final counts = context.select<ProductProvider, Map<String, int>>(
      (p) => p.quantityByLocation,
    );
    final sees = _seesProducts(context);
    final places = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return RankedPanel(
      title: 'Where it is',
      // The days and the supplier above do not change it.
      hint: 'All your stock, right now',
      few: 5,
      rows: [
        for (final MapEntry(key: place, value: count) in places)
          RankedRow(
            name: place,
            count: count,
            onTap: sees
                ? () => _openProducts(context, (p) => p.filterByLocation(place))
                : null,
          ),
      ],
    );
  }
}

class _Recent extends StatelessWidget {
  const _Recent();

  @override
  Widget build(BuildContext context) {
    final products = context.watch<ProductProvider>();
    // The history is a report.
    final all = context.select<AuthProvider, bool>(
      (a) => a.currentUser?.hasPermission(AppPermissions.viewReports) ?? false,
    );
    return RecentPanel(
      changes: context.select<StockProvider, List<StockTransactionModel>>(
        (s) => s.recentTransactions.take(10).toList(),
      ),
      productOf: products.productById,
      loading: _stockIsComing(context),
      onOpen: _seesProducts(context)
          ? (product) => _openProduct(context, product)
          : null,
      onAll: all
          ? () => Navigator.pushNamed(context, AppRoutes.transactionHistory)
          : null,
    );
  }
}
