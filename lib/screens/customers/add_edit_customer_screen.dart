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
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/success_overlay.dart';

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
    if (!_formKey.currentState!.validate()) return;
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
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: _isEditing ? Icons.edit_rounded : Icons.person_add_rounded,
          color: AppTheme.primaryColor,
          title: _isEditing ? 'Edit Customer' : 'Add Customer',
        ),
      ),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: Responsive.formMaxWidth(context),
            ),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(Responsive.horizontalPadding(context)),
              child: GlassPanel(
                borderRadius: 20,
                padding: const EdgeInsets.all(20),
                useContentVariant: true,
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ResponsiveFormRow(
                        children: [
                          TextFormField(
                            controller: _nameController,
                            decoration: const InputDecoration(
                              labelText: 'Name *',
                              prefixIcon: Icon(Icons.person_rounded),
                            ),
                            textCapitalization: TextCapitalization.words,
                            validator: (v) {
                              if (v == null || v.trim().isEmpty) {
                                return 'Name is required';
                              }
                              return null;
                            },
                          ),
                          TextFormField(
                            controller: _companyController,
                            decoration: const InputDecoration(
                              labelText: 'Company',
                              prefixIcon: Icon(Icons.business_rounded),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      ResponsiveFormRow(
                        children: [
                          TextFormField(
                            controller: _emailController,
                            decoration: const InputDecoration(
                              labelText: 'Email',
                              prefixIcon: Icon(Icons.email_rounded),
                            ),
                            keyboardType: TextInputType.emailAddress,
                            validator: (v) {
                              if (v != null &&
                                  v.isNotEmpty &&
                                  !v.contains('@')) {
                                return 'Enter a valid email';
                              }
                              return null;
                            },
                          ),
                          TextFormField(
                            controller: _phoneController,
                            decoration: const InputDecoration(
                              labelText: 'Phone *',
                              prefixIcon: Icon(Icons.phone_rounded),
                            ),
                            keyboardType: TextInputType.phone,
                            validator: validateRequiredPhone,
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _addressController,
                        decoration: const InputDecoration(
                          labelText: 'Address',
                          prefixIcon: Icon(Icons.location_on_rounded),
                        ),
                        maxLines: 2,
                      ),
                      const SizedBox(height: 16),
                      ResponsiveFormRow(
                        children: [
                          TextFormField(
                            controller: _gstinController,
                            decoration: const InputDecoration(
                              labelText: 'GSTIN (optional)',
                              prefixIcon: Icon(Icons.badge_rounded),
                            ),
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
                            initialValue:
                                GstHelpers.stateCodes.containsKey(_stateCode)
                                ? _stateCode
                                : '',
                            decoration: const InputDecoration(
                              labelText: 'State (Place of Supply)',
                              prefixIcon: Icon(Icons.map_rounded),
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Not set'),
                              ),
                              for (final entry in GstHelpers.stateCodes.entries)
                                DropdownMenuItem(
                                  value: entry.key,
                                  child: Text('${entry.key} - ${entry.value}'),
                                ),
                            ],
                            onChanged: (v) =>
                                setState(() => _stateCode = v ?? ''),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _notesController,
                        decoration: const InputDecoration(
                          labelText: 'Notes',
                          prefixIcon: Icon(Icons.note_rounded),
                        ),
                        maxLines: 2,
                      ),
                      if (context
                              .watch<AuthProvider>()
                              .currentUser
                              ?.hasPermission(
                                AppPermissions.manageCreditLimits,
                              ) ==
                          true) ...[
                        const SizedBox(height: 20),
                        Text(
                          'Credit terms',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ResponsiveFormRow(
                          children: [
                            TextFormField(
                              controller: _creditLimitController,
                              decoration: const InputDecoration(
                                labelText: 'Credit limit',
                                helperText: 'Blank means no limit',
                                prefixIcon: Icon(Icons.credit_score_rounded),
                              ),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                            ),
                            TextFormField(
                              controller: _paymentTermsController,
                              decoration: const InputDecoration(
                                labelText: 'Payment terms (days)',
                                helperText:
                                    'If empty, the business setting is used',
                                prefixIcon: Icon(Icons.event_rounded),
                              ),
                              keyboardType: TextInputType.number,
                            ),
                          ],
                        ),
                        SwitchListTile(
                          title: const Text(
                            'Credit hold',
                            style: TextStyle(fontWeight: FontWeight.w500),
                          ),
                          subtitle: const Text(
                            'No more credit sales for this customer, whatever the limit is',
                          ),
                          value: _creditHold,
                          onChanged: (v) => setState(() => _creditHold = v),
                          activeThumbColor: AppTheme.dangerColor,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ],
                      if (_isEditing) ...[
                        const SizedBox(height: 16),
                        SwitchListTile(
                          title: const Text(
                            'Active',
                            style: TextStyle(fontWeight: FontWeight.w500),
                          ),
                          value: _isActive,
                          onChanged: (v) => setState(() => _isActive = v),
                          activeThumbColor: AppTheme.primaryColor,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ],
                      const SizedBox(height: 28),
                      ElevatedButton.icon(
                        onPressed: _isLoading ? null : _save,
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(double.infinity, 52),
                        ),
                        icon: _isLoading
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : Icon(
                                _isEditing
                                    ? Icons.check_rounded
                                    : Icons.person_add_rounded,
                              ),
                        label: Text(
                          _isEditing ? 'Save Changes' : 'Add Customer',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
