import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/business_needs.dart';
import '../../config/feature_access.dart';
import '../../config/feature_map.dart';
import '../../config/routes.dart';
import '../../config/settings_catalog.dart';
import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/workspace_needs.dart';
import '../../utils/desk.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import 'settings_context.dart';
import 'settings_focus.dart';
import 'settings_page_shell.dart';

/// What this business does, one plain switch per answer.
///
/// This page used to open with switches named after parts of the app, over a
/// list of about fifty more. Now each switch is something an owner can answer
/// about their own business and brings along every screen that goes with it;
/// see [BusinessNeeds]. Choosing single screens is still possible, folded away
/// at the end.
class SettingsFeaturesScreen extends StatefulWidget {
  const SettingsFeaturesScreen({super.key, this.focusId});

  final String? focusId;

  @override
  State<SettingsFeaturesScreen> createState() => _SettingsFeaturesScreenState();
}

class _SettingsFeaturesScreenState extends State<SettingsFeaturesScreen>
    with SettingsFocusMixin {
  bool _resolvedFocus = false;

  /// Needs a settings search can land on, by the anchor it uses.
  static const _anchors = {
    'billing': 'features.billing',
    'suppliers': 'features.vendors',
    'barcode': 'features.barcode',
  };

  @override
  Widget build(BuildContext context) {
    if (!_resolvedFocus) {
      _resolvedFocus = true;
      focusAfterLayout(widget.focusId ?? settingsAnchorOf(context));
    }

    final settings = context.watch<SettingsProvider>();
    final needs = WorkspaceNeeds(
      settings,
      context.watch<BillingSettingsProvider>(),
    );
    final active = needs.active;
    final ctx = settingsVisibilityContext(context);
    final readOnly = isInspectingWorkspace(context);
    final setup = SettingsCatalog.leafById('features.setup')!;

    String error() => needs.errorMessage ?? 'Could not save that';

    final pictures = readOnly || !isSettingVisible(setup, ctx)
        ? null
        : AppListRow(
            icon: setup.icon,
            accent: setup.accent,
            title: 'See each one, with pictures',
            subtitle: 'What it is, how it works and where to find it',
            onTap: () =>
                Navigator.pushNamed(context, AppRoutes.setupEverything),
          );
    const note = SettingsNote(
      text:
          'Turn on what your business does. Turning something off only hides '
          'it. Nothing is deleted.',
    );

    return AppScreenScaffold(
      icon: Icons.toggle_on_rounded,
      title: 'What the app shows',
      subtitle: 'For everyone who works here',
      iconColor: AppTheme.infoColor,
      maxWidth: FormSides.widest,
      constrainWidth: !Desk.of(context),
      body: SettingsPageBody(
        width: FormSides.widest,
        children: [
          if (readOnly)
            const SettingsNote(
              text: kInspectionReadOnlyNote,
              icon: Icons.visibility_rounded,
              color: AppTheme.warningColor,
            ),
          if (Desk.of(context))
            Row(
              spacing: 20,
              children: [
                if (pictures != null) Expanded(child: pictures),
                const Expanded(child: note),
              ],
            )
          else ...[
            if (pictures != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
                child: pictures,
              ),
            note,
          ],
          if (canSee('features.modules', ctx))
            SettingsColumns(
              children: [
                for (final group in NeedGroup.values)
                  SettingsGroup(
                    title: group.title,
                    children: [
                      for (final need in BusinessNeeds.all)
                        if (need.group == group &&
                            need.features.any(
                              (id) => ctx.plan?.allowsFeature(id) ?? true,
                            ))
                          _needRow(need, active, needs, readOnly, error),
                      if (group == NeedGroup.money &&
                          canSee('features.pricing', ctx))
                        KeyedSubtree(
                          key: keyFor('features.pricing'),
                          child: AppSwitchRow(
                            icon: Icons.currency_rupee_rounded,
                            accent: AppTheme.successColor,
                            title: 'Show prices',
                            subtitle:
                                'Cost and selling prices on products and reports',
                            value: settings.pricingEnabled,
                            enabled: !readOnly,
                            highlighted: isFlashing('features.pricing'),
                            errorText: error,
                            onChanged: settings.togglePricing,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          if (canSee('features.modules', ctx))
            KeyedSubtree(
              key: keyFor('features.modules'),
              child: _ModulesGroup(
                gates: ctx.gates,
                plan: ctx.plan,
                readOnly: readOnly,
                highlighted: isFlashing('features.modules'),
                errorText: error,
                onChanged: settings.setFeatureHidden,
              ),
            ),
        ],
      ),
    );
  }

  Widget _needRow(
    BusinessNeed need,
    Set<String> active,
    WorkspaceNeeds needs,
    bool readOnly,
    String Function() error,
  ) {
    final anchor = _anchors[need.id];
    final row = AppSwitchRow(
      icon: need.icon,
      accent: AppTheme.primaryColor,
      title: need.title,
      subtitle: [
        for (final id in need.features) FeatureMap.getById(id)!.label,
      ].join(', '),
      value: active.contains(need.id),
      enabled: !readOnly,
      highlighted: anchor != null && isFlashing(anchor),
      errorText: error,
      onChanged: (on) => needs.set(need.id, on),
    );
    return anchor == null ? row : KeyedSubtree(key: keyFor(anchor), child: row);
  }
}

/// Per-feature switches, grouped by area, for hiding what a workspace does not
/// use. Hidden features drop out of Home, the Quick Actions sheet, tab
/// shortcuts, search and tips for every member; nothing is deleted.
class _ModulesGroup extends StatefulWidget {
  const _ModulesGroup({
    required this.gates,
    required this.plan,
    required this.readOnly,
    required this.highlighted,
    required this.errorText,
    required this.onChanged,
  });

  final FeatureGateState gates;
  final CompanyPlan? plan;
  final bool readOnly;
  final bool highlighted;
  final String Function() errorText;
  final Future<bool> Function(String featureId, bool hidden) onChanged;

  @override
  State<_ModulesGroup> createState() => _ModulesGroupState();
}

class _ModulesGroupState extends State<_ModulesGroup> {
  late bool _open = widget.highlighted;

  @override
  void didUpdateWidget(_ModulesGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Arrived at from search: open, and stay open once the highlight fades.
    if (widget.highlighted) _open = true;
  }

  @override
  Widget build(BuildContext context) {
    final _ModulesGroup(
      :gates,
      :plan,
      :readOnly,
      :highlighted,
      :errorText,
      :onChanged,
    ) = widget;
    final open = _open;
    final byCategory = <FeatureCategory, List<FeatureEntry>>{};
    for (final e in FeatureMap.switchable) {
      // A feature the plan does not include cannot be switched on here, and
      // Plan & features already explains it.
      if (plan != null && !plan.allowsFeature(e.id)) continue;
      byCategory.putIfAbsent(e.category, () => []).add(e);
    }
    if (byCategory.isEmpty) return const SizedBox.shrink();

    final choose = AppListRow(
      icon: Icons.tune_rounded,
      accent: AppTheme.accentColor,
      title: 'Choose features one by one',
      subtitle: 'Show or hide a single screen',
      highlighted: highlighted,
      semanticLabel: open ? 'Collapse' : 'Expand',
      trailing: Icon(
        open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        color: AppTheme.iconMute(context),
      ),
      onTap: () => setState(() => _open = !_open),
    );
    _ModuleCategory module(FeatureCategory category) => _ModuleCategory(
      category: category,
      entries: byCategory[category]!,
      gates: gates,
      readOnly: readOnly,
      initiallyExpanded: false,
      errorText: errorText,
      onChanged: onChanged,
    );
    final categories = FeatureCategory.values.where(byCategory.containsKey);

    if (Desk.of(context)) {
      // There is room for all of the switches, so nothing is folded a second
      // time.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsGroup(title: 'One by one', children: [choose]),
          if (open)
            SettingsColumns(
              weights: [
                for (final category in categories)
                  byCategory[category]!.length + 1,
              ],
              children: [for (final category in categories) module(category)],
            ),
        ],
      );
    }
    return SettingsGroup(
      title: 'One by one',
      children: [
        choose,
        if (open)
          for (final category in categories) module(category),
      ],
    );
  }
}

/// One area of [_ModulesGroup]. Collapsed by default on a phone: the full list is
/// about fifty switches.
class _ModuleCategory extends StatefulWidget {
  const _ModuleCategory({
    required this.category,
    required this.entries,
    required this.gates,
    required this.readOnly,
    required this.initiallyExpanded,
    required this.errorText,
    required this.onChanged,
  });

  final FeatureCategory category;
  final List<FeatureEntry> entries;
  final FeatureGateState gates;
  final bool readOnly;
  final bool initiallyExpanded;
  final String Function() errorText;
  final Future<bool> Function(String featureId, bool hidden) onChanged;

  @override
  State<_ModuleCategory> createState() => _ModuleCategoryState();
}

class _ModuleCategoryState extends State<_ModuleCategory> {
  late bool _expanded = widget.initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final meta = FeatureMap.categoryMeta[widget.category]!;
    final accent = FeatureMap.categoryColor(widget.category, context);
    final shown = widget.entries
        .where((e) => !FeatureMap.isHidden(e.id, widget.gates.hiddenFeatures))
        .length;

    if (Desk.of(context)) {
      return SettingsGroup(
        title: meta.title,
        subtitle: '$shown of ${widget.entries.length} shown',
        children: [for (final e in widget.entries) _buildRow(e)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppListRow(
          icon: meta.icon,
          accent: accent,
          title: meta.title,
          subtitle: '$shown of ${widget.entries.length} shown',
          semanticLabel: _expanded ? 'Collapse' : 'Expand',
          trailing: Icon(
            _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
            color: AppTheme.iconMute(context),
          ),
          onTap: () => setState(() => _expanded = !_expanded),
        ),
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(left: AppTheme.spacingMD),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final e in widget.entries) _buildRow(e)],
            ),
          ),
      ],
    );
  }

  Widget _buildRow(FeatureEntry e) {
    final blocked = widget.gates.blockedGatesFor(e);
    return AppSwitchRow(
      icon: e.icon,
      accent: FeatureMap.categoryColor(e.category, context),
      title: e.label,
      subtitle: e.subtitle,
      value: !widget.gates.hiddenFeatures.contains(e.id),
      enabled: !widget.readOnly && blocked.isEmpty,
      disabledReason: blocked.isEmpty
          ? null
          : 'Needs ${FeatureGateState.labelOf(blocked.first)} switched on',
      errorText: widget.errorText,
      onChanged: (show) => widget.onChanged(e.id, !show),
    );
  }
}
