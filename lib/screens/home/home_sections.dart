import 'dart:async';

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
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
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

class _HomeActionCardState extends State<HomeActionCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isDark = AppTheme.isDark(context);
    final reduce = reduceMotion(context);
    final accent = widget.gradient.colors.first;
    final tileBg = isDark ? AppTheme.card(context) : AppTheme.surface(context);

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
            child: AnimatedScale(
              scale: !reduce && _pressed ? 0.95 : 1.0,
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 8,
                ),
                decoration: BoxDecoration(
                  color: tileBg,
                  borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                  boxShadow: AppTheme.shadowFor(
                    context,
                    level: _pressed ? 0 : 1,
                  ),
                  border: Border.all(
                    color: AppTheme.glassBorderCont(context),
                    width: 1,
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppTheme.well(context),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accent.withValues(alpha: isDark ? 0.30 : 0.16),
                          width: 1,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        widget.icon,
                        color: isDark
                            ? Color.lerp(accent, Colors.white, 0.25)
                            : accent,
                        size: 21,
                      ),
                    ),
                    const SizedBox(height: 10),
                    // Two lines, always the same height so every card in a row
                    // matches whether its label wraps or not.
                    SizedBox(
                      height:
                          MediaQuery.textScalerOf(context).scale(13) * 1.2 * 2,
                      child: Center(
                        child: Text(
                          widget.label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppTheme.textPri(context),
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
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
          icon: Icons.inventory_2_rounded,
          color: AppTheme.primary(context),
          isLoading: isInitialLoading,
          onTap: () => goToTab(FloatingNavTabKind.products),
        ),
        _StatData(
          label: 'Low Stock',
          value: lowStock,
          icon: Icons.warning_amber_rounded,
          color: lowStock > 0
              ? AppTheme.warning(context)
              : AppTheme.success(context),
          isLoading: isInitialLoading,
          onTap: () => Navigator.pushNamed(context, AppRoutes.lowStock),
        ),
        _StatData(
          label: 'Out of Stock',
          value: outOfStock,
          icon: Icons.remove_shopping_cart_rounded,
          color: AppTheme.danger(context),
          isLoading: isInitialLoading,
          onTap: () {
            context.read<ProductProvider>().filterByStockStatus('out_of_stock');
            goToTab(FloatingNavTabKind.products);
          },
        ),
      ],
      if (canViewSO || canViewPO)
        _StatData(
          label: 'Pending Orders',
          value: pendingSales + pendingPurchase,
          icon: Icons.pending_actions_rounded,
          color: AppTheme.indigo(context),
          onTap: () => Navigator.pushNamed(
            context,
            canViewSO ? AppRoutes.salesOrders : AppRoutes.purchaseOrders,
          ),
        )
      else if (canViewHistory)
        _StatData(
          label: 'Today',
          value: todayTxns,
          icon: Icons.receipt_long_rounded,
          color: AppTheme.info(context),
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
        LayoutBuilder(
          builder: (context, constraints) {
            // A grid at every width. This used to be a horizontally scrolling
            // strip of pills on mobile, which showed only about 2.5 of the four
            // stats on a 375px screen — Out of Stock and Today were effectively
            // invisible. Two columns fit all four in two compact rows.
            // Every stat on one row where they fit; two rows of two on a phone.
            // Three stats (no orders and no history access) sit on one row of
            // three rather than leaving one stranded on a second row.
            final cols = stats.length == 4
                ? (constraints.maxWidth >= 560 ? 4 : 2)
                : stats.length;
            const spacing = 10.0;
            final cardWidth =
                (constraints.maxWidth - spacing * (cols - 1)) / cols;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: [
                for (var i = 0; i < stats.length; i++)
                  AnimatedListItem(
                    index: i,
                    child: SizedBox(
                      width: cardWidth,
                      child: _StatCard(
                        label: stats[i].label,
                        value: stats[i].value,
                        icon: stats[i].icon,
                        color: stats[i].color,
                        isLoading: stats[i].isLoading,
                        onTap: stats[i].onTap,
                        // Icon beside the number rather than above it, so two
                        // rows of stats stay short on a phone. Tied to the
                        // column count, not the breakpoint: at four columns the
                        // cards are too narrow for a side-by-side label.
                        dense: cols == 2 && stats.length == 4,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

/// Lightweight value object describing one Home stat, shared by the desktop
/// [_StatCard] grid and the mobile [_StatPill] strip.
class _StatData {
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final bool isLoading;
  final VoidCallback? onTap;

  const _StatData({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.isLoading = false,
    this.onTap,
  });
}

/// Compact single-row stat pill for mobile Home. Keeps the seeded/cached value
/// with a [CountUpText] reconcile (reduce-motion aware via [CountUpText]).
class _StatCard extends StatelessWidget {
  final String label;
  final int value;
  final IconData icon;
  final Color color;
  final bool isLoading;
  final VoidCallback? onTap;

  /// Lays the icon beside the number instead of above it, so a two-column grid
  /// of stats stays short enough to sit above the fold on a phone.
  final bool dense;

  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.isLoading = false,
    this.onTap,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final iconBadge = Container(
      width: dense ? 38 : 42,
      height: dense ? 38 : 42,
      decoration: BoxDecoration(
        color: AppTheme.well(context),
        shape: BoxShape.circle,
        border: Border.all(
          color: color.withValues(
            alpha: AppTheme.isDark(context) ? 0.28 : 0.16,
          ),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: color, size: dense ? 18 : 20),
    );

    final valueText = isLoading
        ? Container(
            width: 40,
            height: dense ? 22 : 26,
            decoration: BoxDecoration(
              color: AppTheme.dividerC(context),
              borderRadius: BorderRadius.circular(8),
            ),
          )
        : CountUpText(
            value,
            style: TextStyle(
              fontSize: dense ? 20 : 24,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: AppTheme.tabular,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );

    final labelText = Text(
      label,
      style: TextStyle(
        fontSize: 12.5,
        color: AppTheme.textSec(context),
        fontWeight: FontWeight.w600,
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );

    return GlassCard(
      onTap: isLoading ? null : onTap,
      borderRadius: 16,
      child: Padding(
        padding: EdgeInsets.all(dense ? 10 : 12),
        child: dense
            ? Row(
                children: [
                  iconBadge,
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [valueText, labelText],
                    ),
                  ),
                ],
              )
            : Column(
                children: [
                  iconBadge,
                  const SizedBox(height: 8),
                  valueText,
                  const SizedBox(height: 4),
                  labelText,
                ],
              ),
      ),
    );
  }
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
    final accent = color ?? AppTheme.primary(context);
    return GlassCard(
      onTap: onTap,
      borderRadius: AppTheme.radiusLG,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.tint(
                  context,
                  AppTheme.adaptiveAccent(context, accent),
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                color: AppTheme.adaptiveAccent(context, accent),
                size: 17,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              // A fixed two-line block, so tiles side by side stay the same
              // height whether a label like "Inventory Valuation" wraps or
              // not.
              child: SizedBox(
                // Round each line up so fractional text-scale metrics (e.g.
                // 13 * 1.4 * 1.25 = 22.75 -> 23px/line) never overflow by 0.5px
                // while side-by-side tiles keep identical height.
                height:
                    (MediaQuery.textScalerOf(context).scale(13) * 1.25)
                        .ceilToDouble() *
                    2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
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
            Container(
              width: 4,
              height: 18,
              decoration: BoxDecoration(
                color: AppTheme.danger(context),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Favorites',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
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
  const TipOfTheDay({super.key, this.onDismissed});

  /// Called after the user dismisses today's tip.
  final VoidCallback? onDismissed;

  /// Each tip names the feature it is about, or null when it applies to
  /// everyone. Tips used to be shown regardless of access, so a Staff member
  /// was told to "check the Dashboard" or "set up staff permissions".
  static const List<(String?, String)> _tips = [
    (
      'barcodeScanner',
      'Use the barcode scanner to quickly find products by scanning their barcode.',
    ),
    (
      'lowStock',
      'Set low stock thresholds on each product so you get alerts before running out.',
    ),
    (
      'excelExport',
      'Export your inventory to Excel for easy sharing with your team.',
    ),
    (
      'transfer',
      'Use the Stock Transfer feature to move items between warehouse locations.',
    ),
    (
      'dashboard',
      'Check the Dashboard regularly for visual insights into your inventory health.',
    ),
    (
      'damage',
      'Use the Damage Report to track and write off damaged goods properly.',
    ),
    (
      'purchaseOrders',
      'Create purchase orders to streamline your restocking workflow.',
    ),
    (
      'batchTracking',
      'Use batch tracking to monitor product expiry dates and lot numbers.',
    ),
    (
      'abcAnalysis',
      'The ABC Analysis report helps you focus on your highest-value products.',
    ),
    (
      'userManagement',
      'Set up staff permissions to control who can perform stock operations.',
    ),
    ('auditLog', 'Use the audit log to track every change made in the system.'),
    (
      null,
      'Pin your most-used products as favorites for quick access from Home.',
    ),
    (
      'profitLoss',
      'The profit & loss report gives you a clear picture of your margins.',
    ),
    (
      null,
      'Use search on Home to find any product, customer or feature by name.',
    ),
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

  static Future<bool> isDismissedToday() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_prefKey) ?? false;
  }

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
    widget.onDismissed?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _dismissed) return const SizedBox.shrink();

    final tip = TipOfTheDay.tipFor(FeatureVisibility.watch(context));
    if (tip == null) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppTheme.info(context).withValues(alpha: 0.10),
            AppTheme.primary(context).withValues(alpha: 0.06),
          ],
        ),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: Border.all(
          color: AppTheme.info(context).withValues(alpha: 0.16),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.info(context).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              Icons.lightbulb_rounded,
              color: AppTheme.info(context),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Tip of the Day',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.info(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tip,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.close_rounded,
              size: 18,
              color: AppTheme.iconMute(context),
            ),
            tooltip: 'Dismiss',
            onPressed: _dismiss,
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent activity
// ---------------------------------------------------------------------------
class RecentActivity extends StatelessWidget {
  const RecentActivity({super.key, this.showViewAll = true});

  /// Whether to link to the full transaction history, which is a report.
  final bool showViewAll;

  @override
  Widget build(BuildContext context) {
    return Selector<StockProvider, List<StockTransactionModel>>(
      selector: (_, s) => s.allTransactions.take(3).toList(growable: false),
      shouldRebuild: (prev, next) => !listEquals(prev, next),
      builder: (context, recent, _) {
        // An empty box saying nothing has happened is not worth the space.
        if (recent.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 5,
                  height: 18,
                  decoration: BoxDecoration(
                    color: AppTheme.coralGlow(context),
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Recent Activity',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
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
            const SizedBox(height: 12),
            ...recent.map((txn) => _TransactionTile(txn: txn)),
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
    final (icon, color) = switch (txn.type) {
      TransactionType.stockIn => (
        Icons.add_circle_rounded,
        AppTheme.success(context),
      ),
      TransactionType.stockOut => (
        Icons.remove_circle_rounded,
        AppTheme.primary(context),
      ),
      TransactionType.damage => (
        Icons.broken_image_rounded,
        AppTheme.danger(context),
      ),
      TransactionType.transfer => (
        Icons.swap_horiz_rounded,
        AppTheme.indigo(context),
      ),
      TransactionType.adjustment => (
        Icons.tune_rounded,
        AppTheme.warning(context),
      ),
      TransactionType.hold => (
        Icons.pause_circle_rounded,
        AppTheme.warning(context),
      ),
      TransactionType.holdRelease => (
        Icons.play_circle_rounded,
        AppTheme.success(context),
      ),
      TransactionType.unitConversion => (
        Icons.autorenew_rounded,
        AppTheme.violet(context),
      ),
    };

    final typeLabel = switch (txn.type) {
      TransactionType.stockIn => 'IN',
      TransactionType.stockOut => 'OUT',
      TransactionType.damage => 'DMG',
      TransactionType.transfer => 'TFR',
      TransactionType.adjustment => 'ADJ',
      TransactionType.hold => 'HLD',
      TransactionType.holdRelease => 'REL',
      TransactionType.unitConversion => 'UNIT',
    };

    final now = DateTime.now();
    final diff = now.difference(txn.date);
    String timeAgo;
    if (diff.inMinutes < 1) {
      timeAgo = 'Just now';
    } else if (diff.inMinutes < 60) {
      timeAgo = '${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      timeAgo = '${diff.inHours}h ago';
    } else {
      timeAgo = '${diff.inDays}d ago';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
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
        borderRadius: AppTheme.radiusLG,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppTheme.well(context),
                  shape: BoxShape.circle,
                  border: Border.all(color: color.withValues(alpha: 0.2)),
                ),
                alignment: Alignment.center,
                child: Icon(icon, color: color, size: 17),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      txn.productName,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      txn.location,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                      ),
                      child: Text(
                        txn.type == TransactionType.unitConversion
                            ? '$typeLabel ${txn.conversionSummary}'
                            : '$typeLabel ${txn.quantity}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      timeAgo,
                      style: TextStyle(
                        fontSize: 12,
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
    );
  }
}
