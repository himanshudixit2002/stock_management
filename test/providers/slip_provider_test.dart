import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/name_slip.dart';
import 'package:stock_management/models/stock_hold_model.dart';
import 'package:stock_management/providers/slip_provider.dart';
import 'package:stock_management/services/slip_service.dart';

/// A shop that answers when [answer] is given.
class _FarShop extends SlipService {
  _FarShop() : super(companyId: 'c1', firestore: FakeFirebaseFirestore());

  final answer = Completer<void>();
  int asked = 0;

  @override
  Future<void> change(
    NameSlip slip, {
    DateTime? until,
    bool noDay = false,
    String? note,
    String? remindedBy,
  }) {
    asked++;
    return answer.future;
  }

  @override
  Future<String> asSlip(NameSlip slip) async {
    asked++;
    return 'new';
  }
}

void main() {
  final day = DateTime(2026, 12, 25);
  NameSlip slip({bool old = false}) => NameSlip.of([
    StockHoldModel(
      id: 'a',
      productId: 'saree',
      productName: 'Saree',
      quantity: 1,
      sourceType: old ? StockHoldSourceType.manual : StockHoldSourceType.slip,
      sourceId: old ? '' : 's1',
      createdAt: day,
      updatedAt: day,
    ),
  ]).single;

  late _FarShop shop;
  late SlipProvider slips;
  setUp(() {
    shop = _FarShop();
    slips = SlipProvider(serviceFor: (_) => shop)..bind('c1');
  });

  // Firestore answers a write when the shop has it. Without internet that is hours
  // later, and the new day stands on the tag already.
  testWidgets('a new day without internet is no mistake', (tester) async {
    bool? ok;
    unawaited(slips.change(slip(), until: day).then((v) => ok = v));
    await tester.pump(const Duration(seconds: 2));
    expect(ok, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(ok, isTrue);
    expect((slips.isBusy, slips.errorMessage), (false, null));
  });

  test('a refusal is said', () async {
    shop.answer.completeError(Exception('permission-denied'));
    expect(await slips.change(slip(), until: day), isFalse);
    expect(slips.errorMessage, isNotEmpty);
  });

  test(
    'what was kept before there were slips needs the shop for its bill',
    () async {
      expect(await slips.asSlip(slip(old: true), isOnline: false), isNull);
      expect(slips.errorMessage, contains('needs the internet'));
      expect(shop.asked, 0);
      expect(await slips.asSlip(slip(old: true), isOnline: true), 'new');
      // A slip is one already.
      expect(await slips.asSlip(slip(), isOnline: false), 's1');
    },
  );
}
