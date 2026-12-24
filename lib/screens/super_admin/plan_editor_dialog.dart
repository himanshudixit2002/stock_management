import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import '../../providers/plan_catalog_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/date_formats.dart';
import 'console_widgets.dart';

/// Assigns a plan, its state, trial end, and per-company limit overrides to one
/// company.
///
/// Replaces the single inert radio the console shipped with when the catalog
/// held one plan.
Future<bool> showPlanEditor(BuildContext context, CompanyModel company) async {
  final superAdmin = context.read<SuperAdminProvider>();
  final catalog = context.read<PlanCatalogProvider>();
  final result = await showDialog<bool>(
    context: context,
    // A dialog is its own subtree; both providers are passed down so the plan
    // list here is the live catalog rather than the compiled seed.
    builder: (_) => MultiProvider(
      providers: [
        ChangeNotifierProvider<SuperAdminProvider>.value(value: superAdmin),
        ChangeNotifierProvider<PlanCatalogProvider>.value(value: catalog),
      ],
      child: _PlanEditorDialog(company: company),
    ),
  );
  return result ?? false;
}

class _PlanEditorDialog extends StatefulWidget {
  const _PlanEditorDialog({required this.company});

  final CompanyModel company;

  @override
  State<_PlanEditorDialog> createState() => _PlanEditorDialogState();
}

class _PlanEditorDialogState extends State<_PlanEditorDialog> {
  late String _planId = widget.company.plan.planId;
  late PlanStatus _status = widget.company.plan.status;
  late DateTime? _trialEndsAt = widget.company.plan.trialEndsAt;
  late final TextEditingController _note = TextEditingController(
    text: widget.company.plan.note,
  );
  late final Map<String, TextEditingController> _overrides = {
    for (final key in PlanLimitKeys.all)
      key: TextEditingController(
        text: widget.company.plan.limitOverrides[key]?.toString() ?? '',
      ),
  };
  bool _saving = false;

  /// Rendered inside the dialog. A snackbar here appears *behind* the modal
  /// barrier, so the one message the admin needs is the one they cannot read.
  String? _error;

  @override
  void dispose() {
    _note.dispose();
    for (final c in _overrides.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, int> _collectOverrides() {
    final out = <String, int>{};
    _overrides.forEach((key, controller) {
      final text = controller.text.trim();
      if (text.isEmpty) return;
      final value = int.tryParse(text);
      // A blank field means "no override"; an unparseable one is dropped
      // rather than silently written as 0, which would cap the company at
      // nothing.
      if (value != null) out[key] = value;
    });
    return out;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final provider = context.read<SuperAdminProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await provider.setPlan(
      companyId: widget.company.id,
      planId: _planId,
      status: _status,
      trialEndsAt: _trialEndsAt,
      limitOverrides: _collectOverrides(),
      note: _note.text.trim(),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      Navigator.pop(context, true);
      // Captured before the pop: the success message belongs to the screen
      // underneath, not to this dialog's disposed context.
      messenger.showSnackBar(const SnackBar(content: Text('Plan changed')));
    } else {
      setState(
        () => _error = provider.errorMessage ?? 'Could not change the plan.',
      );
    }
  }

  Future<void> _pickTrialEnd() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _trialEndsAt ?? now,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (picked != null && mounted) setState(() => _trialEndsAt = picked);
  }

  /// `₹999 a month, free now`, what it is, and its limits. A line each.
  static String _about(PlanDefinition plan) => [
    ?priceInWords(plan),
    if (plan.description.isNotEmpty) plan.description,
    if (plan.limits.isEmpty)
      'No limits'
    else
      'Limits: ${[for (final MapEntry(:key, :value) in plan.limits.entries) '${PlanLimitKeys.labelOf(key)} ${consoleNumber(value)}'].join(', ')}',
  ].join('\n');

  @override
  Widget build(BuildContext context) {
    final selected = PlanCatalog.byId(_planId);
    // Only assignable plans are offered, but an archived plan the company is
    // already on stays in the list — otherwise the radio group would have no
    // selected option and the current plan would look wrong.
    final catalog = context.watch<PlanCatalogProvider>();
    final offered = [
      ...catalog.assignable,
      if (!catalog.assignable.any((p) => p.id == _planId) &&
          catalog.plans.any((p) => p.id == _planId))
        catalog.plans.firstWhere((p) => p.id == _planId),
    ];
    final quiet = consoleQuiet(context);

    return ConsoleEditor(
      title: 'Plan of ${widget.company.displayName}',
      saveLabel: 'Save plan',
      onSave: _save,
      saving: _saving,
      error: _error,
      children: [
        RadioGroup<String>(
          groupValue: _planId,
          onChanged: (v) => setState(() => _planId = v ?? _planId),
          child: Column(
            children: [
              for (final plan in offered)
                RadioListTile<String>(
                  value: plan.id,
                  enabled: !_saving,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    plan.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  subtitle: Text(_about(plan), style: quiet),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<PlanStatus>(
          initialValue: _status,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'State of the plan'),
          items: [
            for (final s in PlanStatus.values)
              DropdownMenuItem(
                value: s,
                child: Text(CompanyPlan.statusLabel(s)),
              ),
          ],
          onChanged: _saving
              ? null
              : (v) => setState(() => _status = v ?? _status),
        ),
        const SizedBox(height: 8),
        // The buttons go below the words where the two do not fit.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _trialEndsAt == null
                  ? 'No trial'
                  : 'Trial ends ${AppDates.day.format(_trialEndsAt!)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: _saving ? null : _pickTrialEnd,
                  child: Text(_trialEndsAt == null ? 'Set a day' : 'Change'),
                ),
                if (_trialEndsAt != null)
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => setState(() => _trialEndsAt = null),
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ],
        ),
        const ConsoleEditorPart(
          'Limits for this company only',
          hint:
              'Leave a field empty to keep the limit of the plan. Write -1 for '
              'no limit.',
        ),
        ConsoleLimitFields(
          field: (key) => TextField(
            controller: _overrides[key],
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(signed: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^-?\d*')),
            ],
            decoration: InputDecoration(
              labelText: PlanLimitKeys.labelOf(key),
              // The limit of the plan is there to see without a tap.
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: switch (selected.limitFor(key)) {
                null => 'Plan: no limit',
                final limit => 'Plan: ${consoleNumber(limit)}',
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _note,
          enabled: !_saving,
          decoration: const InputDecoration(
            labelText: 'Note: why this changed',
            helperText: 'The company reads this on its own plan page.',
          ),
          maxLines: 2,
        ),
      ],
    );
  }
}
