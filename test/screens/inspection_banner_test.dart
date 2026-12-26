import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/super_admin/inspection_banner.dart';
import 'package:stock_management/services/super_admin_service.dart';

/// Only what the banner touches: ending the session's inspection.
class _Auth implements AuthProvider {
  bool inspectionEnded = false;

  @override
  void endInspection() => inspectionEnded = true;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late FakeFirebaseFirestore db;
  late SuperAdminProvider superAdmin;
  late _Auth auth;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    await db.collection('superAdmins').doc('root').set({'level': 'full'});
    superAdmin = SuperAdminProvider(service: SuperAdminService(firestore: db));
    await superAdmin.resolveSuperAdmin('root');
    auth = _Auth();
    navigatorKey = GlobalKey<NavigatorState>();
  });

  /// The banner where the app puts it: in MaterialApp.builder, above the
  /// navigator, with a tenant screen pushed over Home.
  Future<void> pumpInspecting(WidgetTester tester, {bool work = false}) async {
    await superAdmin.enterCompany(
      CompanyModel.fromMap({'companyName': 'Acme'}, 'c1'),
      work: work,
    );
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SuperAdminProvider>.value(value: superAdmin),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) =>
              InspectionBanner(navigatorKey: navigatorKey, child: child!),
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    );
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Tenant screen')),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the way back ends the inspection and pops to the root', (
    tester,
  ) async {
    await pumpInspecting(tester);
    expect(find.text('Tenant screen'), findsOneWidget);

    await tester.tap(find.text('Back to super admin'));
    await tester.pumpAndSettle();

    // It used to look up a Navigator above itself, throw, and end nothing.
    expect(tester.takeException(), isNull);
    expect(superAdmin.isInspecting, isFalse);
    expect(auth.inspectionEnded, isTrue);
    final log = await db.collection('platformAuditLogs').get();
    expect(
      [for (final line in log.docs) line.data()['action']],
      ['inspect.enter', 'inspect.exit'],
    );
    expect(find.text('Tenant screen'), findsNothing);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('the banner stays in the accessibility tree under a page', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpInspecting(tester);

    expect(find.bySemanticsLabel(RegExp('Inside Acme')), findsOneWidget);
    expect(find.bySemanticsLabel('Back to super admin'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('looking and working cannot be mixed up', (tester) async {
    await pumpInspecting(tester);
    expect(find.text('Inside Acme'), findsOneWidget);
    expect(find.text('You can only look.'), findsOneWidget);
    Color? ground() => tester
        .widget<Material>(
          find
              .ancestor(
                of: find.text('Back to super admin'),
                matching: find.byType(Material),
              )
              .at(1),
        )
        .color;
    final calm = ground();

    superAdmin.leaveCompany();
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpInspecting(tester, work: true);
    expect(find.text('You work inside Acme'), findsOneWidget);
    expect(find.text('What you change is real.'), findsOneWidget);
    expect(find.text('You can only look.'), findsNothing);
    expect(ground(), isNot(calm));
  });
}
