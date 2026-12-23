import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/feature_map.dart';

/// Remembers which features are opened on this device, so Home can put the
/// ones that matter here first without anybody arranging it.
///
/// Kept on the device and per workspace: a cashier's phone and the owner's
/// laptop should not end up with the same Home.
class FeatureUsage {
  FeatureUsage._();
  static final FeatureUsage instance = FeatureUsage._();

  /// Past this many opens every count is halved, so last year's habits fade.
  static const int _fadeAfter = 300;

  static final Map<String, String> _featureByRoute = {
    for (final e in FeatureMap.all)
      if (e.id != 'aiAssistant') e.route: e.id,
  };

  String _companyId = '';
  Map<String, int> _counts = {};
  List<String> _mostUsed = const [];

  /// Feature ids, most opened first, as they stood when the workspace was
  /// opened. Fixed until the next start: tiles that swap places while someone
  /// is working are worse than tiles in a slightly older order.
  List<String> get mostUsed => _mostUsed;

  /// Whether [featureId] has ever been opened here, today included.
  bool hasOpened(String featureId) => (_counts[featureId] ?? 0) > 0;

  static String _key(String companyId) => 'featureUsage_v1_$companyId';

  Future<void> load(String companyId) async {
    _companyId = companyId;
    _counts = {};
    _mostUsed = const [];
    if (companyId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    if (companyId != _companyId) return;
    _counts = _decode(prefs.getString(_key(companyId)));
    // Ties keep the order they were first opened in, so equal tiles stay put.
    final stored = _counts.keys.toList();
    final place = {for (final (i, id) in stored.indexed) id: i};
    _mostUsed = List.unmodifiable(
      stored..sort((a, b) {
        final byCount = _counts[b]!.compareTo(_counts[a]!);
        return byCount != 0 ? byCount : place[a]!.compareTo(place[b]!);
      }),
    );
  }

  static Map<String, int> _decode(String? raw) {
    if (raw == null) return {};
    try {
      final json = jsonDecode(raw);
      if (json is! Map) return {};
      return {
        for (final MapEntry(:key, :value) in json.entries)
          if (value is int && value > 0 && FeatureMap.getById('$key') != null)
            '$key': value,
      };
    } on FormatException {
      return {};
    }
  }

  /// Counts [route] being opened, if it is a feature.
  void opened(String? route) {
    final id = _featureByRoute[route];
    if (id == null || _companyId.isEmpty) return;
    _counts[id] = (_counts[id] ?? 0) + 1;
    if (_counts.values.fold(0, (a, b) => a + b) > _fadeAfter) {
      _counts = {
        for (final MapEntry(:key, :value) in _counts.entries)
          if (value > 1) key: value ~/ 2,
      };
    }
    unawaited(_save(_companyId, jsonEncode(_counts)));
  }

  static Future<void> _save(String companyId, String counts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(companyId), counts);
  }
}

/// Tells [FeatureUsage] about every screen opened, from one place.
class FeatureUsageObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      FeatureUsage.instance.opened(route.settings.name);
}
