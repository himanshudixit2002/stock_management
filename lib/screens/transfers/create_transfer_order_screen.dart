import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/pack_quantity_field.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../orders/widgets/order_kit.dart';

/// Raises a draft transfer between two locations.
class CreateTransferOrderScreen extends StatefulWidget {
  const CreateTransferOrderScreen({super.key, this.order});

  /// An existing draft being edited. Dispatched orders are not editable.
  final TransferOrderModel? order;

  @override
  State<CreateTransferOrderScreen> createState() =>
      _CreateTransferOrderScreenState();
}

class _CreateTransferOrderScreenState extends State<CreateTransferOrderScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _carrier = TextEditingController();
  final _tracking = TextEditingController();
  final _notes = TextEditingController();

  String _from = '';
  String _to = '';
  DateTime? _expectedAt;
  List<TransferOrderLine> _lines = [];
  final _cursor = OrderCursor();

  bool get _isEditing => widget.order != null;

  @override
  void initState() {
    super.initState();
    final order = widget.order;
    final locations = context.read<SettingsProvider>().locations;
    if (order != null) {
      _reference.text = order.referenceNumber;
      _carrier.text = order.carrier;
      _tracking.text = order.trackingReference;
      _notes.text = order.notes;
      _from = order.fromLocation;
      _to = order.toLocation;
      _expectedAt = order.expectedAt;
      _lines = [...order.lines];
    } else {
      _from = locations.isNotEmpty ? locations.first : 'Main';
      _to = locations.length > 1 ? locations[1] : '';
    }
  }

  @override
  void dispose() {
    _reference.dispose();
    _carrier.dispose();
    _tracking.dispose();
    _notes.dispose();
    _cursor.dispose();
    super.dispose();
  }

  Future<void> _addLine() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Add a product to move',
    );
    if (picked == null || !mounted) return;
    if (_lines.any((l) => l.productId == picked.id)) {
      showInfoSnackBar(context, '${picked.name} is already on this transfer.');
      return;
    }
    _add(picked);
  }

  void _add(ProductModel picked) => setState(() {
    _lines = [
      ..._lines,
      TransferOrderLine(
        productId: picked.id,
        productName: picked.name,
        unit: picked.unit,
        quantity: 1,
      ),
    ];
  });

  void _setLine(int at, TransferOrderLine line) =>
      setState(() => _lines = [..._lines]..[at] = line);

  void _takeLine(int at) => setState(() => _lines = [..._lines]..removeAt(at));

  /// Found by typing on a computer: a new line with one of it, or one more where
  /// it is on the transfer already. Then the cursor stands in how many.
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

  Future<void> _pickExpected() async {
    final now = DateTime.now();
    final picked = await pickOrderDay(
      context,
      at: _expectedAt ?? now.add(const Duration(days: 3)),
      first: now.subtract(const Duration(days: 1)),
      last: DateTime(now.year + 2),
    );
    if (picked != null && mounted) setState(() => _expectedAt = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_from.isEmpty || _to.isEmpty) {
      showErrorSnackBar(context, 'Choose both locations.');
      return;
    }
    if (_from == _to) {
      showErrorSnackBar(context, 'The two places must be different.');
      return;
    }
    final lines = _lines.where((l) => l.quantity > 0).toList();
    if (lines.isEmpty) {
      showErrorSnackBar(context, 'Add at least one product to move.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<TransferOrderProvider>();
    final now = DateTime.now();
    final existing = widget.order;

    final order = TransferOrderModel(
      id: existing?.id ?? '',
      referenceNumber: _reference.text.trim(),
      fromLocation: _from,
      toLocation: _to,
      status: existing?.status ?? TransferOrderStatus.draft,
      lines: lines,
      notes: _notes.text.trim(),
      carrier: _carrier.text.trim(),
      trackingReference: _tracking.text.trim(),
      expectedAt: _expectedAt,
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.updateOrder(order)
        : (await provider.addOrder(order)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Transfer updated.' : 'Transfer drafted.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createTransferOrders,
      featureName: 'Transfer Orders',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final locations = context.watch<SettingsProvider>().locations;
    final busy = context.watch<TransferOrderProvider>().isBusy;
    final products = context.watch<ProductProvider>().analyticsProducts;
    final side = Responsive.horizontalPadding(context);
    final from = _placeField(
      'From',
      _from,
      locations,
      (value) => setState(() => _from = value),
    );
    final to = _placeField(
      'To',
      _to,
      locations,
      (value) => setState(() => _to = value),
    );

    final fromTo = Row(
      children: [
        Expanded(child: from),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Icon(
            Icons.arrow_forward_rounded,
            size: 18,
            color: AppTheme.iconMute(context),
          ),
        ),
        Expanded(child: to),
      ],
    );
    final date = OrderDateField(
      label: _expectedAt == null ? 'Expected on (optional)' : 'Expected on',
      date: _expectedAt,
      onTap: _pickExpected,
      onClear: () => setState(() => _expectedAt = null),
    );
    final save = ShimmerButton(
      onPressed: busy ? null : _save,
      icon: Icons.save_rounded,
      label: busy
          ? 'Saving…'
          : _isEditing
          ? 'Save changes'
          : 'Save draft',
    );
    const about = OrderSmallPrint(
      'Making a draft does not change stock. Stock goes out only when '
      'you send it.',
    );

    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      title: _isEditing ? 'Edit transfer' : 'New transfer',
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides(
          sideWidth: orderSideWidth(context),
          main: orderApart([
            OrderPanel(children: [fromTo]),
            OrderPanel(
              title: 'What is moving',
              children: [_buildTable(products)],
            ),
          ]),
          side: orderApart([
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: OrderSum(
                'In all',
                howMany(_lines.fold(0, (sum, l) => sum + l.quantity), 'unit'),
                strong: true,
              ),
            ),
            save,
            about,
            OrderPanel(
              title: 'Carrier and notes',
              children: [
                date,
                TextField(
                  controller: _carrier,
                  decoration: const InputDecoration(
                    labelText: 'Carrier (optional)',
                    hintText: 'Who is moving it',
                  ),
                ),
                TextField(
                  controller: _tracking,
                  decoration: const InputDecoration(
                    labelText: 'Tracking number (optional)',
                    hintText: 'Vehicle number, LR number, tracking id',
                  ),
                ),
                TextField(
                  controller: _reference,
                  decoration: const InputDecoration(
                    labelText: 'Reference (optional)',
                    hintText: 'Your own docket or challan number',
                  ),
                ),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(
                    labelText: 'Notes',
                    alignLabelWithHint: true,
                  ),
                  maxLines: 3,
                ),
              ],
            ),
          ]),
          padding: EdgeInsets.fromLTRB(side, 8, side, 32),
          narrow: [
            FormSection(
              title: 'From and to',
              icon: Icons.route_rounded,
              index: 0,
              children: [
                // Side by side on a small phone, of "Main Store" an "M" is left.
                if (orderTight(context)) ...[from, to] else fromTo,
                date,
                CustomTextField(
                  controller: _reference,
                  label: 'Reference (optional)',
                  hint: 'Your own docket or challan number',
                ),
              ],
            ),
            FormSection(
              title: 'What is moving',
              icon: Icons.inventory_2_rounded,
              index: 1,
              children: [
                for (var i = 0; i < _lines.length; i++) ...[
                  if (i > 0) const Divider(height: 9),
                  _LineEditor(
                    key: ValueKey('${_lines[i].productId}-$i'),
                    line: _lines[i],
                    product: _productOf(_lines[i], products),
                    from: _from,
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
              title: 'Carrier and notes',
              icon: Icons.local_shipping_rounded,
              index: 2,
              children: [
                CustomTextField(
                  controller: _carrier,
                  label: 'Carrier (optional)',
                  hint: 'Who is moving it',
                ),
                CustomTextField(
                  controller: _tracking,
                  label: 'Tracking number (optional)',
                  hint: 'Vehicle number, LR number, tracking id',
                ),
                CustomTextField(
                  controller: _notes,
                  label: 'Notes',
                  maxLines: 3,
                ),
              ],
            ),
            const SizedBox(height: 4),
            save,
            const SizedBox(height: 12),
            about,
          ],
        ),
      ),
    );
  }

  static ProductModel? _productOf(
    TransferOrderLine line,
    List<ProductModel> products,
  ) => products.where((p) => p.id == line.productId).firstOrNull;

  /// The goods as a table: a product by its name or its code, how many, Enter,
  /// and the next one.
  Widget _buildTable(List<ProductModel> products) {
    final packed = _lines.any(
      (l) => _productOf(l, products)?.hasPackUnit ?? false,
    );
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
      ],
      count: _lines.length,
      keyOf: (i) => ValueKey('${_lines[i].productId}-$i'),
      onRemove: _takeLine,
      cells: (context, i) {
        final line = _lines[i];
        final product = _productOf(line, products);
        final (there, over) = _stockAt(_from, line, product);
        return [
          GoodsName(
            line.productName,
            line: there,
            lineColor: over ? AppTheme.danger(context) : null,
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
        ];
      },
      foot: GoodsSearch(
        focusNode: _cursor.goods,
        products: products,
        showPrice: false,
        autofocus: !_isEditing,
        onPicked: _put,
      ),
    );
  }

  Widget _placeField(
    String label,
    String value,
    List<String> locations,
    ValueChanged<String> onChanged,
  ) => DropdownButtonFormField<String>(
    initialValue: locations.contains(value) ? value : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final location in locations)
        DropdownMenuItem(
          value: location,
          child: Text(location, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );
}

/// What the place it leaves can spare right now, and whether that is too little:
/// caught here, and not when it is sent.
(String, bool tooLittle) _stockAt(
  String from,
  TransferOrderLine line,
  ProductModel? product,
) {
  if (product == null) return ('Stock not known', false);
  final available = product.availableAtLocation(from);
  final there = '${product.formatQuantity(available)} in $from';
  return line.quantity > available ? ('Only $there', true) : (there, false);
}

class _LineEditor extends StatefulWidget {
  const _LineEditor({
    super.key,
    required this.line,
    required this.product,
    required this.from,
    required this.onChanged,
    required this.onRemove,
  });

  final TransferOrderLine line;

  /// Null for one that is not in the shop any more.
  final ProductModel? product;
  final String from;
  final ValueChanged<TransferOrderLine> onChanged;
  final VoidCallback onRemove;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final TextEditingController _quantity = TextEditingController(
    text: '${widget.line.quantity}',
  );

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Moved by the box when the product comes in boxes; the line holds pieces.
    final product = widget.product;
    final packed = product != null && product.hasPackUnit;
    final (there, over) = _stockAt(widget.from, widget.line, product);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        OrderLine(
          name: widget.line.productName,
          words: there,
          wordsColor: over ? AppTheme.danger(context) : null,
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
          )
        else
          TextField(
            controller: _quantity,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: slimField('How many', after: widget.line.unit),
            onChanged: (value) => widget.onChanged(
              widget.line.copyWith(quantity: int.tryParse(value) ?? 0),
            ),
          ),
      ],
    );
  }
}
