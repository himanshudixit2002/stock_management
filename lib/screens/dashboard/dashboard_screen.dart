import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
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
import '../../utils/category_tree.dart';
import '../../utils/desk.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_clock.dart';
import '../../utils/stock_places.dart';
import '../../widgets/animations.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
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
    featureName: 'Stock today',
    child: ListenableBuilder(
      listenable: ShopClock.instance,
      // "Today" is another day in the morning, on a page nobody closed.
      builder: (context, _) => KeyedSubtree(
        key: ValueKey(ShopClock.today),
        child: Builder(builder: _page),
      ),
    ),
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
    final page = MediaQuery.sizeOf(context).width;
    final wide = Responsive.isDesktop(context);
    // On a big screen three beside each other, on a laptop two.
    final three = Desk.of(context) && page >= 1500;
    final gap = wide ? 16.0 : 12.0;
    final room = Responsive.horizontalPadding(context);
    final spare = (page - Responsive.contentMaxWidth(context)) / 2;
    // On a computer the head has the room at its sides inside its width, and the
    // panels stand under it.
    final side = Desk.of(context)
        ? math.max(0.0, spare) + room
        : math.max(room, spare);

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
    return PageScaffold(
      appBar: AppBar(
        // Smaller, not cut off, on a small phone with big letters.
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('Stock today'),
        ),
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
            else if (wide && Desk.of(context))
              // What stands on the shelves, and beside it what to buy.
              inside(
                0,
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: gap,
                  children: [
                    Expanded(child: column(const [_Shelves(), _Health()])),
                    SizedBox(
                      width: three ? 460 : 372,
                      child: const _RunningLow(),
                    ),
                  ],
                ),
              )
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
              if (three)
                inside(
                  3,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: gap,
                    children: [
                      Expanded(
                        flex: 5,
                        child: column([moved, if (places) const _Places()]),
                      ),
                      Expanded(flex: 4, child: most),
                      const Expanded(flex: 4, child: _Recent()),
                    ],
                  ),
                )
              else if (wide)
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

void _openProduct(BuildContext context, ProductModel product) => openRecord(
  context,
  AppRoutes.productDetail,
  arguments: product,
  id: product.id,
);

void _showLow(BuildContext context) => showLowStock(
  context,
  onOpen: _maySeeProducts(context)
      ? (product) => _openProduct(context, product)
      : null,
);

bool _maySeeProducts(BuildContext context) =>
    context.read<AuthProvider>().currentUser?.hasPermission(
      AppPermissions.viewProducts,
    ) ??
    false;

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
    return IconButton(
      tooltip: 'Low stock',
      icon: Badge(
        isLabelVisible: count > 0,
        backgroundColor: AppTheme.danger(context),
        textColor: AppTheme.isDark(context)
            ? AppTheme.bg(context)
            : Colors.white,
        label: Text(count > 99 ? '99+' : '$count'),
        child: const Icon(Icons.warning_amber_rounded),
      ),
      onPressed: () => _showLow(context),
    );
  }
}

/// What is finished and what runs low, beside the shelves on a computer. On a
/// phone it is behind the button on top.
class _RunningLow extends StatelessWidget {
  const _RunningLow();

  static const _few = 4;

  @override
  Widget build(BuildContext context) {
    final goods = context.select<ProductProvider, List<ProductModel>>(
      (p) => p.lowStockProducts,
    );
    final sees = _seesProducts(context);
    final least = [...goods]
      ..sort((a, b) => a.availableQuantity.compareTo(b.availableQuantity));
    return DashboardPanel(
      title: 'Low stock',
      trailing: goods.length <= _few
          ? null
          : TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.only(left: 16),
                minimumSize: const Size(44, 44),
              ),
              onPressed: () => _showLow(context),
              child: Text('Show all ${goods.length}'),
            ),
      child: goods.isEmpty
          ? DashboardPanel.nothing(context, 'There is enough of everything.')
          : Column(
              children: [
                for (final (i, product) in least.take(_few).indexed) ...[
                  if (i > 0) DashboardRow.line,
                  LowStockList.row(
                    context,
                    product,
                    onTap: sees ? () => _openProduct(context, product) : null,
                  ),
                ],
              ],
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
    final fair = _fairness(context);
    final changes = context.select<StockProvider, List<StockTransactionModel>>(
      (s) => s.allTransactions,
    );
    final midnight = ShopClock.today;
    final today =
        movesByDay(
          changes.takeWhile((t) => !t.date.isBefore(midnight)),
          fair,
        ).values.firstOrNull ??
        const {};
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
          '${format(roundCount(count))} $words'.replaceAll(' ', '\u00A0'),
    ];
    final sees = _seesProducts(context);
    return ShelfScene(
      piles: _piles,
      pieces: switch (_goods) {
        null => null,
        final goods => roundCount(
          goods.fold(0.0, (sum, p) => sum + fairCount(p.baseUnit, p.quantity)),
        ),
      },
      withLoose: _goods?.any((p) => isLoose(p.baseUnit)) ?? false,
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
        if (p.categoryName.trim().isNotEmpty) p.bigCategoryName,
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
      onLow: () => _showLow(context),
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
      movesByDay(
        context.select<StockProvider, List<StockTransactionModel>>(
          (s) => s.recentTransactions,
        ),
        _fairness(context),
      ),
      days: days,
      now: ShopClock.now(),
    ),
    loading: _stockIsComing(context),
  );
}

/// How much one change is, as something to add up: see [fairCount].
double Function(StockTransactionModel change) _fairness(BuildContext context) {
  final units = {
    for (final p in context.select<ProductProvider, List<ProductModel>>(
      (p) => p.analyticsProducts,
    ))
      if (isLoose(p.baseUnit)) p.id: p.baseUnit,
  };
  return (change) => fairCount(units[change.productId] ?? '', change.quantity);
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
          now: ShopClock.now(),
          fair: _fairness(context),
        ))
          if (products.productById(moved.productId) case final product)
            RankedRow(
              name: product?.name ?? moved.name,
              count: moved.pieces,
              words: product == null || !isLoose(product.baseUnit)
                  ? null
                  : goodsCount(product.baseUnit, moved.count),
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
    final counts = <String, double>{};
    for (final p in context.select<ProductProvider, List<ProductModel>>(
      (p) => p.analyticsProducts,
    )) {
      for (final MapEntry(key: place, value: count)
          in p.locationQuantities.entries) {
        if (count <= 0) continue;
        counts[place] = (counts[place] ?? 0) + fairCount(p.baseUnit, count);
      }
    }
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
            name: placeWords(place),
            count: count,
            onTap: sees && isShelf(place)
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
      onAll: all && pageIsOpen(context, AppRoutes.transactionHistory)
          ? () => Navigator.pushNamed(context, AppRoutes.transactionHistory)
          : null,
    );
  }
}
