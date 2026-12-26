import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/confirm_sign_out.dart';
import '../../widgets/empty_state_widget.dart';
import 'sections/global_users_section.dart';
import 'sections/health_section.dart';
import 'sections/overview_section.dart';
import 'sections/plans_section.dart';
import 'sections/platform_audit_section.dart';
import 'sections/workspaces_section.dart';

/// One destination in the console.
enum ConsolePage {
  overview('Overview', Icons.dashboard_outlined, Icons.dashboard_rounded),
  companies('Companies', Icons.storefront_outlined, Icons.storefront_rounded),
  users('Users', Icons.people_alt_outlined, Icons.people_alt_rounded),
  plans('Plans', Icons.sell_outlined, Icons.sell_rounded),
  audit('Audit', Icons.history_rounded, Icons.history_rounded),
  health(
    'Health',
    Icons.health_and_safety_outlined,
    Icons.health_and_safety_rounded,
  );

  const ConsolePage(this.label, this.icon, this.openIcon);

  final String label;
  final IconData icon;

  /// The filled one, for the page that is open.
  final IconData openIcon;
}

/// The platform console.
///
/// A super admin gets this instead of the whole app (see `app.dart`), so it has
/// to stand on its own — hence a navigation shell rather than the two-tab bar
/// this replaced. Wide layouts get a rail, narrow ones a bottom bar, following
/// the same split the tenant home screen uses.
class SuperAdminShell extends StatefulWidget {
  const SuperAdminShell({super.key});

  @override
  State<SuperAdminShell> createState() => _SuperAdminShellState();
}

class _SuperAdminShellState extends State<SuperAdminShell> {
  ConsolePage _page = ConsolePage.overview;
  bool _requestedAllStats = false;
  bool _refreshingStats = false;

  /// Captured while the element is still active.
  ///
  /// `dispose()` must not reach for an inherited widget: `unmount()` marks the
  /// element defunct *before* calling it, so `context.read` throws there — and
  /// a `mounted` guard does not help, because `_element` is only nulled after
  /// `dispose()` returns. Holding the reference is the only way the listener
  /// actually gets removed.
  SuperAdminProvider? _provider;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _provider = context.read<SuperAdminProvider>();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final provider = context.read<SuperAdminProvider>();
      provider.startWatching();
      provider.addListener(_loadAllStatsOnce);
    });
  }

  /// Counts for the whole estate, once the company list has arrived.
  ///
  /// The totals on the overview sum whatever has loaded, so leaving this to lazy
  /// per-tile loading meant the headline numbers only counted the companies
  /// someone had scrolled past.
  void _loadAllStatsOnce() {
    if (_requestedAllStats || !mounted) return;
    final provider = context.read<SuperAdminProvider>();
    if (provider.companies.isEmpty) return;
    _requestedAllStats = true;
    provider.loadAllStats();
  }

  @override
  void dispose() {
    _provider?.removeListener(_loadAllStatsOnce);
    super.dispose();
  }

  /// Re-reads every company's counts.
  ///
  /// [SuperAdminProvider.loadAllStats] skips anything already cached, so the
  /// refresh button on top of it did nothing at all after the first load.
  Future<void> _refreshStats() async {
    if (_refreshingStats) return;
    setState(() => _refreshingStats = true);
    _requestedAllStats = true;
    try {
      await context.read<SuperAdminProvider>().reloadAllStats();
    } finally {
      if (mounted) setState(() => _refreshingStats = false);
    }
  }

  void _select(ConsolePage page) {
    if (page == _page) return;
    setState(() => _page = page);
    final provider = context.read<SuperAdminProvider>();
    // Cross-tenant streams are opened only when their page is first entered.
    switch (page) {
      // The companies need them for the names of the owners: a company only
      // knows an id.
      case ConsolePage.companies || ConsolePage.users || ConsolePage.health:
        provider.startWatchingGlobalUsers();
      case ConsolePage.audit:
        provider.startWatchingPlatformAudit();
      case ConsolePage.overview || ConsolePage.plans:
        break;
    }
  }

  Widget _body() => switch (_page) {
    ConsolePage.overview => OverviewSection(
      onOpenWorkspaces: () => _select(ConsolePage.companies),
    ),
    ConsolePage.companies => const WorkspacesSection(),
    ConsolePage.users => const GlobalUsersSection(),
    ConsolePage.plans => const PlansSection(),
    ConsolePage.audit => const PlatformAuditSection(),
    ConsolePage.health => const HealthSection(),
  };

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<SuperAdminProvider>();

    if (!provider.isSuperAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Platform console')),
        body: const EmptyStateWidget(
          icon: Icons.lock_rounded,
          title: 'Not available',
          subtitle: 'Only the people who run the platform can open this.',
        ),
      );
    }

    final wide = Responsive.isWide(context);

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: AppBarTitleRow(
          icon: _page.icon,
          color: AppTheme.primaryColor,
          title: _page.label,
          subtitle: 'Platform console',
        ),
        actions: [
          IconButton(
            tooltip: 'Count everything again',
            icon: _refreshingStats
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
            onPressed: _refreshingStats ? null : _refreshStats,
          ),
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_rounded),
            onPressed: () async {
              final confirmed = await confirmSignOut(
                context,
                title: 'Sign out?',
                message: 'You go back to the sign-in page.',
                confirmLabel: 'Sign out',
              );
              if (!confirmed || !context.mounted) return;
              await context.read<AuthProvider>().logout();
            },
          ),
        ],
      ),
      body: wide
          ? Row(
              children: [
                _ConsoleRail(selected: _page, onSelect: _select),
                VerticalDivider(width: 1, color: AppTheme.dividerC(context)),
                Expanded(child: _body()),
              ],
            )
          : _body(),
      bottomNavigationBar: wide
          ? null
          : _ConsoleBar(selected: _page, onSelect: _select),
    );
  }
}

/// The six pages at the bottom of a phone, each with its name.
///
/// Material's own bar gives every page a sixth of the width. On a phone that is
/// too little for the longest name and more than enough for the others, so it
/// broke that one in two. Here a name takes the room it needs from the short
/// ones.
class _ConsoleBar extends StatelessWidget {
  const _ConsoleBar({required this.selected, required this.onSelect});

  final ConsolePage selected;
  final ValueChanged<ConsolePage> onSelect;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.surface(context),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: SafeArea(
        top: false,
        child: MediaQuery.withClampedTextScaling(
          // Six names side by side. Much larger than the screen has room for,
          // and they would be cut again.
          maxScaleFactor: (MediaQuery.sizeOf(context).width / 340).clamp(
            1,
            1.3,
          ),
          child: Table(
            defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
            children: [
              TableRow(
                children: [
                  for (final page in ConsolePage.values)
                    _ConsoleBarItem(
                      page: page,
                      open: page == selected,
                      onTap: () => onSelect(page),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ConsoleBarItem extends StatelessWidget {
  const _ConsoleBarItem({
    required this.page,
    required this.open,
    required this.onTap,
  });

  final ConsolePage page;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: open,
    label: page.label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: SizedBox(
        height: 64,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                open ? page.openIcon : page.icon,
                size: 24,
                color: open
                    ? AppTheme.primary(context)
                    : AppTheme.textTer(context),
              ),
              const SizedBox(height: 4),
              Text(
                page.label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.fade,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.2,
                  fontWeight: open ? FontWeight.w600 : FontWeight.w400,
                  color: open
                      ? AppTheme.primaryText(context)
                      : AppTheme.textTer(context),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ConsoleRail extends StatelessWidget {
  const _ConsoleRail({required this.selected, required this.onSelect});

  final ConsolePage selected;
  final ValueChanged<ConsolePage> onSelect;

  /// Roughly what one labelled destination occupies, used only to decide
  /// whether all six will fit before the rail lays itself out.
  static const double _labelledDestinationHeight = 72;

  @override
  Widget build(BuildContext context) {
    // A NavigationRail lays its destinations out in a Column that does not
    // scroll, and Responsive.isWide is true for a landscape phone — roughly
    // 330px of body height against the ~450px six labelled destinations need.
    // Unfixed, the rail overflowed and Audit and Health became unreachable.
    return LayoutBuilder(
      builder: (context, constraints) {
        final fitsLabelled =
            constraints.maxHeight >=
            ConsolePage.values.length * _labelledDestinationHeight;

        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: IntrinsicHeight(
              // Its colours come from the theme, which knows about the night.
              child: NavigationRail(
                selectedIndex: selected.index,
                onDestinationSelected: (i) => onSelect(ConsolePage.values[i]),
                labelType: fitsLabelled
                    ? NavigationRailLabelType.all
                    : NavigationRailLabelType.selected,
                destinations: [
                  for (final page in ConsolePage.values)
                    NavigationRailDestination(
                      icon: Tooltip(
                        message: page.label,
                        child: Icon(page.icon),
                      ),
                      selectedIcon: Icon(page.openIcon),
                      label: Text(page.label),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
