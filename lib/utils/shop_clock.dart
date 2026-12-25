import 'dart:async';

import 'package:flutter/widgets.dart';

/// Tells the pages about today that another hour, or another day, has begun.
///
/// A counter computer is never closed. In the morning Home still said "Sold
/// today" over yesterday's sale, because nothing had changed that would have
/// built the page again.
class ShopClock extends ChangeNotifier with WidgetsBindingObserver {
  ShopClock._();
  static final ShopClock instance = ShopClock._();

  static DateTime Function()? _pretend;

  /// Now, for every page that says "today".
  static DateTime now() => (_pretend ?? DateTime.now)();

  /// The day of [at], without its time.
  static DateTime dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

  static DateTime get today => dayOf(now());

  Timer? _timer;
  DateTime? _told;

  static DateTime _hourOf(DateTime at) =>
      DateTime(at.year, at.month, at.day, at.hour);

  @override
  void addListener(VoidCallback listener) {
    if (!hasListeners) {
      WidgetsBinding.instance.addObserver(this);
      _told = _hourOf(now());
      _wait();
    }
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (hasListeners) return;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
  }

  void _wait() {
    _timer?.cancel();
    final at = now();
    final next = DateTime(at.year, at.month, at.day, at.hour + 1);
    _timer = Timer(next.difference(at) + const Duration(seconds: 1), () {
      look();
      _wait();
    });
  }

  /// Looks at the time, and tells everybody when the hour is another one.
  void look() {
    final hour = _hourOf(now());
    if (hour == _told) return;
    _told = hour;
    notifyListeners();
  }

  /// A phone sleeps through the timer, and a closed laptop too.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) look();
  }

  @visibleForTesting
  static void pretend(DateTime Function()? time) => _pretend = time;
}
