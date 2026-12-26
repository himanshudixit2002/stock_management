import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/desk_menu.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';

FeatureVisibility _sees({
  bool everything = true,
  FeatureGateState gates = const FeatureGateState(billing: true),
}) => FeatureVisibility(
  permissions: {for (final p in AppPermissions.all) p.key: everything},
  gates: gates,
);

void main() {
  final inGroups = [for (final (_, _, _, ids) in DeskMenu.groupIds) ...ids];

  test('every feature has a place in the menu, and only one', () {
    final known = {...inGroups, ...DeskMenu.elsewhere};
    expect(
      [
        for (final e in FeatureMap.all)
          if (!known.contains(e.id)) e.id,
      ],
      isEmpty,
      reason: 'add it to DeskMenu.groupIds, or to elsewhere',
    );
    expect(inGroups.toSet().length, inGroups.length);
    expect(DeskMenu.elsewhere.intersection(inGroups.toSet()), isEmpty);
  });

  test('a feature is under the same name on every page', () {
    for (final (id, title, icon, ids) in DeskMenu.groupIds) {
      final category = FeatureCategory.values.byName(id);
      final meta = FeatureMap.categoryMeta[category]!;
      expect((meta.title, meta.icon), (title, icon));
      for (final feature in ids) {
        if (FeatureMap.getById(feature) case final entry?) {
          expect(entry.category, category, reason: feature);
        }
      }
    }
    for (final id in DeskMenu.elsewhere) {
      expect(FeatureMap.getById(id)!.category, FeatureCategory.more);
    }
  });

  test('every name in a group stands for something', () {
    const own = {'products', 'reports', 'suppliers'};
    for (final id in inGroups) {
      expect(own.contains(id) || FeatureMap.getById(id) != null, isTrue);
    }
  });

  test('somebody who may see nothing gets no groups', () {
    final groups = DeskMenu.groupsFor(_sees(everything: false));
    expect([
      for (final g in groups)
        for (final i in g.items)
          if (FeatureMap.getById(i.id)?.permissionKey != null) i.id,
    ], isEmpty);
    expect(DeskMenu.newThings(_sees(everything: false)), isEmpty);
  });

  test('what the shop does not use is not in it', () {
    final ids = [
      for (final g in DeskMenu.groupsFor(
        _sees(
          gates: const FeatureGateState(
            billing: false,
            vendors: false,
            hiddenFeatures: {'boms'},
          ),
        ),
      ))
        for (final i in g.items) i.id,
    ];
    expect(ids, isNot(contains('fastPos')));
    expect(ids, isNot(contains('suppliers')));
    expect(ids, isNot(contains('boms')));
    expect(ids, contains('stockIn'));
  });

  test('a page inside a feature lights up that feature', () {
    final all = [for (final g in DeskMenu.groupsFor(_sees())) ...g.items];
    String? at(String route) => DeskMenu.itemFor(route, all)?.id;
    expect(at(AppRoutes.invoiceDetail), 'invoices');
    expect(at(AppRoutes.createInvoice), 'invoices');
    expect(at(AppRoutes.customerDetail), 'customers');
    // Not "Reports", whose address theirs begin with.
    expect(at(AppRoutes.profitLoss), 'profitLoss');
    expect(at(AppRoutes.lowStock), 'lowStock');
    expect(at(AppRoutes.vendorDetail), 'suppliers');
    expect(at(AppRoutes.profile), isNull);
    expect(at('/nowhere'), isNull);
  });

  test('the letters for new things are all different', () {
    final keys = [for (final (_, key) in DeskMenu.newThings(_sees())) key];
    expect(keys.toSet().length, keys.length);
    expect(keys, contains('B'));
  });

  test('the camera, setup and sign-in have the whole window', () {
    for (final route in [
      AppRoutes.barcodeScanner,
      AppRoutes.setupGuide,
      AppRoutes.setupTalk,
      AppRoutes.login,
      AppRoutes.superAdmin,
      AppRoutes.shopScan,
    ]) {
      expect(DeskMenu.wholeWindow(route), isTrue, reason: route);
    }
    for (final route in [AppRoutes.settings, AppRoutes.fastPos, null]) {
      expect(DeskMenu.wholeWindow(route), isFalse, reason: '$route');
    }
    expect(DeskMenu.smallMenu(AppRoutes.fastPos), isTrue);
  });
}
