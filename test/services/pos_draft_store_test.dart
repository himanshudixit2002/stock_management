import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/pos_cart.dart';
import 'package:stock_management/services/pos_draft_store.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    SharedPreferences.resetStatic();
  });

  test('a save the device refuses is reported, not thrown', () async {
    // Reads work and every write fails, as when browser storage is full.
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method.startsWith('getAll')) return <String, Object>{};
      throw PlatformException(code: 'storage-full');
    });

    const store = PosDraftStore();
    final held = PosDrafts(
      held: [PosCart(id: 'bill', createdAt: DateTime(2026))],
    );

    expect(await store.save('shop', 'cashier', held), isFalse);
    expect(await store.save('shop', 'cashier', const PosDrafts()), isFalse);
  });
}
