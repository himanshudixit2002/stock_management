import 'package:flutter/widgets.dart';

/// Ctrl+Enter presses the marigold button.
///
/// There is one such button in view, for what comes next, so one pair of keys
/// can mean "save", "send" or "add" without a page knowing about it.
abstract final class MarigoldKey {
  static final List<MarigoldTarget> _shown = [];
  static int _ticks = 0;

  static void add(MarigoldTarget target) => _shown.add(target);
  static void remove(MarigoldTarget target) => _shown.remove(target);

  /// While the tick stands there that something was saved, its page is still open
  /// for a second and its button is not grey any more. A second press then made a
  /// second bill.
  static void tickShows() => _ticks++;
  static void tickGoes() => _ticks--;

  /// False when there is nothing to press.
  ///
  /// Only the button of the page that is being typed in counts. Beside a half
  /// made bill somebody may be asking Nova something, and a question over a
  /// record is not the record.
  static bool press() {
    if (_ticks > 0) return true;
    final typedIn = FocusManager.instance.primaryFocus?.context;
    final here = typedIn == null ? null : ModalRoute.of(typedIn);
    if (here == null) return false;
    final target = _shown
        .where((t) => identical(t.route, here) && t.canPress)
        .lastOrNull;
    if (target == null) return false;
    // What was typed last is in the field, but some fields hand it over only
    // when they are left.
    FocusManager.instance.primaryFocus?.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (target.canPress) target.press();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
    return true;
  }
}

abstract interface class MarigoldTarget {
  ModalRoute<dynamic>? get route;

  /// On the page in front, and not greyed out.
  bool get canPress;
  void press();
}
