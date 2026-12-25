import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/purchase_order_model.dart';
import '../../models/sales_order_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/nova_says.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../home_screen.dart';
import '../../widgets/floating_bottom_nav.dart';

// ---------------------------------------------------------------------------
// Action card (customizable Quick Actions surface on Home)
// ---------------------------------------------------------------------------

class HomeActionCard extends StatefulWidget {
  final IconData icon;
  final String label;
  final LinearGradient gradient;
  final VoidCallback onTap;

  const HomeActionCard({
    super.key,
    required this.icon,
    required this.label,
    required this.gradient,
    required this.onTap,
  });

  @override
  State<HomeActionCard> createState() => _HomeActionCardState();
}

/// Height of the board the blocks stand on.
const double _boardHeight = 9;

class _HomeActionCardState extends State<HomeActionCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);

    void activate() {
      HapticFeedback.lightImpact();
      widget.onTap();
    }

    return Semantics(
      button: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                activate();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: activate,
            child: Column(
              children: [
                // Gives under the finger, from the board up.
                AnimatedScale(
                  scale: !reduce && _pressed ? 0.88 : 1.0,
                  alignment: Alignment.bottomCenter,
                  duration: reduce
                      ? Duration.zero
                      : const Duration(milliseconds: 140),
                  curve: Curves.easeOutBack,
                  child: ToyBlock(
                    icon: widget.icon,
                    color: widget.gradient.colors.first,
                    size: 58,
                  ),
                ),
                // Each card brings its own piece, and in a row they make one
                // board from wall to wall.
                Container(
                  height: _boardHeight,
                  color: AppTheme.dividerStrongC(context),
                ),
                const SizedBox(height: 8),
                // Two lines, always the same height so every card in a row
                // matches whether its label wraps or not.
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: SizedBox(
                    height:
                        MediaQuery.textScalerOf(context).scale(13.5) * 1.2 * 2,
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppTheme.textPri(context),
                        fontWeight: FontWeight.w600,
                        fontSize: 13.5,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick stats row
// ---------------------------------------------------------------------------
class QuickStats extends StatelessWidget {
  const QuickStats({super.key});

  @override
  Widget build(BuildContext context) {
    // Only show the skeleton box when we have *nothing* to show yet. When a
    // cached seed (or live data) exists, render the real number immediately and
    // let it reconcile silently as fresh data lands.
    final hasSeededStats = context.select<ProductProvider, bool>(
      (p) => p.hasSeededStats,
    );
    final isInitialLoading =
        context.select<ProductProvider, bool>((p) => p.isLoading) &&
        !hasSeededStats;
    final isRefiningData = context.select<ProductProvider, bool>(
      (p) => p.isLoadingAnalytics && !p.isAnalyticsLoaded,
    );
    final totalProducts = context.select<ProductProvider, int>(
      (p) => p.totalProducts,
    );
    final lowStock = context.select<ProductProvider, int>(
      (p) => p.lowStockCount,
    );
    final outOfStock = context.select<ProductProvider, int>(
      (p) => p.outOfStockCount,
    );
    final todayTxns = context.select<StockProvider, int>((s) {
      final now = DateTime.now();
      return s.allTransactions
          .where(
            (t) =>
                t.date.year == now.year &&
                t.date.month == now.month &&
                t.date.day == now.day,
          )
          .length;
    });

    final vis = FeatureVisibility.watch(context);
    final canViewProducts = vis.has(AppPermissions.viewProducts);
    // The features, not just the permissions: a shop that does not take orders
    // has no use for a count of them.
    final canViewSO = vis.allowsId('salesOrders');
    final canViewPO = vis.allowsId('purchaseOrders');
    // The ledger behind "Today" is a report; Staff have no Reports tab, and
    // tapping the tile used to try to switch to it and do nothing.
    final canViewHistory = vis.allowsId('transactionHistory');

    final pendingSales = canViewSO
        ? context.select<SalesOrderProvider, int>(
            (p) => p.orders
                .where(
                  (o) =>
                      o.status == SOStatus.draft ||
                      o.status == SOStatus.confirmed,
                )
                .length,
          )
        : 0;
    final pendingPurchase = canViewPO
        ? context.select<PurchaseOrderProvider, int>(
            (p) => p.orders
                .where(
                  (o) =>
                      o.status == POStatus.draft ||
                      o.status == POStatus.sent ||
                      o.status == POStatus.partial,
                )
                .length,
          )
        : 0;

    // Resolved by tab kind rather than index arithmetic: HomeScreen owns the
    // permission -> visible tab mapping, and re-deriving it here drifted out of
    // sync whenever the tab set changed.
    void goToTab(FloatingNavTabKind kind) => context
        .findAncestorStateOfType<HomeScreenState>()
        ?.switchToTabKind(kind);

    // One set of numbers. Home used to show these twice more (a "Today" row
    // and a rotating insights strip). The fourth tile is whichever of pending
    // orders and today's activity this user can act on.
    final stats = <_StatData>[
      if (canViewProducts) ...[
        _StatData(
          label: 'Products',
          value: totalProducts,
          color: AppTheme.textPri(context),
          isLoading: isInitialLoading,
          onTap: () => goToTab(FloatingNavTabKind.products),
        ),
        _StatData(
          label: 'Low stock',
          value: lowStock,
          color: lowStock > 0
              ? AppTheme.warning(context)
              : AppTheme.textPri(context),
          isLoading: isInitialLoading,
          onTap: () => Navigator.pushNamed(context, AppRoutes.lowStock),
        ),
        _StatData(
          label: 'Out of stock',
          value: outOfStock,
          color: outOfStock > 0
              ? AppTheme.danger(context)
              : AppTheme.textPri(context),
          isLoading: isInitialLoading,
          onTap: () {
            context.read<ProductProvider>().filterByStockStatus('out_of_stock');
            goToTab(FloatingNavTabKind.products);
          },
        ),
      ],
      // One number for each kind, since each has its own list. Together they
      // opened the sales orders, and the rest was not there.
      if (canViewSO && (pendingSales > 0 || !canViewPO || pendingPurchase == 0))
        _StatData(
          label: 'Orders to send',
          value: pendingSales,
          color: AppTheme.textPri(context),
          onTap: () => Navigator.pushNamed(context, AppRoutes.salesOrders),
        ),
      if (canViewPO && (pendingPurchase > 0 || !canViewSO))
        _StatData(
          label: 'Orders to come',
          value: pendingPurchase,
          color: AppTheme.textPri(context),
          onTap: () => Navigator.pushNamed(context, AppRoutes.purchaseOrders),
        ),
      if (!canViewSO && !canViewPO && canViewHistory)
        _StatData(
          label: 'Today',
          value: todayTxns,
          color: AppTheme.textPri(context),
          onTap: () =>
              Navigator.pushNamed(context, AppRoutes.transactionHistory),
        ),
    ];
    if (stats.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isRefiningData)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: AppTheme.primary(context),
                backgroundColor: AppTheme.primary(
                  context,
                ).withValues(alpha: 0.12),
              ),
            ),
          ),
        GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canViewProducts) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: _StockShelf(
                    total: totalProducts,
                    low: lowStock,
                    out: outOfStock,
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [for (final s in stats) Expanded(child: _Stat(s))],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The whole shop as one shelf: how much of it is fine, low, or finished.
///
/// Three counts in three boxes never said whether two is a lot. Out of twelve
/// it is, and here one can see it.
class _StockShelf extends StatelessWidget {
  const _StockShelf({
    required this.total,
    required this.low,
    required this.out,
  });

  final int total;
  final int low;
  final int out;

  @override
  Widget build(BuildContext context) {
    final fine = math.max(0, total - low - out);
    final parts = [
      (fine, AppTheme.leaf),
      (low, AppTheme.marigoldDeep),
      (out, AppTheme.rani),
    ];
    return ExcludeSemantics(
      child: SizedBox(
        height: 16,
        child: total == 0
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.well(context),
                  borderRadius: BorderRadius.circular(5),
                ),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 3,
                children: [
                  for (final (count, color) in parts)
                    if (count > 0)
                      Expanded(
                        // One finished product among a thousand still shows.
                        flex: math.max(count, (total * .03).ceil()),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                ],
              ),
      ),
    );
  }
}

/// One number of the strip under the shelf.
class _StatData {
  final String label;
  final int value;
  final Color color;
  final bool isLoading;
  final VoidCallback? onTap;

  const _StatData({
    required this.label,
    required this.value,
    required this.color,
    this.isLoading = false,
    this.onTap,
  });
}

/// One number under the shelf, with its name.
class _Stat extends StatelessWidget {
  const _Stat(this.data);

  final _StatData data;

  @override
  Widget build(BuildContext context) => Semantics(
    button: data.onTap != null,
    child: InkWell(
      onTap: data.isLoading ? null : data.onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.isLoading)
              Container(
                width: 40,
                height: 28,
                decoration: BoxDecoration(
                  color: AppTheme.well(context),
                  borderRadius: BorderRadius.circular(8),
                ),
              )
            else
              CountUpText(
                data.value,
                style: AppTheme.display(24, color: data.color, height: 1.17),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            const SizedBox(height: 2),
            Text(
              data.label,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.2,
                color: AppTheme.textSec(context),
                fontWeight: FontWeight.w600,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Compact nav tile for grid sections
// ---------------------------------------------------------------------------
class HomeNavTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final Color? color;
  final VoidCallback onTap;

  const HomeNavTile({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // No box of its own: the tiles share the panel they lie on.
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            ToyBlock(icon: icon, color: color ?? AppTheme.primaryColor),
            const SizedBox(width: 10),
            Expanded(
              // A fixed two-line block, so tiles side by side stay the same
              // height whether a label like "Inventory Valuation" wraps or
              // not.
              child: SizedBox(
                // Round each line up so fractional text-scale metrics (e.g.
                // 13.5 * 1.4 * 1.25 = 23.6 -> 24px/line) never overflow by 0.5px
                // while side-by-side tiles keep identical height.
                height:
                    (MediaQuery.textScalerOf(context).scale(13.5) * 1.25)
                        .ceilToDouble() *
                    2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                      maxLines: subtitle == null || subtitle!.isEmpty ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.25,
                          color: AppTheme.textTer(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Favorites quick access
// ---------------------------------------------------------------------------
class FavoritesSection extends StatelessWidget {
  const FavoritesSection({super.key});

  @override
  Widget build(BuildContext context) {
    final favProvider = context.watch<FavoritesProvider>();
    final productProvider = context.watch<ProductProvider>();

    final favIds = favProvider.ids;
    if (favIds.isEmpty) return const SizedBox.shrink();

    final favProducts = productProvider.allProducts
        .where((p) => favIds.contains(p.id))
        .toList();
    if (favProducts.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Favorites',
              style: AppTheme.display(
                18,
                weight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            const Spacer(),
            TextButton(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.favorites),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primaryText(context),
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: const Text(
                'View All',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            Widget chipFor(product) => Material(
              color: AppTheme.surface(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              child: InkWell(
                onTap: () => Navigator.pushNamed(
                  context,
                  AppRoutes.productDetail,
                  arguments: product,
                ),
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(color: AppTheme.dividerC(context)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.favorite_rounded,
                          size: 14,
                          color: AppTheme.danger(context),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          product.name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );

            if (Responsive.isDesktop(context)) {
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final p in favProducts) chipFor(p)],
              );
            }
            return SizedBox(
              height: 44,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: favProducts.length,
                separatorBuilder: (_, index) => const SizedBox(width: 8),
                itemBuilder: (context, i) => chipFor(favProducts[i]),
              ),
            );
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Tip of the Day
// ---------------------------------------------------------------------------
class TipOfTheDay extends StatefulWidget {
  const TipOfTheDay({super.key, this.topGap = 0});

  /// Space above it, applied only when it shows.
  final double topGap;

  /// Each tip names the feature it is about, or null when it applies to
  /// everyone. Tips used to be shown regardless of access, so a Staff member
  /// was told to "check the Dashboard" or "set up staff permissions".
  static const List<(String?, String)> _tips = [
    ('barcodeScanner', 'Scan a barcode to find a product fast.'),
    (
      'lowStock',
      'Set a low stock limit on each product. The app tells you before '
          'it finishes.',
    ),
    (
      'excelExport',
      'Take your list out to Excel, change many prices, and bring it back.',
    ),
    ('transfer', 'Use Transfer to move stock from one place to another.'),
    ('dashboard', 'Open My shelves often to see how your stock is doing.'),
    ('damage', 'Use Damage to write down what broke or went bad.'),
    (
      'purchaseOrders',
      'To buy makes a list for each supplier. Look at it, and send it.',
    ),
    ('batchTracking', 'Use batches to follow expiry dates.'),
    (
      'abcAnalysis',
      'Best sellers shows the products that bring the most money.',
    ),
    ('userManagement', 'Choose what each staff member can do with stock.'),
    ('auditLog', 'The audit log shows every change and who made it.'),
    (null, 'Mark the products you use most as favourites, to find them fast.'),
    ('profitLoss', 'Profit and loss shows how much you really earn.'),
    (null, 'Use search on Home to find any product, customer or feature.'),
  ];

  /// The feature each tip is about (null for everyone), for tests to check
  /// against the catalog.
  @visibleForTesting
  static List<String?> get tipFeatureIds => [for (final (f, _) in _tips) f];

  /// Today's tip among those the user can act on, or null if none apply.
  static String? tipFor(FeatureVisibility vis) {
    final tips = [
      for (final (feature, text) in _tips)
        if (feature == null || vis.allowsId(feature)) text,
    ];
    if (tips.isEmpty) return null;
    final dayIndex = DateTime.now().difference(DateTime(2024)).inDays;
    return tips[dayIndex % tips.length];
  }

  static String get _prefKey =>
      'tip_dismissed_${DateFormat('yyyy-MM-dd').format(DateTime.now())}';

  @override
  State<TipOfTheDay> createState() => _TipOfTheDayState();
}

class _TipOfTheDayState extends State<TipOfTheDay> {
  bool _dismissed = false;
  bool _loaded = false;

  String get _prefKey => TipOfTheDay._prefKey;

  @override
  void initState() {
    super.initState();
    _checkDismissed();
  }

  Future<void> _checkDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getBool(_prefKey) ?? false;
    if (mounted) {
      setState(() {
        _dismissed = dismissed;
        _loaded = true;
      });
    }
  }

  Future<void> _dismiss() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefKey, true);
    if (mounted) setState(() => _dismissed = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _dismissed) return const SizedBox.shrink();

    final tip = TipOfTheDay.tipFor(FeatureVisibility.watch(context));
    if (tip == null) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: widget.topGap),
      child: NovaSays(text: tip, onClose: _dismiss),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent activity
// ---------------------------------------------------------------------------
class RecentActivity extends StatelessWidget {
  const RecentActivity({super.key, this.showViewAll = true, this.lines = 3});

  final int lines;

  /// Whether to link to the full transaction history, which is a report.
  final bool showViewAll;

  @override
  Widget build(BuildContext context) {
    return Selector<StockProvider, List<StockTransactionModel>>(
      selector: (_, s) => s.history.take(lines).toList(growable: false),
      shouldRebuild: (prev, next) => !listEquals(prev, next),
      builder: (context, recent, _) {
        // An empty box saying nothing has happened is not worth the space.
        if (recent.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'Recent Activity',
                  style: AppTheme.display(
                    18,
                    weight: FontWeight.w700,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const Spacer(),
                if (showViewAll)
                  TextButton(
                    onPressed: () {
                      Navigator.pushNamed(
                        context,
                        AppRoutes.transactionHistory,
                      );
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.primaryText(context),
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: const Text(
                      'View All',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            GlassPanel(
              useContentVariant: true,
              child: Column(
                children: [
                  for (final (i, txn) in recent.indexed) ...[
                    if (i > 0)
                      Divider(indent: 64, color: AppTheme.dividerC(context)),
                    _TransactionTile(txn: txn),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final StockTransactionModel txn;
  const _TransactionTile({required this.txn});

  @override
  Widget build(BuildContext context) {
    // What happened, in a word or two. It said "DMG 5" and "HLD 5" before.
    final n = txn.quantity;
    final (icon, color, what) = switch (txn.type) {
      TransactionType.stockIn => (
        Icons.add_rounded,
        AppTheme.success(context),
        '+$n',
      ),
      TransactionType.stockOut => (
        Icons.remove_rounded,
        AppTheme.primary(context),
        '−$n',
      ),
      TransactionType.damage => (
        Icons.broken_image_rounded,
        AppTheme.danger(context),
        '$n damaged',
      ),
      TransactionType.transfer => (
        Icons.swap_horiz_rounded,
        AppTheme.indigo(context),
        '$n moved',
      ),
      TransactionType.adjustment => (
        Icons.tune_rounded,
        AppTheme.warning(context),
        '$n corrected',
      ),
      TransactionType.hold => (
        Icons.pause_rounded,
        AppTheme.warning(context),
        '$n kept aside',
      ),
      TransactionType.holdRelease => (
        Icons.play_arrow_rounded,
        AppTheme.success(context),
        '$n put back',
      ),
      TransactionType.unitConversion => (
        Icons.autorenew_rounded,
        AppTheme.violet(context),
        txn.conversionSummary,
      ),
    };

    final now = DateTime.now();
    final diff = now.difference(txn.date);
    String timeAgo;
    if (diff.inMinutes < 1) {
      timeAgo = 'just now';
    } else if (diff.inMinutes < 60) {
      timeAgo = '${diff.inMinutes} min ago';
    } else if (diff.inHours < 24) {
      timeAgo = '${diff.inHours} h ago';
    } else {
      timeAgo = diff.inDays == 1 ? '1 day ago' : '${diff.inDays} days ago';
    }

    return InkWell(
      onTap: () {
        final product = context
            .read<ProductProvider>()
            .allProducts
            .where((p) => p.id == txn.productId)
            .firstOrNull;
        if (product != null) {
          Navigator.pushNamed(
            context,
            AppRoutes.productDetail,
            arguments: product,
          );
        }
      },
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            ToyBlock(icon: icon, color: color, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txn.productName,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${txn.place}, $timeAgo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Text(
                what,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.display(
                  15.5,
                  weight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
