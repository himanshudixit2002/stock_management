import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'config/dev_emulators.dart';
import 'config/firebase_app_options.dart';
import 'services/firestore_config.dart';
import 'app.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Suppress trackpad assertion on Flutter web — a known framework bug
  // where PointerEventConverter rejects PointerDeviceKind.trackpad.
  if (kIsWeb) {
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      if (msg.contains('PointerDeviceKind.trackpad')) return;
      originalOnError?.call(details);
    };
  }

  FlutterError.onError ??= FlutterError.presentError;
  final previousOnError = FlutterError.onError!;
  FlutterError.onError = (details) {
    if (kReleaseMode) {
      FlutterError.dumpErrorToConsole(details, forceReport: true);
      return;
    }
    previousOnError(details);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('Uncaught platform error: $error\n$stack');
    return true;
  };

  if (!kIsWeb) {
    try {
      await Firebase.initializeApp(
        options: DevEmulators.enabled
            ? DevEmulators.options
            : FlavoredFirebaseOptions.currentPlatform,
      );
      // Before anything can reach FirebaseFirestore.instance — settings are
      // read once, when the client is first started, and ignored after.
      FirestoreConfig.apply();
      if (DevEmulators.enabled) await DevEmulators.connect();
    } catch (e, stack) {
      debugPrint('Firebase init failed: $e\n$stack');
      // Never carry on in test mode: a phone may already have started with the
      // real project from its built-in settings file, and a "test" build would
      // then go on to talk to real shops' data.
      if (DevEmulators.enabled) rethrow;
      // Still launch the app — AuthWrapper will show an error/retry screen.
    }
  }

  runApp(const StockManagementApp());
}
