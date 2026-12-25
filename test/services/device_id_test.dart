import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/services/device_id.dart';

void main() {
  const channel = MethodChannel('smartshelfkart/device');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  void phoneSays(Future<Object?>? Function(MethodCall) reply) =>
      messenger.setMockMethodCallHandler(channel, reply);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DeviceId.forget();
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('an app that is being tried out never costs anything', () async {
    // Tests run as `flutter run` does.
    expect(await DeviceId.get(), DeviceId.practice);
    final server = File('rag_backend/practice.py').readAsStringSync();
    expect(server, contains('DEVICE = "${DeviceId.practice}"'));
  });

  test('an Android phone is known by its own name', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phoneSays((_) async => 'a1b2c3d4e5f60718');
    expect(await DeviceId.get(trial: false), 'a1b2c3d4e5f60718');
  });

  test('anywhere else one is made up once and kept', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    // Two questions at the same moment are still one device.
    final both = await Future.wait([
      DeviceId.get(trial: false),
      DeviceId.get(trial: false),
    ]);
    expect(both.toSet(), hasLength(1));
    // What the server takes for a name: see `_DEVICE` in spending.py.
    expect(both.first, matches(RegExp(r'^[A-Za-z0-9_-]{8,80}$')));

    DeviceId.forget();
    expect(
      await DeviceId.get(trial: false),
      both.first,
      reason: 'after a new start',
    );
  });

  test('a phone that has no name gets one that is kept', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phoneSays((_) async => null);
    final made = await DeviceId.get(trial: false);
    DeviceId.forget();
    expect(made, isNotEmpty);
    expect(await DeviceId.get(trial: false), made);
  });

  test('trouble is no error, and is tried again', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    phoneSays((_) async => throw PlatformException(code: 'no'));
    expect(await DeviceId.get(trial: false), '');
    phoneSays((_) async => 'a1b2c3d4e5f60718');
    expect(await DeviceId.get(trial: false), 'a1b2c3d4e5f60718');
  });
}
