import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/date_formats.dart';
import '../utils/shop_clock.dart';

/// Something customers asked for that the shop did not have.
class AskedItem {
  const AskedItem(this.words, this.times, this.last);

  /// As it was typed, half a word too: whoever reads it knows what was meant.
  final String words;
  final int times;
  final DateTime last;

  String get timesInWords => times == 1 ? 'once' : '$times times';
}

/// What customers asked for and nobody could sell them.
///
/// A shop hears it many times a day, and it is gone with the next customer. Kept
/// on the device where it was typed: the counter.
class AskedFor extends ChangeNotifier {
  AskedFor._();
  static final AskedFor instance = AskedFor._();

  /// Not asked for in so many days, it was not worth much.
  static const int _days = 30;
  static const int _most = 50;

  String _shop = '';
  List<AskedItem> _items = const [];

  /// The most wanted first.
  List<AskedItem> get items => _items;

  String get _key => 'asked_for_$_shop';

  static String _same(String words) =>
      words.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Reads the list of a shop. The same shop again costs nothing.
  Future<void> load(String companyId) async {
    if (companyId == _shop) return;
    _shop = companyId;
    _items = const [];
    if (companyId.isEmpty) return notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    if (companyId != _shop) return;
    final from = ShopClock.today.subtract(const Duration(days: _days));
    _items = _sorted([
      for (final text in prefs.getStringList(_key) ?? const <String>[])
        if (_read(text) case final item? when !item.last.isBefore(from)) item,
    ]);
    notifyListeners();
  }

  /// `3|2026-12-25|Maggi 4 pack`
  static AskedItem? _read(String text) {
    final parts = text.split('|');
    if (parts.length < 3) return null;
    final times = int.tryParse(parts[0]);
    final last = DateTime.tryParse(parts[1]);
    final words = parts.skip(2).join('|');
    return times == null || last == null || words.isEmpty
        ? null
        : AskedItem(words, times, last);
  }

  static List<AskedItem> _sorted(List<AskedItem> items) => items
    ..sort((a, b) {
      final more = b.times.compareTo(a.times);
      return more != 0 ? more : b.last.compareTo(a.last);
    });

  /// Writes [words] down, or that they were asked for once more.
  Future<void> add(String words) async {
    final text = words.trim();
    if (text.isEmpty || _shop.isEmpty) return;
    final before = _items.where((i) => _same(i.words) == _same(text));
    _items = _sorted([
      AskedItem(text, (before.firstOrNull?.times ?? 0) + 1, ShopClock.today),
      for (final i in _items)
        if (_same(i.words) != _same(text)) i,
    ]).take(_most).toList();
    await _save();
  }

  Future<void> forget(String words) async {
    _items = [
      for (final i in _items)
        if (_same(i.words) != _same(words)) i,
    ];
    await _save();
  }

  Future<void> _save() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, [
      for (final i in _items)
        '${i.times}|${AppDates.isoDay.format(i.last)}|${i.words}',
    ]);
  }

  @visibleForTesting
  void reset() {
    _shop = '';
    _items = const [];
  }
}
