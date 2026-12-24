import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether this device keeps the shop's money off the screen.
///
/// The counter faces customers. One tap on the eye turns the amounts on Home and
/// Reports into dots, and it stays that way until it is tapped again.
class HiddenAmounts extends ValueNotifier<bool> {
  HiddenAmounts._() : super(false) {
    _load();
  }

  static final HiddenAmounts instance = HiddenAmounts._();
  static const _key = 'hide_amounts';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      value = prefs.getBool(_key) ?? false;
    } catch (_) {
      // Shown, as if nobody had ever asked.
    }
  }

  Future<void> toggle() async {
    value = !value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, value);
    } catch (_) {
      // Still hidden for now; it is only not remembered.
    }
  }

  static const String dots = '•••••';
}
