import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/product_provider.dart';
import '../providers/stock_provider.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/home_customization_provider.dart';
import '../config/feature_map.dart';
import '../config/feature_visibility.dart';
import '../config/theme.dart';
import '../config/motion.dart';
import '../models/user_model.dart';
import '../utils/responsive.dart';
import '../utils/dialogs.dart';
import '../widgets/feature_tour.dart';
import '../widgets/keyboard_shortcuts_scope.dart';
import 'home/home_tab.dart';
import 'products/product_list_screen.dart';
import 'reports/reports_tab.dart';
import 'ai/ask_ai_launcher.dart';
import 'settings/settings_screen.dart' deferred as settings_screen;
import '../widgets/deferred_screen_loader.dart';
import '../widgets/animations.dart';
import '../widgets/floating_bottom_nav.dart';
import '../widgets/offline_banner.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../widgets/branded_splash.dart';
import '../widgets/floating_nav_padding.dart';
import '../widgets/neumorphic.dart';
import '../models/company_plan_model.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  /// Key used by [AuthWrapper] so browser/system back can unwind tabs on the
  /// shell route instead of popping the logged-in route off the stack.
  static final GlobalKey<HomeScreenState> shellKey =
      GlobalKey<HomeScreenState>();

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;
  DateTime? _lastBackPress;
  bool _showTour = false;

  // Visited-tab stack so the back gesture/button returns to the previously
  // viewed tab (natural in-app navigation) instead of jumping straight out.
  final List<int> _tabHistory = [];

  // Tabs that have been visited at least once. Bodies are built lazily on
  // first visit, then kept mounted by the IndexedStack so their state/scroll
  // position is preserved. Unvisited tabs render a zero-cost placeholder and
  // therefore never build their widget tree or touch Firestore until opened.
  // Keyed by tab *kind* so the set stays correct even if permissions change
  // the tab list/indices.
  final Set<FloatingNavTabKind> _mountedTabs = {FloatingNavTabKind.home};

  // Cached once so HomeScreen rebuilds never pass a new Future to
  // DeferredScreenLoader (which would flash the skeleton and remount Settings).
  late final Future<void> _settingsLoad = settings_screen.loadLibrary();

  // Drives a gentle fade + rise when switching tabs. The IndexedStack keeps its
  // identity (so each tab's state/scroll position is preserved) while this
  // controller animates only the opacity/offset for a soft, cloudy settle.
  late final AnimationController _tabController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );
  late final Animation<double> _tabFade = CurvedAnimation(
    parent: _tabController,
    curve: Curves.easeOutCubic,
  );
  late final Animation<Offset> _tabSlide = Tween<Offset>(
    begin: const Offset(0, 0.012),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _tabController, curve: Curves.easeOutQuart));

  void _playTabTransition() {
    if (reduceMotion(context)) {
      _tabController.value = 1.0;
      return;
    }
    _tabController.forward(from: 0.25);
  }

  Widget _tabTransition(Widget child) => FadeTransition(
    opacity: _tabFade,
    child: SlideTransition(position: _tabSlide, child: child),
  );

  void switchToTab(int index) {
    if (index == _currentIndex) return;
    _tabHistory.add(_currentIndex);
    setState(() => _currentIndex = index);
    _playTabTransition();
    _loadAnalyticsIfNeeded(index);
  }

  /// Home and Reports are the only tabs that read the full-catalog analytics,
  /// so they warm it on arrival. Resolved by tab *kind* rather than index —
  /// permissions change which tabs exist, and index arithmetic silently
  /// pointed at the wrong tab whenever the visible set changed.
  void _loadAnalyticsIfNeeded(int index) {
    final tabs = _visibleTabs(_currentPermissions);
    if (index < 0 || index >= tabs.length) return;
    final kind = tabs[index].kind;
    if (kind == FloatingNavTabKind.home ||
        kind == FloatingNavTabKind.reports) {
      context.read<ProductProvider>().loadAnalytics();
    }
  }

  Map<String, bool> get _currentPermissions =>
      context.read<AuthProvider>().currentUser?.effectivePermissions ??
      UserModel.defaultPermissions;

  /// Switches to the tab of the given [kind], if the current permissions make
  /// it visible. Callers elsewhere used to re-derive the index from permissions
  /// themselves, which broke whenever the visible tab set changed.
  void switchToTabKind(FloatingNavTabKind kind) {
    final index = _visibleTabs(
      _currentPermissions,
    ).indexWhere((t) => t.kind == kind);
    if (index >= 0) switchToTab(index);
  }

  /// Handles browser/system back when the app shell is the top route (no pushed
  /// sub-page). Unwinds tab history (e.g. Products → Home), then stays on web.
  void handleShellBack() {
    if (_tabHistory.isNotEmpty) {
      final previous = _tabHistory.removeLast();
      setState(() => _currentIndex = previous);
      _playTabTransition();
      _loadAnalyticsIfNeeded(previous);
      return;
    }
    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
      _playTabTransition();
      _loadAnalyticsIfNeeded(0);
      return;
    }
    // At the root Home tab with no history to unwind.
    if (kIsWeb) return; // Stay on the page; do not leave the website.
    final now = DateTime.now();
    if (_lastBackPress != null &&
        now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPress = now;
    showInfoSnackBar(context, 'Press back again to exit');
  }

  Future<void> _checkFeatureTour() async {
    final completed = await FeatureTour.isCompleted();
    if (!completed && mounted) {
      setState(() => _showTour = true);
    }
  }

  @override
  void initState() {
    super.initState();
    _tabController.value = 1.0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadAnalyticsIfNeeded(0);
      _checkFeatureTour();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  /// Opens the categorized Quick Actions sheet, merged from the floating nav's
  /// raised centre button. Built from [FeatureMap] homePrimary entries so no
  /// daily-operation route is lost. Routes/permissions are unchanged.
  void _openQuickActionsSheet(List<FeatureEntry> entries) {
    if (entries.isEmpty) return;
    // Group by category so the sheet reads as a clear catalog.
    final grouped = <FeatureCategory, List<FeatureEntry>>{};
    for (final e in entries) {
      grouped.putIfAbsent(e.category, () => []).add(e);
    }

    showModalBottomSheet<void>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => SlideUpSheet(
        title: 'Quick Actions',
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                for (final entry in grouped.entries) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                    child: Text(
                      FeatureMap.categoryMeta[entry.key]?.title ?? '',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.3,
                        color: AppTheme.textTer(ctx),
                      ),
                    ),
                  ),
                  ...entry.value.map(
                    (feature) => _QuickActionTile(
                      feature: feature,
                      color: FeatureMap.categoryColor(feature.category, ctx),
                      onTap: () {
                        Navigator.pop(ctx);
                        Navigator.pushNamed(context, feature.route);
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = Responsive.isWide(context);

    final perms = context.select<AuthProvider, Map<String, bool>>(
      (a) =>
          a.currentUser?.effectivePermissions ?? UserModel.defaultPermissions,
    );
    // Narrow subscriptions: only these four flags matter here, and watching the
    // whole providers rebuilt the entire shell (every mounted tab body) on any
    // unrelated settings change.
    final (barcodeEnabled, vendorsEnabled, pricingEnabled, plan, hidden) =
        context.select<
          SettingsProvider,
          (bool, bool, bool, CompanyPlan, Set<String>)
        >(
          (s) => (
            s.barcodeEnabled,
            s.vendorsEnabled,
            s.pricingEnabled,
            s.plan,
            s.hiddenFeatures,
          ),
        );
    final billingOn = context.select<BillingSettingsProvider, bool>(
      (b) => b.billingEnabled,
    );

    final quickActions = FeatureMap.visibleEntriesFor(
      FeaturePlacement.homePrimary,
      perms,
      billingEnabled: billingOn,
      barcodeEnabled: barcodeEnabled,
      vendorsEnabled: vendorsEnabled,
      pricingEnabled: pricingEnabled,
      plan: plan,
      hiddenFeatures: hidden,
    );

    // The assistant is the one plan-locked feature in the catalog (Starter and
    // Growth lock it), and this FAB is its real entry point — it was rendered
    // unconditionally, with neither a plan nor a permission check, so the tier's
    // headline paid feature was reachable on every tier.
    final aiAvailable = plan.allowsFeature('aiAssistant');

    final tabs = _visibleTabs(perms);

    final safeIndex = _currentIndex.clamp(0, tabs.length - 1);
    // Mount the active tab on demand (idempotent); previously visited tabs stay
    // in [_mountedTabs] so the IndexedStack keeps their state alive.
    _mountedTabs.add(tabs[safeIndex].kind);

    Widget scaffold;

    if (isWide) {
      scaffold = Scaffold(
        backgroundColor: AppTheme.bg(context),
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: Row(
            children: [
              _buildNavigationRail(context, tabs, safeIndex, quickActions),
              Expanded(
                child: FloatingNavExtras(
                  askAiVisible: aiAvailable,
                  child: _tabTransition(
                    IndexedStack(
                      index: safeIndex,
                      children: _buildTabBodies(tabs),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        floatingActionButton: aiAvailable
            ? _buildAskAIFab(context, isWide: true)
            : null,
      );
    } else {
      scaffold = Scaffold(
        backgroundColor: AppTheme.bg(context),
        // No Scaffold.bottomNavigationBar — the floating pill is overlaid so
        // body content scrolls behind it.
        body: Container(
          decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
          child: Stack(
            children: [
              Positioned.fill(
                child: FloatingNavExtras(
                  askAiVisible: aiAvailable,
                  child: _tabTransition(
                    IndexedStack(
                      index: safeIndex,
                      children: _buildTabBodies(tabs),
                    ),
                  ),
                ),
              ),
              // Both overlays sit at a fixed offset from the bottom of the
              // Scaffold body, and the body shrinks away from the keyboard —
              // so with a field focused they were carried up and left floating
              // on top of the keyboard.
              if (!floatingNavHidden(context))
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: FloatingBottomNav(
                    currentIndex: safeIndex,
                    tabs: tabs.map((t) => t.toNavTab()).toList(),
                    onTap: switchToTab,
                  ),
                ),
              if (aiAvailable && !floatingNavHidden(context))
                Positioned(
                  right: 16,
                  // Sits just above the pill using the same shared geometry the
                  // pill positions itself with. The old hardcoded 100 overlapped
                  // it by 14-28px once the device's gesture/navigation inset was
                  // taken into account.
                  bottom: floatingNavTopOffset(context) + kAskAiButtonGap,
                  child: _buildAskAIFab(context, isWide: false),
                ),
            ],
          ),
        ),
      );
    }

    final isDark = AppTheme.isDark(context);
    return KeyboardShortcutsScope(
      child: AnnotatedRegion<SystemUiOverlayStyle>(
      // Bar colours are deliberately not set here; see [AppTheme.systemBars].
      // Under edge-to-edge the bars are transparent already, so the floating
      // pill shows over content and the body gradient fills the gesture area.
      value: AppTheme.systemBars(isDark),
      child: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            // The banner already sits under the status bar and pads for it, so
            // the tabs below must not pad for it a second time.
            child: MediaQuery.removePadding(
              context: context,
              removeTop: context.select<ConnectivityProvider, bool>(
                (c) => c.isOffline,
              ),
              child: Stack(
              children: [
                scaffold,
                if (_showTour)
                  FeatureTour(
                    navigation: _tourNavigation(context, tabs, isWide),
                    onComplete: () => setState(() => _showTour = false),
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

  FeatureTourNavigation _tourNavigation(
    BuildContext context,
    List<_ShellTab> tabs,
    bool isWide,
  ) {
    final layout = context.read<HomeCustomizationProvider>();
    return FeatureTourNavigation(
      tabLabels: [for (final t in tabs) t.label],
      isWide: isWide,
      hasQuickActions:
          layout.isSectionVisible(HomeSection.quickActions) &&
          layout.visibleActions(FeatureVisibility.read(context)).isNotEmpty,
      hasFeatureShortcuts: layout.isSectionVisible(
        HomeSection.featureShortcuts,
      ),
    );
  }

  /// The tabs visible for [perms]. Single source of truth: [build] renders
  /// these and [_loadAnalyticsIfNeeded] maps an index back to a tab kind
  /// through the same list.
  List<_ShellTab> _visibleTabs(Map<String, bool> perms) => [
    _ShellTab(
      Icons.home_rounded,
      Icons.home_outlined,
      'Home',
      FloatingNavTabKind.home,
      (_) => const HomeTab(),
    ),
    if (perms['canViewProducts'] == true)
      _ShellTab(
        Icons.inventory_2_rounded,
        Icons.inventory_2_outlined,
        'Products',
        FloatingNavTabKind.products,
        (_) => const ProductListScreen(),
      ),
    if (perms['canViewReports'] == true)
      _ShellTab(
        Icons.analytics_rounded,
        Icons.analytics_outlined,
        'Reports',
        FloatingNavTabKind.reports,
        (_) => const ReportsTab(),
      ),
    _ShellTab(
      Icons.settings_rounded,
      Icons.settings_outlined,
      'Settings',
      FloatingNavTabKind.settings,
      // Deferred: Settings is the largest single screen in the app and most
      // sessions never open it. The tab already mounts lazily on first visit,
      // so the loader is only ever seen once, on that first tap.
      (_) => DeferredScreenLoader(
        future: _settingsLoad,
        builder: (_) => settings_screen.SettingsScreen(isTab: true),
      ),
    ),
  ];

  /// Builds the IndexedStack children, mounting a tab's real body only once it
  /// has been visited and a lightweight placeholder otherwise. Visited bodies
  /// keep a stable key so the IndexedStack preserves their element/state when
  /// switching tabs (instant, <100ms-feel switching with no rebuild cost).
  List<Widget> _buildTabBodies(List<_ShellTab> tabs) {
    return [
      for (final t in tabs)
        if (_mountedTabs.contains(t.kind))
          KeyedSubtree(
            key: ValueKey<FloatingNavTabKind>(t.kind),
            child: Builder(builder: t.builder),
          )
        else
          const SizedBox.shrink(),
    ];
  }

  // ---------------------------------------------------------------------------
  // Wide screens: upgraded glass NavigationRail with badges + quick actions.
  // ---------------------------------------------------------------------------
  Widget _buildNavigationRail(
    BuildContext context,
    List<_ShellTab> tabs,
    int safeIndex,
    List<FeatureEntry> quickActions,
  ) {
    final outOfStock = context.select<ProductProvider, int>(
      (p) => p.outOfStockCount,
    );
    final lowStock = context.select<ProductProvider, int>(
      (p) => p.lowStockCount,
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

    Widget railIcon(_ShellTab t, IconData icon) {
      switch (t.kind) {
        case FloatingNavTabKind.products:
          if (outOfStock > 0) {
            return Badge(
              label: Text(outOfStock > 99 ? '99+' : '$outOfStock'),
              backgroundColor: AppTheme.danger(context),
              child: Icon(icon),
            );
          }
          if (lowStock > 0) {
            return Badge(
              label: Text(lowStock > 99 ? '99+' : '$lowStock'),
              backgroundColor: AppTheme.warning(context),
              child: Icon(icon),
            );
          }
          return Icon(icon);
        case FloatingNavTabKind.reports:
          return Badge(
            isLabelVisible: todayTxns > 0,
            backgroundColor: AppTheme.info(context),
            child: Icon(icon),
          );
        case FloatingNavTabKind.home:
        case FloatingNavTabKind.ai:
        case FloatingNavTabKind.settings:
          return Icon(icon);
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        border: Border(
          right: BorderSide(
            color: AppTheme.glassBorder(context),
            width: 1,
          ),
        ),
        boxShadow: AppTheme.shadowFor(context, level: 1),
      ),
      child: NavigationRail(
        selectedIndex: safeIndex,
        onDestinationSelected: switchToTab,
        labelType: NavigationRailLabelType.all,
        minWidth: 80,
        backgroundColor: Colors.transparent,
        indicatorColor: AppTheme.primary(context).withValues(alpha: 0.14),
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(
          color: AppTheme.primary(context),
          size: 26,
        ),
        unselectedIconTheme: IconThemeData(
          color: AppTheme.iconMute(context),
          size: 24,
        ),
        selectedLabelTextStyle: TextStyle(
          fontFamily: AppTheme.fontFamily,
          color: AppTheme.primary(context),
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: AppTheme.fontFamily,
          color: AppTheme.textTer(context),
          fontSize: 12,
        ),
        leading: Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 12),
          child: Column(
            children: [
              const BrandLogo(size: 38),
              const SizedBox(height: 8),
              Container(
                width: 28,
                height: 3,
                decoration: BoxDecoration(
                  color: AppTheme.coralGlow(context).withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                ),
              ),
            ],
          ),
        ),
        // Pinned to the bottom, with the destinations scrolling between it and
        // the logo. The rail used to be one fixed column, so a landscape phone
        // or a short window overflowed it.
        scrollable: true,
        trailingAtBottom: true,
        trailing: Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const NeumorphicThemeToggle(width: 54, height: 30),
              if (quickActions.isNotEmpty) ...[
                const SizedBox(height: 16),
                _RailQuickActionsButton(
                  onTap: () => _openQuickActionsSheet(quickActions),
                ),
              ],
            ],
          ),
        ),
        destinations: tabs
            .map(
              (t) => NavigationRailDestination(
                icon: Tooltip(
                  message: t.label,
                  child: railIcon(t, t.inactiveIcon),
                ),
                selectedIcon: Tooltip(
                  message: t.label,
                  child: railIcon(t, t.icon),
                ),
                label: Text(t.label),
              ),
            )
            .toList(),
      ),
    );
  }

  Widget _buildAskAIFab(BuildContext context, {required bool isWide}) {
    final borderRadius = BorderRadius.circular(isWide ? 22 : 24);
    final fab = Semantics(
      button: true,
      label: 'Ask AI',
      child: Tooltip(
        message: 'Ask AI',
        excludeFromSemantics: true,
        child: Container(
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGrad(context),
            shape: isWide ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: isWide ? borderRadius : null,
            boxShadow: AppTheme.coloredShadow(AppTheme.primary(context)),
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: borderRadius,
            child: InkWell(
              borderRadius: borderRadius,
              onTap: () {
                HapticFeedback.lightImpact();
                openAskAi(context);
              },
              child: Padding(
                padding: isWide
                    ? const EdgeInsets.symmetric(horizontal: 15, vertical: 10)
                    : const EdgeInsets.all(12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      color: AppTheme.onPrimary(context),
                      size: isWide ? 19 : 21,
                    ),
                    if (isWide) ...[
                      const SizedBox(width: 8),
                      Text(
                        'Ask AI',
                        style: TextStyle(
                          color: AppTheme.onPrimary(context),
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (reduceMotion(context)) return fab;
    return fab.animate().scale(
      begin: const Offset(0.92, 0.92),
      end: const Offset(1, 1),
      delay: 80.ms,
      duration: 200.ms,
      curve: Curves.easeOutQuart,
    );
  }
}

/// Internal description of a shell tab (lazy body builder + nav metadata).
class _ShellTab {
  final IconData icon;
  final IconData inactiveIcon;
  final String label;
  final FloatingNavTabKind kind;

  /// Built lazily on first visit so unvisited tabs cost nothing.
  final WidgetBuilder builder;

  const _ShellTab(
    this.icon,
    this.inactiveIcon,
    this.label,
    this.kind,
    this.builder,
  );

  FloatingNavTab toNavTab() => FloatingNavTab(
    icon: icon,
    inactiveIcon: inactiveIcon,
    label: label,
    kind: kind,
  );
}

/// A compact "Quick Actions" button docked at the bottom of the rail.
class _RailQuickActionsButton extends StatelessWidget {
  final VoidCallback onTap;

  const _RailQuickActionsButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Quick actions',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            HapticFeedback.mediumImpact();
            onTap();
          },
          borderRadius: BorderRadius.circular(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: AppTheme.primaryGrad(context),
                  shape: BoxShape.circle,
                  boxShadow: AppTheme.coloredShadow(AppTheme.primary(context)),
                ),
                child: Icon(
                  Icons.add_rounded,
                  color: AppTheme.onPrimary(context),
                  size: 26,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Actions',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A single row in the categorized Quick Actions sheet.
class _QuickActionTile extends StatelessWidget {
  final FeatureEntry feature;
  final Color color;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.feature,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        ),
        child: Icon(feature.icon, color: color, size: 22),
      ),
      title: Text(
        feature.label,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: AppTheme.textPri(context),
        ),
      ),
      subtitle: Text(
        feature.subtitle,
        style: TextStyle(fontSize: 12, color: AppTheme.textTer(context)),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}
