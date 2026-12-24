import '../config/business_needs.dart';
import '../config/feature_access.dart';
import '../config/feature_map.dart';
import '../config/feature_visibility.dart';
import '../config/home_actions.dart';
import '../config/home_tools.dart';
import 'shop_settings.dart';

/// What stands on Home: the shortcuts, and the tools under them.
///
/// Worked out by the rules Home itself goes by, for the pictures of it in
/// setup. They used to have rules of their own, and "This is your Home now"
/// showed buttons that nobody then found there.
class HomeLook {
  const HomeLook._(this.shortcuts, this.tools);

  final List<HomeAction> shortcuts;
  final List<FeatureEntry> tools;

  /// Home as it is on this device or, with [needs], as it will be for a shop
  /// that has those and nothing else.
  factory HomeLook.of(ShopSettings s, {Set<String>? needs}) {
    final vis = needs == null ? s.visibility : _with(needs, s.visibility);
    final shortcuts = s.home.visibleActions(vis);
    return HomeLook._(
      shortcuts,
      pickHomeTools(
        vis,
        mostUsed: s.home.mostUsedFeatures,
        alreadyShown: {for (final a in shortcuts) a.route},
        limit: 6,
      ),
    );
  }

  static FeatureVisibility _with(Set<String> needs, FeatureVisibility now) =>
      FeatureVisibility(
        permissions: now.permissions,
        plan: now.plan,
        tailored: true,
        gates: FeatureGateState(
          billing: needs.contains('billing'),
          barcode: needs.contains('barcode'),
          vendors: needs.contains('suppliers'),
          pricing: now.gates.pricing,
          hiddenFeatures: BusinessNeeds.hiddenFeaturesFor(needs),
        ),
      );

  /// The features with a shortcut on Home, for [WhereItIs].
  Set<String> get ids => {for (final a in shortcuts) a.featureId};
}
