import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../providers/customer_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/validators.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/success_overlay.dart';
import 'form_check.dart';

class AddEditCustomerScreen extends StatefulWidget {
  final CustomerModel? customer;

  const AddEditCustomerScreen({super.key, this.customer});

  @override
  State<AddEditCustomerScreen> createState() => _AddEditCustomerScreenState();
}

class _AddEditCustomerScreenState extends State<AddEditCustomerScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _emailController;
  late final TextEditingController _phoneController;
  late final TextEditingController _addressController;
  late final TextEditingController _companyController;
  late final TextEditingController _gstinController;
  late final TextEditingController _notesController;
  late final TextEditingController _creditLimitController;
  late final TextEditingController _paymentTermsController;
  String _stateCode = '';
  bool _creditHold = false;
  bool _isLoading = false;
  bool _isActive = true;

  bool get _isEditing => widget.customer != null;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.customer?.name ?? '');
    _emailController = TextEditingController(
      text: widget.customer?.email ?? '',
    );
    _phoneController = TextEditingController(
      text: widget.customer?.phone ?? '',
    );
    _addressController = TextEditingController(
      text: widget.customer?.address ?? '',
    );
    _companyController = TextEditingController(
      text: widget.customer?.company ?? '',
    );
    _gstinController = TextEditingController(
      text: widget.customer?.gstin ?? '',
    );
    _stateCode = GstHelpers.stateCodeOf(widget.customer?.state ?? '');
    _notesController = TextEditingController(
      text: widget.customer?.notes ?? '',
    );
    _isActive = widget.customer?.isActive ?? true;
    // Blank rather than "0" when unset: a limit of zero means no limit here,
    // and showing a zero invites somebody to read it as "no credit".
    _creditLimitController = TextEditingController(
      text: (widget.customer?.creditLimit ?? 0) == 0
          ? ''
          : widget.customer!.creditLimit.toStringAsFixed(0),
    );
    _paymentTermsController = TextEditingController(
      text: (widget.customer?.paymentTermDays ?? 0) == 0
          ? ''
          : '${widget.customer!.paymentTermDays}',
    );
    _creditHold = widget.customer?.creditHold ?? false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _companyController.dispose();
    _gstinController.dispose();
    _notesController.dispose();
    _creditLimitController.dispose();
    _paymentTermsController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!checkForm(_formKey)) return;
    setState(() => _isLoading = true);

    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      setState(() => _isLoading = false);
      return;
    }

    // Credit terms are a separate grant from editing a customer's contact
    // details, so a user without it saves the terms unchanged rather than
    // silently clearing them.
    final canSetCredit = user.hasPermission(AppPermissions.manageCreditLimits);

    final now = DateTime.now();
    final customer = CustomerModel(
      id: widget.customer?.id ?? '',
      name: _nameController.text.trim(),
      email: _emailController.text.trim(),
      phone: _phoneController.text.trim(),
      address: _addressController.text.trim(),
      company: _companyController.text.trim(),
      gstin: _gstinController.text.trim().toUpperCase(),
      state: _stateCode,
      notes: _notesController.text.trim(),
      totalOrders: widget.customer?.totalOrders ?? 0,
      totalSpent: widget.customer?.totalSpent ?? 0,
      creditLimit: canSetCredit
          ? (double.tryParse(_creditLimitController.text.trim()) ?? 0)
          : (widget.customer?.creditLimit ?? 0),
      paymentTermDays: canSetCredit
          ? (int.tryParse(_paymentTermsController.text.trim()) ?? 0)
          : (widget.customer?.paymentTermDays ?? 0),
      creditHold: canSetCredit
          ? _creditHold
          : (widget.customer?.creditHold ?? false),
      isActive: _isActive,
      createdAt: widget.customer?.createdAt ?? now,
      updatedAt: now,
      createdBy: widget.customer?.createdBy ?? user.uid,
      createdByName: widget.customer?.createdByName ?? user.name,
    );

    String? newId;
    bool success;
    if (_isEditing) {
      success = await context.read<CustomerProvider>().updateCustomer(customer);
    } else {
      final result = await context.read<CustomerProvider>().addCustomer(
        customer,
      );
      success = result != null;
      newId = result?.id;
    }

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (success) {
      HapticFeedback.mediumImpact();
      showSuccessOverlay(
        context,
        message: _isEditing ? 'Customer updated' : 'Customer added',
        popResult: newId,
      );
    } else {
      showErrorSnackBar(
        context,
        context.read<CustomerProvider>().errorMessage ?? 'Operation failed',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: _isEditing
          ? AppPermissions.editCustomers
          : AppPermissions.addCustomers,
      featureName: _isEditing ? 'Edit Customer' : 'Add Customer',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final canSetCredit =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.manageCreditLimits,
        ) ==
        true;
    final desk = FormSides.fitsIn(context);
    return PageScaffold(
      maxWidth: FormSides.widest,
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: _isEditing ? Icons.edit_rounded : Icons.person_add_rounded,
          color: AppTheme.primaryColor,
          title: _isEditing ? 'Edit Customer' : 'Add Customer',
        ),
      ),
      body: desk
          // Each half in one piece: a field that scrolled out of a list would
          // not be looked at when it is saved.
          ? Form(
              key: _formKey,
              child: FormSides(
                main: [
                  Column(children: [_whoSection(), _addressSection()]),
                ],
                side: [
                  _saveButton(),
                  const SizedBox(height: 18),
                  Column(
                    children: [
                      if (canSetCredit) _creditSection(),
                      _moreSection(),
                    ],
                  ),
                ],
              ),
            )
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.formMaxWidth(context),
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _whoSection(),
                        _addressSection(),
                        if (canSetCredit) _creditSection(),
                        _moreSection(),
                        const SizedBox(height: 8),
                        _saveButton(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _saveButton() => ShimmerButton(
    label: _isLoading
        ? 'Saving…'
        : _isEditing
        ? 'Save Changes'
        : 'Add Customer',
    icon: _isLoading ? null : Icons.check_rounded,
    onPressed: _isLoading ? null : _save,
  );

  Widget _whoSection() => FormSection(
    title: 'Who',
    icon: Icons.person_rounded,
    children: [
      _row([
        TextFormField(
          controller: _nameController,
          // On a phone the keyboard would jump up over the page.
          autofocus: !_isEditing && FormSides.fitsIn(context),
          decoration: const InputDecoration(labelText: 'Name *'),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: (v) {
            if (v == null || v.trim().isEmpty) {
              return 'Name is required';
            }
            return null;
          },
        ),
        TextFormField(
          controller: _phoneController,
          decoration: const InputDecoration(labelText: 'Phone *'),
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          validator: validateRequiredPhone,
        ),
      ]),
      _row([
        TextFormField(
          controller: _companyController,
          decoration: const InputDecoration(labelText: 'Shop or company'),
          textInputAction: TextInputAction.next,
        ),
        TextFormField(
          controller: _emailController,
          decoration: const InputDecoration(labelText: 'Email'),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          validator: (v) {
            if (v != null && v.isNotEmpty && !v.contains('@')) {
              return 'Enter a valid email';
            }
            return null;
          },
        ),
      ]),
    ],
  );

  Widget _addressSection() => FormSection(
    title: 'Address and GST',
    icon: Icons.location_on_rounded,
    accent: AppTheme.infoColor,
    index: 1,
    children: [
      TextFormField(
        controller: _addressController,
        decoration: const InputDecoration(labelText: 'Address'),
        maxLines: 2,
      ),
      _row([
        TextFormField(
          controller: _gstinController,
          decoration: const InputDecoration(labelText: 'GST number'),
          textCapitalization: TextCapitalization.characters,
          onChanged: (v) {
            final code = GstHelpers.stateCodeOf(v);
            if (code.isNotEmpty && _stateCode.isEmpty) {
              setState(() => _stateCode = code);
            }
          },
          validator: (v) {
            final trimmed = v?.trim().toUpperCase() ?? '';
            if (trimmed.isEmpty) return null;
            return GstHelpers.isValidGstin(trimmed)
                ? null
                : 'Enter a valid 15-character GSTIN';
          },
        ),
        DropdownButtonFormField<String>(
          initialValue: GstHelpers.stateCodes.containsKey(_stateCode)
              ? _stateCode
              : '',
          // Some state names are wider than a phone.
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'State (for GST)'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Not set')),
            for (final entry in GstHelpers.stateCodes.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(
                  '${entry.key} - ${entry.value}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _stateCode = v ?? ''),
        ),
      ]),
    ],
  );

  Widget _creditSection() => FormSection(
    title: 'Selling on credit',
    icon: Icons.credit_score_rounded,
    accent: AppTheme.successColor,
    index: 2,
    children: [
      _row([
        TextFormField(
          controller: _creditLimitController,
          decoration: const InputDecoration(
            labelText: 'Credit limit',
            helperText: 'Leave empty for no limit',
          ),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        TextFormField(
          controller: _paymentTermsController,
          decoration: const InputDecoration(
            labelText: 'Days to pay',
            helperText: 'Leave empty to use your usual days',
          ),
          keyboardType: TextInputType.number,
        ),
      ]),
      SwitchListTile(
        title: const Text('Stop credit'),
        subtitle: const Text('No more sales on credit, whatever the limit is'),
        value: _creditHold,
        onChanged: (v) => setState(() => _creditHold = v),
        activeTrackColor: AppTheme.danger(context),
        contentPadding: EdgeInsets.zero,
      ),
    ],
  );

  Widget _moreSection() => FormSection(
    title: 'Notes',
    icon: Icons.sticky_note_2_rounded,
    accent: AppTheme.warningColor,
    index: 3,
    children: [
      TextFormField(
        controller: _notesController,
        decoration: const InputDecoration(
          labelText: 'Anything to remember about them',
        ),
        maxLines: 2,
      ),
      if (_isEditing)
        SwitchListTile(
          title: const Text('Active'),
          subtitle: const Text('You can choose this customer on a bill'),
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
          contentPadding: EdgeInsets.zero,
        ),
    ],
  );

  Widget _row(List<Widget> fields) =>
      ResponsiveFormRow(stackedSpacing: AppTheme.spacingMD, children: fields);
}
