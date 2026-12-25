import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/serial_model.dart';
import '../../models/service_job_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/serial_provider.dart';
import '../../providers/service_job_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart';

/// Books a unit in for repair.
class CreateServiceJobScreen extends StatefulWidget {
  const CreateServiceJobScreen({super.key, this.serial});

  /// Pre-fills the unit when the job is raised from a serial's detail sheet.
  final SerialModel? serial;

  @override
  State<CreateServiceJobScreen> createState() => _CreateServiceJobScreenState();
}

class _CreateServiceJobScreenState extends State<CreateServiceJobScreen> {
  final _formKey = GlobalKey<FormState>();
  final _jobNumber = TextEditingController();
  final _fault = TextEditingController();
  final _technician = TextEditingController();
  final _notes = TextEditingController();

  String _customerId = '';
  String _customerName = '';
  String _customerPhone = '';
  String _productId = '';
  String _productName = '';
  String _serialId = '';
  String _serialNumber = '';
  DateTime? _warrantyUntil;
  DateTime? _promisedAt;

  @override
  void initState() {
    super.initState();
    final serial = widget.serial;
    if (serial != null) {
      _serialId = serial.id;
      _serialNumber = serial.serialNumber;
      _productId = serial.productId;
      _productName = serial.productName;
      _warrantyUntil = serial.warrantyUntil;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isEmpty) return;
      context.read<ServiceJobProvider>().initialize(companyId: companyId);
      context.read<SerialProvider>().initialize(companyId: companyId);
    });
  }

  @override
  void dispose() {
    _jobNumber.dispose();
    _fault.dispose();
    _technician.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickCustomer() async {
    final customers = context.read<CustomerProvider>().customers;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Whose is it?',
      selectedValue: _customerId.isEmpty ? null : _customerId,
      items: [
        for (final c in customers)
          PickerItem(
            value: c.id,
            label: c.name,
            subtitle: c.phone,
            leading: LetterBlock(c.name, size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final customer = context.read<CustomerProvider>().customers.firstWhere(
      (c) => c.id == selected,
    );
    setState(() {
      _customerId = customer.id;
      _customerName = customer.name;
      _customerPhone = customer.phone;
    });
  }

  Future<void> _pickSerial() async {
    final serials = context.read<SerialProvider>().serials;
    if (serials.isEmpty) {
      showInfoSnackBar(
        context,
        'You have no serial numbers yet. Choose the product instead.',
      );
      return;
    }
    final selected = await showSearchablePicker(
      context: context,
      title: 'Which one is it?',
      selectedValue: _serialId.isEmpty ? null : _serialId,
      items: [
        for (final serial in serials)
          PickerItem(
            value: serial.id,
            label: serial.serialNumber,
            subtitle: serial.productName,
            leading: ProductAvatar(
              look: ProductLook.named(serial.productName),
              size: 36,
            ),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final serial = serials.firstWhere((s) => s.id == selected);
    setState(() {
      _serialId = serial.id;
      _serialNumber = serial.serialNumber;
      _productId = serial.productId;
      _productName = serial.productName;
      // Copied, not read live: the warranty position of a job is a fact about
      // the day the unit came in.
      _warrantyUntil = serial.warrantyUntil;
    });
  }

  Future<void> _pickProduct() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Which product?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _productId = picked.id;
      _productName = picked.name;
    });
  }

  Future<void> _pickPromised() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _promisedAt ?? now.add(const Duration(days: 3)),
      firstDate: now,
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null && mounted) setState(() => _promisedAt = picked);
  }

  Future<void> _save() async {
    final wrong = _formKey.currentState?.validateGranularly() ?? const {};
    if (wrong.isNotEmpty) {
      // It may be far above the button.
      Scrollable.ensureVisible(wrong.first.context, alignment: .3);
      return;
    }
    if (_productId.isEmpty && _serialId.isEmpty) {
      showErrorSnackBar(context, 'Choose what is being repaired.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<ServiceJobProvider>();
    final now = DateTime.now();

    final job = ServiceJobModel(
      id: '',
      jobNumber: _jobNumber.text.trim(),
      customerId: _customerId,
      customerName: _customerName,
      customerPhone: _customerPhone,
      productId: _productId,
      productName: _productName,
      serialId: _serialId,
      serialNumber: _serialNumber,
      warrantyUntil: _warrantyUntil,
      status: ServiceJobStatus.received,
      faultDescription: _fault.text.trim(),
      technicianId: '',
      technicianName: _technician.text.trim(),
      promisedAt: _promisedAt,
      receivedAt: now,
      notes: _notes.text.trim(),
      createdBy: user?.uid ?? '',
      createdByName: user?.name ?? '',
      createdAt: now,
      updatedAt: now,
    );

    final id = await provider.addJob(job);
    if (!mounted) return;
    if (id != null) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Repair saved.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageServiceJobs,
      featureName: 'Service Jobs',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<ServiceJobProvider>().isBusy;
    final inWarranty =
        _warrantyUntil != null && DateTime.now().isBefore(_warrantyUntil!);

    final serial = EntityPickerField(
      label: 'Serial number, if it has one',
      icon: Icons.qr_code_2_rounded,
      value: _serialNumber.isEmpty ? null : _serialNumber,
      placeholder: 'Choose from your list',
      detail: _warrantyUntil == null
          ? 'No warranty date on this one'
          : (inWarranty
                ? 'In warranty until '
                      '${AppDates.day.format(_warrantyUntil!)}'
                : 'Warranty ended on '
                      '${AppDates.day.format(_warrantyUntil!)}'),
      onTap: _pickSerial,
      onClear: _serialId.isEmpty
          ? null
          : () => setState(() {
              _serialId = '';
              _serialNumber = '';
              _warrantyUntil = null;
            }),
    );
    final product = EntityPickerField(
      label: 'Product',
      icon: Icons.inventory_2_rounded,
      leading: ProductAvatar(look: ProductLook.named(_productName), size: 36),
      value: _productName.isEmpty ? null : _productName,
      placeholder: 'What is being repaired?',
      onTap: _pickProduct,
    );
    final customer = EntityPickerField(
      label: 'Customer',
      icon: Icons.person_rounded,
      leading: LetterBlock(_customerName, size: 36),
      value: _customerName.isEmpty ? null : _customerName,
      placeholder: 'Whose is it?',
      detail: _customerPhone.isEmpty ? null : _customerPhone,
      onTap: _pickCustomer,
    );
    final fault = CustomTextField(
      controller: _fault,
      label: 'What the customer says',
      hint: 'It does not switch on',
      maxLines: 3,
      validator: (value) => (value?.trim().isEmpty ?? true)
          ? 'Write what is wrong with it'
          : null,
    );
    final ready = _DateField(
      label: 'Ready by (optional)',
      date: _promisedAt,
      onTap: _pickPromised,
      onClear: () => setState(() => _promisedAt = null),
    );
    final number = CustomTextField(
      controller: _jobNumber,
      label: 'Job number (optional)',
    );
    final technician = CustomTextField(
      controller: _technician,
      label: 'Who repairs it (optional)',
    );
    final notes = CustomTextField(
      controller: _notes,
      label: 'Notes (optional)',
      maxLines: 2,
    );
    final save = [
      ShimmerButton(
        label: busy ? 'Saving…' : 'Save repair',
        icon: busy ? null : Icons.check_rounded,
        onPressed: busy ? null : _save,
      ),
      const SizedBox(height: 10),
      Text(
        'You can add parts later. Stock goes out only when you take '
        'them.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
      ),
    ];

    return AppScreenScaffold(
      icon: Icons.build_circle_rounded,
      title: 'New repair',
      iconColor: AppTheme.infoColor,
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides.fitsIn(context)
            ? FormSides(
                // One child, so that a field out of view is still asked when
                // saving.
                main: [
                  Column(
                    children: [
                      FormSection(
                        title: 'What came in',
                        icon: Icons.move_to_inbox_rounded,
                        children: [
                          customer,
                          ResponsiveFormRow(children: [serial, product]),
                        ],
                      ),
                      FormSection(
                        title: 'What is wrong',
                        icon: Icons.report_problem_rounded,
                        index: 1,
                        children: [fault],
                      ),
                    ],
                  ),
                ],
                side: [
                  FormSection(title: 'Ready by', children: [ready]),
                  ...save,
                  const SizedBox(height: 16),
                  FormSection(
                    title: 'For your shop',
                    children: [technician, number, notes],
                  ),
                ],
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.formMaxWidth(context),
                  ),
                  // Not a ListView: with the keyboard up that lets go of "What
                  // is wrong", and an empty one would no longer be noticed when
                  // saving.
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FormSection(
                          title: 'What came in',
                          icon: Icons.move_to_inbox_rounded,
                          index: 0,
                          children: [serial, product, customer],
                        ),
                        FormSection(
                          title: 'What is wrong',
                          icon: Icons.report_problem_rounded,
                          index: 1,
                          children: [fault, ready],
                        ),
                        FormSection(
                          title: 'For your shop',
                          icon: Icons.handyman_rounded,
                          index: 2,
                          children: [
                            ResponsiveFormRow(
                              stackedSpacing: 12,
                              children: [number, technician],
                            ),
                            notes,
                          ],
                        ),
                        ...save,
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// A date, looking like the text fields around it.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InputDecorator(
      isEmpty: date == null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: date == null
            ? const Icon(Icons.event_rounded, size: 20)
            : IconButton(
                tooltip: 'Clear',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
      ),
      child: Text(
        date == null ? '' : AppDates.day.format(date!),
        style: TextStyle(fontSize: 16, color: AppTheme.textPri(context)),
      ),
    ),
  );
}
