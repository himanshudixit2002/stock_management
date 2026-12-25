import 'dart:async';

import '../models/billing_settings_model.dart';
import '../models/product_model.dart';
import '../models/workspace_setup_plan.dart';
import '../providers/auth_provider.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/category_provider.dart';
import '../providers/product_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/gst_helpers.dart';
import '../utils/signup_defaults.dart';
import '../utils/upi_payment_helper.dart';
import 'setup_talk.dart';
import 'shop_settings.dart';

/// One part of carrying out a setup, as the building screen shows it.
enum SetupStep {
  screens('Choosing your screens'),
  details('Adding your business details'),
  categories('Creating your categories'),
  products('Adding the products you named'),
  settings('Setting the rest you told me');

  const SetupStep(this.label);
  final String label;
}

/// Carries out a [WorkspaceSetupPlan] the owner has approved.
///
/// Every step can be run again safely: each one adds only what is missing, so
/// a retry after a dropped connection finishes the job instead of doubling it.
class WorkspaceSetupApplier {
  WorkspaceSetupApplier({
    required this.auth,
    required this.settings,
    required this.billing,
    required this.categories,
    required this.products,
    required this.isNewWorkspace,
    this.shop,
  });

  /// Reaches every other setting; see [WorkspaceSetupPlan.settings].
  final ShopSettings Function()? shop;

  final AuthProvider auth;
  final SettingsProvider settings;
  final BillingSettingsProvider billing;
  final CategoryProvider categories;
  final ProductProvider products;

  /// Nobody has used this workspace yet, so nothing in it is a choice to keep.
  final bool isNewWorkspace;

  /// Ids of categories made here. The provider's list follows a live query,
  /// which can lag behind the products that need them.
  final Map<String, String> _categoryIds = {};
  final Set<String> _addedProducts = {};

  static List<SetupStep> stepsFor(WorkspaceSetupPlan plan) => [
    SetupStep.screens,
    SetupStep.details,
    if (_categoryNames(plan).isNotEmpty) SetupStep.categories,
    if (plan.items.isNotEmpty) SetupStep.products,
    if (plan.settings.isNotEmpty) SetupStep.settings,
  ];

  /// A write made offline waits for a connection rather than failing, so
  /// without a limit the building screen would sit there forever.
  static const Duration stepTimeout = Duration(seconds: 25);

  /// Runs [step]; false if any part of it did not save.
  Future<bool> run(SetupStep step, WorkspaceSetupPlan plan) async {
    try {
      return await switch (step) {
        SetupStep.screens => _screens(plan),
        SetupStep.details => _details(plan),
        SetupStep.categories => _categories(plan),
        SetupStep.products => _products(plan),
        SetupStep.settings => _settings(plan),
      }.timeout(stepTimeout);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _screens(WorkspaceSetupPlan plan) => settings.applyNeeds(
    plan.needs,
    billingOn: billing.billingEnabled,
    fromScratch: isNewWorkspace,
    setup: WorkspaceSetupRecord(
      businessType: plan.preset.id,
      label: plan.label,
      source: plan.source.name,
    ),
    locations: plan.locations,
    sizes: plan.sizes,
    brands: plan.brands,
    units: plan.units,
  );

  Future<bool> _details(WorkspaceSetupPlan plan) async {
    final name = plan.details.businessName.trim();
    // Only a workspace still on its signup name. Renaming one people already
    // work in would leave every other member's copy of the name behind.
    final unnamed = auth.currentUser?.companyName == kDefaultSignupCompanyName;
    if (name.isNotEmpty && unnamed && !await auth.renameWorkspace(name)) {
      return false;
    }
    final next = billingFor(plan, billing.settings);
    return next == null || await billing.updateSettings(next);
  }

  /// [current] with what the plan knows, or null when nothing changes.
  ///
  /// The owner has just reviewed the details, so what they left filled in
  /// wins; anything blank leaves the saved value alone.
  static BillingSettings? billingFor(
    WorkspaceSetupPlan plan,
    BillingSettings current,
  ) {
    String keep(String next, String saved) =>
        next.trim().isEmpty ? saved : next.trim();
    final d = plan.details;
    final next = current.copyWith(
      billingEnabled: plan.needs.contains('billing'),
      enableTax: plan.needs.contains('gst'),
      defaultTaxRate: plan.taxRate ?? current.defaultTaxRate,
      businessName: keep(d.businessName, current.businessName),
      businessPhone: keep(d.phone, current.businessPhone),
      businessEmail: keep(d.email, current.businessEmail),
      businessAddress: keep(d.address, current.businessAddress),
      businessState: keep(d.state, current.businessState),
      // Looked at once more in the one place that saves them: a wrong one here
      // is printed on every bill, and sends a customer's money elsewhere.
      taxId: keep(
        GstHelpers.gstinProblem(d.gstin) == null ? d.gstin : '',
        current.taxId,
      ),
      upiId: keep(
        UpiPaymentHelper.isValidVpa(d.upiId) ? d.upiId : '',
        current.upiId,
      ),
    );
    final before = current.toMap();
    final changed = next.toMap().entries.any(
      (e) => e.value is! Map && e.value != before[e.key],
    );
    return changed ? next : null;
  }

  Future<bool> _settings(WorkspaceSetupPlan plan) async {
    final shop = this.shop;
    if (shop == null) return true;
    for (final MapEntry(:key, :value) in plan.settings.entries) {
      // Null when it is so already, or when what it belongs to is off.
      final change = SetupTalk.changeOf(key, value, shop());
      if (change == null || !change.option.applies(shop())) continue;
      if (!await change.option.save(shop(), change.value)) return false;
      unawaited(shop().settings.markGuideAnswered([key]));
    }
    return true;
  }

  static List<String> _categoryNames(WorkspaceSetupPlan plan) {
    final seen = <String>{};
    return [
      for (final name in [
        ...plan.categories,
        for (final item in plan.items) item.category,
        // Products must belong to a category.
        if (plan.items.any((i) => i.category.isEmpty)) _otherCategory,
      ])
        if (name.trim().isNotEmpty && seen.add(name.trim().toLowerCase()))
          name.trim(),
    ];
  }

  static const _otherCategory = 'General';

  Future<bool> _categories(WorkspaceSetupPlan plan) async {
    for (final c in categories.categories) {
      _categoryIds.putIfAbsent(c.name.trim().toLowerCase(), () => c.id);
    }
    final user = auth.currentUser;
    var saved = true;
    for (final name in _categoryNames(plan)) {
      if (_categoryIds.containsKey(name.toLowerCase())) continue;
      final created = await categories.addCategory(
        name,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
      );
      if (created == null) {
        saved = false;
      } else {
        _categoryIds[name.toLowerCase()] = created.id;
      }
    }
    return saved;
  }

  Future<bool> _products(WorkspaceSetupPlan plan) async {
    final user = auth.currentUser;
    final existing = {
      for (final p in products.allProducts) p.name.trim().toLowerCase(),
      ..._addedProducts,
    };
    final now = DateTime.now();
    // The place bills will take it from again, not the first one that was said:
    // "a godown and a shop" put the goods where no bill looked for them.
    final location = settings.startPlace.isNotEmpty
        ? settings.startPlace
        : plan.locations.firstOrNull ?? plan.preset.defaultLocation;
    var saved = true;
    for (final item in plan.items) {
      final key = item.name.toLowerCase();
      if (existing.contains(key)) continue;
      final category = item.category.isEmpty ? _otherCategory : item.category;
      final categoryId = _categoryIds[category.toLowerCase()];
      if (categoryId == null) {
        saved = false;
        continue;
      }
      final unit = item.unit.isEmpty ? 'pcs' : item.unit;
      final quantity = item.quantity ?? 0;
      final added = await products.addProduct(
        ProductModel(
          id: '',
          name: item.name,
          categoryId: categoryId,
          categoryName: category,
          quantity: quantity,
          unit: unit,
          baseUnit: unit,
          locationQuantities: quantity > 0 ? {location: quantity} : const {},
          costPrice: item.cost ?? 0,
          sellingPrice: item.price ?? 0,
          lowStockThreshold: settings.lowStockDefault,
          createdAt: now,
          updatedAt: now,
          createdBy: user?.uid ?? '',
          createdByName: user?.name ?? '',
          updatedBy: user?.uid ?? '',
          updatedByName: user?.name ?? '',
        ),
      );
      if (added) {
        existing.add(key);
        _addedProducts.add(key);
      } else {
        saved = false;
      }
    }
    return saved;
  }
}
