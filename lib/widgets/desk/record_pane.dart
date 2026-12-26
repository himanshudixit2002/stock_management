import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/theme.dart';
import '../../services/last_opened.dart';
import '../../utils/desk.dart';
import 'desk_nav.dart';
import 'one_messenger.dart';

/// Opens the page of a record: beside the list where there is room for both,
/// over it where there is not.
///
/// [id] is what the list calls the record, so that it can mark the open one with
/// [isOpenBeside] and the arrow keys know where they are.
///
/// The list keeps the bigger half. With [listWidth] it is only that wide, for a
/// short list of names beside long pages, as in Settings. There the page also
/// [stays]: it has no cross, since the list alone would be half a page.
void openRecord(
  BuildContext context,
  String route, {
  Object? arguments,
  required String id,
  double? listWidth,
  bool stays = false,
}) {
  final host = context.findAncestorStateOfType<RecordPaneHostState>();
  if (host != null && host.hasRoom && !host.widget.wholePage(route)) {
    host.show(route, arguments, id, listWidth: listWidth, stays: stays);
  } else if (host != null && host._isOffered) {
    // Nobody asked for it, so nobody is taken away from their list.
    return;
  } else {
    Navigator.of(context).pushNamed(route, arguments: arguments);
  }
}

/// Whether the record called [id] is open beside this list.
bool isOpenBeside(BuildContext context, String id) =>
    context.dependOnInheritedWidgetOfExactType<_OpenRecord>()?.id == id;

class _OpenRecord extends InheritedWidget {
  const _OpenRecord({required this.id, required super.child});

  final String? id;

  @override
  bool updateShouldNotify(_OpenRecord old) => old.id != id;
}

/// Stands around every page and gives it a second half when a record is opened
/// with [openRecord].
///
/// The record gets a navigator of its own. What it opens (its bills, its form)
/// stays in the pane, with an arrow back, and the list never moves. A page that
/// needs the whole width is handed on to the app's navigator, see [wholePage].
class RecordPaneHost extends StatefulWidget {
  const RecordPaneHost({
    super.key,
    required this.child,
    required this.routeFor,
    required this.wholePage,
  });

  final Widget child;

  /// Makes a page from its address, as the app's own navigator does.
  final Route<dynamic>? Function(RouteSettings settings) routeFor;

  /// Whether the page at this address is too wide for a pane.
  final bool Function(String? route) wholePage;

  @override
  State<RecordPaneHost> createState() => RecordPaneHostState();
}

class RecordPaneHostState extends State<RecordPaneHost> implements OpenPane {
  /// Of the open record. Another record gets another one, or it would take over
  /// the pages of the last.
  GlobalKey<NavigatorState> _pane = GlobalKey<NavigatorState>();
  final _listFocus = FocusNode(debugLabel: 'list beside a record');

  (String route, Object? arguments, String id)? _open;

  /// The records of the list in its order, for the arrow keys. The list hands
  /// them over when it draws itself.
  List<(String id, VoidCallback open)> _order = const [];
  double _width = 0;

  bool get hasRoom => Desk.hasMenu(context) && _width >= Desk.paneFrom;

  /// The pages in the pane, without the empty one under them.
  late _PaneWatcher _watcher = _PaneWatcher(_emptied, _deeper);

  @override
  bool get takesBack =>
      mounted &&
      _open != null &&
      !_stays &&
      !_byItself &&
      Visibility.of(context);

  /// The open record was opened by nobody, see [offerFirst]. The way back leaves
  /// the page then, as it would without it.
  bool _byItself = false;

  /// Somebody works in the record that opened by itself: from now on it is theirs.
  /// The way back asks before what was typed in it is lost, as in any other.
  void _isTheirs() {
    if (_byItself) setState(() => _byItself = false);
  }

  /// Somebody opened a record here, or closed one. From then on they decide.
  bool _isTouched = false;
  bool _isOffered = false;
  bool _wasOffered = false;

  /// Opens the first record of a list on a big screen, so that the third of the
  /// window beside the list is used. [open] is what a click on it does.
  ///
  /// Once, and not again at the next bill that comes in. A record that opens
  /// somewhere else than beside its list took people away from it, each time they
  /// came back.
  void offerFirst(VoidCallback open) {
    if (_isTouched || _wasOffered || _open != null) return;
    if (_width < Desk.firstOpenFrom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _isTouched || _wasOffered || _open != null) return;
      if (!hasRoom || !Visibility.of(context)) return;
      _wasOffered = true;
      _isOffered = true;
      open();
      _isOffered = false;
    });
  }

  DateTime _openedAt = DateTime(0);

  @override
  void initState() {
    super.initState();
    DeskNav.instance.addPane(this);
  }

  @override
  void dispose() {
    DeskNav.instance.removePane(this);
    _listFocus.dispose();
    super.dispose();
  }

  void inOrder(List<(String, VoidCallback)> order) => _order = order;

  double? _listWidth;

  @override
  bool get stays => _open != null && _stays;
  bool _stays = false;

  Future<void> show(
    String route,
    Object? arguments,
    String id, {
    double? listWidth,
    bool stays = false,
  }) async {
    final byItself = _isOffered;
    if (!byItself) _isTouched = true;
    // A second click on the open one closes it. The second half of a double
    // click does not: whoever makes one wants to see the record.
    if (_open?.$3 == id) {
      final double = DateTime.now().difference(_openedAt).inMilliseconds < 600;
      // Nobody had opened it, so a click on it is not one to close it.
      if (_byItself) {
        setState(() => _byItself = false);
        _listFocus.requestFocus();
      } else if (!_stays && !double) {
        await closePane();
      }
      return;
    }
    if (!await closePane(keepOpen: true) || !mounted) return;
    setState(() {
      _pane = GlobalKey<NavigatorState>();
      _watcher = _PaneWatcher(_emptied, _deeper);
      _openedAt = DateTime.now();
      _open = (route, arguments, id);
      _listWidth = listWidth;
      _stays = stays;
      _byItself = byItself;
    });
    // The search field of the list keeps the keys when nobody asked for this.
    if (!byItself) _listFocus.requestFocus();
  }

  /// While this takes the pages of a pane away, that they are gone is no news.
  bool _closing = false;

  @override
  Future<bool> closePane({bool keepOpen = false}) async {
    final pane = _pane.currentState;
    if (_open == null || pane == null) return true;
    _closing = true;
    try {
      // Half typed: let that page ask, as it does for its own arrow back.
      while (true) {
        final top = _topOf(pane);
        if (top == null || top.isFirst) break;
        if (top.popDisposition != RoutePopDisposition.doNotPop) {
          pane.pop();
          continue;
        }
        if (!await DeskNav.askToLeave(pane, top)) return false;
        if (!mounted) return true;
      }
    } finally {
      _closing = false;
    }
    if (!keepOpen) {
      _isTouched = true;
      if (mounted) setState(() => _open = null);
    }
    return true;
  }

  Route<dynamic>? _topOf(NavigatorState navigator) {
    Route<dynamic>? top;
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  /// One page back in the pane, and with the first one it closes.
  Future<void> _back() async {
    if (_watcher.pages.length > 1) {
      await _pane.currentState?.maybePop();
    } else {
      await closePane();
    }
  }

  /// Up and down go through the list, Esc goes back.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _open == null) return KeyEventResult.ignored;
    if (Desk.writingIn != null) return KeyEventResult.ignored;
    // An open menu in the record has these keys for itself.
    if (_watcher.pages.lastOrNull is PopupRoute) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_stays && _watcher.pages.length < 2) return KeyEventResult.ignored;
      _back();
      return KeyEventResult.handled;
    }
    final by = key == LogicalKeyboardKey.arrowDown
        ? 1
        : key == LogicalKeyboardKey.arrowUp
        ? -1
        : 0;
    // Deeper in a record they are for what is on that page.
    if (by == 0 || _watcher.pages.length > 1) return KeyEventResult.ignored;
    final at = _order.indexWhere((r) => r.$1 == _open!.$3);
    if (at < 0) return KeyEventResult.ignored;
    final next = at + by;
    if (next >= 0 && next < _order.length) _order[next].$2();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _width = box.maxWidth;
      final open = _open;
      final beside = open != null && hasRoom;
      // A narrower window, or Nova, leaves no room for two. Then the record lies
      // over its list, with everything that was typed in it.
      final over = open != null && !beside && !_stays;
      final media = MediaQuery.of(context);
      final paneWidth = !beside
          ? _width
          : _listWidth == null
          ? Desk.paneWidth(_width)
          : _width - _listWidth!;
      final width = beside ? _width - paneWidth : _width;
      // Of a tab that is behind another one nobody wants to go back.
      final seen = Visibility.of(context);
      return PopScope(
        canPop: open == null || _stays || _byItself || !seen,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && takesBack) _back();
        },
        child: Focus(
          focusNode: _listFocus,
          canRequestFocus: open != null,
          skipTraversal: true,
          onKeyEvent: _onKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                key: const ValueKey('list'),
                left: 0,
                top: 0,
                bottom: 0,
                width: width,
                child: _Half(
                  hidden: over,
                  child: MediaQuery(
                    data: media.copyWith(size: Size(width, media.size.height)),
                    child: _OpenRecord(
                      id: beside ? open.$3 : null,
                      child: widget.child,
                    ),
                  ),
                ),
              ),
              if (open != null)
                Positioned(
                  key: const ValueKey('record'),
                  right: 0,
                  top: 0,
                  bottom: 0,
                  width: paneWidth,
                  child: _Half(
                    hidden: !beside && !over,
                    child: _besideIt(context, open, media, paneWidth),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _besideIt(
    BuildContext context,
    (String, Object?, String) open,
    MediaQueryData media,
    double width,
  ) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      border: Border(left: BorderSide(color: AppTheme.dividerStrongC(context))),
    ),
    child: MediaQuery(
      data: media.copyWith(size: Size(width, media.size.height)),
      child: PaneScope(
        close: _stays ? null : closePane,
        child: Listener(
          behavior: HitTestBehavior.deferToChild,
          onPointerDown: (_) => _isTheirs(),
          child: ClipRect(
            // Another record is another navigator: nothing of the last one stays.
            child: OneMessenger(
              key: ValueKey('${open.$1} ${open.$3}'),
              child: Navigator(
                key: _pane,
                observers: [_watcher],
                onGenerateInitialRoutes: (_, _) => [
                  // Something to go back to, so that a record which closes itself
                  // after being deleted finds a page under it.
                  PageRouteBuilder<void>(
                    pageBuilder: (context, _, _) =>
                        ColoredBox(color: AppTheme.bg(context)),
                  ),
                  _still(RouteSettings(name: open.$1, arguments: open.$2)),
                ],
                onGenerateRoute: _pageInPane,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// The first page does not slide in: with the arrow keys that would flicker.
  Route<dynamic> _still(RouteSettings settings) {
    final made = _byItself
        ? LastOpened.instance.unasked(() => widget.routeFor(settings))
        : widget.routeFor(settings);
    if (made is! PageRoute) return made ?? _nothing(settings);
    return PageRouteBuilder<dynamic>(
      settings: settings,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (context, animation, secondary) =>
          PaneFirstPage(child: made.buildPage(context, animation, secondary)),
    );
  }

  Route<dynamic> _nothing(RouteSettings settings) => PageRouteBuilder<dynamic>(
    settings: settings,
    pageBuilder: (_, _, _) => const SizedBox.shrink(),
  );

  Route<dynamic>? _pageInPane(RouteSettings settings) =>
      widget.wholePage(settings.name)
      ? HandedOn(settings, Navigator.of(context))
      : widget.routeFor(settings);

  /// Another page, a question or a menu opened in the record.
  void _deeper() {
    if (!_byItself) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _isTheirs();
    });
  }

  /// The record has closed itself.
  void _emptied() {
    if (_closing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pane = _pane.currentState;
      if (mounted && _open != null && pane != null && !pane.canPop()) {
        setState(() => _open = null);
      }
    });
  }
}

/// The list or the record. Hidden, it keeps what is in it.
class _Half extends StatelessWidget {
  const _Half({required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: hidden,
    child: TickerMode(
      enabled: !hidden,
      child: ExcludeFocus(excluding: hidden, child: child),
    ),
  );
}

class _PaneWatcher extends NavigatorObserver {
  _PaneWatcher(this.onEmpty, this.onDeeper);

  final VoidCallback onEmpty;
  final VoidCallback onDeeper;

  /// Without the empty one at the bottom.
  final List<Route<dynamic>> pages = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // The empty one is the first of a new navigator.
    if (previousRoute == null) {
      pages.clear();
    } else {
      pages.add(route);
      if (pages.length > 1) onDeeper();
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : pages.indexOf(oldRoute);
    if (at >= 0 && newRoute != null) pages[at] = newRoute;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _gone(route);

  void _gone(Route<dynamic> route) {
    pages.remove(route);
    if (pages.isEmpty) onEmpty();
  }
}

/// Opens its page in the app's own navigator, and brings the answer back to
/// whoever in the small one is waiting for it.
///
/// With [waits] false nobody waits: it is gone at once, as it lies over the page
/// that opened it and takes the clicks on that. Nova goes on talking.
class HandedOn extends PageRouteBuilder<dynamic> {
  HandedOn(RouteSettings settings, this._app, {this.waits = true})
    : super(
        settings: settings,
        opaque: false,
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      );

  final NavigatorState _app;
  final bool waits;

  @override
  TickerFuture didPush() {
    final pushed = super.didPush();
    unawaited(_open());
    return pushed;
  }

  Future<void> _open() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!isActive || settings.name == null) return;
    if (!waits) {
      navigator?.removeRoute(this);
      unawaited(
        _app.pushNamed<dynamic>(settings.name!, arguments: settings.arguments),
      );
      return;
    }
    final answer = await _app.pushNamed<dynamic>(
      settings.name!,
      arguments: settings.arguments,
    );
    if (isCurrent) {
      navigator?.pop(answer);
    } else if (isActive) {
      navigator?.removeRoute(this);
    }
  }
}
