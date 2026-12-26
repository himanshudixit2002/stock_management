import '../config/business_needs.dart';
import '../config/feature_access.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/settings_provider.dart';

/// The workspace's [BusinessNeeds], read from and written to the two settings
/// groups they are spread across.
///
/// Which features show, and the vendor and barcode switches, live in the
/// workspace settings; whether bills are made, and whether they carry tax,
/// live with the billing settings. An owner thinks of them as one list.
class WorkspaceNeeds {
  const WorkspaceNeeds(this.settings, this.billing);

  final SettingsProvider settings;
  final BillingSettingsProvider billing;

  /// The switches as the shop itself has set them. With what holds because of super admin
  /// the next change of any of them would save that as the wish of the shop.
  FeatureGateState get gates => FeatureGateState(
    billing: billing.billingEnabled,
    barcode: settings.barcodeEnabled,
    vendors: settings.vendorsChosen,
    pricing: settings.pricingEnabled,
    hiddenFeatures: settings.hiddenFeatures,
  );

  Set<String> get active => _activeIn(gates);

  Set<String> _activeIn(FeatureGateState gates) {
    final on = BusinessNeeds.activeIn(gates);
    // A shop can hide tax on its bills and still have the tax report showing.
    return billing.settings.enableTax ? on : (on..remove('gst'));
  }

  /// Switches one need on or off, along with whatever it relies on or whatever
  /// relies on it.
  ///
  /// Off and on again is always back where it started. That matters most for
  /// bills: a shop that switched them off for a minute must not go on to print
  /// them without GST.
  Future<bool> set(String id, bool on) {
    if (!on) return save(BusinessNeeds.without(active, id));
    final wanted = BusinessNeeds.withRequirements([id]);
    return save({...wanted, ..._activeIn(_withSwitchesFor(wanted))});
  }

  /// [gates] as they will be with the switches [needs] rely on turned on,
  /// which is what brings back the things those switches were hiding.
  FeatureGateState _withSwitchesFor(Set<String> needs) => FeatureGateState(
    billing: gates.billing || needs.contains('billing'),
    barcode: gates.barcode || needs.contains('barcode'),
    vendors: gates.vendors || needs.contains('suppliers'),
    pricing: gates.pricing,
    hiddenFeatures: {
      for (final feature in gates.hiddenFeatures)
        if (!needs.contains(BusinessNeeds.ofFeature(feature)?.id)) feature,
    },
  );

  /// Both halves start at once. One after the other, a shop with no internet
  /// had only the first: "Charge GST" showed the GST report and no GST.
  Future<bool> save(Set<String> needs) async {
    final saved = await Future.wait([
      settings.applyNeeds(needs, billingOn: billing.billingEnabled),
      billing.updateSwitches(
        billingEnabled: needs.contains('billing'),
        // With no bills there is no tax to switch, so leave the choice alone.
        enableTax: needs.contains('billing')
            ? needs.contains('gst')
            : billing.settings.enableTax,
      ),
    ]);
    return saved.every((ok) => ok);
  }

  String? get errorMessage => settings.errorMessage ?? billing.errorMessage;
}
