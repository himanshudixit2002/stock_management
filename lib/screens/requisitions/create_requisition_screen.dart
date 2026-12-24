import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/requisition_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/requisition_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/searchable_picker.dart';
import '../orders/widgets/order_kit.dart';

/// Raises or edits a request to buy.
class CreateRequisitionScreen extends StatefulWidget {
  const CreateRequisitionScreen({super.key, this.requisition});

  final RequisitionModel? requisition;

  @override
  State<CreateRequisitionScreen> createState() =>
      _CreateRequisitionScreenState();
}

class _CreateRequisitionScreenState extends State<CreateRequisitionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _reference = TextEditingController();
  final _department = TextEditingController();
  final _justification = TextEditingController();

  RequisitionUrgency _urgency = RequisitionUrgency.normal;
  String _vendorId = '';
  String _vendorName = '';
  DateTime? _neededBy;
  List<RequisitionLine> _lines = [];

  bool get _isEditing => widget.requisition != null;

  @override
  void initState() {
    super.initState();
    final requisition = widget.requisition;
    if (requisition != null) {
      _title.text = requisition.title;
      _reference.text = requisition.referenceNumber;
      _department.text = requisition.department;
      _justification.text = requisition.justification;
      _urgency = requisition.urgency;
      _vendorId = requisition.vendorId;
      _vendorName = requisition.vendorName;
      _neededBy = requisition.neededBy;
      _lines = [...requisition.lines];
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _reference.dispose();
    _department.dispose();
    _justification.dispose();
    super.dispose();
  }

  Future<void> _pickVendor() async {
    final vendors = context.read<VendorProvider>().vendors;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Suggested supplier',
      selectedValue: _vendorId.isEmpty ? null : _vendorId,
      items: [
        for (final VendorModel vendor in vendors)
          PickerItem(
            value: vendor.id,
            label: vendor.name,
            subtitle: vendor.phone,
            leading: LetterBlock(vendor.name, size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final vendor = vendors.where((v) => v.id == selected).firstOrNull;
    setState(() {
      _vendorId = vendor?.id ?? '';
      _vendorName = vendor?.name ?? '';
    });
  }

  Future<void> _addLine() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'What do you need?',
    );
    if (picked == null || !mounted) return;
    if (_lines.any((l) => l.productId == picked.id)) {
      showInfoSnackBar(context, '${picked.name} is already on this request.');
      return;
    }
    setState(() {
      _lines = [
        ..._lines,
        RequisitionLine(
          productId: picked.id,
          productName: picked.name,
          unit: picked.unit,
          quantity: 1,
          // Seeded from the product's cost so the approver sees a number
          // without the requester having to look one up.
          estimatedUnitCost: picked.costPrice,
        ),
      ];
    });
  }

  Future<void> _pickNeededBy() async {
    final now = DateTime.now();
    final picked = await pickOrderDay(
      context,
      at: _neededBy ?? now.add(const Duration(days: 7)),
      first: now,
      last: DateTime(now.year + 2),
    );
    if (picked != null && mounted) setState(() => _neededBy = picked);
  }

  RequisitionModel _compose() {
    final user = context.read<AuthProvider>().currentUser;
    final now = DateTime.now();
    final existing = widget.requisition;
    return RequisitionModel(
      id: existing?.id ?? '',
      referenceNumber: _reference.text.trim(),
      title: _title.text.trim(),
      status: existing?.status ?? RequisitionStatus.draft,
      urgency: _urgency,
      lines: _lines.where((l) => l.quantity > 0).toList(),
      vendorId: _vendorId,
      vendorName: _vendorName,
      department: _department.text.trim(),
      justification: _justification.text.trim(),
      neededBy: _neededBy,
      requestedBy: existing?.requestedBy ?? user?.uid ?? '',
      requestedByName: existing?.requestedByName ?? user?.name ?? '',
      submittedAt: existing?.submittedAt,
      decidedBy: existing?.decidedBy ?? '',
      decidedByName: existing?.decidedByName ?? '',
      decidedAt: existing?.decidedAt,
      decisionNote: existing?.decisionNote ?? '',
      purchaseOrderId: existing?.purchaseOrderId ?? '',
      purchaseOrderNumber: existing?.purchaseOrderNumber ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );
  }

  Future<void> _save({required bool submit}) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final requisition = _compose();
    if (requisition.lines.isEmpty) {
      showErrorSnackBar(context, 'Add at least one item.');
      return;
    }

    final provider = context.read<RequisitionProvider>();
    final toSave = submit
        ? requisition.copyWith(
            status: RequisitionStatus.submitted,
            submittedAt: DateTime.now(),
            decisionNote: '',
          )
        : requisition;

    final ok = _isEditing
        ? await provider.update(toSave)
        : (await provider.add(toSave)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        submit ? 'Sent for approval.' : 'Saved as a draft.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createRequisitions,
      featureName: 'Stock requests',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<RequisitionProvider>().isBusy;
    final symbol = Money.symbolOf(context);
    final estimate = _lines.fold(0.0, (acc, l) => acc + l.estimatedTotal);
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.assignment_rounded,
      title: _isEditing ? 'Edit request' : 'New request',
      subtitle: estimate > 0
          ? 'About ${Money.withSymbol(symbol, estimate)}'
          : null,
      body: Form(
        key: _formKey,
        child: ResponsiveBody(
          useFormWidth: true,
          child: ListView(
            padding: EdgeInsets.fromLTRB(side, 8, side, 32),
            children: [
              FormSection(
                title: 'What is it about?',
                icon: Icons.assignment_rounded,
                index: 0,
                children: [
                  CustomTextField(
                    controller: _title,
                    label: 'Title',
                    hint: 'e.g. Packaging for the festive run',
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? 'Give the request a title'
                        : null,
                  ),
                  DropdownButtonFormField<RequisitionUrgency>(
                    initialValue: _urgency,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'How urgent is it?',
                    ),
                    items: [
                      for (final urgency in RequisitionUrgency.values)
                        DropdownMenuItem(
                          value: urgency,
                          child: Text(RequisitionModel.urgencyLabelOf(urgency)),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _urgency = value);
                    },
                  ),
                  OrderDateField(
                    label: _neededBy == null
                        ? 'Needed by (optional)'
                        : 'Needed by',
                    date: _neededBy,
                    onTap: _pickNeededBy,
                    onClear: () => setState(() => _neededBy = null),
                  ),
                  OrderPickField(
                    label: 'Supplier (optional)',
                    icon: Icons.local_shipping_rounded,
                    name: _vendorName,
                    hint: 'Where to buy it from',
                    onTap: _pickVendor,
                    onClear: () => setState(() {
                      _vendorId = '';
                      _vendorName = '';
                    }),
                  ),
                  ResponsiveFormRow(
                    // As between the other fields of the section.
                    stackedSpacing: AppTheme.spacingMD,
                    children: [
                      CustomTextField(
                        controller: _reference,
                        label: 'Reference (optional)',
                        hint: 'Your own number for it',
                      ),
                      CustomTextField(
                        controller: _department,
                        label: 'Department (optional)',
                      ),
                    ],
                  ),
                ],
              ),
              FormSection(
                title: 'Items',
                icon: Icons.inventory_2_rounded,
                index: 1,
                children: [
                  for (var i = 0; i < _lines.length; i++) ...[
                    if (i > 0) const Divider(height: 9),
                    _RequisitionLineEditor(
                      key: ValueKey('${_lines[i].productId}-$i'),
                      line: _lines[i],
                      symbol: symbol,
                      onChanged: (line) => setState(() {
                        final next = [..._lines];
                        next[i] = line;
                        _lines = next;
                      }),
                      onRemove: () => setState(() {
                        final next = [..._lines]..removeAt(i);
                        _lines = next;
                      }),
                    ),
                  ],
                  OutlinedButton.icon(
                    onPressed: _addLine,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(
                      _lines.isEmpty ? 'Add a product' : 'Add another product',
                    ),
                  ),
                ],
              ),
              FormSection(
                title: 'Why you need it',
                subtitle: 'What should the approver know?',
                icon: Icons.chat_rounded,
                index: 2,
                children: [
                  CustomTextField(
                    controller: _justification,
                    label: 'Why this is needed',
                    maxLines: 3,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ShimmerButton(
                onPressed: busy ? null : () => _save(submit: true),
                icon: Icons.send_rounded,
                label: busy ? 'Saving…' : 'Send for approval',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: busy ? null : () => _save(submit: false),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save draft'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RequisitionLineEditor extends StatefulWidget {
  const _RequisitionLineEditor({
    super.key,
    required this.line,
    required this.symbol,
    required this.onChanged,
    required this.onRemove,
  });

  final RequisitionLine line;
  final String symbol;
  final ValueChanged<RequisitionLine> onChanged;
  final VoidCallback onRemove;

  @override
  State<_RequisitionLineEditor> createState() => _RequisitionLineEditorState();
}

class _RequisitionLineEditorState extends State<_RequisitionLineEditor> {
  late final TextEditingController _quantity = TextEditingController(
    text: '${widget.line.quantity}',
  );
  late final TextEditingController _cost = TextEditingController(
    text: widget.line.estimatedUnitCost == 0
        ? ''
        : widget.line.estimatedUnitCost.toStringAsFixed(2),
  );

  @override
  void dispose() {
    _quantity.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Asked for by the box when the product comes in boxes; the line holds
    // pieces, which is what the estimated cost is per.
    final product = context
        .watch<ProductProvider>()
        .analyticsProducts
        .where((p) => p.id == widget.line.productId)
        .firstOrNull;
    final packed = product != null && product.hasPackUnit;
    final total = widget.line.estimatedTotal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        OrderLine(
          name: widget.line.productName,
          words: total > 0
              ? 'About ${Money.withSymbol(widget.symbol, total)}'
              : '',
          trailing: IconButton(
            onPressed: widget.onRemove,
            icon: const Icon(Icons.close_rounded, size: 18),
            tooltip: 'Remove',
          ),
        ),
        if (packed)
          PackQuantityField(
            controller: _quantity,
            unitsPerPack: product.unitsPerPack,
            packUnit: product.packUnit,
            baseUnit: product.baseUnit,
            label: 'How many',
            dense: true,
            onChanged: (total) =>
                widget.onChanged(widget.line.copyWith(quantity: total)),
          ),
        OrderFieldRow(
          under: 340,
          children: [
            if (!packed)
              TextField(
                controller: _quantity,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: slimField('How many', after: widget.line.unit),
                onChanged: (value) => widget.onChanged(
                  widget.line.copyWith(quantity: int.tryParse(value) ?? 0),
                ),
              ),
            TextField(
              controller: _cost,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
              ],
              decoration: slimField(
                'Cost of one, about',
                before: widget.symbol,
              ),
              onChanged: (value) => widget.onChanged(
                widget.line.copyWith(
                  estimatedUnitCost: double.tryParse(value) ?? 0,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
