import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/home_actions.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/services/workspace_needs.dart';

import '../helpers/firebase_test_setup.dart';

/// Settings that keep what is saved in memory, by the provider's own rules.
class _Settings extends SettingsProvider {
  _Settings(Set<String> needs)
    : hidden = BusinessNeeds.hiddenFeaturesFor(needs),
      vendors = needs.contains('suppliers'),
      barcode = needs.contains('barcode');

  Set<String> hidden;
  bool vendors;
  bool barcode;

  @override
  Set<String> get hiddenFeatures => hidden;
  @override
  bool get vendorsEnabled => vendors;
  @override
  bool get vendorsChosen => vendors;
  @override
  bool get barcodeEnabled => barcode;

  @override
  Future<bool> applyNeeds(
    Set<String> needs, {
    required bool billingOn,
    bool fromScratch = false,
    WorkspaceSetupRecord? setup,
    List<String> locations = const [],
    List<String> sizes = const [],
    List<String> brands = const [],
    List<String> units = const [],
  }) async {
    hidden = BusinessNeeds.hiddenFeaturesFor(
      needs,
      current: FeatureGateState(
        billing: billingOn,
        barcode: barcode,
        vendors: vendors,
        hiddenFeatures: hidden,
      ),
    );
    bool gate(HomeActionFeatureGate g) =>
        BusinessNeeds.all.any((n) => n.gate == g && needs.contains(n.id));
    vendors = gate(HomeActionFeatureGate.vendors);
    barcode = gate(HomeActionFeatureGate.barcode);
    return true;
  }
}

class _Billing extends BillingSettingsProvider {
  _Billing({bool on = true, bool tax = true})
    : now = BillingSettings(billingEnabled: on, enableTax: tax);

  BillingSettings now;

  @override
  BillingSettings get settings => now;
  @override
  bool get billingEnabled => now.billingEnabled;

  @override
  Future<bool> updateSwitches({
    required bool billingEnabled,
    required bool enableTax,
  }) async {
    now = now.copyWith(billingEnabled: billingEnabled, enableTax: enableTax);
    return true;
  }
}

void main() {
  setUpAll(setupFirebaseForTests);

  const shop = {'billing', 'counter', 'gst', 'credit', 'suppliers', 'expiry'};

  test(
    'billing off and on again is back where it started, GST included',
    () async {
      final billing = _Billing();
      final needs = WorkspaceNeeds(_Settings(shop), billing);

      await needs.set('billing', false);
      expect(needs.active, {'suppliers', 'expiry'});
      expect(billing.now.billingEnabled, isFalse);

      await needs.set('billing', true);
      expect(needs.active, shop);
      // Otherwise the next bill prints without tax and nobody is told.
      expect(billing.now.enableTax, isTrue);
    },
  );

  test('something else can change while billing is off', () async {
    final needs = WorkspaceNeeds(_Settings(shop), _Billing());
    await needs.set('billing', false);
    await needs.set('repairs', true);
    await needs.set('expiry', false);
    expect(needs.active, {'suppliers', 'repairs'});
    await needs.set('billing', true);
    expect(needs.active, shop.difference({'expiry'}).union({'repairs'}));
  });

  test(
    'a need switched off by itself does not come back with billing',
    () async {
      final billing = _Billing();
      final needs = WorkspaceNeeds(_Settings(shop), billing);
      await needs.set('gst', false);
      expect(billing.now.enableTax, isFalse);
      await needs.set('billing', false);
      await needs.set('billing', true);
      expect(needs.active, shop.difference({'gst'}));
      expect(billing.now.enableTax, isFalse);
    },
  );

  test('switching on brings what it relies on', () async {
    final needs = WorkspaceNeeds(
      _Settings(const {'suppliers'}),
      _Billing(on: false),
    );
    await needs.set('till_shifts', true);
    expect(
      needs.active,
      containsAll(['till_shifts', 'counter', 'billing', 'suppliers']),
    );
  });

  test('every need can be switched off and on alone', () async {
    for (final need in BusinessNeeds.all) {
      final all = {for (final n in BusinessNeeds.all) n.id};
      final needs = WorkspaceNeeds(_Settings(all), _Billing());
      await needs.set(need.id, false);
      expect(needs.active, isNot(contains(need.id)), reason: need.id);
      await needs.set(need.id, true);
      expect(needs.active, contains(need.id), reason: need.id);
    }
  });

  test('tax hidden on bills reads as not charging GST', () {
    final needs = WorkspaceNeeds(_Settings(shop), _Billing(tax: false));
    expect(needs.active, isNot(contains('gst')));
  });
}
