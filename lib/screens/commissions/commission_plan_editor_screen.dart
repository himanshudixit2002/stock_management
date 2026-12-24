import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/commission_plan_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/commission_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/auth_service.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_section.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart';
import '../budgets/widgets/named_field_row.dart';
import '../pos/widgets/pos_ui.dart' show plainNumber;

/// Writes or edits a commission scheme.
class CommissionPlanEditorScreen extends StatefulWidget {
  const CommissionPlanEditorScreen({super.key, this.plan});

  final CommissionPlanModel? plan;

  @override
  State<CommissionPlanEditorScreen> createState() =>
      _CommissionPlanEditorScreenState();
}

class _CommissionPlanEditorScreenState
    extends State<CommissionPlanEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _percent = TextEditingController();
  final _minimum = TextEditingController();
  final _notes = TextEditingController();

  CommissionBasis _basis = CommissionBasis.revenue;
  bool _includeUnpaid = false;
  bool _isActive = true;
  List<String> _userIds = [];
  List<CommissionRate> _rates = [];

  bool get _isEditing => widget.plan != null;

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    if (plan != null) {
      _name.text = plan.name;
      _percent.text = plan.defaultPercent.toString();
      _minimum.text = plan.minimumSaleValue == 0
          ? ''
          : plainNumber(plan.minimumSaleValue);
      _notes.text = plan.notes;
      _basis = plan.basis;
      _includeUnpaid = plan.includeUnpaid;
      _isActive = plan.isActive;
      _userIds = [...plan.userIds];
      _rates = [...plan.categoryRates];
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _percent.dispose();
    _minimum.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _addCategoryRate() async {
    final categories = context.read<CategoryProvider>().categories;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Which category?',
      items: [
        for (final category in categories)
          if (!_rates.any((r) => r.categoryId == category.id))
            PickerItem(
              value: category.id,
              label: category.name,
              leading: ProductAvatar(
                look: ProductLook.named(category.name),
                size: 36,
              ),
            ),
      ],
    );
    if (selected == null || !mounted) return;
    final category = categories.firstWhere((c) => c.id == selected);
    setState(() {
      _rates = [
        ..._rates,
        CommissionRate(
          categoryId: category.id,
          categoryName: category.name,
          percent: double.tryParse(_percent.text.trim()) ?? 0,
        ),
      ];
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final percent = double.tryParse(_percent.text.trim()) ?? 0;
    if (percent <= 0 && _rates.isEmpty) {
      showErrorSnackBar(context, 'Set a rate, or add a category rate.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<CommissionProvider>();
    final now = DateTime.now();
    final existing = widget.plan;

    final plan = CommissionPlanModel(
      id: existing?.id ?? '',
      name: _name.text.trim(),
      basis: _basis,
      defaultPercent: percent,
      categoryRates: _rates,
      userIds: _userIds,
      includeUnpaid: _includeUnpaid,
      minimumSaleValue: double.tryParse(_minimum.text.trim()) ?? 0,
      isActive: _isActive,
      effectiveFrom: existing?.effectiveFrom,
      effectiveTo: existing?.effectiveTo,
      notes: _notes.text.trim(),
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.updatePlan(plan)
        : (await provider.addPlan(plan)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Plan updated.' : 'Commission plan created.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  Future<void> _delete() async {
    final plan = widget.plan;
    if (plan == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this plan?',
      message:
          'Old reports use the plans you have now. If you delete a plan, old '
          'reports will change. Turn it off instead to keep them the same.',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<CommissionProvider>();
    final ok = await provider.deletePlan(plan.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Plan deleted.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Delete failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageCommissions,
      featureName: 'Commission Plans',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<CommissionProvider>().isBusy;
    final companyId = context.watch<SettingsProvider>().companyId;

    return AppScreenScaffold(
      icon: Icons.percent_rounded,
      title: _isEditing ? 'Edit Plan' : 'New Commission Plan',
      actions: [
        if (_isEditing)
          IconButton(
            onPressed: busy ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete',
          ),
      ],
      body: ResponsiveCenter(
        maxWidth: 720,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              FormSection(
                title: 'The plan',
                icon: Icons.percent_rounded,
                index: 0,
                gap: 14,
                children: [
                  TextFormField(
                    controller: _name,
                    decoration: const InputDecoration(
                      labelText: 'Plan name',
                      hintText: 'Counter team, Diwali push…',
                    ),
                    validator: (value) => (value?.trim().isEmpty ?? true)
                        ? 'Give the plan a name'
                        : null,
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final (label, basis) in const [
                            ('On sales', CommissionBasis.revenue),
                            ('On profit', CommissionBasis.margin),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _basis == basis,
                              onSelected: (_) => setState(() => _basis = basis),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _basis == CommissionBasis.revenue
                            ? 'A part (%) of the sale, after discount and without tax.'
                            : 'A part (%) of the profit. Profit is the sale price minus the cost '
                                  'price. A bigger discount means less commission.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    // The rate stays level with its neighbour, which has a line
                    // of help below.
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _percent,
                          decoration: const InputDecoration(
                            labelText: 'Commission %',
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _minimum,
                          decoration: InputDecoration(
                            labelText: 'Smallest sale',
                            helperText: 'Optional. Smaller ones do not count.',
                            prefixText: '${Money.symbolOf(context)} ',
                          ),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _includeUnpaid,
                    onChanged: (value) =>
                        setState(() => _includeUnpaid = value),
                    title: const Text('Count unpaid bills too'),
                    subtitle: Text(
                      _includeUnpaid
                          ? 'Commission counts when the invoice is made, paid or not.'
                          : 'Commission counts only on the money received. If half is paid, '
                                'half the commission counts.',
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _isActive,
                    onChanged: (value) => setState(() => _isActive = value),
                    title: const Text('Active'),
                  ),
                ],
              ),
              FormSection(
                title: 'Category rates',
                subtitle: 'Use a different rate for some categories',
                icon: Icons.category_rounded,
                index: 1,
                gap: 14,
                children: [
                  for (var i = 0; i < _rates.length; i++)
                    _RateEditor(
                      // Each category is here once, so its field goes with it
                      // when the one above is taken away.
                      key: ValueKey(_rates[i].categoryId),
                      rate: _rates[i],
                      onPercent: (percent) {
                        final next = [..._rates];
                        next[i] = next[i].copyWith(percent: percent);
                        _rates = next;
                      },
                      onRemove: () => setState(() {
                        final next = [..._rates]..removeAt(i);
                        _rates = next;
                      }),
                    ),
                  OutlinedButton.icon(
                    onPressed: _addCategoryRate,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add a category'),
                  ),
                ],
              ),
              FormSection(
                title: 'Who gets it',
                subtitle: 'If you choose nobody, it is for everybody',
                icon: Icons.people_rounded,
                index: 2,
                gap: 14,
                children: [
                  StreamBuilder<List<UserModel>>(
                    stream: companyId.isEmpty
                        ? const Stream.empty()
                        : AuthService().getAllUsers(companyId: companyId),
                    builder: (context, snapshot) {
                      final users = snapshot.data ?? const <UserModel>[];
                      if (users.isEmpty) {
                        return Text(
                          'No team members to choose from yet.',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppTheme.textSec(context),
                          ),
                        );
                      }
                      return Wrap(
                        spacing: 8,
                        children: [
                          for (final user in users)
                            FilterChip(
                              label: Text(
                                user.name.isEmpty ? user.email : user.name,
                              ),
                              selected: _userIds.contains(user.uid),
                              onSelected: (selected) => setState(() {
                                _userIds = selected
                                    ? [..._userIds, user.uid]
                                    : (_userIds..remove(user.uid)).toList();
                              }),
                            ),
                        ],
                      );
                    },
                  ),
                  TextFormField(
                    controller: _notes,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optional)',
                      alignLabelWithHint: true,
                    ),
                    maxLines: 2,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ShimmerButton(
                label: busy
                    ? 'Saving…'
                    : _isEditing
                    ? 'Save changes'
                    : 'Create plan',
                onPressed: busy ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One category and the rate for it.
class _RateEditor extends StatelessWidget {
  const _RateEditor({
    super.key,
    required this.rate,
    required this.onPercent,
    required this.onRemove,
  });

  final CommissionRate rate;
  final ValueChanged<double> onPercent;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final percent = rate.percent;
    return NamedFieldRow(
      picture: ProductAvatar(
        look: ProductLook.named(rate.categoryName),
        size: 40,
      ),
      name: rate.categoryName,
      fieldWidth: 88,
      onRemove: onRemove,
      field: TextFormField(
        initialValue: percent == percent.roundToDouble()
            ? '${percent.round()}'
            : '$percent',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.center,
        decoration: const InputDecoration(labelText: '%', isDense: true),
        onChanged: (value) => onPercent(double.tryParse(value) ?? 0),
      ),
    );
  }
}
