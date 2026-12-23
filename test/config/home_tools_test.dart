import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/home_actions.dart';
import 'package:stock_management/config/home_tools.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/services/feature_usage.dart';

FeatureVisibility _vis({Set<String>? needs, Map<String, bool>? permissions}) =>
    FeatureVisibility(
      permissions: permissions ?? AppPermissions.allTrue(),
      gates: needs == null
          ? const FeatureGateState(billing: true)
          : FeatureGateState(
              billing: needs.contains('billing'),
              barcode: needs.contains('barcode'),
              vendors: needs.contains('suppliers'),
              hiddenFeatures: BusinessNeeds.hiddenFeaturesFor(needs),
            ),
      tailored: needs != null,
    );

List<String> _pick(
  FeatureVisibility vis, {
  List<String> mostUsed = const [],
  Set<String> alreadyShown = const {},
  int limit = 6,
}) => [
  for (final e in pickHomeTools(
    vis,
    mostUsed: mostUsed,
    alreadyShown: alreadyShown,
    limit: limit,
  ))
    e.id,
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await FeatureUsage.instance.load('');
  });

  group('tools on Home', () {
    test('are a handful even with every feature on', () {
      expect(_pick(_vis()), hasLength(6));
    });

    test('start with everyday ones when nothing is known', () {
      expect(_pick(_vis()).first, 'customers');
      expect(_pick(_vis()), isNot(contains('boms')));
    });

    test('lead with what the owner said the business does', () {
      expect(
        _pick(_vis(needs: {'billing', 'repairs', 'suppliers'})).first,
        'serviceJobs',
      );
    });

    test('follow what is really used', () {
      expect(_pick(_vis(), mostUsed: ['dashboard', 'damage']).take(2), [
        'dashboard',
        'damage',
      ]);
    });

    test('never show something hidden, forbidden or already a shortcut', () {
      expect(
        _pick(_vis(needs: {'billing'}), mostUsed: ['serviceJobs'], limit: 50),
        isNot(contains('serviceJobs')),
      );
      expect(_pick(_vis(permissions: AppPermissions.allFalse())), [
        // Needs no permission of its own.
        'barcodeScanner',
      ]);
      expect(
        _pick(_vis(), alreadyShown: {AppRoutes.customers}, limit: 50),
        isNot(contains('customers')),
      );
    });
  });

  group('shortcuts', () {
    test('follow the business until someone chooses their own', () async {
      final layout = HomeCustomizationProvider();
      await layout.setCompanyId('c1');
      final vis = _vis(needs: {'billing', 'orders', 'suppliers'});
      final ids = layout.visibleActions(vis).map((a) => a.id).toList();
      expect(ids.first, 'invoices');
      expect(ids, contains('salesOrders'));
      expect(ids.length, lessThanOrEqualTo(HomeActionsRegistry.maxActions));

      await layout.saveActions(['damage']);
      expect(layout.idsFor(vis), ['damage']);
      await layout.resetToDefaults();
      expect(layout.idsFor(vis).first, 'invoices');
    });

    test('stay as they were on a workspace that is not set up', () async {
      final layout = HomeCustomizationProvider();
      await layout.setCompanyId('c1');
      expect(layout.idsFor(_vis()), HomeActionsRegistry.defaultActionIds);
    });
  });

  group('usage', () {
    final usage = FeatureUsage.instance;

    test('ranks by opens, from the next start on', () async {
      await usage.load('c1');
      usage
        ..opened(AppRoutes.dashboard)
        ..opened(AppRoutes.customers)
        ..opened(AppRoutes.customers)
        ..opened('/not/a/feature')
        ..opened(null);
      // Tiles must not move while someone is using them.
      expect(usage.mostUsed, isEmpty);
      await Future<void>.delayed(Duration.zero);
      await usage.load('c1');
      expect(usage.mostUsed, ['customers', 'dashboard']);
    });

    test('is kept apart per workspace', () async {
      await usage.load('c1');
      usage.opened(AppRoutes.customers);
      await Future<void>.delayed(Duration.zero);
      await usage.load('c2');
      expect(usage.mostUsed, isEmpty);
    });

    test('survives a damaged or outdated record', () async {
      SharedPreferences.setMockInitialValues({
        'featureUsage_v1_c1': '{"customers": 2, "gone": 9, "dashboard": "x"}',
        'featureUsage_v1_c2': 'not json',
      });
      await usage.load('c1');
      expect(usage.mostUsed, ['customers']);
      await usage.load('c2');
      expect(usage.mostUsed, isEmpty);
    });

    test('lets old habits fade', () async {
      await usage.load('c1');
      for (var i = 0; i < 290; i++) {
        usage.opened(AppRoutes.dashboard);
      }
      for (var i = 0; i < 180; i++) {
        usage.opened(AppRoutes.customers);
      }
      await Future<void>.delayed(Duration.zero);
      await usage.load('c1');
      expect(usage.mostUsed.first, 'customers');
    });
  });
}
