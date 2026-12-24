import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How big the words are, on top of what the phone itself is set to.
enum TextSize {
  normal('Normal', 1),
  big('Big', 1.15),
  bigger('Very big', 1.3);

  const TextSize(this.label, this.factor);
  final String label;
  final double factor;
}

class ThemeProvider extends ChangeNotifier {
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  TextSize _textSize = TextSize.normal;
  TextSize get textSize => _textSize;

  ThemeProvider() {
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString('themeMode') ?? 'system';
    _themeMode = switch (mode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final size = prefs.getString('textSize');
    _textSize =
        TextSize.values.where((s) => s.name == size).firstOrNull ??
        TextSize.normal;
    notifyListeners();
  }

  Future<void> setTextSize(TextSize size) async {
    if (size == _textSize) return;
    _textSize = size;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('textSize', size.name);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeMode', switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    });
  }
}
