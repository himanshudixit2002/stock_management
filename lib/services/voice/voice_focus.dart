import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'voice_piece.dart';

/// Good manners on somebody's phone.
///
/// Music goes down while Nova speaks and comes back after. During a call she
/// says nothing. When the headphones are pulled out, the phone is locked or
/// another app comes to the front she stops, so that the whole shop does not
/// hear what a customer owes. `VoiceFocus.kt` is the other end. A browser
/// settles the music and the calls by itself.
class VoiceFocus {
  VoiceFocus({MethodChannel channel = const MethodChannel(_name)})
    : _channel = channel;

  static const _name = 'smartshelf/voice_focus';
  final MethodChannel _channel;
  AppLifecycleListener? _leaving;

  static bool get _here =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get _onAPhone =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Nobody has the app in front of them, so nothing may be said or listened to.
  /// On a computer a window behind another one is still in use.
  static bool get isAway =>
      _onAPhone &&
      switch (WidgetsBinding.instance.lifecycleState) {
        null ||
        AppLifecycleState.resumed ||
        AppLifecycleState.inactive => false,
        _ => true,
      };

  /// Null when she may speak now, or why not. [onLost] is called when she has to
  /// stop.
  Future<VoiceQuiet?> hold(VoidCallback onLost) async {
    if (isAway) return VoiceQuiet.away;
    if (_onAPhone) _leaving ??= AppLifecycleListener(onHide: onLost);
    if (!_here) return null;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'lost') onLost();
    });
    try {
      final free = await _channel.invokeMethod<bool>('hold') ?? true;
      return free ? null : VoiceQuiet.call;
    } catch (_) {
      return null; // Without manners is better than without a voice.
    }
  }

  Future<void> letGo() async {
    _leaving?.dispose();
    _leaving = null;
    if (!_here) return;
    try {
      await _channel.invokeMethod<void>('letGo');
    } catch (_) {
      // There was nothing to let go of.
    }
  }
}
