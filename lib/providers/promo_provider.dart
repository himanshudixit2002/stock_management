import 'package:flutter/foundation.dart';

import '../models/promo_config_model.dart';
import '../services/platform_log.dart';
import '../services/promo_service.dart';

/// The founding-member offer, for the signed-out screens and the console.
///
/// Deliberately failure-tolerant everywhere: [config] simply stays null when
/// the read fails, and the banner renders nothing. A promotion must never be
/// able to block a signup.
class PromoProvider extends ChangeNotifier {
  PromoProvider({PromoService? service}) : _service = service ?? PromoService();

  final PromoService _service;

  PromoConfig? _config;
  bool _loaded = false;
  bool _loading = false;
  bool _failed = false;

  /// The current offer, or null when there is none or it could not be read.
  PromoConfig? get config => _config;

  /// True once a load has completed, successfully or not.
  bool get loaded => _loaded;

  /// The last load did not work, so [config] says nothing about what is offered.
  bool get failed => _failed;

  /// The offer to actually show: null unless one is configured *and* enabled.
  PromoConfig? get visibleConfig {
    final c = _config;
    return (c != null && c.enabled) ? c : null;
  }

  /// Loads the offer once. Safe to call from every screen that shows a banner.
  Future<void> load({bool force = false}) async {
    if (_loading || (_loaded && !force)) return;
    _loading = true;
    try {
      _config = await _service.fetch();
      _failed = false;
    } catch (_) {
      _failed = true;
    } finally {
      _loading = false;
      _loaded = true;
      notifyListeners();
    }
  }

  /// Writes what is another in the offer than [before]. Platform admin only — the
  /// rules enforce it. Throws when it did not work.
  Future<void> save(
    PromoConfig config, {
    required PromoConfig before,
    required PlatformActor actor,
  }) async {
    await _service.save(config, before: before, actor: actor);
    _config = config;
    _loaded = true;
    notifyListeners();
  }

  void reset() {
    _config = null;
    _loaded = false;
    notifyListeners();
  }
}
