import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/pos_cart.dart';
import '../utils/parse_helpers.dart';

/// The bills one person has on the go at one counter.
class PosDrafts {
  const PosDrafts({this.open, this.held = const []});

  final PosCart? open;
  final List<PosCart> held;
}

/// Keeps open and held bills on this device, so leaving the screen, a refresh
/// or a crash does not lose what has been rung up.
///
/// Keyed by workspace and person: two cashiers sharing a tablet do not see
/// each other's bills, and switching workspace does not carry one across.
class PosDraftStore {
  const PosDraftStore();

  static String _billsKey(String companyId, String userId) =>
      'pos_bills_v1_${companyId}_$userId';
  static String _locationKey(String companyId) => 'pos_location_v1_$companyId';
  static const _autoPrintKey = 'pos_auto_print_v1';

  Future<PosDrafts> load(String companyId, String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_billsKey(companyId, userId));
      if (raw == null) return const PosDrafts();
      final map = safeMap(jsonDecode(raw));
      final open = map['open'];
      return PosDrafts(
        open: open is Map ? PosCart.fromMap(safeMap(open)) : null,
        held: [
          if (map['held'] is List)
            for (final bill in map['held'] as List)
              if (bill is Map) PosCart.fromMap(safeMap(bill)),
        ],
      );
    } catch (_) {
      // Unreadable drafts must not keep the counter from opening.
      return const PosDrafts();
    }
  }

  /// Whether the bills are safely on the device. A failure is reported rather
  /// than thrown: the sale in hand matters more than the backup of it.
  Future<bool> save(String companyId, String userId, PosDrafts drafts) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _billsKey(companyId, userId);
      final open = drafts.open;
      if ((open == null || open.isEmpty) && drafts.held.isEmpty) {
        return await prefs.remove(key);
      }
      return await prefs.setString(
        key,
        jsonEncode({
          if (open != null && open.isNotEmpty) 'open': open.toMap(),
          'held': [for (final bill in drafts.held) bill.toMap()],
        }),
      );
    } catch (_) {
      return false;
    }
  }

  Future<String> loadLocation(String companyId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_locationKey(companyId)) ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> saveLocation(String companyId, String location) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_locationKey(companyId), location);
    } catch (_) {
      // The choice still holds until the screen closes.
    }
  }

  Future<bool> loadAutoPrint() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_autoPrintKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveAutoPrint(bool value) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoPrintKey, value);
    } catch (_) {
      // As above.
    }
  }
}
