import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/promo_config_model.dart';
import 'package:stock_management/providers/plan_catalog_provider.dart';
import 'package:stock_management/providers/promo_provider.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/super_admin/super_admin_company_screen.dart';
import 'package:stock_management/services/plan_catalog_service.dart';
import 'package:stock_management/services/promo_service.dart';
import 'package:stock_management/services/super_admin_service.dart';

/// The longest name a company has in these tests. Real ones are typed by people.
const longCompanyName =
    'Shri Venkateshwara Provision Stores, General Merchants and Wholesale '
    'Suppliers of Household Goods';

/// A platform with a few companies, which writes down what it is asked to
/// change instead of changing anything.
class PretendPlatform extends SuperAdminService {
  PretendPlatform({List<CompanyModel>? companies})
    : _companies = companies ?? platformCompanies();

  List<CompanyModel> _companies;
  late final StreamController<List<CompanyModel>> _changes =
      StreamController<List<CompanyModel>>.broadcast();

  /// `suspended c1 (Suspended by platform admin)`, in the order it came.
  final List<String> asked = [];

  /// Companies whose counts cannot be read.
  Set<String> uncountable = {};

  /// Held back until a test completes it.
  Completer<void>? purge;

  @override
  Future<bool> isSuperAdmin(String uid) async => true;

  @override
  Stream<List<CompanyModel>> watchCompanies() async* {
    yield _companies;
    yield* _changes.stream;
  }

  @override
  Future<CompanyStats> companyStats(String companyId) async {
    if (uncountable.contains(companyId)) throw StateError('denied');
    return switch (companyId) {
      'c1' => const CompanyStats(
        users: 3,
        products: 248,
        invoices: 100,
        salesOrders: 12,
        purchaseOrders: 7,
      ),
      'c2' => const CompanyStats(
        users: 123456,
        products: 987654,
        invoices: 456789,
        salesOrders: 33333,
        purchaseOrders: 44444,
      ),
      'c3' => const CompanyStats(
        usersUnknown: true,
        products: 30,
        invoices: 51,
      ),
      _ => const CompanyStats(users: 1),
    };
  }

  @override
  Future<CompanyStats> expandedCompanyStats(String companyId) async =>
      const CompanyStats(
        users: 3,
        roles: 5,
        products: 248,
        categories: 12,
        invoices: 1234567,
        salesOrders: 12,
        purchaseOrders: 7,
        transactions: 2350,
        customers: 41,
        vendors: 9,
        batches: 0,
        returns: 2,
      );

  @override
  Future<Map<String, int>> moduleCounts(String companyId) async => {
    for (final feature in SuperAdminService.moduleCollections)
      feature.name: switch (feature.name) {
        'expenses' => 84,
        'quotations' => 6,
        'budgets' => 1,
        _ => 0,
      },
  };

  @override
  Stream<List<Map<String, dynamic>>> getAllUsersGlobal({int? limit}) =>
      Stream.value([
        {
          'id': 'u1',
          'name': 'Asha Kulkarni',
          'email': 'asha@gupta-store.test',
          'role': 'admin',
          'companyName': 'Gupta General Store',
          'companyId': 'c1',
        },
        {
          'id': 'u2',
          'name': 'Somebody With A Rather Long Display Name Indeed',
          'email': 'somebody.with.a.long.address@example-company.test',
          'role': 'admin',
          'companyName': longCompanyName,
          'companyId': 'c2',
          'companyMemberships': [
            {'companyId': 'c2'},
            {'companyId': 'c1'},
          ],
        },
        {
          'id': 'u3',
          'name': '',
          'email': 'nobody.in.any.company@example.test',
          'role': 'staff',
          'companyId': '',
        },
        {
          'id': 'u4',
          'name': 'Ravi Menon',
          'email': 'ravi@example.test',
          'role': 'staff',
          'companyId': 'gone',
          'companyName': 'Old Shop',
        },
      ]);

  @override
  Stream<List<Map<String, dynamic>>> watchPlatformAuditLogs({int limit = 200}) {
    final now = DateTime.now();
    Map<String, dynamic> log(
      String action,
      String company, {
      int daysAgo = 0,
    }) => {
      'id': 'log-$action-$daysAgo',
      'action': action,
      'targetName': company,
      'targetId': 'c1',
      'actorEmail': 'platform.administrator@example-company.test',
      'timestamp': Timestamp.fromDate(
        DateTime(now.year, now.month, now.day - daysAgo, 10, 4),
      ),
    };
    return Stream.value([
      log('plan.set', 'Gupta General Store'),
      log('inspect.enter', longCompanyName),
      log('status.suspended', 'Sai Medical & General', daysAgo: 1),
      log('company.purge', 'Old Shop', daysAgo: 9),
    ]);
  }

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyUsers(String companyId) =>
      Stream.value([
        {
          'id': 'u1',
          'name': 'Asha Kulkarni',
          'email': 'asha@gupta-store.test',
          'role': 'admin',
        },
        {'id': 'u9', 'name': 'Ravi Menon', 'email': '', 'role': 'staff'},
      ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyRoles(String companyId) =>
      Stream.value([
        {
          'id': 'cashier',
          'name': 'Cashier',
          'description': 'Sells and takes the money',
          'permissions': {'a': true, 'b': true, 'c': false},
          'isSystem': true,
        },
      ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyProducts(
    String companyId, {
    int? limit,
  }) => Stream.value([
    {
      'id': 'p1',
      'name': 'Toor Dal 1kg',
      'categoryName': 'Grocery',
      'quantity': 42,
      'unit': 'pcs',
      'updatedAt': _at(24),
    },
  ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyTransactions(
    String companyId, {
    int? limit,
  }) => Stream.value([
    {
      'id': 't1',
      'type': 'stock_in',
      'productName': 'Toor Dal 1kg',
      'quantity': 20,
      'location': 'Main Store',
      'userName': 'Asha Kulkarni',
      'date': _at(23),
    },
  ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyInvoices(
    String companyId, {
    int? limit,
  }) => Stream.value([
    {
      'id': 'i1',
      'invoiceNumber': 'INV-0051',
      'customerName': 'Cafe Aroma',
      'grandTotal': 125000.5,
      'status': 'partiallyPaid',
      'createdAt': _at(24),
    },
  ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanySalesOrders(
    String companyId, {
    int? limit,
  }) => Stream.value([
    {
      'id': 'abcdefghij',
      'customerName': 'Cafe Aroma',
      'totalAmount': 2708,
      'status': 'confirmed',
      'createdAt': _at(24),
    },
  ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyPurchaseOrders(
    String companyId, {
    int? limit,
  }) => Stream.value([
    {
      'id': 'klmnopqrst',
      'vendorName': 'Konkan Foods Wholesale',
      'totalAmount': 15117,
      'status': 'partial',
      'createdAt': _at(22),
    },
  ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyAuditLogs(
    String companyId, {
    int? limit,
  }) => Stream.value([
    {
      'id': 'a1',
      'action': 'product_updated',
      'entityType': 'product',
      'entityName': 'Toor Dal 1kg',
      'userName': 'Asha Kulkarni',
      'timestamp': _at(24),
    },
  ]);

  @override
  Stream<List<Map<String, dynamic>>> watchCompanyCollection(
    String companyId,
    String name, {
    int limit = 200,
  }) => Stream.value([
    {
      'id': 'e1',
      'name': 'Shop rent',
      'status': 'paid',
      'amount': 12000,
      'expenseDate': _at(1),
    },
  ]);

  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) async => {
    'barcodeEnabled': true,
    'lowStockThreshold': 10,
    'locations': ['Main Store', 'Godown'],
    'billing': {
      'currencySymbol': '₹',
      'billingEnabled': true,
      'defaultPaymentTermsDays': 30,
    },
  };

  @override
  Future<void> setStatus({
    required String companyId,
    required CompanyStatus status,
    String note = '',
    PlatformActor? actor,
    CompanyStatus? previous,
    String? companyName,
  }) async {
    asked.add('${status.name} $companyId ($note)');
    _companies = [
      for (final c in _companies)
        c.id == companyId ? c.copyWith(status: status, statusNote: note) : c,
    ];
    _changes.add(_companies);
  }

  @override
  Future<void> setPlan({
    required String companyId,
    required String planId,
    PlanStatus status = PlanStatus.active,
    DateTime? trialEndsAt,
    Map<String, int> limitOverrides = const {},
    String note = '',
    PlatformActor? actor,
    CompanyPlan? previous,
    String? companyName,
  }) async => asked.add('plan $planId $companyId $limitOverrides ($note)');

  @override
  Future<void> purgeCompany({
    required String companyId,
    void Function(String collection, int deleted)? onProgress,
    PlatformActor? actor,
    String? companyName,
  }) async {
    asked.add('purge $companyId');
    onProgress?.call('transactions', 1500);
    await purge?.future;
  }

  @override
  Future<void> logInspection({
    required PlatformActor? actor,
    required String companyId,
    required String companyName,
    required bool entering,
  }) async => asked.add('${entering ? 'enter' : 'exit'} $companyId');
}

Timestamp _at(int day) => Timestamp.fromDate(DateTime(2026, 12, day, 16, 30));

/// Three companies that are fine, one that is stopped and one that is deleted.
List<CompanyModel> platformCompanies() => [
  CompanyModel(
    id: 'c1',
    companyName: 'Gupta General Store',
    adminUid: 'u1',
    permanentJoinCode: '9CS662',
    createdAt: DateTime(2026, 12, 24, 22, 4),
    plan: CompanyPlan(
      planId: PlanCatalog.starterId,
      startedAt: DateTime(2026, 12, 24),
      trialEndsAt: DateTime(2036, 1, 12),
      limitOverrides: const {
        PlanLimitKeys.users: 5,
        PlanLimitKeys.invoices: -1,
      },
      note: 'Asked for two more people',
    ),
  ),
  CompanyModel(
    id: 'c2',
    companyName: longCompanyName,
    adminUid: 'u2',
    permanentJoinCode: '8WSH2S',
    createdAt: DateTime(2026, 11, 3, 9),
    plan: const CompanyPlan(
      planId: PlanCatalog.growthId,
      status: PlanStatus.pastDue,
    ),
  ),
  CompanyModel(
    id: 'c3',
    companyName: 'Rangoli Textiles',
    adminUid: 'missing-owner-0000000000000000',
    permanentJoinCode: '8WSH2S',
    createdAt: DateTime(2026, 10, 12, 9),
    plan: CompanyPlan(
      planId: PlanCatalog.proId,
      trialEndsAt: DateTime(2026, 11, 12),
    ),
  ),
  CompanyModel(
    id: 'c4',
    companyName: 'Sai Medical & General',
    adminUid: 'u4',
    createdAt: DateTime(2026, 9, 1, 9),
    status: CompanyStatus.suspended,
    statusNote: 'Suspended by platform admin',
    statusChangedAt: DateTime(2026, 12, 23, 10, 4),
  ),
  CompanyModel(
    id: 'c5',
    companyName: 'Old Shop',
    adminUid: 'u5',
    status: CompanyStatus.deleted,
    statusNote: 'Deleted by platform admin',
  ),
];

/// Publishes nothing, so the compiled plans stand — without touching Firestore.
class PretendCatalog extends PlanCatalogService {
  final List<String> asked = [];

  @override
  Stream<List<PlanDefinition>> watchPlans() => const Stream.empty();

  @override
  Future<void> savePlan(PlanDefinition plan) async =>
      asked.add('save ${plan.toMap()} as ${plan.id}');

  @override
  Future<void> deletePlan(String planId) async => asked.add('delete $planId');

  @override
  Future<bool> seedIfEmpty() async {
    asked.add('seed');
    return true;
  }
}

/// A live offer, without reaching Firestore.
///
/// PlansSection loads the promo on mount; left to the real service it would sit
/// on an uninitialised Firebase channel and the test would hang rather than
/// fail.
class PretendPromo extends PromoService {
  PromoConfig? saved;

  @override
  Future<PromoConfig?> fetch() async => const PromoConfig(
    enabled: true,
    headline: 'Founding member offer with a deliberately long headline',
    capCount: 1000,
    claimedCount: 250,
  );

  @override
  Future<void> save(PromoConfig config) async => saved = config;
}

/// A platform admin who sees [platform], with everything counted.
Future<SuperAdminProvider> platformAdmin(PretendPlatform platform) async {
  final provider = SuperAdminProvider(service: platform);
  await provider.resolveSuperAdmin('root');
  provider.startWatching();
  // Microtasks, not Future.delayed: testWidgets runs under a fake clock, so a
  // real timer here never fires and the test deadlocks instead of failing.
  for (var i = 0; i < 5; i++) {
    await Future<void>.microtask(() {});
  }
  await provider.loadAllStats();
  return provider;
}

/// The console around [home], as `app.dart` and the router put it there.
Widget consoleApp(
  SuperAdminProvider provider,
  Widget home, {
  bool night = false,
  double letters = 1,
  PretendCatalog? catalog,
  PretendPromo? promo,
}) => MultiProvider(
  providers: [
    ChangeNotifierProvider<SuperAdminProvider>.value(value: provider),
    ChangeNotifierProvider<PromoProvider>(
      create: (_) => PromoProvider(service: promo ?? PretendPromo()),
    ),
    ChangeNotifierProvider<PlanCatalogProvider>(
      create: (_) => PlanCatalogProvider(service: catalog ?? PretendCatalog()),
    ),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: night ? AppTheme.darkTheme : AppTheme.lightTheme,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(letters)),
      child: child!,
    ),
    home: home,
    onGenerateRoute: (settings) => settings.name == AppRoutes.superAdminCompany
        ? MaterialPageRoute<void>(
            builder: (_) => SuperAdminCompanyScreen(
              company: settings.arguments! as CompanyModel,
            ),
          )
        : null,
  ),
);

/// Gives the screen a size, until the test is over.
void screenOf(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}
