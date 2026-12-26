import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/desk_menu.dart';
import '../../config/feature_visibility.dart';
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
  Set<String> _open = {'sell', 'stock'};

  /// The page this last unfolded a group for, so that a group somebody folds by
  /// hand stays folded.
  String? _unfoldedFor;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final open = prefs.getStringList(_openKey);
      if (mounted && open != null) setState(() => _open = open.toSet());
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _fold(String group) {
    setState(() => _open.remove(group) || _open.add(group));
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setStringList(_openKey, _open.toList()),
    );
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
      if (group != null) _open.add(group.id);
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
                  Expanded(
                    child: ScrollConfiguration(
                      behavior: ScrollConfiguration.of(
                        context,
                      ).copyWith(scrollbars: false),
                      child: ListView(
                        controller: _scroll,
                        padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                        children: [
                          MenuLine(
                            icon: Icons.home_rounded,
                            label: 'Home',
                            small: small,
                            chosen: home,
                            onTap: () => _nav.go(tab: FloatingNavTabKind.home),
                          ),
                          for (final g in groups)
                            if (small)
                              _FoldOut(
                                group: g,
                                current: current,
                                badge: _badge(context, g.items),
                                onGo: _go,
                              )
                            else ...[
                              _GroupName(
                                g.title,
                                open: _open.contains(g.id),
                                onTap: () => _fold(g.id),
                              ),
                              if (_open.contains(g.id))
                                for (final item in g.items)
                                  MenuLine(
                                    key: ValueKey('menu-${item.id}'),
                                    icon: item.icon,
                                    label: item.label,
                                    chosen: item.id == current?.id,
                                    badge: _badge(context, [item]),
                                    onTap: () => _go(item),
                                  ),
                            ],
                        ],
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
                        MenuLine(
                          icon: Icons.notifications_rounded,
                          label: 'Alerts',
                          small: small,
                          chosen: here == AppRoutes.notifications,
                          badge: context.select<NotificationProvider, int>(
                            (n) => n.unreadCount,
                          ),
                          onTap: () => _nav.go(route: AppRoutes.notifications),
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
                leadingIcon: Icon(item.icon, size: 19),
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
        borderRadius: BorderRadius.circular(14),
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
      style: AppTheme.display(
        14,
        weight: FontWeight.w700,
        color: AppTheme.textPri(context),
      ),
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
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        keys,
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: 11,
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
            iconSize: 19,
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
            style: AppTheme.display(
              15,
              weight: FontWeight.w700,
              height: 1.15,
              color: Colors.white,
            ),
          ),
        ),
        if (many)
          const Icon(Icons.unfold_more_rounded, size: 17, color: MenuInk.quiet),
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
                    borderRadius: BorderRadius.circular(10),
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
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 38,
              child: small
                  ? Icon(icon, size: 21, color: ink)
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
                                fontSize: 13.5,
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
  const _GroupName(this.title, {required this.open, required this.onTap});

  final String title;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Semantics(
      button: true,
      expanded: open,
      label: title,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: MenuInk.hover,
        child: SizedBox(
          height: 30,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: MenuInk.quiet,
                    ),
                  ),
                ),
                Icon(
                  open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 17,
                  color: MenuInk.quiet,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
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
    final drawn = picture ?? Icon(icon, size: small ? 21 : 18, color: ink);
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
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(9),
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
                                  fontSize: 13.5,
                                  fontWeight: chosen
                                      ? FontWeight.w700
                                      : FontWeight.w500,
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
          leadingIcon: Icon(item.icon, size: 19),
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
          fontWeight: FontWeight.w700,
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
          leadingIcon: const Icon(Icons.person_rounded, size: 19),
          onPressed: () => nav.go(route: AppRoutes.profile),
          child: const Text('Profile'),
        ),
        if (hasPeople)
          MenuItemButton(
            leadingIcon: const Icon(Icons.people_rounded, size: 19),
            onPressed: () => nav.go(route: AppRoutes.userManagement),
            child: const Text('People'),
          ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.storefront_rounded, size: 19),
          onPressed: () => nav.go(route: AppRoutes.companySwitcher),
          child: const Text('Your shops'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.apps_rounded, size: 19),
          onPressed: () => nav.go(route: AppRoutes.allFeatures),
          child: const Text('All features'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.help_rounded, size: 19),
          onPressed: () => nav.go(route: AppRoutes.help),
          child: const Text('Help & Support'),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
            size: 19,
          ),
          onPressed: () => context.read<ThemeProvider>().setThemeMode(
            dark ? ThemeMode.light : ThemeMode.dark,
          ),
          child: Text(dark ? 'Light mode' : 'Dark mode'),
        ),
        MenuItemButton(
          leadingIcon: const Icon(Icons.logout_rounded, size: 19),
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
