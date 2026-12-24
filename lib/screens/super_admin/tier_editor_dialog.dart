import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../providers/plan_catalog_provider.dart';
import '../../utils/responsive.dart';
import 'console_widgets.dart';

/// Creates or edits one plan in the platform catalog.
///
/// The plans used to be `const` in the Dart source, so a price change was a
/// redeploy. This writes `plans/{id}`, which every client hydrates
/// [PlanCatalog] from at boot.
Future<bool> showTierEditor(
  BuildContext context, {
  PlanDefinition? plan,
  required int workspacesOnPlan,
}) async {
  final catalog = context.read<PlanCatalogProvider>();
  final result = await showDialog<bool>(
    context: context,
    // The dialog is a separate subtree, so the provider is handed down
    // explicitly rather than looked up under a route that does not carry it.
    builder: (_) => ChangeNotifierProvider<PlanCatalogProvider>.value(
      value: catalog,
      child: _TierEditorDialog(plan: plan, workspacesOnPlan: workspacesOnPlan),
    ),
  );
  return result ?? false;
}

class _TierEditorDialog extends StatefulWidget {
  const _TierEditorDialog({required this.plan, required this.workspacesOnPlan});

  /// Null when creating a new plan.
  final PlanDefinition? plan;
  final int workspacesOnPlan;

  @override
  State<_TierEditorDialog> createState() => _TierEditorDialogState();
}

class _TierEditorDialogState extends State<_TierEditorDialog> {
  late final bool _isNew = widget.plan == null;

  late final TextEditingController _id = TextEditingController(
    text: widget.plan?.id ?? '',
  );
  late final TextEditingController _label = TextEditingController(
    text: widget.plan?.label ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.plan?.description ?? '',
  );
  late final TextEditingController _nominal = TextEditingController(
    text: widget.plan?.nominalPrice?.toString() ?? '',
  );
  late final TextEditingController _promotional = TextEditingController(
    text: widget.plan?.promotionalPrice?.toString() ?? '',
  );
  late final TextEditingController _sortOrder = TextEditingController(
    text: (widget.plan?.sortOrder ?? 0).toString(),
  );
  late final Map<String, TextEditingController> _limits = {
    for (final key in PlanLimitKeys.all)
      key: TextEditingController(
        text: widget.plan?.limits[key]?.toString() ?? '',
      ),
  };
  late final Set<String> _locked = {...?widget.plan?.lockedFeatures};
  late bool _archived = widget.plan?.archived ?? false;

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    _label.dispose();
    _description.dispose();
    _nominal.dispose();
    _promotional.dispose();
    _sortOrder.dispose();
    for (final c in _limits.values) {
      c.dispose();
    }
    super.dispose();
  }

  String get _resolvedId {
    if (!_isNew) return widget.plan!.id;
    // Slugified so a plan id is always a safe document id and a stable key for
    // the `plan.planId` already stored on company documents.
    return _id.text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
  }

  Future<void> _save() async {
    final id = _resolvedId;
    if (id.isEmpty) {
      setState(() => _error = 'Give the plan an id.');
      return;
    }
    if (_label.text.trim().isEmpty) {
      setState(() => _error = 'Give the plan a name.');
      return;
    }
    // MAX is the fallback for every company doc with no plan field, so it must
    // always exist and always remain assignable.
    if (id == PlanCatalog.defaultId && _archived) {
      setState(
        () => _error =
            'You cannot archive the default plan. Every company without a plan '
            'of its own gets it.',
      );
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    final limits = <String, int>{};
    _limits.forEach((key, controller) {
      final value = int.tryParse(controller.text.trim());
      // Blank means "no cap on this key" — not zero, which would cap it at
      // nothing and refuse the tenant's very next write.
      if (value != null && value >= 0) limits[key] = value;
    });

    final plan = PlanDefinition(
      id: id,
      label: _label.text.trim(),
      description: _description.text.trim(),
      nominalPrice: int.tryParse(_nominal.text.trim()),
      promotionalPrice: int.tryParse(_promotional.text.trim()),
      limits: limits,
      lockedFeatures: _locked,
      sortOrder: int.tryParse(_sortOrder.text.trim()) ?? 0,
      archived: _archived,
    );

    final ok = await context.read<PlanCatalogProvider>().savePlan(plan);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = 'Could not save the plan. Check the internet.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.workspacesOnPlan;
    const gap = SizedBox(height: 12);

    return ConsoleEditor(
      title: _isNew ? 'New plan' : 'Edit ${widget.plan!.label}',
      saveLabel: _isNew ? 'Make plan' : 'Save',
      onSave: _save,
      saving: _saving,
      error: _error,
      children: [
        if (!_isNew && on > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              '${companiesInWords(on)} ${on == 1 ? 'is' : 'are'} on this plan. '
              'What you change here counts for ${on == 1 ? 'it' : 'them'} at '
              'once.',
              style: consoleQuiet(context).copyWith(
                fontWeight: FontWeight.w600,
                color: AppTheme.warning(context),
              ),
            ),
          ),
        if (_isNew)
          TextField(
            controller: _id,
            enabled: !_saving,
            decoration: const InputDecoration(
              labelText: 'Plan id',
              helperText:
                  'It is saved with every company on this plan. You cannot '
                  'change it later.',
            ),
          )
        else
          Text('Plan id: ${widget.plan!.id}', style: consoleQuiet(context)),
        gap,
        TextField(
          controller: _label,
          enabled: !_saving,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        gap,
        TextField(
          controller: _description,
          enabled: !_saving,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'What it is for'),
        ),
        gap,
        ResponsiveFormRow(
          stackedSpacing: 12,
          children: [
            _number(_nominal, label: 'Price a month'),
            _number(
              _promotional,
              label: 'Price now',
              helper: '0 is free. Empty is no special price.',
            ),
          ],
        ),
        const ConsoleEditorPart(
          'Limits',
          hint: 'Leave a field empty for no limit.',
        ),
        ConsoleLimitFields(
          field: (key) =>
              _number(_limits[key]!, label: PlanLimitKeys.labelOf(key)),
        ),
        ConsoleEditorPart(
          'Locked features (${_locked.length})',
          hint:
              'Tap a feature to lock it. Companies on this plan cannot use '
              'what is locked.',
        ),
        // Driven by FeatureMap so the picker cannot drift from what the app
        // actually offers.
        for (final MapEntry(key: category, value: meta)
            in FeatureMap.categoryMeta.entries) ...[
          Text(
            meta.title,
            style: consoleQuiet(context).copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final feature in FeatureMap.all)
                if (feature.category == category) _feature(feature),
            ],
          ),
          const SizedBox(height: 16),
        ],
        const ConsoleEditorPart('In the list of plans'),
        _number(
          _sortOrder,
          label: 'Place in the list',
          helper: 'The smallest number comes first.',
          digitsOnly: false,
        ),
        const SizedBox(height: 4),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _archived,
          onChanged: _saving ? null : (v) => setState(() => _archived = v),
          title: const Text('Archived'),
          subtitle: const Text(
            'You cannot give it to more companies. The ones on it keep it.',
          ),
        ),
      ],
    );
  }

  Widget _number(
    TextEditingController controller, {
    required String label,
    String? helper,
    bool digitsOnly = true,
  }) => TextField(
    controller: controller,
    enabled: !_saving,
    keyboardType: TextInputType.number,
    inputFormatters: [if (digitsOnly) FilteringTextInputFormatter.digitsOnly],
    decoration: InputDecoration(labelText: label, helperText: helper),
  );

  Widget _feature(FeatureEntry feature) {
    final locked = _locked.contains(feature.id);
    return FilterChip(
      avatar: locked
          ? Icon(
              Icons.lock_rounded,
              size: 16,
              color: Theme.of(context).colorScheme.onPrimary,
            )
          : null,
      label: Text(feature.label, overflow: TextOverflow.ellipsis),
      // There are about seventy of them.
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selected: locked,
      onSelected: _saving
          ? null
          : (on) => setState(() {
              on ? _locked.add(feature.id) : _locked.remove(feature.id);
            }),
    );
  }
}
