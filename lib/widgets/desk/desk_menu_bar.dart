import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/desk_menu.dart';
import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/notification_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/theme_provider.dart';
import '../../screens/ai/ask_ai_launcher.dart';
import '../../screens/ai/widgets/nova_orb.dart';
import '../branded_splash.dart' show BrandLogo;
import '../chiku/chiku_door.dart';
import '../confirm_sign_out.dart';
import '../floating_bottom_nav.dart' show FloatingNavTabKind;
import '../guide/guide_layer.dart';
import 'desk_nav.dart';

/// `Ctrl` or `⌘`, as it is written on this keyboard.
final String commandKey = defaultTargetPlatform == TargetPlatform.macOS
    ? '⌘'
    : 'Ctrl ';

/// The menu itself: the shop's name, what to make, where to go, who is here.
class DeskMenuBar extends StatefulWidget {
  const DeskMenuBar({
    super.key,
    required this.small,
    required this.newThings,
    required this.onSearch,
    required this.onResize,
    required this.navigatorKey,
  });

  /// Only pictures; the groups fold out beside it.
  final bool small;
  final MenuController newThings;
  final VoidCallback onSearch;

  /// Null where the size is not the person's to choose.
  final ValueChanged<bool>? onResize;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<DeskMenuBar> createState() => DeskMenuBarState();
}

class DeskMenuBarState extends State<DeskMenuBar> {
  static const _openKey = 'desk_menu_open';

  final _nav = DeskNav.instance;
  final _scroll = ScrollController();

  /// The one group that shows its lines. With two of them open, four of the six
  /// lay under the edge, and with them the page somebody was on.
  String? _open = 'sell';

  /// The page this last unfolded a group for, so that a group somebody folds by
  /// hand stays folded.
  String? _unfoldedFor;

  /// The lit line, and the group that is open: to roll the menu to them.
  final _lit = GlobalKey();
  final _unfolded = GlobalKey();

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final open = prefs.getStringList(_openKey);
      // The group of the page that is open goes before the one of last time.
      if (mounted && open != null && _unfoldedFor == null) {
        setState(() => _open = open.firstOrNull);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _fold(String group) {
    setState(() => _open = _open == group ? null : group);
    if (_open != null) _rollTo(_unfolded);
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setStringList(_openKey, [?_open]),
    );
  }

  /// Rolls the menu until [what] is in view, and not at all when it is. Of what is
  /// higher than the menu, the beginning is shown.
  void _rollTo(GlobalKey what) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      for (final policy in const [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        final at = what.currentContext;
        if (!mounted || at == null || !at.mounted) return;
        await Scrollable.ensureVisible(
          at,
          alignmentPolicy: policy,
          duration: reduceMotion(at)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _go(DeskMenuItem item) {
    if (item.tab case final tab?) {
      _nav.go(tab: tab);
    } else if (_nav.page != item.route || _nav.cover != null) {
      _nav.go(route: item.route);
    }
  }

  /// The letter after `N`. Any other closes the list again.
  bool chooseNew(String? letter) {
    if (letter == null) return false;
    for (final (item, key) in DeskMenu.newThings(
      FeatureVisibility.read(context),
    )) {
      if (key == letter.toUpperCase()) {
        widget.newThings.close();
        _go(item);
        return true;
      }
    }
    return false;
  }

  void _askNova() {
    final pages = widget.navigatorKey.currentContext;
    if (pages != null && _nav.cover == null) openAskAi(pages);
  }

  @override
  Widget build(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final user = context.select<AuthProvider, UserModel?>((a) => a.currentUser);
    final groups = DeskMenu.groupsFor(vis);
    final here = _nav.page;
    final all = [for (final g in groups) ...g.items];
    final current = here == null
        ? all.where((i) => i.tab == _nav.tab).firstOrNull
        : DeskMenu.itemFor(here, all);
    final group = groups
        .where((g) => g.items.any((i) => i.id == current?.id))
        .firstOrNull;
    if (current != null && _unfoldedFor != current.id) {
      _unfoldedFor = current.id;
      if (group != null) _open = group.id;
      _rollTo(_lit);
    }
    final settings = here == null
        ? _nav.tab == FloatingNavTabKind.settings
        : here.startsWith(AppRoutes.settings) ||
              here == AppRoutes.billingSettings;
    final home = here == null && _nav.tab == FloatingNavTabKind.home;
    final small = widget.small;
    final side = small ? 10.0 : 12.0;
    final asks =
        vis.allowsId('aiAssistant') && vis.has(AppPermissions.viewReports);

    return Stack(
      children: [
        Positioned.fill(
          child: Material(
            color: MenuInk.ground(context),
            // On a tablet this wide the bars of the system lie over it.
            child: SafeArea(
              right: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(side, 14, side, 10),
                    child: _Sign(
                      small: small,
                      name: user?.companyName ?? '',
                      many: (user?.companyMemberships.length ?? 0) > 1,
                      onSwitch: () => _nav.go(route: AppRoutes.companySwitcher),
                      onResize: widget.onResize,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: _newAndSearch(vis),
                  ),
                  const SizedBox(height: 10),
                  // Not in the list that rolls: one click home, from anywhere.
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: MenuLine(
                      icon: Icons.home_rounded,
                      label: 'Home',
                      small: small,
                      chosen: home,
                      onTap: () => _nav.go(tab: FloatingNavTabKind.home),
                    ),
                  ),
                  Expanded(
                    child: _FadedEdges(
                      ground: MenuInk.ground(context),
                      child: SingleChildScrollView(
                        controller: _scroll,
                        padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final g in groups)
                              if (small)
                                _FoldOut(
                                  group: g,
                                  current: current,
                                  badge: _badge(context, g.items),
                                  onGo: _go,
                                )
                              else
                                _groupOf(
                                  context,
                                  g,
                                  current: current,
                                  holdsPage: g.id == group?.id,
                                ),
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
                        if (asks)
                          MenuLine(
                            picture: const NovaOrb(size: 24, showAura: false),
                            label: 'Ask Nova',
                            small: small,
                            onTap: _askNova,
                          ),
                        // At the counter and on a camera he does not come.
                        if (GuideLayer.of(context) case final guide?
                            when guide.isOffered)
                          MenuLine(
                            picture: const ChikuDoor(
                              key: GuideLayer.door,
                              size: 24,
                            ),
                            label: 'Show me how',
                            small: small,
                            onTap: guide.call,
                          ),
                        if (vis.isOpen('alerts'))
                          MenuLine(
                            icon: Icons.notifications_rounded,
                            label: 'Alerts',
                            small: small,
                            chosen: here == AppRoutes.notifications,
                            badge: context.select<NotificationProvider, int>(
                              (n) => n.unreadCount,
                            ),
                            onTap: () =>
                                _nav.go(route: AppRoutes.notifications),
                          ),
                        MenuLine(
                          icon: Icons.settings_rounded,
                          label: 'Settings',
                          small: small,
                          chosen: settings,
                          onTap: () =>
                              _nav.go(tab: FloatingNavTabKind.settings),
                        ),
                        _Person(
                          small: small,
                          user: user,
                          chosen: const {
                            AppRoutes.profile,
                            AppRoutes.userManagement,
                            AppRoutes.giveKey,
                            AppRoutes.staffPermissions,
                            AppRoutes.roles,
                            AppRoutes.roleEditor,
                            AppRoutes.companySwitcher,
                            AppRoutes.allFeatures,
                            AppRoutes.help,
                            AppRoutes.about,
                          }.contains(here),
                          hasPeople: vis.allowsId('userManagement'),
                          navigatorKey: widget.navigatorKey,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Under a question the menu is as dark as the page. A click on it
        // closes the question and does nothing else.
        if (_nav.cover?.barrierColor case final shade? when shade.a > 0)
          Positioned.fill(
            child: ExcludeSemantics(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.navigatorKey.currentState?.maybePop(),
                child: ColoredBox(color: shade),
              ),
            ),
          ),
      ],
    );
  }

  /// The name of a group, and its lines while it is open.
  Widget _groupOf(
    BuildContext context,
    DeskMenuGroup g, {
    required DeskMenuItem? current,
    required bool holdsPage,
  }) {
    final open = _open == g.id;
    return Column(
      key: open ? _unfolded : null,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _GroupName(
          g.title,
          open: open,
          // Folded, it is lit in the place of the line that is in it.
          chosen: holdsPage && !open,
          badge: open ? 0 : _badge(context, g.items),
          onTap: () => _fold(g.id),
        ),
        if (open)
          for (final item in g.items)
            KeyedSubtree(
              key: item.id == current?.id ? _lit : null,
              child: MenuLine(
                key: ValueKey('menu-${item.id}'),
                icon: item.icon,
                label: item.label,
                chosen: item.id == current?.id,
                badge: _badge(context, [item]),
                onTap: () => _go(item),
              ),
            ),
      ],
    );
  }

  /// How many products ran out or run low, on the line where they are.
  int _badge(BuildContext context, List<DeskMenuItem> items) =>
      items.any((i) => i.id == 'lowStock')
      ? context.select<ProductProvider, int>(
          (p) => p.outOfStockCount + p.lowStockCount,
        )
      : 0;

  Widget _newAndSearch(FeatureVisibility vis) {
    final things = DeskMenu.newThings(vis);
    final small = widget.small;
    final search = MenuButtonLine(
      icon: Icons.search_rounded,
      label: 'Search',
      hint: '${commandKey}K',
      small: small,
      onTap: widget.onSearch,
    );
    if (things.isEmpty) return search;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        MenuAnchor(
          controller: widget.newThings,
          style: MenuInk.foldOut(context),
          alignmentOffset: const Offset(6, 0),
          menuChildren: [
            const MenuTitle('Make something new'),
            for (final (item, key) in things)
              MenuItemButton(
                leadingIcon: Icon(item.icon, size: 20),
                trailingIcon: KeyHint(key),
                onPressed: () => _go(item),
                child: Text(item.label),
              ),
          ],
          builder: (context, menu, _) => MenuButtonLine(
            icon: Icons.add_rounded,
            label: 'New',
            hint: 'N',
            small: small,
            solid: true,
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
        search,
      ],
    );
  }
}

/// The colours of the menu: the dark ground the shop's sign is painted on.
abstract final class MenuInk {
  static Color ground(BuildContext context) => AppTheme.isDark(context)
      ? AppTheme.surface(context)
      : AppTheme.peacockDeep;
  static const Color words = Color(0xFFDCEBED);
  static const Color quiet = Color(0xFF9FC3CA);
  static Color line(BuildContext context) => Colors.white.withValues(alpha: .1);
  static const Color hover = Color(0x14FFFFFF);
  static const Color chosen = Color(0x29FFFFFF);

  static MenuStyle foldOut(BuildContext context) => MenuStyle(
    alignment: AlignmentDirectional.topEnd,
    backgroundColor: WidgetStatePropertyAll(AppTheme.card(context)),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    elevation: const WidgetStatePropertyAll(8),
    padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
    minimumSize: const WidgetStatePropertyAll(Size(220, 0)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        side: BorderSide(color: AppTheme.dividerC(context)),
      ),
    ),
  );
}

/// A name over a list that has folded out.
class MenuTitle extends StatelessWidget {
  const MenuTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
    child: Text(
      text,
      style: AppTheme.display(14, color: AppTheme.textPri(context)),
    ),
  );
}

/// The key that does the same as the line it stands on.
class KeyHint extends StatelessWidget {
  const KeyHint(this.keys, {super.key, this.color, this.ground});

  final String keys;
  final Color? color;
  final Color? ground;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: ground ?? AppTheme.well(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusXS),
      ),
      child: Text(
        keys,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: 12,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: color ?? AppTheme.textSec(context),
        ),
      ),
    ),
  );
}

/// The logo and the shop's name, and the button that makes the menu small.
class _Sign extends StatelessWidget {
  const _Sign({
    required this.small,
    required this.name,
    required this.many,
    required this.onSwitch,
    required this.onResize,
  });

  final bool small;
  final String name;
  final bool many;
  final VoidCallback onSwitch;
  final ValueChanged<bool>? onResize;

  @override
  Widget build(BuildContext context) {
    final resize = onResize == null
        ? null
        : IconButton(
            tooltip: small ? 'Show the names' : 'Make the menu small',
            visualDensity: VisualDensity.compact,
            color: MenuInk.quiet,
            iconSize: 20,
            onPressed: () => onResize!(!small),
            icon: Icon(small ? Icons.menu_rounded : Icons.menu_open_rounded),
          );
    const logo = BrandLogo(size: 32);
    if (small) {
      return Column(children: [logo, const SizedBox(height: 6), ?resize]);
    }
    final sign = Row(
      children: [
        logo,
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            name.isEmpty ? 'SmartShelfKart' : name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(15, height: 1.15, color: Colors.white),
          ),
        ),
        if (many)
          const Icon(Icons.expand_more_rounded, size: 18, color: MenuInk.quiet),
      ],
    );
    return Row(
      children: [
        Expanded(
          child: many
              ? Tooltip(
                  message: 'Switch company',
                  child: InkWell(
                    onTap: onSwitch,
                    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: sign,
                    ),
                  ),
                )
              : sign,
        ),
        ?resize,
      ],
    );
  }
}

/// New and Search: a button as wide as the menu, with its key.
class MenuButtonLine extends StatelessWidget {
  const MenuButtonLine({
    super.key,
    required this.icon,
    required this.label,
    required this.hint,
    required this.small,
    required this.onTap,
    this.solid = false,
  });

  final IconData icon;
  final String label;
  final String hint;
  final bool small;
  final bool solid;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = solid ? AppTheme.peacockDeep : MenuInk.words;
    return Tooltip(
      message: small ? '$label  ($hint)' : '',
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: solid ? const Color(0xFFEAF6F6) : MenuInk.hover,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: SizedBox(
              height: 38,
              child: small
                  ? Icon(icon, size: 20, color: ink)
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        children: [
                          Icon(icon, size: 20, color: ink),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                          ),
                          KeyHint(
                            hint,
                            color: ink,
                            ground: solid
                                ? const Color(0x1F063E4B)
                                : MenuInk.hover,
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

class _GroupName extends StatelessWidget {
  const _GroupName(
    this.title, {
    required this.open,
    required this.onTap,
    this.chosen = false,
    this.badge = 0,
  });

  final String title;
  final bool open;

  /// The page that is open is one of its lines, and they are folded away.
  final bool chosen;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = chosen ? Colors.white : MenuInk.quiet;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        button: true,
        expanded: open,
        selected: chosen,
        label: badge > 0 ? '$title, $badge' : title,
        excludeSemantics: true,
        child: Material(
          color: chosen ? MenuInk.chosen : Colors.transparent,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            hoverColor: MenuInk.hover,
            child: SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    if (badge > 0) ...[
                      Badge(
                        backgroundColor: AppTheme.dangerColor,
                        textColor: Colors.white,
                        label: Text(badge > 99 ? '99+' : '$badge'),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Icon(
                      open
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: ink,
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

/// Lets a list that goes on under its edge fade away there, so that it does not
/// look finished.
class _FadedEdges extends StatefulWidget {
  const _FadedEdges({required this.ground, required this.child});

  final Color ground;
  final Widget child;

  @override
  State<_FadedEdges> createState() => _FadedEdgesState();
}

class _FadedEdgesState extends State<_FadedEdges> {
  bool _above = false;
  bool _below = false;

  bool _measured(ScrollMetrics at) {
    final above = at.extentBefore > 2;
    final below = at.extentAfter > 2;
    if (above == _above && below == _below) return false;
    // The news comes while the menu is being laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _above = above;
        _below = below;
      });
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    Widget edge({required bool top, required bool shown}) => Positioned(
      left: 0,
      right: 0,
      top: top ? 0 : null,
      bottom: top ? null : 0,
      height: 36,
      child: IgnorePointer(
        child: AnimatedOpacity(
          key: ValueKey(top ? 'more-above' : 'more-below'),
          opacity: shown ? 1 : 0,
          duration: const Duration(milliseconds: 120),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: top ? Alignment.topCenter : Alignment.bottomCenter,
                end: top ? Alignment.bottomCenter : Alignment.topCenter,
                colors: [widget.ground, widget.ground.withValues(alpha: 0)],
              ),
            ),
          ),
        ),
      ),
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _measured(n.metrics),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) => _measured(n.metrics),
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Stack(
            children: [
              Positioned.fill(child: widget.child),
              edge(top: true, shown: _above),
              edge(top: false, shown: _below),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line of the menu; only its picture when the menu is small.
class MenuLine extends StatelessWidget {
  const MenuLine({
    super.key,
    this.icon,
    this.picture,
    required this.label,
    required this.onTap,
    this.small = false,
    this.chosen = false,
    this.badge = 0,
  });

  final IconData? icon;

  /// Instead of [icon].
  final Widget? picture;
  final String label;
  final bool small;
  final bool chosen;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = chosen ? Colors.white : MenuInk.words;
    final drawn = picture ?? Icon(icon, size: small ? 20 : 18, color: ink);
    final many = badge > 99 ? '99+' : '$badge';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Tooltip(
        message: small ? label : '',
        child: Semantics(
          button: true,
          selected: chosen,
          label: badge > 0 ? '$label, $badge' : label,
          excludeSemantics: true,
          child: Material(
            color: chosen ? MenuInk.chosen : Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              hoverColor: MenuInk.hover,
              child: SizedBox(
                height: small ? 42 : 34,
                child: small
                    ? Center(
                        child: Badge(
                          isLabelVisible: badge > 0,
                          backgroundColor: AppTheme.dangerColor,
                          textColor: Colors.white,
                          label: Text(many),
                          child: drawn,
                        ),
                      )
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          children: [
                            SizedBox(width: 24, child: Center(child: drawn)),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: chosen
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: ink,
                                ),
                              ),
                            ),
                            if (badge > 0)
                              Badge(
                                backgroundColor: AppTheme.dangerColor,
                                textColor: Colors.white,
                                label: Text(many),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A group in the small menu: a picture whose lines fold out beside it.
class _FoldOut extends StatelessWidget {
  const _FoldOut({
    required this.group,
    required this.current,
    required this.badge,
    required this.onGo,
  });

  final DeskMenuGroup group;
  final DeskMenuItem? current;
  final int badge;
  final ValueChanged<DeskMenuItem> onGo;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    style: MenuInk.foldOut(context),
    alignmentOffset: const Offset(6, 0),
    menuChildren: [
      MenuTitle(group.title),
      for (final item in group.items)
        MenuItemButton(
          leadingIcon: Icon(item.icon, size: 20),
          style: item.id == current?.id
              ? ButtonStyle(
                  backgroundColor: WidgetStatePropertyAll(
                    AppTheme.primaryTint(context),
                  ),
                )
              : null,
          onPressed: () => onGo(item),
          child: Text(item.label),
        ),
    ],
    builder: (context, menu, _) => MenuLine(
      icon: group.icon,
      label: group.title,
      small: true,
      chosen: group.items.any((i) => i.id == current?.id),
      badge: badge,
      onTap: () => menu.isOpen ? menu.close() : menu.open(),
    ),
  );
}

/// Who is signed in, and what belongs to them.
class _Person extends StatelessWidget {
  const _Person({
    required this.small,
    required this.user,
    required this.chosen,
    required this.hasPeople,
    required this.navigatorKey,
  });

  final bool small;
  final UserModel? user;
  final bool chosen;

  /// They say who works here.
  final bool hasPeople;
  final GlobalKey<NavigatorState> navigatorKey;

  Future<void> _logOut(BuildContext context) async {
    final pages = navigatorKey.currentContext;
    if (pages == null) return;
    final auth = context.read<AuthProvider>();
    if (!await confirmSignOut(pages)) return;
    await auth.logout();
    navigatorKey.currentState?.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final name = user?.name.trim() ?? '';
    final dark = AppTheme.isDark(context);
    final face = CircleAvatar(
      radius: 12,
      backgroundColor: AppTheme.peacockLit,
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        textScaler: TextScaler.noScaling,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
    final nav = DeskNav.instance;
    return MenuAnchor(
      style: MenuInk.foldOut(context),
      alignmentOffset: const Offset(6, 0),
      menuChildren: [
        MenuItemButton(
          leadingIcon: const Icon(Icons.person_rounded, size: 20),
          onPressed: () => nav.go(route: AppRoutes.profile),
          child: const Text('Profile'),
        ),
        if (hasPeople)
          MenuItemButton(
            leadingIcon: const Icon(Icons.people_rounded, size: 20),
            onPressed: () => nav.go(route: AppRoutes.userManagement),
            child: const Text('People'),
          ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.storefront_rounded, size: 20),
          onPressed: () => nav.go(route: AppRoutes.companySwitcher),
          child: const Text('Your shops'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.apps_rounded, size: 20),
          onPressed: () => nav.go(route: AppRoutes.allFeatures),
          child: const Text('All features'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.help_rounded, size: 20),
          onPressed: () => nav.go(route: AppRoutes.help),
          child: const Text('Help and support'),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            size: 20,
          ),
          onPressed: () => context.read<ThemeProvider>().setThemeMode(
            dark ? ThemeMode.light : ThemeMode.dark,
          ),
          child: Text(dark ? 'Light mode' : 'Dark mode'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.logout_rounded, size: 20),
          onPressed: () => _logOut(context),
          child: const Text('Log out'),
        ),
      ],
      builder: (context, menu, _) => MenuLine(
        picture: face,
        label: name.isEmpty ? 'You' : name,
        small: small,
        chosen: chosen,
        onTap: () {
          HapticFeedback.selectionClick();
          menu.isOpen ? menu.close() : menu.open();
        },
      ),
    );
  }
}
