import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../config/dev_emulators.dart';

/// Which device this is. The server counts by it how much AI one device has
/// used this month (`rag_backend/spending.py`), and nothing else.
///
/// Android has a name of its own for this app on this phone. It stays the same
/// when the app is removed and put on again, whoever signs in. A browser has
/// none, so one is made up and kept with the app's other settings.
///
/// An app that is being tried out (`flutter run`, or one that talks to the
/// emulators) calls itself [practice]. The server then answers with made-up
/// bills and recorded answers, and Google is not asked, so testing costs
/// nothing: `rag_backend/practice.py`. `--dart-define=REAL_AI=true` asks Google.
class DeviceId {
  const DeviceId._();

  static const _channel = MethodChannel('smartshelfkart/device');
  static const _key = 'device_id';

  /// The server knows this name: `DEVICE` in `rag_backend/practice.py`.
  static const practice = 'practice';

  /// Never in a release: [kDebugMode] is false there, whatever it is built with.
  static const _isTrial =
      (kDebugMode || DevEmulators.enabled) && !bool.fromEnvironment('REAL_AI');

  static Future<String>? _found;

  /// Never fails and never holds a question up for long. Empty when it cannot
  /// be told: the server then counts by who is signed in.
  static Future<String> get({@visibleForTesting bool trial = _isTrial}) async {
    if (trial) return practice;
    final id = await (_found ??= _find());
    // Perhaps it works the next time.
    if (id.isEmpty) _found = null;
    return id;
  }

  static Future<String> _find() async {
    try {
      return await _look().timeout(const Duration(seconds: 2));
    } catch (e) {
      debugPrint('Device id: ${e.runtimeType}');
      return '';
    }
  }

  static Future<String> _look() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final own = await _channel.invokeMethod<String>('id');
      if (own != null && own.length >= 8) return own;
    }
    final prefs = await SharedPreferences.getInstance();
    final kept = prefs.getString(_key);
    if (kept != null && kept.isNotEmpty) return kept;
    final made = const Uuid().v4();
    // One that is not kept would be a new device at every start.
    return await prefs.setString(_key, made) ? made : '';
  }

  @visibleForTesting
  static void forget() => _found = null;
}
