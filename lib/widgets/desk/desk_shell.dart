import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/desk_menu.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../utils/desk.dart';
import '../keyboard_shortcuts_scope.dart';
import 'desk_menu_bar.dart';
import 'desk_nav.dart';
import 'marigold_key.dart';
import 'one_messenger.dart';
import 'record_pane.dart' show HandedOn;

/// Keeps the menu beside every page on a computer.
///
/// It stands around the app's navigator, in the `builder` of the `MaterialApp`.
/// Inside `HomeScreen`, where the menu used to be, every page that opened
/// covered it, and the way from the bills to the customers was back, down Home,
/// and a tile.
class DeskShell extends StatefulWidget {
  const DeskShell({super.key, required this.navigatorKey, required this.child});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<DeskShell> createState() => _DeskShellState();
}

class _DeskShellState extends State<DeskShell> {
  static const _smallKey = 'desk_menu_small';

  final _nav = DeskNav.instance;
  final _newThings = MenuController();

  /// Null until the person has chosen; then the window decides.
  bool? _small;
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    _nav.addListener(_changed);
    HardwareKeyboard.instance.addHandler(_onKey);
    SharedPreferences.getInstance().then((prefs) {
      final small = prefs.getBool(_smallKey);
      if (mounted && small != null) setState(() => _small = small);
    });
  }

  @override
  void dispose() {
    _nav.removeListener(_changed);
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _resize(bool small) {
    setState(() => _small = small);
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setBool(_smallKey, small),
    );
  }

  // -- Keys -----------------------------------------------------------------

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !_shown) return false;
    final key = event.logicalKey;
    final board = HardwareKeyboard.instance;
    final command = board.isControlPressed || board.isMetaPressed;

    // The counter has keys of its own, this one among them.
    final counter = _nav.page == AppRoutes.fastPos;
    if (command &&
        !counter &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      return MarigoldKey.press();
    }
    if (_nav.cover != null) return false;
    if (command && key == LogicalKeyboardKey.keyK) {
      _search();
      return true;
    }
    // Somebody who is typing gets the letters they type.
    if (command || board.isAltPressed || Desk.writingIn != null) return false;
    if (_newThings.isOpen) {
      if (_menuBar.currentState?.chooseNew(event.character) ?? false) {
        return true;
      }
      // Another letter or a figure was not meant for this list: a scanner types
      // whole codes.
      final letter = event.character ?? '';
      if (RegExp(r'^[a-zA-Z0-9]$').hasMatch(letter)) _newThings.close();
      return false;
    }
    if (counter) return false;
    switch (event.character) {
      case '/':
        _search();
        return true;
      case 'n' || 'N':
        _newThings.open();
        return true;
      case '?':
        final pages = widget.navigatorKey.currentContext;
        if (pages != null) showKeyboardShortcuts(pages);
        return true;
    }
    return false;
  }

  void _search() {
    if (_nav.page == AppRoutes.globalSearch) return;
    widget.navigatorKey.currentState?.pushNamed(AppRoutes.globalSearch);
  }

  final _menuBar = GlobalKey<DeskMenuBarState>();

  // -- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final window = media.size.width;
    _shown =
        _nav.inShop &&
        window >= Desk.menuFrom &&
        !DeskMenu.wholeWindow(_nav.page);
    _nav
      ..menuShown = _shown
      ..hasRoomForNova = _shown && window >= Desk.novaFrom;
    final nova = _nav.hasRoomForNova ? _nav.nova : null;
    final small =
        DeskMenu.smallMenu(_nav.page) ||
        (nova != null && window < Desk.wordsWithNovaFrom) ||
        (_small ?? window < Desk.wordsFrom);
    final menu = !_shown
        ? 0.0
        : small
        ? Desk.smallMenu
        : Desk.wideMenu;

    // For the names that show on hover and the lists that fold out: outside the
    // navigator there is nothing else to draw them on.
    return Overlay.wrap(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_shown)
            SizedBox(
              key: const ValueKey('desk-menu'),
              width: menu,
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                label: 'Menu',
                child: FocusTraversalGroup(
                  child: DeskMenuBar(
                    key: _menuBar,
                    small: small,
                    newThings: _newThings,
                    onSearch: _search,
                    // The counter decides for itself.
                    onResize: DeskMenu.smallMenu(_nav.page) ? null : _resize,
                    navigatorKey: widget.navigatorKey,
                  ),
                ),
              ),
            ),
          Expanded(
            // The pages keep this one place whether or not the menu shows.
            key: const ValueKey('desk-pages'),
            child: MediaQuery(
              // The bars of a tablet at the sides are beside the menu and Nova.
              data: media
                  .removePadding(removeLeft: _shown, removeRight: nova != null)
                  .copyWith(
                    size: Size(
                      window - menu - (nova == null ? 0 : Desk.nova),
                      media.size.height,
                    ),
                  ),
              child: DeskScope(
                menu: _shown,
                child: Semantics(container: true, child: widget.child),
              ),
            ),
          ),
          // Where there is no room for her for a while, she keeps the talk.
          if (_nav.nova case final kept?)
            SizedBox(
              key: const ValueKey('desk-nova'),
              width: nova == null ? 0 : Desk.nova,
              child: ClipRect(
                child: OverflowBox(
                  minWidth: Desk.nova,
                  maxWidth: Desk.nova,
                  alignment: Alignment.centerLeft,
                  child: Offstage(
                    offstage: nova == null,
                    child: TickerMode(
                      enabled: nova != null,
                      child: ExcludeFocus(
                        excluding: nova == null,
                        child: _NovaBeside(
                          key: ObjectKey(kept),
                          nova: kept,
                          height: media.size.height,
                          navigatorKey: widget.navigatorKey,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Nova in a column of her own. What she opens opens in the page beside her, and
/// the talk goes on.
class _NovaBeside extends StatelessWidget {
  const _NovaBeside({
    super.key,
    required this.nova,
    required this.height,
    required this.navigatorKey,
  });

  final NovaBeside nova;
  final double height;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: AppTheme.dividerStrongC(context))),
    ),
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Nova',
      child: MediaQuery(
        data: MediaQuery.of(context)
            .removePadding(removeLeft: true)
            .copyWith(size: Size(Desk.nova, height)),
        child: PaneScope(
          close: DeskNav.instance.hideNova,
          child: ClipRect(
            child: OneMessenger(
              // Beside the app's navigator this one would share its pictures that
              // fly from page to page, and take them along when she closes. Then no
              // page opened any more.
              child: HeroControllerScope.none(
                child: Navigator(
                  onGenerateInitialRoutes: (_, _) => [
                    PageRouteBuilder<void>(
                      pageBuilder: (context, _, _) => nova.chat(context),
                    ),
                  ],
                  onGenerateRoute: (settings) => HandedOn(
                    settings,
                    navigatorKey.currentState!,
                    waits: false,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
