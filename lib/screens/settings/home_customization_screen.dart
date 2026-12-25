import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_access.dart';
import '../../config/feature_visibility.dart';
import '../../config/home_actions.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/home_customization_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/shimmer_loading.dart';
import 'widgets/setting_rows.dart';

class HomeCustomizationScreen extends StatefulWidget {
  const HomeCustomizationScreen({super.key, this.focusId});

  /// Accepted so a settings search hit can route here like any other page.
  /// The screen is a single list, so there is nothing finer to scroll to.
  final String? focusId;

  @override
  State<HomeCustomizationScreen> createState() =>
      _HomeCustomizationScreenState();
}

class _HomeCustomizationScreenState extends State<HomeCustomizationScreen> {
  late List<String> _selected;
  late Set<HomeSection> _hiddenSections;

  /// Each change is kept the moment it is made, one after the other. The page
  /// used to have a Save button, and going back without it lost everything
  /// without a word.
  Future<void> _saving = Future.value();

  @override
  void initState() {
    super.initState();
    final layout = context.read<HomeCustomizationProvider>();
    _selected = layout
        .idsFor(FeatureVisibility.read(context))
        .take(HomeActionsRegistry.maxActions)
        .toList();
    _hiddenSections = {
      for (final section in HomeSection.values)
        if (!layout.isSectionVisible(section)) section,
    };
  }

  void _setSectionVisible(HomeSection section, bool visible) {
    setState(
      () => visible
          ? _hiddenSections.remove(section)
          : _hiddenSections.add(section),
    );
    _keep();
  }

  void _toggle(String id) {
    if (_selected.contains(id) && _selected.length == 1) {
      showInfoSnackBar(
        context,
        'Keep at least one, or turn Quick actions off above.',
      );
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        if (_selected.length >= HomeActionsRegistry.maxActions) return;
        _selected.add(id);
      }
    });
    _keep();
  }

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      if (newIndex > oldIndex) newIndex--;
      final item = _selected.removeAt(oldIndex);
      _selected.insert(newIndex, item);
    });
    _keep();
  }

  void _keep() {
    final layout = context.read<HomeCustomizationProvider>();
    final actions = List.of(_selected);
    final hidden = Set.of(_hiddenSections);
    _saving = _saving.then((_) async {
      if (actions.isNotEmpty) await layout.saveActions(actions);
      for (final section in HomeSection.values) {
        final visible = !hidden.contains(section);
        if (layout.isSectionVisible(section) != visible) {
          await layout.setSectionVisible(section, visible);
        }
      }
    });
  }

  void _reset() {
    HapticFeedback.mediumImpact();
    final (actions, hidden) = (_selected, _hiddenSections);
    setState(() {
      _selected = HomeCustomizationProvider.defaultIdsFor(
        FeatureVisibility.read(context),
      ).take(HomeActionsRegistry.maxActions).toList();
      _hiddenSections = Set.of(HomeCustomizationProvider.defaultHiddenSections);
    });
    _keep();
    showUndoSnackBar(context, 'Home is as it was at first', () {
      if (!mounted) return;
      setState(() {
        _selected = actions;
        _hiddenSections = hidden;
      });
      _keep();
    });
  }

  String _gateDisplayName(HomeActionFeatureGate gate) {
    switch (gate) {
      case HomeActionFeatureGate.billing:
        return 'Billing';
      case HomeActionFeatureGate.barcode:
        return 'Barcode scanner';
      case HomeActionFeatureGate.vendors:
        return 'Suppliers';
      case HomeActionFeatureGate.pricing:
        return 'Pricing';
    }
  }

  Future<void> _enableFeature(HomeActionFeatureGate gate) async {
    switch (gate) {
      case HomeActionFeatureGate.billing:
        final billing = context.read<BillingSettingsProvider>();
        final ok = await billing.toggleBilling(true);
        if (!mounted) return;
        if (!ok) {
          showErrorSnackBar(
            context,
            billing.errorMessage ?? 'Could not enable billing',
          );
        }
      case HomeActionFeatureGate.barcode:
        final settings = context.read<SettingsProvider>();
        final ok = await settings.toggleBarcode(true);
        if (!mounted) return;
        if (!ok) {
          showErrorSnackBar(
            context,
            settings.errorMessage ?? 'Could not save the setting',
          );
        }
      case HomeActionFeatureGate.vendors:
        final settings = context.read<SettingsProvider>();
        final ok = await settings.toggleVendors(true);
        if (!mounted) return;
        if (!ok) {
          showErrorSnackBar(
            context,
            settings.errorMessage ?? 'Could not save the setting',
          );
        }
      case HomeActionFeatureGate.pricing:
        final settings = context.read<SettingsProvider>();
        final ok = await settings.togglePricing(true);
        if (!mounted) return;
        if (!ok) {
          showErrorSnackBar(
            context,
            settings.errorMessage ?? 'Could not save the setting',
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final homeCustomization = context.watch<HomeCustomizationProvider>();
    final vis = FeatureVisibility.watch(context);
    final isAdmin = context.watch<AuthProvider>().currentUser?.isAdmin ?? false;

    return AppScreenScaffold(
      icon: Icons.dashboard_customize_rounded,
      title: 'Change Home',
      constrainWidth: false,
      isLoading: !homeCustomization.isLoaded,
      shimmerLayout: ShimmerLayout.listTile,
      actions: [
        // On a small phone with big letters the word left no room for the title.
        if (MediaQuery.sizeOf(context).width <
            MediaQuery.textScalerOf(context).scale(260))
          IconButton(
            tooltip: 'Reset',
            onPressed: _reset,
            icon: const Icon(Icons.restart_alt_rounded),
          )
        else
          TextButton.icon(
            onPressed: _reset,
            icon: const Icon(Icons.restart_alt_rounded, size: 18),
            label: const Text('Reset'),
          ),
      ],
      maxWidth: FormSides.widest,
      body: _buildBody(context, vis, isAdmin: isAdmin),
    );
  }

  Widget _buildBody(
    BuildContext context,
    FeatureVisibility vis, {
    required bool isAdmin,
  }) {
    final sections = _buildSectionsSection(vis, isAdmin: isAdmin);
    final shortcuts = _hiddenSections.contains(HomeSection.quickActions)
        ? const <Widget>[]
        : [
            _buildSelectedSection(vis),
            const SizedBox(height: 20),
            _buildAvailableSection(
              vis,
              // The switches are company settings, so whoever may change
              // those can turn one on from here, not only admins.
              canManage: vis.has(AppPermissions.manageCompanySettings),
            ),
          ];
    final page = MediaQuery.sizeOf(context).width;
    return FormSides(
      // Two halves: neither is more than the other.
      sideWidth:
          math.min(page, FormSides.widest) / 2 -
          Responsive.horizontalPadding(context) -
          10,
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        12,
        Responsive.horizontalPadding(context),
        24,
      ),
      main: [sections],
      side: shortcuts,
      narrow: [
        sections,
        if (shortcuts.isNotEmpty) ...[const SizedBox(height: 20), ...shortcuts],
      ],
    );
  }

  /// Sections this user could see at all. Getting started is an admin
  /// checklist, and the AI panel needs the plan and the report permission, so
  /// offering either switch to someone who never gets the section only
  /// confused them.
  List<HomeSection> _sectionsFor(
    FeatureVisibility vis, {
    required bool isAdmin,
  }) => [
    for (final section in HomeSection.values)
      if (switch (section) {
        HomeSection.gettingStarted => isAdmin,
        HomeSection.aiInsights =>
          vis.allowsId('aiAssistant') && vis.has(AppPermissions.viewReports),
        _ => true,
      })
        section,
  ];

  Widget _buildSectionsSection(FeatureVisibility vis, {required bool isAdmin}) {
    return SettingCard(
      title: 'What Home shows',
      children: [
        for (final section in _sectionsFor(vis, isAdmin: isAdmin))
          if (HomeCustomizationProvider.sectionInfo[section] case final info?)
            SettingSwitch(
              icon: info.icon,
              title: info.title,
              subtitle: info.subtitle,
              value: !_hiddenSections.contains(section),
              onChanged: (v) => _setSectionVisible(section, v),
            ),
      ],
    );
  }

  Widget _buildSelectedSection(FeatureVisibility vis) {
    final count = '${_selected.length} of ${HomeActionsRegistry.maxActions}';
    return SettingCard(
      title: 'Your shortcuts',
      hint: _selected.length > 1
          // The handle starts a drag straight away; there is no long press.
          ? '$count. Hold the lines and move one to change the order.'
          : count,
      children: [
        if (_selected.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Tap one below to add it here',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            child: ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(vertical: 6),
              buildDefaultDragHandles: false,
              itemCount: _selected.length,
              onReorder: _reorder,
              proxyDecorator: (child, index, animation) => Material(
                color: AppTheme.card(context),
                elevation: 4,
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                child: child,
              ),
              itemBuilder: (context, index) {
                final action = HomeActionsRegistry.getById(_selected[index]);
                if (action == null) {
                  return const SizedBox.shrink(key: ValueKey('empty'));
                }
                return _SelectedTile(
                  key: ValueKey(action.id),
                  action: action,
                  index: index,
                  available: HomeCustomizationProvider.isActionAvailable(
                    action,
                    vis,
                  ),
                  onRemove: () => _toggle(action.id),
                );
              },
            ),
          ),
      ],
    );
  }

  /// Actions worth offering: ones the user can use now, plus — for someone
  /// who manages company settings — ones held back by a workspace switch,
  /// which they can turn on from the card. Actions behind a permission, the plan or a hidden module used to
  /// be listed too, padlocked, for people with no way to unlock them.
  Widget _buildAvailableSection(
    FeatureVisibility vis, {
    required bool canManage,
  }) {
    final offered = <(HomeAction, HomeActionFeatureGate?)>[];
    for (final action in HomeActionsRegistry.allActions) {
      if (HomeCustomizationProvider.isActionAvailable(action, vis)) {
        offered.add((action, null));
        continue;
      }
      if (!canManage) continue;
      final gate = HomeCustomizationProvider.firstUnsatisfiedFeatureGate(
        action,
        billingEnabled: vis.gates.billing,
        barcodeEnabled: vis.gates.barcode,
        vendorsEnabled: vis.gates.vendors,
        pricingEnabled: vis.gates.pricing,
      );
      // Only a switch is something the admin can fix from here.
      if (gate == null) continue;
      final withGateOn = FeatureVisibility(
        permissions: vis.permissions,
        gates: FeatureGateState(
          billing: true,
          barcode: true,
          vendors: true,
          pricing: true,
          hiddenFeatures: vis.gates.hiddenFeatures,
        ),
        plan: vis.plan,
      );
      if (HomeCustomizationProvider.isActionAvailable(action, withGateOn)) {
        offered.add((action, gate));
      }
    }

    final isFull = _selected.length >= HomeActionsRegistry.maxActions;
    return SettingCard(
      title: 'More shortcuts',
      hint: isFull
          ? 'Home has room for ${HomeActionsRegistry.maxActions}. Take one out '
                'to put in another.'
          : 'Tap one to put it on Home.',
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: LayoutBuilder(
            builder: (context, box) {
              final columns = (box.maxWidth / 104).floor().clamp(3, 8);
              // Rounded down, or a hair too much sends the last one of a row
              // to the next.
              final width = (box.maxWidth / columns).floorToDouble();
              return Wrap(
                runSpacing: 4,
                children: [
                  for (final (i, (action, gate)) in offered.indexed)
                    SizedBox(
                      width: width,
                      child: FadeSlideIn(
                        index: i,
                        child: _ShortcutTile(
                          action: action,
                          chosen: _selected.contains(action.id),
                          needs: gate == null ? null : _gateDisplayName(gate),
                          onTap:
                              _selected.contains(action.id) ||
                                  (gate == null && !isFull)
                              ? () => _toggle(action.id)
                              : null,
                          onTurnOn: gate == null
                              ? null
                              : () => _enableFeature(gate),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SelectedTile extends StatelessWidget {
  final HomeAction action;
  final int index;

  /// False when Home will skip this action for the current user.
  final bool available;
  final VoidCallback onRemove;

  const _SelectedTile({
    super.key,
    required this.action,
    required this.index,
    required this.available,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: index,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(
                  Icons.drag_handle_rounded,
                  color: AppTheme.iconMute(context),
                  size: 20,
                ),
              ),
            ),
            ToyBlock(
              icon: action.icon,
              color: action.gradient.colors.first,
              size: 36,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    action.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (!available)
                    Text(
                      'Not on Home: you cannot use it right now',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: AppTheme.iconMute(context),
              ),
              onPressed: onRemove,
            ),
          ],
        ),
      ),
    );
  }
}

/// A shortcut one can put on Home, as the block it will be there.
class _ShortcutTile extends StatelessWidget {
  const _ShortcutTile({
    required this.action,
    required this.chosen,
    required this.needs,
    required this.onTap,
    required this.onTurnOn,
  });

  final HomeAction action;

  /// It is on Home already. A tap takes it off.
  final bool chosen;

  /// The part of the app that has to be turned on first.
  final String? needs;
  final VoidCallback? onTap;
  final VoidCallback? onTurnOn;

  @override
  Widget build(BuildContext context) {
    final needs = this.needs;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MergeSemantics(
          child: Semantics(
            button: true,
            selected: chosen,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  // The name is as wide as the tile, so all of it can be tapped.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Opacity(
                            opacity: onTap == null ? .45 : 1,
                            child: ToyBlock(
                              icon: action.icon,
                              color: action.gradient.colors.first,
                              size: 50,
                            ),
                          ),
                          if (chosen)
                            Positioned(
                              right: -7,
                              top: -7,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: AppTheme.card(context),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  Icons.check_circle_rounded,
                                  size: 22,
                                  color: AppTheme.success(context),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      action.label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: onTap == null
                            ? AppTheme.textTer(context)
                            : AppTheme.textPri(context),
                      ),
                    ),
                    if (needs != null)
                      Text(
                        '$needs is off',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (needs != null)
          TextButton(
            onPressed: onTurnOn,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text('Turn on', semanticsLabel: 'Turn on $needs'),
          ),
      ],
    );
  }
}
