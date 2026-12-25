import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/expense_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/day_book_service.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/money_input.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/searchable_picker.dart';
import '../../utils/date_formats.dart';

/// Records or edits one operating expense.
class ExpenseEditorScreen extends StatefulWidget {
  const ExpenseEditorScreen({super.key, this.expense});

  final ExpenseModel? expense;

  @override
  State<ExpenseEditorScreen> createState() => _ExpenseEditorScreenState();
}

class _ExpenseEditorScreenState extends State<ExpenseEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _tax = TextEditingController();
  final _reference = TextEditingController();
  final _customCategory = TextEditingController();
  final _notes = TextEditingController();

  ExpenseCategory _category = ExpenseCategory.rent;
  ExpenseStatus _status = ExpenseStatus.paid;

  /// How it was paid: one of [DayBookService.standardAccounts].
  String _way = 'cash';
  DateTime _date = DateTime.now();
  String _vendorId = '';
  String _vendorName = '';
  bool _isRecurring = false;

  /// Cash, and it was taken from the drawer. The evening counts with that.
  bool _fromDrawer = true;
  bool get _isCash => _status == ExpenseStatus.paid && _way == 'cash';

  bool get _isEditing => widget.expense != null;

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;
    if (expense != null) {
      _amount.text = expense.amount.toStringAsFixed(2);
      _tax.text = expense.taxAmount == 0
          ? ''
          : expense.taxAmount.toStringAsFixed(2);
      _reference.text = expense.reference;
      _customCategory.text = expense.customCategory;
      _way = DayBookService.normalizeAccount(expense.paymentMethod);
      _notes.text = expense.notes;
      _category = expense.category;
      _status = expense.status;
      _fromDrawer = expense.fromDrawer ?? true;
      _date = expense.expenseDate;
      _vendorId = expense.vendorId;
      _vendorName = expense.vendorName;
      _isRecurring = expense.isRecurring;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _tax.dispose();
    _reference.dispose();
    _customCategory.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickVendor() async {
    final vendors = context.read<VendorProvider>().vendors;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Who was paid?',
      selectedValue: _vendorId.isEmpty ? null : _vendorId,
      items: [
        for (final v in vendors)
          PickerItem(
            value: v.id,
            label: v.name,
            subtitle: v.phone,
            leading: LetterBlock(v.name, size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final vendor = context.read<VendorProvider>().vendors.firstWhere(
      (v) => v.id == selected,
    );
    setState(() {
      _vendorId = vendor.id;
      _vendorName = vendor.name;
    });
  }

  Future<void> _pickDate() async {
    final earliest = DateTime(DateTime.now().year - 3);
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: _date.isBefore(earliest) ? _date : earliest,
      lastDate: DateTime(DateTime.now().year + 1),
    );
    if (picked != null && mounted) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final amount = readAmount(_amount.text) ?? 0;
    if (amount <= 0) {
      showErrorSnackBar(context, 'Enter the amount this cost.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<ExpenseProvider>();
    final now = DateTime.now();
    final existing = widget.expense;

    final expense = ExpenseModel(
      id: existing?.id ?? '',
      reference: _reference.text.trim(),
      category: _category,
      customCategory: _category == ExpenseCategory.other
          ? _customCategory.text.trim()
          : '',
      vendorId: _vendorId,
      vendorName: _vendorName,
      amount: amount,
      taxAmount: readAmount(_tax.text) ?? 0,
      status: _status,
      // Kept as it was written unless another one is chosen.
      paymentMethod:
          existing != null &&
              DayBookService.normalizeAccount(existing.paymentMethod) == _way
          ? existing.paymentMethod
          : _way,
      expenseDate: _date,
      paidAt: _status == ExpenseStatus.paid ? _paidAt(existing, now) : null,
      notes: _notes.text.trim(),
      isRecurring: _isRecurring,
      fromDrawer: _isCash && _fromDrawer,
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.updateExpense(expense)
        : (await provider.addExpense(expense)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Expense updated.' : 'Expense recorded.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  /// The money left on the day of the expense. Rent written down on Friday for
  /// Monday stood in Friday's Day book.
  DateTime _paidAt(ExpenseModel? existing, DateTime now) {
    final paid = existing?.paidAt;
    // Paid later than it was made: that day was said, or was today, and stays
    // unless the date is changed.
    if (paid != null && DateUtils.isSameDay(existing!.expenseDate, _date)) {
      return paid;
    }
    return DateUtils.isSameDay(_date, now)
        ? now
        : DateTime(_date.year, _date.month, _date.day, 12);
  }

  Future<void> _delete() async {
    final expense = widget.expense;
    if (expense == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this expense?',
      message:
          'It will also go from the month totals and from any budget that '
          'uses them.',
    );
    if (!confirmed || !mounted) return;
    final provider = context.read<ExpenseProvider>();
    final ok = await provider.deleteExpense(expense.id);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Expense deleted.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Delete failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageExpenses,
      featureName: 'Expenses',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<ExpenseProvider>().isBusy;
    final symbol = Money.symbolOf(context);

    final kind = DropdownButtonFormField<ExpenseCategory>(
      initialValue: _category,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Kind of expense'),
      items: [
        for (final category in ExpenseCategory.values)
          DropdownMenuItem(
            value: category,
            child: Text(
              ExpenseModel.categoryLabelOf(category),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: (value) {
        if (value != null) setState(() => _category = value);
      },
    );
    final ownName = TextFormField(
      controller: _customCategory,
      decoration: const InputDecoration(
        labelText: 'Give it a name',
        hintText: 'Cleaning, subscriptions, licence fees…',
        helperText:
            'Use the same name next month. Then they are added together.',
      ),
    );
    final paidTo = EntityPickerField(
      label: 'Paid to (optional)',
      icon: Icons.store_rounded,
      placeholder: 'Choose a supplier',
      value: _vendorName.isEmpty ? null : _vendorName,
      leading: LetterBlock(_vendorName, size: 36),
      onTap: _pickVendor,
      onClear: _vendorId.isEmpty
          ? null
          : () => setState(() {
              _vendorId = '';
              _vendorName = '';
            }),
    );
    final number = TextFormField(
      controller: _reference,
      decoration: const InputDecoration(
        labelText: 'Bill or voucher number (optional)',
      ),
    );
    final amounts = Row(
      // The amount stays level with the tax, which has a line of help below.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: TextFormField(
            controller: _amount,
            decoration: InputDecoration(
              labelText: 'Amount',
              prefixText: '$symbol ',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInput,
            validator: (value) {
              final parsed = readAmount(value ?? '');
              if (parsed == null || parsed <= 0) return 'Enter an amount';
              return null;
            },
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: TextFormField(
            controller: _tax,
            decoration: InputDecoration(
              labelText: 'Tax (optional)',
              helperText: 'Not part of the amount',
              prefixText: '$symbol ',
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: amountInput,
          ),
        ),
      ],
    );
    final date = InkWell(
      onTap: _pickDate,
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Date',
          suffixIcon: Icon(Icons.calendar_today_rounded, size: 18),
        ),
        child: Text(
          AppDates.day.format(_date),
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    );
    final paidOrNot = Wrap(
      spacing: 8,
      children: [
        for (final (label, status) in const [
          ('Paid', ExpenseStatus.paid),
          ('Not paid yet', ExpenseStatus.unpaid),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _status == status,
            onSelected: (_) => setState(() => _status = status),
          ),
      ],
    );
    final how = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How was it paid?',
          style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final way in DayBookService.standardAccounts)
              ChoiceChip(
                label: Text(DayBookService.accountLabel(way)),
                selected: _way == way,
                onSelected: (_) => setState(() => _way = way),
              ),
          ],
        ),
        if (_isCash)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _fromDrawer,
            onChanged: (value) => setState(() => _fromDrawer = value),
            title: const Text('Taken out of the drawer'),
            subtitle: const Text(
              'Switch it off when the money came from your own pocket.',
            ),
          ),
      ],
    );
    final again = SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: _isRecurring,
      onChanged: (value) => setState(() => _isRecurring = value),
      title: const Text('This comes again and again'),
      subtitle: const Text(
        'Only a note for you. The app does not add it by itself.',
      ),
    );
    final notes = TextFormField(
      controller: _notes,
      decoration: const InputDecoration(
        labelText: 'Notes (optional)',
        alignLabelWithHint: true,
      ),
      maxLines: 2,
    );
    final button = ShimmerButton(
      label: busy
          ? 'Saving…'
          : _isEditing
          ? 'Save changes'
          : 'Save expense',
      onPressed: busy ? null : _save,
    );
    // Beside the list the form is longer than the window, and the button would
    // be under its edge.
    final pinned = Desk.inPane(context) && !FormSides.fitsIn(context);
    final save = [
      if (!pinned) button,
      const SizedBox(height: 10),
      Text(
        'It is also counted in Profit and loss.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
      ),
    ];
    final wide = FormSides.fitsIn(context);

    return AppScreenScaffold(
      icon: Icons.account_balance_wallet_rounded,
      title: _isEditing ? 'Edit Expense' : 'New Expense',
      maxWidth: FormSides.widest,
      bottomNavigationBar: pinned
          ? BottomActionBar(
              maxWidth: double.infinity,
              minimum: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: button,
            )
          : null,
      actions: [
        if (_isEditing)
          IconButton(
            onPressed: busy ? null : _delete,
            icon: const Icon(Icons.delete_outline_rounded),
            tooltip: 'Delete',
          ),
      ],
      body: Form(
        key: _formKey,
        child: wide
            ? FormSides(
                main: [
                  FormSection(
                    title: 'What it was for',
                    icon: Icons.category_rounded,
                    gap: 14,
                    children: [
                      if (_category == ExpenseCategory.other)
                        ResponsiveFormRow(children: [kind, ownName])
                      else
                        kind,
                      paidTo,
                      number,
                    ],
                  ),
                  FormSection(
                    title: 'How much',
                    icon: Icons.payments_rounded,
                    index: 1,
                    gap: 14,
                    children: [
                      amounts,
                      if (_status == ExpenseStatus.paid)
                        ResponsiveFormRow(children: [date, how])
                      else
                        date,
                    ],
                  ),
                ],
                side: [
                  _buildTotal(symbol, paidOrNot),
                  const SizedBox(height: 14),
                  ...save,
                  const SizedBox(height: 18),
                  FormSection(
                    title: 'Notes',
                    gap: 10,
                    children: [again, notes],
                  ),
                ],
              )
            : ResponsiveCenter(
                maxWidth: 720,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                  children: [
                    FormSection(
                      title: 'What it was for',
                      icon: Icons.category_rounded,
                      index: 0,
                      gap: 14,
                      children: [
                        kind,
                        if (_category == ExpenseCategory.other) ownName,
                        paidTo,
                        number,
                      ],
                    ),
                    FormSection(
                      title: 'How much',
                      icon: Icons.payments_rounded,
                      index: 1,
                      gap: 14,
                      children: [
                        amounts,
                        date,
                        paidOrNot,
                        if (_status == ExpenseStatus.paid) how,
                        again,
                        notes,
                      ],
                    ),
                    const SizedBox(height: 4),
                    ...save,
                  ],
                ),
              ),
      ),
    );
  }

  /// What it comes to with the tax, while it is typed, and whether it is paid.
  Widget _buildTotal(String symbol, Widget paidOrNot) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Total', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        ListenableBuilder(
          listenable: Listenable.merge([_amount, _tax]),
          builder: (context, _) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.withSymbol(
                symbol,
                (double.tryParse(_amount.text.trim()) ?? 0) +
                    (double.tryParse(_tax.text.trim()) ?? 0),
              ),
              style: AppTheme.display(30, color: AppTheme.textPri(context)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        paidOrNot,
      ],
    ),
  );
}
