import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/requisition_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/requisition_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/records.dart' show FigureCell;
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
  final _cursor = OrderCursor();

  bool get _isEditing => widget.requisition != null;

  /// A number of its own and a department: for a shop that has such things. One with
  /// two helpers read "Department" and did not know what to write.
  late bool _more =
      _reference.text.isNotEmpty ||
      _department.text.isNotEmpty ||
      context.read<RequisitionProvider>().requisitions.any(
        (r) => r.referenceNumber.isNotEmpty || r.department.isNotEmpty,
      );

  Widget get _moreButton => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      key: const Key('request-more'),
      onPressed: () => setState(() => _more = true),
      icon: const Icon(Icons.add_rounded, size: 18),
      label: const Text('Your own number, or a department'),
    ),
  );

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
    _cursor.dispose();
    super.dispose();
  }

  static List<PickerItem> _choices(List<VendorModel> vendors) => [
    for (final vendor in vendors)
      PickerItem(
        value: vendor.id,
        label: vendor.name,
        subtitle: vendor.phone,
        leading: LetterBlock(vendor.name, size: 40),
      ),
  ];

  Future<void> _pickVendor() async {
    final selected = await showSearchablePicker(
      context: context,
      title: 'Suggested supplier',
      selectedValue: _vendorId.isEmpty ? null : _vendorId,
      items: _choices(context.read<VendorProvider>().vendors),
    );
    if (selected == null || !mounted) return;
    _setVendor(selected);
  }

  void _setVendor(String selected) {
    final vendors = context.read<VendorProvider>().vendors;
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
    _add(picked);
  }

  void _add(ProductModel picked) => setState(() {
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

  void _setLine(int at, RequisitionLine line) =>
      setState(() => _lines = [..._lines]..[at] = line);

  void _takeLine(int at) => setState(() => _lines = [..._lines]..removeAt(at));

  /// Found by typing on a computer: a new line with one of it, or one more where
  /// it is on the request already. Then the cursor stands in how many.
  void _put(ProductModel product) {
    var at = _lines.indexWhere((l) => l.productId == product.id);
    if (at == -1) {
      _add(product);
      at = _lines.length - 1;
    } else {
      _setLine(at, _lines[at].copyWith(quantity: _lines[at].quantity + 1));
    }
    _cursor.toMany(at);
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
    if (!checkForm(_formKey)) return;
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
    // What a thing costs goes along with the request, for whoever says yes to it.
    // Somebody who may not see it is not shown it here either.
    final sees = context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final estimate = sees
        ? _lines.fold(0.0, (acc, l) => acc + l.estimatedTotal)
        : 0.0;
    final side = Responsive.horizontalPadding(context);

    String? titleNeeded(String? value) =>
        (value ?? '').trim().isEmpty ? 'Give the request a title' : null;
    final urgency = DropdownButtonFormField<RequisitionUrgency>(
      icon: const Icon(Icons.expand_more_rounded),
      initialValue: _urgency,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'How urgent is it?'),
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
    );
    final date = OrderDateField(
      label: _neededBy == null ? 'Needed by (optional)' : 'Needed by',
      date: _neededBy,
      onTap: _pickNeededBy,
      onClear: () => setState(() => _neededBy = null),
    );
    void noVendor() => setState(() {
      _vendorId = '';
      _vendorName = '';
    });
    final send = ShimmerButton(
      onPressed: busy ? null : () => _save(submit: true),
      icon: Icons.send_rounded,
      label: busy ? 'Saving…' : 'Send for approval',
    );
    final draft = OutlinedButton.icon(
      onPressed: busy ? null : () => _save(submit: false),
      icon: const Icon(Icons.save_outlined),
      label: const Text('Save draft'),
    );

    return AppScreenScaffold(
      icon: Icons.assignment_rounded,
      title: _isEditing ? 'Edit request' : 'New request',
      // On a computer it stands over the button.
      subtitle: estimate > 0 && !FormSides.fitsIn(context)
          ? 'About ${Money.withSymbol(symbol, estimate)}'
          : null,
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides(
          sideWidth: orderSideWidth(context),
          main: orderApart([
            OrderPanel(
              children: [
                OrderFieldRow(
                  flex: const [5, 3],
                  children: [
                    TextFormField(
                      controller: _title,
                      autofocus: !_isEditing,
                      decoration: const InputDecoration(
                        labelText: 'Title',
                        hintText: 'e.g. Packaging for the festive run',
                      ),
                      validator: titleNeeded,
                      onFieldSubmitted: (_) => _cursor.toGoods(),
                    ),
                    urgency,
                  ],
                ),
              ],
            ),
            OrderPanel(
              title: 'Items',
              children: [_buildTable(symbol, sees: sees)],
            ),
            OrderPanel(
              title: 'Why you need it',
              children: [
                TextField(
                  controller: _justification,
                  decoration: const InputDecoration(
                    hintText: 'What should the owner know?',
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ]),
          side: orderApart([
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: Column(
                children: [
                  OrderSum(
                    'In all',
                    piecesSaid(_lines.fold(0, (sum, l) => sum + l.quantity)),
                  ),
                  if (sees)
                    OrderSum(
                      'About',
                      Money.withSymbol(symbol, estimate),
                      strong: true,
                    ),
                ],
              ),
            ),
            send,
            draft,
            OrderPanel(
              title: 'When and from whom',
              children: [
                date,
                OrderFindField(
                  label: 'Supplier (optional)',
                  icon: Icons.local_shipping_rounded,
                  hint: 'Where to buy it from',
                  items: _choices(context.watch<VendorProvider>().vendors),
                  selected: _vendorId,
                  name: _vendorName,
                  onPicked: _setVendor,
                  onClear: noVendor,
                ),
                if (_more) ...[
                  TextField(
                    controller: _reference,
                    decoration: const InputDecoration(
                      labelText: 'Your own number (optional)',
                    ),
                  ),
                  TextField(
                    controller: _department,
                    decoration: const InputDecoration(
                      labelText: 'Department (optional)',
                    ),
                  ),
                ] else
                  _moreButton,
              ],
            ),
          ]),
          padding: EdgeInsets.fromLTRB(side, 8, side, 32),
          button: send,
          narrow: [
            FormSection(
              title: 'What is it about?',
              icon: Icons.assignment_rounded,
              index: 0,
              children: [
                CustomTextField(
                  controller: _title,
                  label: 'Title',
                  hint: 'e.g. Packaging for the festive run',
                  validator: titleNeeded,
                ),
                urgency,
                date,
                OrderPickField(
                  label: 'Supplier (optional)',
                  icon: Icons.local_shipping_rounded,
                  name: _vendorName,
                  hint: 'Where to buy it from',
                  onTap: _pickVendor,
                  onClear: noVendor,
                ),
                if (_more)
                  ResponsiveFormRow(
                    // As between the other fields of the section.
                    stackedSpacing: AppTheme.spacingMD,
                    children: [
                      CustomTextField(
                        controller: _reference,
                        label: 'Your own number (optional)',
                      ),
                      CustomTextField(
                        controller: _department,
                        label: 'Department (optional)',
                      ),
                    ],
                  )
                else
                  _moreButton,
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
                    seesCosts: sees,
                    onChanged: (line) => _setLine(i, line),
                    onRemove: () => _takeLine(i),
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
              subtitle: 'What should the owner know?',
              icon: Icons.chat_rounded,
              index: 2,
              children: [
                CustomTextField(
                  controller: _justification,
                  label: 'Why this is needed (optional)',
                  maxLines: 3,
                ),
              ],
            ),
            draft,
          ],
        ),
      ),
    );
  }

  /// The goods as a table: a product by its name or its code, how many, Enter,
  /// and the next one.
  Widget _buildTable(String symbol, {required bool sees}) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final byId = {for (final p in products) p.id: p};
    final packed = _lines.any((l) => byId[l.productId]?.hasPackUnit ?? false);
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
        if (sees) ...[
          const OrderColumn('Cost of 1', width: 104),
          const OrderColumn('About', width: 108, from: 480),
        ],
      ],
      count: _lines.length,
      keyOf: (i) => ValueKey('${_lines[i].productId}-$i'),
      onRemove: _takeLine,
      cells: (context, i) {
        final line = _lines[i];
        final product = byId[line.productId];
        return [
          GoodsName(
            line.productName,
            line: product == null
                ? null
                : '${product.formatQuantity(product.quantity)} in stock',
            lineColor: product == null
                ? null
                : AppTheme.stockColorFor(
                    context,
                    product.quantity,
                    threshold: product.lowStockThreshold,
                  ),
          ),
          OrderCountCell(
            quantity: line.quantity,
            product: product,
            unit: line.unit,
            besidePacks: packed,
            focusNode: _cursor.many(i),
            onChanged: (many) => _setLine(i, line.copyWith(quantity: many)),
            onDone: _cursor.toGoods,
          ),
          if (sees) ...[
            OrderNumberCell(
              label: 'Cost of one',
              value: line.estimatedUnitCost,
              onChanged: (cost) =>
                  _setLine(i, line.copyWith(estimatedUnitCost: cost)),
              onDone: _cursor.toGoods,
            ),
            FigureCell(
              line.estimatedTotal > 0
                  ? Money.withSymbol(symbol, line.estimatedTotal)
                  : null,
            ),
          ],
        ];
      },
      foot: GoodsSearch(
        focusNode: _cursor.goods,
        products: products,
        showPrice: false,
        onPicked: _put,
      ),
    );
  }
}

class _RequisitionLineEditor extends StatefulWidget {
  const _RequisitionLineEditor({
    super.key,
    required this.line,
    required this.symbol,
    required this.seesCosts,
    required this.onChanged,
    required this.onRemove,
  });

  final RequisitionLine line;
  final String symbol;
  final bool seesCosts;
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
          words: total > 0 && widget.seesCosts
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
            if (widget.seesCosts)
              TextField(
                controller: _cost,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                ],
                decoration: slimField('Cost of one', before: widget.symbol),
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
