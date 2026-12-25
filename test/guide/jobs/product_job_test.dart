import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/screens/products/add_edit_product_screen.dart';
import 'package:stock_management/widgets/guide/guide_layer.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../../screens/products/product_test_app.dart';
import 'newcomer.dart';

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
    await GuideLayer.ready();
  });

  final page = JobApp(
    pages: (route) => route.name == AppRoutes.addProduct
        ? const AddEditProductScreen()
        : null,
  );

  for (final size in const [phone, computer]) {
    testWidgets('a new product, ${size.width.round()} wide', (tester) async {
      final app = ProductTestApp(items: []);
      await app.pump(tester, const SizedBox(), app: page, size: size);
      final somebody = Newcomer(
        tester,
        'addProduct',
        does: {
          'What is it called?': Newcomer.types(tester, 'Parle-G 80g'),
          'What do you sell it for?': Newcomer.types(tester, '10'),
          'How many are there now?': Newcomer.types(tester, '24'),
        },
        watch: ({required isDone}) async =>
            expect(app.products.created, isDone ? hasLength(1) : isEmpty),
      );
      await somebody.follow();
      final (made, _) = app.products.created.single;
      expect(
        (made.name, made.sellingPrice, made.quantity),
        ('Parle-G 80g', 10, 24),
      );
      expect(somebody.said, hasLength(4));
      await somebody.close();
    });
  }
}
