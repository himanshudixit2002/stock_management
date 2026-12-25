import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../utils/parse_helpers.dart';
import 'key_service.dart';

/// The keys that opened the shop on this device before: number, shop and first
/// name, never the digits. A phone at the counter is used by several people, and
/// nobody should have to look for the link again.
class KeysOnDevice {
  const KeysOnDevice._();

  static const String storageKey = 'smartshelf_keys_v1';
  static const int _most = 8;

  /// The one used last comes first.
  static Future<List<KeyTag>> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final decoded = jsonDecode(prefs.getString(storageKey) ?? '[]');
      return [
        for (final entry in decoded as List)
          if (entry is Map && safeString(entry['number']).isNotEmpty)
            KeyTag(
              number: safeString(entry['number']),
              shop: safeString(entry['shop']),
              name: safeString(entry['name']),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> remember(KeyTag tag) async {
    final others = await load();
    await _save([
      tag,
      for (final other in others)
        if (other.number != tag.number) other,
    ]);
  }

  static Future<void> forget(String number) async => _save([
    for (final tag in await load())
      if (tag.number != number) tag,
  ]);

  static Future<void> _save(List<KeyTag> tags) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        storageKey,
        jsonEncode([
          for (final tag in tags.take(_most))
            {'number': tag.number, 'shop': tag.shop, 'name': tag.name},
        ]),
      );
    } catch (_) {
      // The link still opens the door.
    }
  }
}
