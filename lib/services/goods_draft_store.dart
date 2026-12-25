import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/goods_draft.dart';
import '../utils/json_timestamps.dart';
import '../utils/parse_helpers.dart';

/// Keeps deliveries that are being counted on this device, so that a customer, a
/// phone call or an empty battery costs nothing.
///
/// Keyed by shop and person, as the open bills of the counter are. There can be
/// more than one: the second van does not wait until the first is done.
class GoodsDraftStore {
  const GoodsDraftStore();

  /// Nobody counts more vans than this at once. The oldest go first.
  static const int most = 6;

  static String _key(String companyId, String userId) =>
      'goods_in_v1_${companyId}_$userId';

  /// The latest first.
  Future<List<GoodsDraft>> load(String companyId, String userId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Another tab of the browser may have written since.
      await prefs.reload();
      final raw = prefs.getString(_key(companyId, userId));
      if (raw == null) return const [];
      final list = documentFromJson(jsonDecode(raw));
      return [
        if (list is List)
          for (final draft in list)
            if (draft is Map) GoodsDraft.fromMap(safeMap(draft)),
      ];
    } catch (_) {
      // A list nobody can read must not keep the page from opening.
      return const [];
    }
  }

  /// Keeps [draft] as the latest one. An empty one is let go.
  Future<bool> keep(String companyId, String userId, GoodsDraft draft) async {
    final others = [
      for (final other in await load(companyId, userId))
        if (other.id != draft.id) other,
    ];
    return _save(companyId, userId, [if (!draft.isEmpty) draft, ...others]);
  }

  Future<bool> forget(String companyId, String userId, String draftId) async =>
      _save(companyId, userId, [
        for (final draft in await load(companyId, userId))
          if (draft.id != draftId) draft,
      ]);

  Future<bool> _save(
    String companyId,
    String userId,
    List<GoodsDraft> drafts,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final key = _key(companyId, userId);
      if (drafts.isEmpty) return await prefs.remove(key);
      return await prefs.setString(
        key,
        jsonEncode(
          documentToJson([for (final d in drafts.take(most)) d.toMap()]),
        ),
      );
    } catch (_) {
      return false;
    }
  }
}
