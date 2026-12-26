import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../providers/theme_provider.dart';
import '../../utils/desk.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/branded_splash.dart' show BrandLogo;
import '../../widgets/confirm_sign_out.dart';
import '../../widgets/desk/desk_menu_bar.dart';
import '../../widgets/empty_state_widget.dart';
import 'company/company_page.dart';
import 'console_data.dart';
import 'console_scope.dart';
import 'console_search.dart';
import 'pages/ai_page.dart';
import 'pages/companies_page.dart';
import 'pages/features_page.dart';
import 'pages/health_page.dart';
import 'pages/home_page.dart';
import 'pages/invitations_page.dart';
import 'pages/log_page.dart';
import 'pages/messages_page.dart';
import 'pages/people_page.dart';
import 'pages/plans_page.dart';
import 'pages/settings_page.dart';
import 'person/person_page.dart';
import 'platform_claim_card.dart';

/// The console of whoever runs the platform.
///
/// They get it instead of the app (see `app.dart`), so it stands on its own: a
/// menu that stays, and beside it the pages in a navigator of their own. On a
/// phone the four pages that are used most are at the bottom.
class SuperAdminShell extends StatefulWidget {
  const SuperAdminShell({super.key});

  @override
  State<SuperAdminShell> createState() => SuperAdminShellState();
}

class SuperAdminShellState extends State<SuperAdminShell>
    implements ConsoleNav {
  /// From this width of the window the menu is at the side and not below.
  static const double sideMenuFrom = 700;

  final _pages = GlobalKey<NavigatorState>();
  late final SuperAdminProvider _admin;
  late final ConsoleData _data = ConsoleData(_admin);
  late final _Trail _trail = _Trail(_moved);

  /// Where somebody was before they went into a company.
  late final String? _cameFrom = _admin.takeCameFrom();

  ConsolePage _here = ConsolePage.home;

  bool get _atSide => MediaQuery.sizeOf(context).width >= sideMenuFrom;
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _admin = context.read<SuperAdminProvider>();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  bool _begun = false;
  Timer? _lookAgain;

  /// Begins to load, once somebody may see it. That can be later than this opens:
  /// whoever owns the platform becomes a super admin on this very page.
  void _begin() {
    if (_begun) return;
    _begun = true;
    _counted = const {};
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _admin
        ..removeListener(_onAdmin)
        ..addListener(_onAdmin)
        ..showsConsole(true)
        ..startWatching();
      _data.people.start();
      _data.feedback.start();
      // Somebody can leave this open for days.
      _lookAgain ??= Timer.periodic(Asked.fresh, (_) => _data.lookAgain());
    });
  }

  void _onAdmin() {
    if (_admin.isSuperAdmin) {
      _countNewOnes();
    } else {
      // Somebody took it away. A form that is open would lie over whatever comes
      // now.
      Navigator.of(
        context,
        rootNavigator: true,
      ).popUntil((route) => route.isFirst);
    }
  }

  Set<String> _counted = const {};

  /// Counts what every company holds, when their list comes, and again for one
  /// that is new on it.
  void _countNewOnes() {
    final now = {for (final company in _admin.companies) company.id};
    if (_counted.containsAll(now)) return;
    _counted = now;
    unawaited(_admin.loadAllStats());
  }

  @override
  void dispose() {
    _lookAgain?.cancel();
    _admin.showsConsole(false);
    HardwareKeyboard.instance.removeHandler(_onKey);
    _admin.removeListener(_onAdmin);
    _data.dispose();
    super.dispose();
  }

  // --- Ways -----------------------------------------------------------------

  void _moved() {
    // The navigator says so while it is being drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final now = _trail.here;
      if (mounted && now != null && now != _here) setState(() => _here = now);
    });
  }

  Route<void> _route(ConsolePage under, Widget page) {
    final settings = RouteSettings(name: under.name);
    if (!_atSide) {
      return MaterialPageRoute(settings: settings, builder: (_) => page);
    }
    // Beside a menu that stays, a page that slides in moves half the window.
    return PageRouteBuilder(
      settings: settings,
      transitionDuration: const Duration(milliseconds: 140),
      reverseTransitionDuration: const Duration(milliseconds: 100),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
  }

  static Widget _bodyOf(ConsolePage page, Object? ask) => switch (page) {
    ConsolePage.home => const HomePage(),
    ConsolePage.companies => CompaniesPage(
      show: ask is CompanyFilter ? ask : CompanyFilter.all,
      planId: ask is String ? ask : null,
    ),
    ConsolePage.people => PeoplePage(
      show: ask is PeopleFilter ? ask : PeopleFilter.all,
    ),
    ConsolePage.invitations => const InvitationsPage(),
    ConsolePage.features => const FeaturesPage(),
    ConsolePage.plans => const PlansPage(),
    ConsolePage.messages => MessagesPage(toShops: ask == 'shops'),
    ConsolePage.ai => const AiPage(),
    ConsolePage.health => const HealthPage(),
    ConsolePage.log => const LogPage(),
    ConsolePage.settings => const PlatformSettingsPage(),
  };

  @override
  void go(ConsolePage page, {Object? ask}) {
    if (!page.isListed) {
      // It lies behind the settings, and the way back leads there.
      _pages.currentState?.push(
        _route(ConsolePage.settings, _bodyOf(page, ask)),
      );
      return;
    }
    _pages.currentState?.pushAndRemoveUntil(
      _route(page, _bodyOf(page, ask)),
      (_) => false,
    );
  }

  @override
  void openCompany(String id, {CompanyTab tab = CompanyTab.overview}) =>
      _pages.currentState?.push(
        _route(ConsolePage.companies, CompanyPage(companyId: id, tab: tab)),
      );

  @override
  void openPerson(String uid) => _pages.currentState?.push(
    _route(ConsolePage.people, PersonPage(uid: uid)),
  );

  @override
  void openFeature(String id) => _pages.currentState?.push(
    _route(ConsolePage.features, FeaturePage(featureId: id)),
  );

  /// The button of the browser, or of the phone. Never out of the console: that
  /// would leave the site.
  void _back() {
    final pages = _pages.currentState;
    if (pages == null) return;
    if (pages.canPop()) {
      pages.maybePop();
    } else if (_here != ConsolePage.home) {
      go(ConsolePage.home);
    }
  }

  // --- Keys -----------------------------------------------------------------

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    // Not under a question or a form that is open.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    final keys = HardwareKeyboard.instance;
    final command = keys.isControlPressed || keys.isMetaPressed;
    if ((command && event.logicalKey == LogicalKeyboardKey.keyK) ||
        (!command &&
            event.logicalKey == LogicalKeyboardKey.slash &&
            Desk.writingIn == null)) {
      search();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape &&
        Desk.writingIn == null &&
        (_pages.currentState?.canPop() ?? false)) {
      _pages.currentState?.maybePop();
      return true;
    }
    return false;
  }

  /// Also where a window of the console opens from. Out here the app still says
  /// how it is drawn without the console's menu, so a computer got what a phone
  /// gets.
  @override
  BuildContext? get inside => mounted ? _pages.currentContext : null;

  @override
  void search() => unawaited(_search());

  Future<void> _search() async {
    if (_searching) return;
    _searching = true;
    try {
      await showConsoleSearch(inside ?? context, data: _data, nav: this);
    } finally {
      _searching = false;
    }
  }

  Future<void> _signOut() async {
    final auth = context.read<AuthProvider>();
    final sure = await confirmSignOut(
      inside ?? context,
      title: 'Sign out?',
      message: 'You go back to the sign-in page.',
      confirmLabel: 'Sign out',
    );
    if (sure) await auth.logout();
  }

  Future<void> _more() async {
    final page = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _More(here: _here),
    );
    if (!mounted) return;
    if (page is ConsolePage) go(page);
    if (page == 'search') search();
    if (page == 'out') await _signOut();
  }

  // --- Drawing --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final allowed = context.select<SuperAdminProvider, bool>(
      (a) => a.isSuperAdmin,
    );
    if (!allowed) {
      _begun = false;
      return Scaffold(
        appBar: AppBar(title: const Text('Super admin')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EmptyStateWidget(
                    icon: Icons.lock_rounded,
                    title: 'Not available',
                    subtitle:
                        'Only the people who run the platform can open this.',
                  ),
                  // Whoever owns the platform, and has a shop too, comes in here.
                  PlatformClaimCard(),
                ],
              ),
            ),
          ),
        ),
      );
    }
    _begin();
    final side = _atSide;
    // Without the words there is more room for the page.
    final small = MediaQuery.sizeOf(context).width < Desk.wordsFrom;
    return DeskScope(
      menu: side,
      child: ConsoleScope(
        data: _data,
        nav: this,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
            backgroundColor: AppTheme.bg(context),
            body: Row(
              children: [
                if (side)
                  SizedBox(
                    width: small ? Desk.smallMenu : Desk.wideMenu,
                    child: _ConsoleMenu(
                      small: small,
                      here: _here,
                      data: _data,
                      onGo: go,
                      onSearch: search,
                      onSignOut: _signOut,
                    ),
                  ),
                Expanded(
                  // The pages keep this one place when the window gets another
                  // width, and so what is typed into them.
                  key: const ValueKey('console-pages'),
                  // A page hides whatever was drawn before it from a screen
                  // reader, in the same container. That was the whole menu.
                  child: Semantics(
                    container: true,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeLeft: side,
                      child: HeroControllerScope.none(
                        child: Navigator(
                          key: _pages,
                          observers: [_trail],
                          onGenerateInitialRoutes: (_, _) => [
                            _route(ConsolePage.home, const HomePage()),
                            if (_cameFrom case final id?)
                              _route(
                                ConsolePage.companies,
                                CompanyPage(companyId: id),
                              ),
                          ],
                          onGenerateRoute: (_) =>
                              _route(ConsolePage.home, const HomePage()),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            bottomNavigationBar: side
                ? null
                : _ConsoleBar(
                    here: _here,
                    data: _data,
                    onGo: go,
                    onMore: _more,
                  ),
          ),
        ),
      ),
    );
  }
}

/// Knows which page of the menu the open one belongs to.
class _Trail extends NavigatorObserver {
  _Trail(this.onMoved);

  final VoidCallback onMoved;
  final _routes = <Route<dynamic>>[];

  ConsolePage? get here {
    for (final route in _routes.reversed) {
      final name = route.settings.name;
      for (final page in ConsolePage.values) {
        if (page.name == name) return page;
      }
    }
    return null;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    onMoved();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    onMoved();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    onMoved();
  }
}

/// The menu at the side.
class _ConsoleMenu extends StatelessWidget {
  const _ConsoleMenu({
    required this.small,
    required this.here,
    required this.data,
    required this.onGo,
    required this.onSearch,
    required this.onSignOut,
  });

  /// Only pictures.
  final bool small;
  final ConsolePage here;
  final ConsoleData data;
  final ValueChanged<ConsolePage> onGo;
  final VoidCallback onSearch;
  final VoidCallback onSignOut;

  /// What belongs together stands together.
  static const _groups = [
    [ConsolePage.home],
    [
      ConsolePage.companies,
      ConsolePage.people,
      ConsolePage.invitations,
      ConsolePage.features,
      ConsolePage.plans,
    ],
    [ConsolePage.messages],
    [ConsolePage.ai, ConsolePage.health, ConsolePage.log, ConsolePage.settings],
  ];

  @override
  Widget build(BuildContext context) {
    final side = small ? 10.0 : 12.0;
    final dark = AppTheme.isDark(context);
    final user = context.watch<AuthProvider>().currentUser;
    // The plans come into the menu once they count.
    context.plansCount;
    final name = user?.name.trim() ?? '';
    const logo = BrandLogo(size: 32);
    return Material(
      color: MenuInk.ground(context),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 14, side, 12),
              child: small
                  ? const Center(child: logo)
                  : Row(
                      children: [
                        logo,
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'SmartShelfKart',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.display(
                                  16,
                                  height: 1.2,
                                  color: Colors.white,
                                ),
                              ),
                              const Text(
                                'Super admin',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.3,
                                  color: MenuInk.quiet,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: MenuButtonLine(
                icon: Icons.search_rounded,
                label: 'Search',
                hint: '${commandKey}K',
                small: small,
                onTap: onSearch,
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: false),
                child: ListenableBuilder(
                  listenable: data.feedback,
                  builder: (context, _) => ListView(
                    padding: EdgeInsets.fromLTRB(side, 4, side, 12),
                    children: [
                      for (final (i, group) in _groups.indexed) ...[
                        if (i > 0) const SizedBox(height: 12),
                        for (final page in group)
                          if (page.isListed)
                            MenuLine(
                              key: ValueKey('console-${page.name}'),
                              icon: page.icon,
                              label: page.label,
                              small: small,
                              chosen: page == here,
                              badge: page == ConsolePage.messages
                                  ? data.waiting ?? 0
                                  : 0,
                              onTap: () => onGo(page),
                            ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Container(height: 1, color: MenuInk.line(context)),
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!small)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                      child: Text(
                        name.isEmpty ? user?.email ?? '' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: MenuInk.words,
                        ),
                      ),
                    ),
                  MenuLine(
                    icon: dark
                        ? Icons.light_mode_rounded
                        : Icons.dark_mode_rounded,
                    label: dark ? 'Light mode' : 'Dark mode',
                    small: small,
                    onTap: () => context.read<ThemeProvider>().setThemeMode(
                      dark ? ThemeMode.light : ThemeMode.dark,
                    ),
                  ),
                  MenuLine(
                    icon: Icons.logout_rounded,
                    label: 'Sign out',
                    small: small,
                    onTap: onSignOut,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The pages at the bottom of a phone, each with its name.
///
/// Material's own bar gives every page the same width. On a phone that is too
/// little for the longest name and more than enough for the others, so it broke
/// that one in two. Here a name takes the room it needs from the short ones.
class _ConsoleBar extends StatelessWidget {
  const _ConsoleBar({
    required this.here,
    required this.data,
    required this.onGo,
    required this.onMore,
  });

  final ConsolePage here;
  final ConsoleData data;
  final ValueChanged<ConsolePage> onGo;
  final VoidCallback onMore;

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
          // Five names side by side. Much larger than the screen has room for,
          // and they would be cut again.
          maxScaleFactor: (MediaQuery.sizeOf(context).width / 320).clamp(
            1,
            1.3,
          ),
          child: ListenableBuilder(
            listenable: data.feedback,
            builder: (context, _) => Table(
              defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
              children: [
                TableRow(
                  children: [
                    for (final page in ConsolePage.first)
                      _BarItem(
                        icon: page.icon,
                        label: page.label,
                        open: page == here,
                        badge: page == ConsolePage.messages
                            ? data.waiting ?? 0
                            : 0,
                        onTap: () => onGo(page),
                      ),
                    _BarItem(
                      icon: Icons.menu_rounded,
                      label: 'More',
                      open: !ConsolePage.first.contains(here),
                      onTap: onMore,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _BarItem extends StatelessWidget {
  const _BarItem({
    required this.icon,
    required this.label,
    required this.open,
    required this.onTap,
    this.badge = 0,
  });

  final IconData icon;
  final String label;
  final bool open;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    selected: open,
    label: badge > 0 ? '$label, $badge' : label,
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
              Badge(
                isLabelVisible: badge > 0,
                backgroundColor: AppTheme.dangerColor,
                textColor: Colors.white,
                label: Text(badge > 99 ? '99+' : '$badge'),
                child: Icon(
                  icon,
                  size: 24,
                  color: open
                      ? AppTheme.primary(context)
                      : AppTheme.textTer(context),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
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

/// The search and the other pages of a phone, day or night, and the way out.
class _More extends StatelessWidget {
  const _More({required this.here});

  final ConsolePage here;

  static String _about(ConsolePage page) => switch (page) {
    ConsolePage.invitations => 'Codes for new shops, and who came',
    ConsolePage.features => 'What shops can use: switch it on or off',
    ConsolePage.plans => 'What each costs, allows and locks',
    ConsolePage.ai => 'What it costs, limits, and the switch',
    ConsolePage.health => 'Finds what does not fit together',
    ConsolePage.log => 'Who did what, and when',
    ConsolePage.settings => 'Who may come in, what is free, a break, support',
    _ => '',
  };

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.isDark(context);
    context.plansCount;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          RowPanel(
            children: [
              AppListRow(
                icon: Icons.search_rounded,
                title: 'Search',
                subtitle: 'A company, a person, a page',
                showChevron: false,
                onTap: () => Navigator.pop(context, 'search'),
              ),
              for (final page in ConsolePage.values)
                if (page.isListed && !ConsolePage.first.contains(page))
                  AppListRow(
                    icon: page.icon,
                    title: page.label,
                    subtitle: _about(page),
                    highlighted: page == here,
                    onTap: () => Navigator.pop(context, page),
                  ),
            ],
          ),
          RowPanel(
            children: [
              AppListRow(
                icon: dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                title: dark ? 'Light mode' : 'Dark mode',
                showChevron: false,
                onTap: () => context.read<ThemeProvider>().setThemeMode(
                  dark ? ThemeMode.light : ThemeMode.dark,
                ),
              ),
              AppListRow(
                icon: Icons.logout_rounded,
                title: 'Sign out',
                showChevron: false,
                onTap: () => Navigator.pop(context, 'out'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
