import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/business_needs.dart';
import '../config/feature_map.dart';
import '../config/feature_visibility.dart';
import '../config/home_actions.dart';
import '../services/feature_usage.dart';

/// The blocks Home is built from, in display order.
enum HomeSection {
  gettingStarted,
  today,
  quickActions,
  stats,
  aiInsights,
  favoritesAndTips,
  featureShortcuts,
  recentActivity,
}

/// How a [HomeSection] is presented in Home customization.
class HomeSectionInfo {
  const HomeSectionInfo(this.title, this.subtitle, this.icon);
  final String title;
  final String subtitle;
  final IconData icon;
}

class HomeCustomizationProvider extends ChangeNotifier {
  String _companyId = '';
  List<String> _selectedIds = List.from(HomeActionsRegistry.defaultActionIds);
  Set<HomeSection> _hiddenSections = Set.of(defaultHiddenSections);
  bool _loaded = false;

  /// Someone has chosen the shortcuts on this device. Until then they follow
  /// what the business does.
  bool _actionsChosen = false;

  /// Sections Home starts without. The AI panel makes several backend calls
  /// on every visit and fills most of a phone screen, so it is opt-in.
  static const Set<HomeSection> defaultHiddenSections = {
    HomeSection.aiInsights,
  };

  static const Map<HomeSection, HomeSectionInfo> sectionInfo = {
    HomeSection.today: HomeSectionInfo(
      'Sold today',
      'Today\'s sale, bills and profit, and the last seven days',
      Icons.today_rounded,
    ),
    HomeSection.quickActions: HomeSectionInfo(
      'Quick actions',
      'Your shortcut cards at the top',
      Icons.bolt_rounded,
    ),
    HomeSection.stats: HomeSectionInfo(
      'At a glance',
      'Stock levels and what needs attention',
      Icons.insights_rounded,
    ),
    HomeSection.gettingStarted: HomeSectionInfo(
      'Getting started',
      'Setup checklist for a new business (admins)',
      Icons.flag_rounded,
    ),
    HomeSection.aiInsights: HomeSectionInfo(
      'What Nova noticed',
      'Unusual changes, what to buy and what will soon be finished',
      Icons.tips_and_updates_rounded,
    ),
    HomeSection.favoritesAndTips: HomeSectionInfo(
      'Favorites and tips',
      'Your pinned products, once you have some',
      Icons.favorite_rounded,
    ),
    HomeSection.featureShortcuts: HomeSectionInfo(
      'Your tools',
      'The tools you use most, and All features',
      Icons.grid_view_rounded,
    ),
    HomeSection.recentActivity: HomeSectionInfo(
      'Recent activity',
      'The latest stock changes',
      Icons.history_rounded,
    ),
  };

  List<String> get selectedIds => List.unmodifiable(_selectedIds);

  /// The shortcut ids in effect for [vis]: the ones chosen here, or those that
  /// suit the business when nobody has chosen.
  List<String> idsFor(FeatureVisibility vis) =>
      _actionsChosen ? selectedIds : defaultIdsFor(vis);

  /// The shortcuts Home has when nobody has chosen any.
  static List<String> defaultIdsFor(FeatureVisibility vis) => vis.tailored
      ? BusinessNeeds.homeActionsFor(BusinessNeeds.activeIn(vis.gates))
      : HomeActionsRegistry.defaultActionIds;

  /// Features opened most on this device; see [FeatureUsage.mostUsed].
  List<String> get mostUsedFeatures => FeatureUsage.instance.mostUsed;
  bool get isLoaded => _loaded;

  bool isSectionVisible(HomeSection section) =>
      !_hiddenSections.contains(section);

  String _prefsKey(String companyId) => 'homeQuickActions_v1_$companyId';
  String _sectionsKey(String companyId) => 'homeHiddenSections_v1_$companyId';

  /// Call when the active company changes (e.g. after login or company switch).
  Future<void> setCompanyId(String companyId) async {
    if (companyId.isEmpty) return;
    if (companyId == _companyId && _loaded) return;

    _companyId = companyId;
    _loaded = false;
    _selectedIds = List.from(HomeActionsRegistry.defaultActionIds);
    _hiddenSections = Set.of(defaultHiddenSections);
    _actionsChosen = false;
    notifyListeners();

    await FeatureUsage.instance.load(companyId);
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey(companyId));
    if (saved != null) {
      _actionsChosen = true;
      // A saved list is the user's own choice and is used exactly as saved.
      // Missing defaults used to be appended back up to six on every cold
      // start, so an action someone removed reappeared the next day.
      _selectedIds = saved
          // "Free or send" is on Kept aside now.
          .map((id) => id == 'release' ? 'holds' : id)
          .where((id) => HomeActionsRegistry.getById(id) != null)
          // Two that are one by now stand there once.
          .map(FeatureMap.nowCalled)
          .toSet()
          .take(HomeActionsRegistry.maxActions)
          .toList();
    }
    final savedSections = prefs.getStringList(_sectionsKey(companyId));
    if (savedSections != null) {
      _hiddenSections = {
        for (final name in savedSections)
          for (final s in HomeSection.values)
            if (s.name == name) s,
      };
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> saveActions(List<String> ids) async {
    if (_companyId.isEmpty) return;
    _selectedIds = ids.take(HomeActionsRegistry.maxActions).toList();
    _actionsChosen = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefsKey(_companyId), _selectedIds);
  }

  Future<void> setSectionVisible(HomeSection section, bool visible) async {
    if (_companyId.isEmpty) return;
    final next = {..._hiddenSections};
    visible ? next.remove(section) : next.add(section);
    _hiddenSections = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _sectionsKey(_companyId),
      next.map((s) => s.name).toList(),
    );
  }

  Future<void> resetToDefaults() async {
    if (_companyId.isEmpty) return;
    _selectedIds = List.from(HomeActionsRegistry.defaultActionIds);
    _hiddenSections = Set.of(defaultHiddenSections);
    _actionsChosen = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey(_companyId));
    await prefs.remove(_sectionsKey(_companyId));
  }

  void reset() {
    _companyId = '';
    _selectedIds = List.from(HomeActionsRegistry.defaultActionIds);
    _hiddenSections = Set.of(defaultHiddenSections);
    _actionsChosen = false;
    _loaded = false;
    unawaited(FeatureUsage.instance.load(''));
    notifyListeners();
  }

  static bool satisfiesFeatureGates(
    HomeAction action, {
    required bool billingEnabled,
    required bool barcodeEnabled,
    required bool vendorsEnabled,
    required bool pricingEnabled,
  }) {
    for (final gate in action.featureGates) {
      switch (gate) {
        case HomeActionFeatureGate.billing:
          if (!billingEnabled) return false;
        case HomeActionFeatureGate.barcode:
          if (!barcodeEnabled) return false;
        case HomeActionFeatureGate.vendors:
          if (!vendorsEnabled) return false;
        case HomeActionFeatureGate.pricing:
          if (!pricingEnabled) return false;
      }
    }
    return true;
  }

  /// First gate on the action that is not satisfied, or null if all satisfied.
  static HomeActionFeatureGate? firstUnsatisfiedFeatureGate(
    HomeAction action, {
    required bool billingEnabled,
    required bool barcodeEnabled,
    required bool vendorsEnabled,
    required bool pricingEnabled,
  }) {
    for (final gate in action.featureGates) {
      switch (gate) {
        case HomeActionFeatureGate.billing:
          if (!billingEnabled) return gate;
        case HomeActionFeatureGate.barcode:
          if (!barcodeEnabled) return gate;
        case HomeActionFeatureGate.vendors:
          if (!vendorsEnabled) return gate;
        case HomeActionFeatureGate.pricing:
          if (!pricingEnabled) return gate;
      }
    }
    return null;
  }

  /// Whether [action] can be used by the user [vis] describes: its permission,
  /// its workspace switches, and — through the feature catalog — the plan and
  /// any module an admin switched off. Quick actions checked only the first
  /// two, so a plan-locked or switched-off feature stayed on Home.
  static bool isActionAvailable(HomeAction action, FeatureVisibility vis) {
    final entry = FeatureMap.getById(action.featureId);
    // The page itself knows who may open it. Some ask for any of several rights.
    if (entry == null &&
        action.permissionKey != null &&
        !vis.has(action.permissionKey!)) {
      return false;
    }
    if (!satisfiesFeatureGates(
      action,
      billingEnabled: vis.gates.billing,
      barcodeEnabled: vis.gates.barcode,
      vendorsEnabled: vis.gates.vendors,
      pricingEnabled: vis.gates.pricing,
    )) {
      return false;
    }
    return entry == null || vis.allows(entry);
  }

  /// The shortcuts in effect that the user can actually use, in order.
  List<HomeAction> visibleActions(FeatureVisibility vis) => [
    for (final id in idsFor(vis))
      if (HomeActionsRegistry.getById(id) case final action?)
        if (isActionAvailable(action, vis)) action,
  ].take(HomeActionsRegistry.maxActions).toList();
}
