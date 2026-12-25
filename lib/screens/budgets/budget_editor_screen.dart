import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/budget_model.dart';
import '../../models/expense_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/budget_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/searchable_picker.dart';
import '../expenses/widgets/expense_toy.dart';
import '../pos/widgets/pos_ui.dart' show plainNumber;
import 'widgets/budget_line_toy.dart';
import 'widgets/named_field_row.dart';

/// Writes or edits a period budget.
class BudgetEditorScreen extends StatefulWidget {
  const BudgetEditorScreen({super.key, this.budget});

  final BudgetModel? budget;

  @override
  State<BudgetEditorScreen> createState() => _BudgetEditorScreenState();
}

class _BudgetEditorScreenState extends State<BudgetEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _notes = TextEditingController();

  BudgetPeriod _period = BudgetPeriod.month;
  late DateTime _periodStart = BudgetModel.normalizeStart(
    DateTime.now(),
    BudgetPeriod.month,
  );
  List<BudgetLine> _lines = [];
  bool _isActive = true;

  bool get _isEditing => widget.budget != null;

  @override
  void initState() {
    super.initState();
    final budget = widget.budget;
    if (budget != null) {
      _name.text = budget.name;
      _notes.text = budget.notes;
      _period = budget.period;
      _periodStart = budget.periodStart;
      _lines = [...budget.lines];
      _isActive = budget.isActive;
    } else {
      // A budget with nothing in it measures nothing, so the two lines every
      // workspace has are there from the start.
      _lines = const [
        BudgetLine(type: BudgetLineType.revenue, label: 'Sales'),
        BudgetLine(type: BudgetLineType.purchases, label: 'Purchases'),
      ];
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickPeriodStart() async {
    final earliest = DateTime(DateTime.now().year - 3);
    final picked = await showDatePicker(
      context: context,
      initialDate: _periodStart,
      firstDate: _periodStart.isBefore(earliest) ? _periodStart : earliest,
      lastDate: DateTime(DateTime.now().year + 3),
      helpText: 'Any day inside the period',
    );
    if (picked != null && mounted) {
      setState(() {
        _periodStart = BudgetModel.normalizeStart(picked, _period);
      });
    }
  }

  Future<void> _addExpenseLine() async {
    final selected = await showSearchablePicker(
      context: context,
      title: 'Which expense?',
      items: [
        const PickerItem(
          value: '',
          label: 'All expenses together',
          subtitle: 'One amount for everything',
          leading: ExpenseToy(category: null, size: 36),
        ),
        for (final category in ExpenseCategory.values)
          PickerItem(
            value: ExpenseModel.categoryToString(category),
            label: ExpenseModel.categoryLabelOf(category),
            leading: ExpenseToy(category: category, size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final key = 'expense:$selected';
    if (_lines.any((l) => l.key == key)) {
      showInfoSnackBar(context, 'That one is already in the plan.');
      return;
    }
    setState(() {
      _lines = [
        ..._lines,
        BudgetLine(
          type: BudgetLineType.expense,
          categoryKey: selected,
          label: selected.isEmpty
              ? 'Operating expenses'
              : ExpenseModel.savedLabelOf(
                  ExpenseModel.categoryFromString(selected),
                ),
        ),
      ];
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final lines = _lines.where((l) => l.amount > 0).toList();
    if (lines.isEmpty) {
      showErrorSnackBar(context, 'Write an amount for at least one.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<BudgetProvider>();
    final now = DateTime.now();
    final existing = widget.budget;

    final budget = BudgetModel(
      id: existing?.id ?? '',
      name: _name.text.trim(),
      period: _period,
      periodStart: BudgetModel.normalizeStart(_periodStart, _period),
      lines: lines,
      isActive: _isActive,
      notes: _notes.text.trim(),
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.updateBudget(budget)
        : (await provider.addBudget(budget)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Budget updated.' : 'Budget set.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  Future<void> _delete() async {
    final budget = widget.budget;
    if (budget == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this budget?',
      message:
          'Nothing else changes. Your sales and expenses stay as they are.',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<BudgetProvider>();
    final ok = await provider.deleteBudget(budget.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Budget deleted.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Delete failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageBudgets,
      featureName: 'Budgets',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<BudgetProvider>().isBusy;
    final symbol = Money.symbolOf(context);
    final preview = BudgetModel(
      id: '',
      name: '',
      period: _period,
      periodStart: BudgetModel.normalizeStart(_periodStart, _period),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final name = TextFormField(
      controller: _name,
      decoration: const InputDecoration(
        labelText: 'Name',
        hintText: 'December plan, Diwali season…',
      ),
      validator: (value) =>
          (value?.trim().isEmpty ?? true) ? 'Give the budget a name' : null,
    );
    final periods = Wrap(
      spacing: 8,
      children: [
        for (final (label, period) in const [
          ('Month', BudgetPeriod.month),
          ('3 months', BudgetPeriod.quarter),
          ('Year', BudgetPeriod.year),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _period == period,
            onSelected: (_) => setState(() {
              _period = period;
              _periodStart = BudgetModel.normalizeStart(_periodStart, _period);
            }),
          ),
      ],
    );
    final start = InkWell(
      onTap: _pickPeriodStart,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: switch (_period) {
            BudgetPeriod.month => 'Which month',
            BudgetPeriod.quarter => 'Which 3 months',
            BudgetPeriod.year => 'Which year',
          },
          suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
        ),
        child: Text(
          preview.periodLabel,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
    final active = SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _isActive,
      onChanged: (value) => setState(() => _isActive = value),
      title: const Text('Active'),
    );
    final lines = [
      for (var i = 0; i < _lines.length; i++)
        _LineEditor(
          // Each kind is in a budget once, so its field goes with
          // it when the one above is taken away.
          key: ValueKey(_lines[i].key),
          line: _lines[i],
          symbol: symbol,
          onAmount: (amount) {
            final next = [..._lines];
            next[i] = next[i].copyWith(amount: amount);
            // Also for the sums beside it on a computer.
            setState(() => _lines = next);
          },
          onRemove: () => setState(() {
            final next = [..._lines]..removeAt(i);
            _lines = next;
          }),
        ),
      OutlinedButton.icon(
        onPressed: _addExpenseLine,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add an expense'),
      ),
      Text(
        'Sales come from your bills, without tax. Buying comes from the '
        'bills of your suppliers, and from lists you sent that have no bill '
        'yet. Expenses come from the expenses you saved.',
        style: TextStyle(
          fontSize: 12.5,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
    ];
    final notes = TextFormField(
      controller: _notes,
      decoration: const InputDecoration(
        labelText: 'Notes (optional)',
        alignLabelWithHint: true,
      ),
      maxLines: 2,
    );
    final save = ShimmerButton(
      label: busy
          ? 'Saving…'
          : _isEditing
          ? 'Save changes'
          : 'Save budget',
      onPressed: busy ? null : _save,
    );

    return AppScreenScaffold(
      icon: Icons.donut_small_rounded,
      title: _isEditing ? 'Edit Budget' : 'New Budget',
      actions: [
        if (_isEditing)
          IconButton(
            onPressed: busy ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete',
          ),
      ],
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides.fitsIn(context)
            ? FormSides(
                main: [
                  FormSection(
                    title: 'For which time',
                    icon: Icons.event_rounded,
                    gap: 14,
                    children: [
                      ResponsiveFormRow(children: [name, start]),
                      periods,
                    ],
                  ),
                  FormSection(
                    title: 'Your plan',
                    subtitle: 'The app compares it with what really happens',
                    icon: Icons.savings_rounded,
                    index: 1,
                    gap: 14,
                    children: lines,
                  ),
                ],
                side: [
                  _buildResult(symbol),
                  const SizedBox(height: 14),
                  save,
                  const SizedBox(height: 16),
                  FormSection(
                    title: 'Notes',
                    gap: 10,
                    children: [notes, active],
                  ),
                ],
              )
            : ResponsiveCenter(
                maxWidth: 720,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    FormSection(
                      title: 'For which time',
                      icon: Icons.event_rounded,
                      index: 0,
                      gap: 14,
                      children: [name, periods, start, active],
                    ),
                    FormSection(
                      title: 'Your plan',
                      subtitle: 'The app compares it with what really happens',
                      icon: Icons.savings_rounded,
                      index: 1,
                      gap: 14,
                      children: [...lines, notes],
                    ),
                    const SizedBox(height: 4),
                    save,
                  ],
                ),
              ),
      ),
    );
  }

  /// What is left of the planned sales after the planned spending, while the
  /// amounts are typed.
  Widget _buildResult(String symbol) {
    final sales = _lines
        .where((l) => !l.isSpend)
        .fold(0.0, (sum, l) => sum + l.amount);
    final spending = _lines
        .where((l) => l.isSpend)
        .fold(0.0, (sum, l) => sum + l.amount);
    Widget row(String label, double amount) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            Money.withSymbol(symbol, amount),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              fontFeatures: AppTheme.tabular,
              color: AppTheme.textPri(context),
            ),
          ),
        ],
      ),
    );
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Planned result', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.withSymbol(symbol, sales - spending),
              style: AppTheme.display(30, color: AppTheme.textPri(context)),
            ),
          ),
          Divider(height: 23, color: AppTheme.dividerC(context)),
          row('Sales', sales),
          row('Spending', spending),
        ],
      ),
    );
  }
}

/// One part of the plan and the amount for it.
class _LineEditor extends StatelessWidget {
  const _LineEditor({
    super.key,
    required this.line,
    required this.symbol,
    required this.onAmount,
    required this.onRemove,
  });

  final BudgetLine line;
  final String symbol;
  final ValueChanged<double> onAmount;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return NamedFieldRow(
      picture: BudgetLineToy(line),
      name: line.displayLabel,
      fieldWidth: 116,
      onRemove: onRemove,
      field: TextFormField(
        initialValue: line.amount == 0 ? '' : plainNumber(line.amount),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.end,
        decoration: InputDecoration(
          labelText: 'Amount',
          isDense: true,
          prefixText: symbol,
        ),
        onChanged: (value) => onAmount(double.tryParse(value) ?? 0),
      ),
    );
  }
}
