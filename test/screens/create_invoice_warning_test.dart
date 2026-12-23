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

class _Auth extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _Products extends ProductProvider {
  final items = [
    ProductModel(
      id: 'p1',
      name: 'Assam Tea',
      categoryId: 'c',
      quantity: 20,
      sellingPrice: 40,
      barcode: '890123456',
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    ),
  ];
  @override
  List<ProductModel> get allProducts => items;
  @override
  List<ProductModel> get analyticsProducts => items;
  @override
  Future<List<ProductModel>> fullCatalog() async => items;
}

/// Saves every document, with [warning] about the order beside it.
class _Billing extends BillingProvider {
  _Billing(this.warning);
  final String? warning;
  InvoiceModel? saved;

  @override
  String? get saveWarning => saved == null ? null : warning;
  @override
  Future<String?> getNextInvoiceNumber(
    String prefix, {
    InvoiceType type = InvoiceType.sales,
  }) async => 'DOC-0001';
  @override
  Future<String?> addInvoice(
    InvoiceModel incoming, {
    String userId = '',
    String userName = '',
    String defaultLocation = 'Main',
    bool autoCreateStandaloneSalesOrder = false,
    bool autoCreateStandalonePurchaseOrder = false,
  }) async {
    saved = incoming;
    return 'doc1';
  }
}

/// Opens the form from another screen, adds one line and saves it.
Future<_Billing> _save(
  WidgetTester tester,
  InvoiceType type,
  String? warning,
) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final billing = _Billing(warning);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
        ChangeNotifierProvider(create: (_) => BillingSettingsProvider()),
        ChangeNotifierProvider<BillingProvider>.value(value: billing),
        ChangeNotifierProvider(create: (_) => CustomerProvider()),
        ChangeNotifierProvider(create: (_) => VendorProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => PriceListProvider()),
        ChangeNotifierProvider(create: (_) => SalesOrderProvider()),
        ChangeNotifierProvider(create: (_) => PurchaseOrderProvider()),
        ChangeNotifierProvider<ProductProvider>(create: (_) => _Products()),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CreateInvoiceScreen(
                    initialType: type,
                    preselectedCustomerId: 'k1',
                    preselectedCustomerName: 'Neha Rao',
                    preselectedVendorId: 'v1',
                    preselectedVendorName: 'Tea Traders',
                  ),
                ),
              ),
              child: const Text('Open form'),
            ),
          ),
        ),
        onGenerateRoute: (settings) => settings.name == AppRoutes.barcodeScanner
            ? MaterialPageRoute<String>(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.pop(context, '890123456'),
                    child: const Text('Return scan'),
                  ),
                ),
              )
            : null,
      ),
    ),
  );
  await tester.tap(find.text('Open form'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Scan item'));
  await tester.tap(find.text('Scan item'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Return scan'));
  await tester.pumpAndSettle();
  // Let the "Added" message leave, so it cannot stand in for the warning.
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  await tester.tap(
    find.text(type == InvoiceType.purchase ? 'Create Bill' : 'Create Invoice'),
  );
  await tester.pump();
  // The tick plays, the form closes, and the person is back where they were.
  await tester.pump(const Duration(milliseconds: 1500));
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  return billing;
}

void main() {
  setUpAll(setupFirebaseForTests);

  for (final (type, order) in const [
    (InvoiceType.sales, 'sales order'),
    (InvoiceType.purchase, 'purchase order'),
  ]) {
    testWidgets('a saved ${type.name} document says its $order is missing', (
      tester,
    ) async {
      final warning = 'Saved, but the linked $order was not created.';
      final billing = await _save(tester, type, warning);
      expect(billing.saved?.invoiceType, type);
      expect(find.byType(CreateInvoiceScreen), findsNothing);
      expect(find.text('Open form').hitTestable(), findsOneWidget);
      expect(find.text(warning).hitTestable(), findsOneWidget);
      // A saved document is not a failure for the other billing screens.
      expect(billing.errorMessage, isNull);
      await tester.pumpAndSettle(const Duration(seconds: 10));
    });
  }

  testWidgets('nothing extra is shown when all of it was saved', (
    tester,
  ) async {
    final billing = await _save(tester, InvoiceType.sales, null);
    expect(billing.saved, isNotNull);
    expect(find.byType(CreateInvoiceScreen), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
