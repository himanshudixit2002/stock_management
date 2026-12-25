import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/customer_provider.dart';
import 'package:stock_management/providers/price_list_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/purchase_order_provider.dart';
import 'package:stock_management/providers/sales_order_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/vendor_provider.dart';
import 'package:stock_management/screens/billing/create_invoice_screen.dart';

import '../helpers/firebase_test_setup.dart';

class _FakeAuthProvider extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _FakeProductProvider extends ProductProvider {
  _FakeProductProvider(this.items);
  final List<ProductModel> items;

  @override
  List<ProductModel> get allProducts => items;

  @override
  List<ProductModel> get analyticsProducts => items;

  @override
  Future<List<ProductModel>> fullCatalog() async => items;
}

void main() {
  setUpAll(setupFirebaseForTests);

  final tea = ProductModel(
    id: 'p1',
    name: 'Assam Tea',
    categoryId: 'cat-1',
    quantity: 20,
    sellingPrice: 40,
    barcode: '890123456',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  Future<void> pumpInvoice(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider(create: (_) => BillingProvider()),
          ChangeNotifierProvider(create: (_) => CustomerProvider()),
          ChangeNotifierProvider(create: (_) => VendorProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => PriceListProvider()),
          ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
          ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
          ChangeNotifierProvider<ProductProvider>.value(
            value: _FakeProductProvider([tea]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CreateInvoiceScreen(
            start: NewBillStart(kind: InvoiceType.purchase),
          ),
          onGenerateRoute: (settings) {
            if (settings.name == AppRoutes.barcodeScanner) {
              final code = settings.arguments is BarcodeScannerArgs
                  ? '890123456'
                  : '';
              return MaterialPageRoute<String>(
                builder: (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.pop(ctx, code),
                    child: const Text('Return scan'),
                  ),
                ),
              );
            }
            return null;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> scanOnce(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Scan item'));
    await tester.tap(find.text('Scan item'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Return scan'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('Scan item sits beside Add item', (tester) async {
    await pumpInvoice(tester);
    expect(find.text('Add item'), findsOneWidget);
    expect(find.text('Scan item'), findsOneWidget);
  });

  testWidgets('scanning a matching SKU adds it as a line item', (tester) async {
    await pumpInvoice(tester);
    await scanOnce(tester);

    expect(find.text('Assam Tea'), findsOneWidget);
    expect(find.text('Added Assam Tea'), findsWidgets);
  });

  testWidgets('scanning an already-added SKU increments quantity', (
    tester,
  ) async {
    await pumpInvoice(tester);
    await scanOnce(tester);
    await scanOnce(tester);

    expect(find.text('Assam Tea'), findsOneWidget);
    expect(find.text('Assam Tea quantity updated to 2'), findsWidgets);
    final qtyFields = tester.widgetList<TextFormField>(
      find.byType(TextFormField),
    );
    expect(qtyFields.any((field) => field.controller?.text == '2'), isTrue);
  });

  testWidgets('scanning an unknown barcode shows Item not found', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(
            value: _FakeAuthProvider(),
          ),
          ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
          ChangeNotifierProvider(create: (_) => BillingProvider()),
          ChangeNotifierProvider(create: (_) => CustomerProvider()),
          ChangeNotifierProvider(create: (_) => VendorProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => PriceListProvider()),
          ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
          ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
          ChangeNotifierProvider<ProductProvider>.value(
            value: _FakeProductProvider([tea]),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CreateInvoiceScreen(
            start: NewBillStart(kind: InvoiceType.purchase),
          ),
          onGenerateRoute: (settings) {
            if (settings.name == AppRoutes.barcodeScanner) {
              return MaterialPageRoute<String>(
                builder: (ctx) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.pop(ctx, 'missing-sku'),
                    child: const Text('Return scan'),
                  ),
                ),
              );
            }
            return null;
          },
        ),
      ),
    );
    await tester.pump();
    await scanOnce(tester);

    expect(find.text('Item not found'), findsWidgets);
    expect(find.text('Assam Tea'), findsNothing);
  });
}
