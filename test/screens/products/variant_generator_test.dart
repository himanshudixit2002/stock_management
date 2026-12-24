import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/screens/products/variant_generator_screen.dart';

import '../../helpers/firebase_test_setup.dart';
import 'product_test_app.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  // The page tidied away a box that is only made for people who may add
  // products, and looked for the shop's settings to make it, too late.
  testWidgets('who may not add products can look and leave', (tester) async {
    final app = ProductTestApp(
      user: staffWithout({AppPermissions.addProducts}),
    );
    await app.pump(tester, const VariantGeneratorScreen());
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('the low stock limit starts where the shop wants', (
    tester,
  ) async {
    final app = ProductTestApp();
    await app.pump(tester, const VariantGeneratorScreen());
    await tester.pump();
    expect(find.text('10'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
}
