import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/home_actions.dart' show HomeAction;
import '../../config/home_tools.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/home_customization_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_clock.dart';
import '../../utils/signup_defaults.dart';
import '../../widgets/animations.dart';
import '../../widgets/floating_nav_padding.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/guide/guide_face.dart';
import '../../widgets/neumorphic.dart';
import '../../widgets/ai/autonomous_dashboard_widget.dart';
import 'day_list_card.dart';
import 'desk_home.dart';
import 'first_product_card.dart';
import 'home_sections.dart';
import 'platform_notices.dart';
import 'today_card.dart';

/// The Home tab body, built from [HomeSection]s the user can switch on and off
/// in Home customization.
///
/// It shows only what the signed-in user can use: every block, card and tile is
/// filtered through [FeatureVisibility] (permissions, workspace switches and
/// hidden modules, plan). It used to stack nine blocks for everyone, including a
/// rotating insights strip and a second "Today" row that repeated the stat
/// cards, so a phone showed the same low-stock number three times before the
/// first feature tile.
class HomeTab extends StatelessWidget {
  const HomeTab({super.key});

  // "Good morning" and the date, on a computer that is never closed.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ShopClock.instance,
    builder: (context, _) => _home(context),
  );

  Widget _home(BuildContext context) {
    final user = context.select<AuthProvider, UserModel?>((a) => a.currentUser);
    if (user == null) return const SizedBox.shrink();

    final vis = FeatureVisibility.watch(context);
    final layout = context.watch<HomeCustomizationProvider>();

    final initials = user.name.trim().isNotEmpty
        ? user.name
              .trim()
              .split(' ')
              .where((w) => w.isNotEmpty)
              .map((w) => w[0])
              .take(2)
              .join()
              .toUpperCase()
        : '?';

    final actions = layout.isSectionVisible(HomeSection.quickActions)
        ? layout.visibleActions(vis)
        : const <HomeAction>[];

    // The tips say what is sold for less than it cost, which is for those who
    // may see reports. A tap asks Nova, so the plan has to include her as well.
    final showAi =
        layout.isSectionVisible(HomeSection.aiInsights) &&
        vis.allowsId('aiAssistant') &&
        vis.has(AppPermissions.viewReports);

    // Each section with whether it spaces itself. Those that may turn out to
    // have nothing to show ("Show favorites" without any) put the gap above
    // themselves only when they do; a fixed gap left an empty band where they
    // rendered nothing.
    const gap = 16.0;
    // Until the first bill the list of the day comes first, and "Make a bill"
    // stands in the card above it. Then the counter is what one comes back for.
    final waits =
        layout.isSectionVisible(HomeSection.today) && vis.isOpen('dayList');
    final today = ShopClock.today;
    final isMorning = !context.select<BillingProvider, bool>(
      (b) => b.invoices.any((i) => i.isSales && !i.invoiceDate.isBefore(today)),
    );
    // Nothing on the shelf: no day to look at, and nothing to count.
    final empty = FirstProductCard.isNext(context);
    final sections = <(Widget, bool)>[
      // How the day is going: what the owner came to see. Nothing here explains the
      // app. Whoever wants help asks Chiku, in his round door above.
      if (empty)
        (const FirstProductCard(), false)
      else if (layout.isSectionVisible(HomeSection.today) &&
          TodayCard.shownTo(vis))
        (const TodayCard(), false),
      if (waits && isMorning) (const DayListCard(topGap: gap), true),
      if (actions.isNotEmpty)
        (
          _QuickActionsSection(
            actions: [
              for (final a in actions)
                HomeActionCard(
                  icon: a.icon,
                  label: a.label,
                  gradient: a.gradient,
                  onTap: () => Navigator.pushNamed(context, a.route),
                ),
            ],
          ),
          false,
        ),
      if (waits && !isMorning) (const DayListCard(topGap: gap), true),
      if (!empty && layout.isSectionVisible(HomeSection.stats))
        (const QuickStats(), false),
      if (showAi) (const AutonomousDashboardWidget(), false),
      if (layout.isSectionVisible(HomeSection.favoritesAndTips))
        (const _HomeMoreSection(topGap: gap), true),
      if (layout.isSectionVisible(HomeSection.featureShortcuts))
        (
          _YourTools(
            vis: vis,
            mostUsed: layout.mostUsedFeatures,
            // A feature already pinned as a quick action is not repeated.
            quickActionRoutes: {
              for (final a in actions) a.route,
              // It stands on top already, as the first way to begin.
              if (empty) AppRoutes.shopScan,
            },
          ),
          false,
        ),
      if (layout.isSectionVisible(HomeSection.recentActivity))
        (
          RecentActivity(
            showViewAll:
                vis.has(AppPermissions.viewReports) &&
                vis.isOpen('transactionHistory'),
          ),
          false,
        ),
    ];

    // A computer has room for the bills and the goods themselves. The tools are
    // in the menu beside the page, and the way to the search and the alerts too.
    final side = Responsive.horizontalPadding(context);
    if (Desk.hasMenu(context)) {
      return _onDesk(context, user, vis, layout, actions, showAi, side, empty);
    }

    return SafeArea(
      // The bottom inset is owned by [floatingNavContentInset] (via the
      // trailing FloatingNavPadding), which already accounts for the gesture
      // bar. Letting SafeArea add it too would double-count it.
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.contentMaxWidth(context),
          ),
          child: RefreshIndicator(
            onRefresh: () async {
              final pp = context.read<ProductProvider>();
              pp.invalidateAnalytics();
              await pp.loadAnalytics();
            },
            child: ListView(
              cacheExtent: 600,
              padding: EdgeInsets.fromLTRB(
                Responsive.horizontalPadding(context),
                8,
                Responsive.horizontalPadding(context),
                24,
              ),
              children: [
                _buildTopBar(context, user.name, initials, user),
                _buildUpdatedLabel(context),
                const SizedBox(height: 10),
                const PlatformNotices(),
                // One gap between sections, whichever are switched on. Fixed
                // spacers around each block left double gaps where a block was
                // hidden or rendered nothing.
                for (var i = 0; i < sections.length; i++) ...[
                  if (i > 0 && !sections[i].$2) const SizedBox(height: gap),
                  sections[i].$1,
                ],
                const FloatingNavPadding(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _onDesk(
    BuildContext context,
    UserModel user,
    FeatureVisibility vis,
    HomeCustomizationProvider layout,
    List<HomeAction> actions,
    bool showAi,
    double side,
    bool empty,
  ) {
    const gap = SizedBox(height: 16);
    final glance = !empty && layout.isSectionVisible(HomeSection.stats);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: Responsive.contentMaxWidth(context),
        ),
        child: ListView(
          cacheExtent: 600,
          padding: EdgeInsets.fromLTRB(side, 18, side, 32),
          children: [
            _buildHello(context, user),
            _buildUpdatedLabel(context),
            gap,
            const PlatformNotices(),
            DeskHome(
              day: [
                if (empty) ...[
                  const FirstProductCard(),
                  gap,
                ] else if (layout.isSectionVisible(HomeSection.today) &&
                    TodayCard.shownTo(vis)) ...[
                  const TodayCard(),
                  gap,
                ],
                if (glance) ...[const QuickStats(), gap],
                if (LastBills.shownTo(vis)) const LastBills(),
                if (layout.isSectionVisible(HomeSection.recentActivity))
                  RecentActivity(
                    lines: 6,
                    showViewAll:
                        vis.has(AppPermissions.viewReports) &&
                        vis.isOpen('transactionHistory'),
                  ),
              ],
              waiting: [
                if (layout.isSectionVisible(HomeSection.today) &&
                    vis.isOpen('dayList'))
                  const DayListCard(bottomGap: 16),
                if (actions.isNotEmpty) ...[
                  _QuickActionsSection(
                    titled: false,
                    actions: [
                      for (final a in actions)
                        HomeActionCard(
                          icon: a.icon,
                          label: a.label,
                          gradient: a.gradient,
                          onTap: () => Navigator.pushNamed(context, a.route),
                        ),
                    ],
                  ),
                  gap,
                ],
                if (glance && RunningLow.shownTo(vis)) const RunningLow(),
                if (glance && ToCollect.shownTo(vis)) const ToCollect(),
                if (showAi) ...[const AutonomousDashboardWidget(), gap],
                if (layout.isSectionVisible(HomeSection.favoritesAndTips))
                  const _HomeMoreSection(topGap: 16),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Search, alerts and the shop's name are in the menu beside it.
  Widget _buildHello(BuildContext context, UserModel user) {
    final unnamed = user.name.trim() == signupDisplayName(email: user.email);
    final first = user.name.trim().split(' ').firstOrNull ?? user.name;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            unnamed && user.companyName.isNotEmpty
                ? '${_greeting()}, ${user.companyName}'
                : '${_greeting()}, $first',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(24, color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(width: 14),
        Text(
          DateFormat('EEEE, d MMMM').format(ShopClock.now()),
          style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Merged top bar: avatar + greeting + search + notifications (single header)
  // ---------------------------------------------------------------------------
  Widget _buildTopBar(
    BuildContext context,
    String name,
    String initials,
    UserModel user,
  ) {
    // Nobody asked for a name at sign-up, so it may only be the front of the
    // email. The shop's own name is the better greeting then.
    final unnamed = name.trim() == signupDisplayName(email: user.email);
    final firstName = name.trim().split(' ').firstOrNull ?? name;
    final multiCompany = user.companyMemberships.length > 1;

    final avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: AppTheme.heroGrad(context),
      ),
      child: CircleAvatar(
        radius: 20,
        backgroundColor: Colors.transparent,
        child: Text(
          initials,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppTheme.onPrimary(context),
          ),
        ),
      ),
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Row(
        children: [
          if (multiCompany)
            Semantics(
              button: true,
              label: 'Switch company',
              child: InkWell(
                onTap: () =>
                    Navigator.pushNamed(context, AppRoutes.companySwitcher),
                borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    avatar,
                    Positioned(
                      right: -2,
                      bottom: -2,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: AppTheme.surface(context),
                          shape: BoxShape.circle,
                          border: Border.all(color: AppTheme.dividerC(context)),
                        ),
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 11,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Semantics(
              button: true,
              label: 'Your account',
              excludeSemantics: true,
              child: InkWell(
                key: const Key('home-account'),
                onTap: () => Navigator.pushNamed(context, AppRoutes.profile),
                customBorder: const CircleBorder(),
                child: Padding(
                  // The finger gets 48, and the letters stay on the edge.
                  padding: const EdgeInsets.only(top: 4, right: 4, bottom: 4),
                  child: avatar,
                ),
              ),
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // A name that is a little too long gets smaller. Only a very long one
                // is cut.
                LayoutBuilder(
                  builder: (context, room) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: room.maxWidth * 1.3,
                      ),
                      child: Text(
                        unnamed && user.companyName.isNotEmpty
                            ? user.companyName
                            : 'Hi, $firstName',
                        style: AppTheme.display(
                          20,
                          height: 1.2,
                          color: AppTheme.textPri(context),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
                if (user.companyName.isNotEmpty)
                  Text(
                    unnamed ? _greeting() : user.companyName,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSec(context),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          NeumorphicCircleButton(
            size: 38,
            tooltip: 'Search',
            onPressed: () =>
                Navigator.pushNamed(context, AppRoutes.globalSearch),
            child: Icon(
              Icons.search_rounded,
              size: 20,
              color: AppTheme.textSec(context),
            ),
          ),
          if (FeatureVisibility.watch(context).isOpen('alerts')) ...[
            const SizedBox(width: 6),
            Consumer<NotificationProvider>(
              builder: (context, notifProvider, _) {
                final unread = notifProvider.unreadCount;
                return NeumorphicCircleButton(
                  size: 38,
                  tooltip: 'Alerts',
                  onPressed: () =>
                      Navigator.pushNamed(context, AppRoutes.notifications),
                  child: Badge(
                    isLabelVisible: unread > 0,
                    label: Text(
                      unread > 99 ? '99+' : '$unread',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Icon(
                      Icons.notifications_outlined,
                      size: 20,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                );
              },
            ),
          ],
          const SizedBox(width: 4),
          const GuideFace(room: 0),
        ],
      ),
    );
  }

  static String _greeting() => switch (ShopClock.now().hour) {
    < 12 => 'Good morning',
    < 17 => 'Good afternoon',
    _ => 'Good evening',
  };

  Widget _buildUpdatedLabel(BuildContext context) {
    return Selector<ProductProvider, DateTime?>(
      selector: (_, p) => p.analyticsFetchedAt,
      builder: (context, fetchedAt, _) {
        if (fetchedAt == null) return const SizedBox.shrink();
        final ago = DateTime.now().difference(fetchedAt);
        // Fresh numbers need no caption; only say so when they may be old.
        if (ago.inMinutes < 10) return const SizedBox.shrink();
        final label = ago.inMinutes < 60
            ? 'Updated ${ago.inMinutes}m ago'
            : 'Updated ${DateFormat.jm().format(fetchedAt)}';
        return Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: AppTheme.textTer(context)),
          ),
        );
      },
    );
  }
}

/// The few features this workspace uses most, and the way to all the others.
///
/// This was four sections listing everything the user could open, which on a
/// workspace with every feature on meant scrolling past thirty-odd tiles to
/// reach the end of Home. See [pickHomeTools] for how the few are chosen.
class _YourTools extends StatelessWidget {
  const _YourTools({
    required this.vis,
    required this.mostUsed,
    required this.quickActionRoutes,
  });

  final FeatureVisibility vis;
  final List<String> mostUsed;
  final Set<String> quickActionRoutes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Your tools', animate: false),
        const SizedBox(height: 8),
        GlassPanel(
          useContentVariant: true,
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final cols = width >= 1000
                  ? 4
                  : width >= 620
                  ? 3
                  : 2;
              final cardWidth = width / cols;
              final tools = pickHomeTools(
                vis,
                mostUsed: mostUsed,
                alreadyShown: quickActionRoutes,
                limit: cols == 4 ? 8 : 6,
              );
              return Wrap(
                children: [
                  for (final e in tools)
                    SizedBox(
                      width: cardWidth,
                      child: HomeNavTile(
                        icon: e.icon,
                        label: e.label,
                        // Only where all of it fits. On a phone and a tablet it was
                        // cut in the middle of a word.
                        subtitle: cardWidth >= 320 ? e.subtitle : null,
                        color: FeatureMap.categoryColor(e.category, context),
                        onTap: () => Navigator.pushNamed(context, e.route),
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Divider(),
                  ),
                  SizedBox(
                    width: width,
                    child: HomeNavTile(
                      icon: Icons.apps_rounded,
                      label: 'All features',
                      subtitle: 'Everything the app can do, in one place',
                      onTap: () =>
                          Navigator.pushNamed(context, AppRoutes.allFeatures),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The user's quick actions, as painted blocks standing on a shelf: two boards
/// of three on a phone, one of six where there is room.
class _QuickActionsSection extends StatelessWidget {
  const _QuickActionsSection({required this.actions, this.titled = true});

  final List<Widget> actions;
  final bool titled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (titled) ...[
          const SectionHeader(
            title: 'Quick actions',
            padding: EdgeInsets.symmetric(vertical: 4),
          ),
          const SizedBox(height: 8),
        ],
        FadeSlideIn(
          index: 1,
          child: GlassPanel(
            useContentVariant: true,
            padding: const EdgeInsets.only(top: 16, bottom: 6),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cols = constraints.maxWidth >= 640 ? 6 : 3;
                return Wrap(
                  runSpacing: 12,
                  children: [
                    for (final card in actions)
                      SizedBox(width: constraints.maxWidth / cols, child: card),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Folds the favourite products away behind one line, so they do not push the
/// rest of Home down. Renders nothing until something is pinned.
class _HomeMoreSection extends StatefulWidget {
  const _HomeMoreSection({this.topGap = 0});

  /// Space above the section, applied only when it shows something.
  final double topGap;

  @override
  State<_HomeMoreSection> createState() => _HomeMoreSectionState();
}

class _HomeMoreSectionState extends State<_HomeMoreSection> {
  bool _expanded = false;

  void _toggle() {
    HapticFeedback.selectionClick();
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    final hasFavorites = context.select<FavoritesProvider, bool>(
      (f) => f.ids.isNotEmpty,
    );
    if (!hasFavorites) return const SizedBox.shrink();

    final reduce = reduceMotion(context);
    return Padding(
      padding: EdgeInsets.only(top: widget.topGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _toggle,
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _expanded ? 'Hide favorites' : 'Show favorites',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryText(context),
                        ),
                      ),
                      const SizedBox(width: 2),
                      AnimatedRotation(
                        turns: _expanded ? 0.5 : 0,
                        duration: reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 20,
                          color: AppTheme.primaryText(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity, height: 0),
            secondChild: !_expanded
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: const FadeSlideIn(child: FavoritesSection()),
                  ),
            crossFadeState: _expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: reduce
                ? Duration.zero
                : const Duration(milliseconds: 220),
            sizeCurve: Curves.easeOutCubic,
          ),
        ],
      ),
    );
  }
}
