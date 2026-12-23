import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/widgets/animated_list_item.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/deferred_screen_loader.dart';
import 'package:stock_management/widgets/stock_badge.dart';

ProductModel _lowStockProduct() => ProductModel(
  id: 'p1',
  name: 'Tape',
  categoryId: 'c1',
  quantity: 2,
  lowStockThreshold: 10,
  unit: 'pcs',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

void main() {
  testWidgets('StockBadge low-stock state does not schedule idle frames', (
    tester,
  ) async {
    final product = _lowStockProduct();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: StockBadge(product: product)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        '${product.formatQuantity(product.availableQuantity)}/${product.formatQuantity(product.quantity)}',
      ),
      findsOneWidget,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('AnimatedGradientBackground renders statically without frames', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AnimatedGradientBackground(
          colors: [Colors.white, Colors.blue],
          child: SizedBox(width: 100, height: 100),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('AnimatedListItem skips animation overhead past fold threshold', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedListItem(
            index: AnimatedListItem.maxAnimatedIndex + 1,
            child: Text('Deep item'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Deep item'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AnimatedListItem),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('DeferredLibraryLoader retries and renders after failure', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: DeferredLibraryLoader(
          loadLibrary: () async {
            attempts++;
            if (attempts == 1) throw Exception('chunk 404');
          },
          builder: (_) => const Text('Loaded'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Could not load this screen'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Loaded'), findsOneWidget);
  });
}
