import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../floating_bottom_nav.dart' show FloatingNavTabKind;

/// A list with a record open beside it, which has to be asked before its page
/// is left: something may be half typed in there.
abstract interface class OpenPane {
  /// Closes it. False when the person chose to stay.
  Future<bool> closePane();

  /// Whether it is as much part of the page as the list is.
  bool get stays;

  /// Whether "back" is for it: it is open, and in view.
  bool get takesBack;
}

/// Knows which page is open, for the menu that stands beside the pages.
///
/// The menu is outside the app's `Navigator`, so it cannot ask `ModalRoute`.
/// This listens to the navigator instead.
class DeskNav extends ChangeNotifier {
  DeskNav._();

  static final DeskNav instance = DeskNav._();

  late final NavigatorObserver observer = _Watcher(this);

  final List<Route<dynamic>> _stack = [];
  final Set<OpenPane> _panes = {};

  /// Home, Products, Reports or Settings, while no page is open over them.
  FloatingNavTabKind _tab = FloatingNavTabKind.home;
  ValueChanged<FloatingNavTabKind>? _switchTab;
  Object? _shop;

  /// Whether somebody is signed in and has a shop open.
  bool get inShop => _shop != null;

  FloatingNavTabKind get tab => _tab;

  /// The address of the page on top. Null while that is one of the four tabs.
  /// A page without a name counts as part of the one below it.
  String? get page {
    for (final route in _stack.reversed) {
      if (route.isFirst) return null;
      final name = route.settings.name;
      if (route is PageRoute && name != null) return name;
    }
    return null;
  }

  /// The page on top, or what lies over it.
  Route<dynamic>? get top => _stack.lastOrNull;

  /// What lies over the page: a question, a list of choices.
  PopupRoute<dynamic>? get cover => switch (_stack.lastOrNull) {
    final PopupRoute<dynamic> route => route,
    _ => null,
  };

  /// Whether [route] was opened from the menu, straight over the four tabs.
  /// Then it needs no arrow back: the menu is right there.
  bool isFirstPage(Route<dynamic>? route) =>
      _stack.length > 1 && identical(_stack[1], route);

  void enterShop(
    Object shop,
    FloatingNavTabKind tab,
    ValueChanged<FloatingNavTabKind> switchTab,
  ) {
    _shop = shop;
    _tab = tab;
    _switchTab = switchTab;
    _tell();
  }

  /// [shop] is what [enterShop] was given, so that the old one, which goes after
  /// the new one has come, does not close it.
  void leaveShop(Object shop) {
    if (!identical(_shop, shop)) return;
    _shop = null;
    _nova = null;
    _switchTab = null;
    _tell();
  }

  void showsTab(FloatingNavTabKind tab) {
    if (_tab == tab) return;
    _tab = tab;
    _tell();
  }

  /// "Back" on one of the four tabs asks the pane and the tabs alike. With a record
  /// open it is for that, and the tab stays.
  bool get paneTakesBack => page == null && _panes.any((p) => p.takesBack);

  void addPane(OpenPane pane) => _panes.add(pane);
  void removePane(OpenPane pane) => _panes.remove(pane);

  /// What Nova was opened with. Null while she is not beside the page.
  NovaBeside? _nova;
  NovaBeside? get nova => _nova;

  /// Whether the window has room for her beside a page. Told by `DeskShell`.
  bool hasRoomForNova = false;

  /// Whether the menu stands beside the page. Told by `DeskShell`.
  bool menuShown = false;

  /// Opens Nova beside the page, where she stays while the pages change. A
  /// question or words from her voice begin a new talk; without them the open one
  /// goes on, and a second call closes her.
  void showNova(WidgetBuilder chat, {required bool fresh}) {
    final now = DateTime.now();
    if (_nova == null || fresh) {
      _nova = NovaBeside(chat);
      _novaSince = now;
    } else if (now.difference(_novaSince).inMilliseconds > 600) {
      _nova = null;
    }
    _tell();
  }

  DateTime _novaSince = DateTime(0);

  void hideNova() {
    if (_nova == null) return;
    _nova = null;
    _tell();
  }

  bool _leaving = false;

  /// Goes to [route], or to a tab, from wherever the person is. A page with
  /// something half typed asks first, as it does for the arrow back.
  Future<void> go({
    String? route,
    Object? arguments,
    FloatingNavTabKind? tab,
  }) async {
    final navigator = observer.navigator;
    if (navigator == null || _leaving) return;
    // The first click beside an open question only closes it, as everywhere.
    if (cover != null) {
      await navigator.maybePop();
      return;
    }
    // Here already. The second half of a double click ended on Home.
    if (route != null && route == page) return;
    _leaving = true;
    try {
      if (tab != null && page == null && tab == _tab) {
        // Here already.
        for (final pane in [..._panes]) {
          if (!pane.stays) await pane.closePane();
        }
        return;
      }
      if (!await _mayLeave(navigator)) return;
      if (tab != null) {
        navigator.popUntil((r) => r.isFirst);
        _switchTab?.call(tab);
      } else if (route != null) {
        unawaited(
          navigator.pushNamedAndRemoveUntil<void>(
            route,
            (r) => r.isFirst,
            arguments: arguments,
          ),
        );
      }
    } finally {
      _leaving = false;
    }
  }

  Future<bool> _mayLeave(NavigatorState navigator) async {
    for (final pane in [..._panes]) {
      if (!await pane.closePane()) return false;
    }
    // A list with a pane open closes that before it can be left itself. It knows
    // that the pane is gone only when it has been drawn again.
    if (_panes.isNotEmpty) await WidgetsBinding.instance.endOfFrame;
    while (true) {
      final asks = _stack
          .where(
            (r) =>
                !r.isFirst && r.popDisposition == RoutePopDisposition.doNotPop,
          )
          .lastOrNull;
      if (asks == null) return true;
      navigator.popUntil((r) => identical(r, asks));
      if (!await askToLeave(navigator, asks)) return false;
    }
  }

  /// Lets [route] ask its own question about leaving. True when it is gone.
  ///
  /// The question is the page's, and nothing says how it was answered but the
  /// page going, or being the top one again.
  static Future<bool> askToLeave(
    NavigatorState navigator,
    Route<dynamic> route,
  ) async {
    await navigator.maybePop();
    var quiet = 0;
    while (route.isActive && quiet < 4) {
      await Future<void>.delayed(const Duration(milliseconds: 90));
      // The question lies over the whole app, also when the page that asks is in
      // a pane and is still the top one there.
      final asking = instance.cover != null || !route.isCurrent;
      quiet = asking ? 0 : quiet + 1;
    }
    return !route.isActive;
  }

  bool _telling = false;

  /// Pages come and go in the middle of a build, where nothing may be rebuilt.
  void _tell() {
    if (_telling) return;
    _telling = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _telling = false;
      notifyListeners();
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }
}

/// One talk with Nova. Another one is another object, so its page begins anew.
class NovaBeside {
  NovaBeside(this.chat);

  final WidgetBuilder chat;
}

class _Watcher extends NavigatorObserver {
  _Watcher(this._nav);

  final DeskNav _nav;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // The first page of a navigator that has just been made.
    if (previousRoute == null) _nav._stack.clear();
    _nav
      .._stack.add(route)
      .._tell();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _nav._stack.indexOf(oldRoute);
    if (newRoute != null) {
      at < 0 ? _nav._stack.add(newRoute) : _nav._stack[at] = newRoute;
    } else if (at >= 0) {
      _nav._stack.removeAt(at);
    }
    _nav._tell();
  }

  void _gone(Route<dynamic> route) => _nav
    .._stack.remove(route)
    .._tell();
}
