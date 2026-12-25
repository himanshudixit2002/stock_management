import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/searchable_picker.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/currency.dart';
import 'widgets/order_kit.dart';

class CreatePurchaseOrderScreen extends StatefulWidget {
  const CreatePurchaseOrderScreen({super.key});

  @override
  State<CreatePurchaseOrderScreen> createState() =>
      _CreatePurchaseOrderScreenState();
}

class _ItemRow {
  String? productId;
  String productName = '';
  String baseUnit = 'pcs';
  String packUnit = 'box';
  int unitsPerPack = 1;
  final TextEditingController qtyController = TextEditingController(); // packs
  final TextEditingController pieceController = TextEditingController();
  final TextEditingController priceController = TextEditingController();

  int get baseQuantity => toBaseQuantity(
    packs: int.tryParse(qtyController.text) ?? 0,
    pieces: int.tryParse(pieceController.text) ?? 0,
    unitsPerPack: unitsPerPack,
  );

  void dispose() {
    qtyController.dispose();
    pieceController.dispose();
    priceController.dispose();
  }
}

class _CreatePurchaseOrderScreenState extends State<CreatePurchaseOrderScreen> {
  final _formKey = GlobalKey<FormState>();
  String? _selectedVendorId;
  String _selectedVendorName = '';
  final _notesController = TextEditingController();
  DateTime _expectedDate = DateTime.now().add(const Duration(days: 7));
  final List<_ItemRow> _items = [_ItemRow()];
  final _cursor = OrderCursor();
  bool _isLoading = false;

  double get _totalAmount {
    double total = 0;
    for (final item in _items) {
      final qty = item.baseQuantity;
      final price = double.tryParse(item.priceController.text) ?? 0;
      total += qty * price;
    }
    return total;
  }

  @override
  void dispose() {
    _notesController.dispose();
    _cursor.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await pickOrderDay(
      context,
      at: _expectedDate,
      first: now,
      last: now.add(const Duration(days: 365)),
    );
    if (date != null && mounted) setState(() => _expectedDate = date);
  }

  void _addItem() => setState(() => _items.add(_ItemRow()));

  void _removeItem(int index) {
    if (_items.length <= 1) return;
    setState(() {
      _items[index].dispose();
      _items.removeAt(index);
    });
  }

  Future<void> _saveOrder({required bool asDraft}) async {
    if (!_formKey.currentState!.validate()) {
      // In a table a field turns red, and has no room to say why.
      if (FormSides.fitsIn(context)) {
        showErrorSnackBar(context, 'Write how many. The empty ones are red.');
      }
      return;
    }
    if (_selectedVendorId == null) {
      showErrorSnackBar(context, 'Choose a supplier first.');
      return;
    }

    final validItems = _items.where((i) => i.productId != null).toList();
    if (validItems.isEmpty) {
      showErrorSnackBar(context, 'Add at least one item');
      return;
    }

    setState(() => _isLoading = true);
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) {
      setState(() => _isLoading = false);
      return;
    }

    final now = DateTime.now();
    final poItems = validItems
        .map(
          (i) => POItem(
            productId: i.productId!,
            productName: i.productName,
            quantity: i.baseQuantity,
            unitPrice: double.tryParse(i.priceController.text) ?? 0,
          ),
        )
        .toList();

    final order = PurchaseOrderModel(
      id: '',
      vendorId: _selectedVendorId!,
      vendorName: _selectedVendorName,
      status: asDraft ? POStatus.draft : POStatus.sent,
      items: poItems,
      totalAmount: _totalAmount,
      expectedDate: _expectedDate,
      notes: _notesController.text.trim(),
      createdBy: user.uid,
      createdByName: user.name,
      createdAt: now,
      updatedAt: now,
    );

    final id = await context.read<PurchaseOrderProvider>().addOrder(order);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (id != null) {
      HapticFeedback.mediumImpact();
      showSuccessOverlay(
        context,
        message: asDraft ? 'Draft saved' : 'Purchase order sent',
      );
      Navigator.pop(context);
    } else {
      showErrorSnackBar(
        context,
        context.read<PurchaseOrderProvider>().errorMessage ??
            'Could not create order',
      );
    }
  }

  Future<void> _showProductPicker(int itemIndex) async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final p = await showProductPicker(
      context: context,
      products: products,
      selectedProductId: _items[itemIndex].productId,
    );
    if (p == null || !mounted) return;
    setState(() => _fill(_items[itemIndex], p));
  }

  void _fill(_ItemRow item, ProductModel p) {
    item.productId = p.id;
    item.productName = p.name;
    item.baseUnit = p.baseUnit;
    item.packUnit = p.unitsPerPack > 1 ? p.packUnit : p.baseUnit;
    item.unitsPerPack = p.unitsPerPack;
    if (item.priceController.text.isEmpty) {
      double price = p.costPrice;
      if (_selectedVendorId != null &&
          p.vendorPrices.containsKey(_selectedVendorId)) {
        price = p.vendorPrices[_selectedVendorId!] ?? price;
      }
      if (price > 0) item.priceController.text = price.toStringAsFixed(2);
    }
  }

  /// Found by typing on a computer: a new line with one of it, or one more where
  /// it is on the order already. Then the cursor stands in how many.
  void _put(ProductModel p) {
    var item = _items.where((i) => i.productId == p.id).firstOrNull;
    setState(() {
      if (item == null) {
        item = _items.where((i) => i.productId == null).firstOrNull;
        if (item == null) _items.add(item = _ItemRow());
        _fill(item!, p);
      }
      final many = item!.qtyController;
      many.text = '${(int.tryParse(many.text) ?? 0) + 1}';
    });
    _cursor.toMany(item!);
  }

  /// The table of a computer shows no empty line, but the form counts on one.
  void _take(_ItemRow item) => setState(() {
    _items.remove(item);
    item.dispose();
    if (_items.isEmpty) _items.add(_ItemRow());
  });

  void _fillWithLowStock() {
    final productProvider = context.read<ProductProvider>();
    final lowStockProducts = productProvider.lowStockProducts;

    if (lowStockProducts.isEmpty) {
      showInfoSnackBar(context, 'All products have enough stock.');
      return;
    }

    // What was chosen by hand stays. Only empty rows make room.
    final before = _items.where((i) => i.productId != null).length;
    setState(() {
      for (final item in _items.where((i) => i.productId == null)) {
        item.dispose();
      }
      _items.removeWhere((i) => i.productId == null);

      for (final p in lowStockProducts) {
        if (_items.any((i) => i.productId == p.id)) continue;
        final row = _ItemRow();
        row.productId = p.id;
        row.productName = p.name;
        row.baseUnit = p.baseUnit;
        row.packUnit = p.unitsPerPack > 1 ? p.packUnit : p.baseUnit;
        row.unitsPerPack = p.unitsPerPack > 0 ? p.unitsPerPack : 1;

        final neededBase = (p.lowStockThreshold * 2 - p.quantity).clamp(5, 500);
        final packs = (neededBase / row.unitsPerPack).ceil();

        row.qtyController.text = packs.toString();
        row.pieceController.text = '0';
        row.priceController.text = p.costPrice.toStringAsFixed(2);

        _items.add(row);
      }
    });

    final added = _items.length - before;
    if (added == 0) {
      showInfoSnackBar(context, 'All low stock items are on this order.');
      return;
    }
    HapticFeedback.heavyImpact();
    showSuccessSnackBar(
      context,
      '${howMany(added, 'item')} added, with how many to buy.',
    );
  }

  static const _addVendor = '__create_new__';

  static List<PickerItem> _choices(List<VendorModel> vendors) => [
    for (final v in vendors)
      PickerItem(
        value: v.id,
        label: v.name,
        leading: LetterBlock(v.name, size: 36),
      ),
  ];

  Future<void> _pickVendor(List<VendorModel> vendors) async => _setVendor(
    await showSearchablePicker(
      context: context,
      title: 'Supplier',
      selectedValue: _selectedVendorId,
      addNewLabel: 'Add a new supplier',
      addNewValue: _addVendor,
      items: _choices(vendors),
    ),
  );

  Future<void> _setVendor(String? result) async {
    if (!mounted) return;
    var id = result;
    if (result == _addVendor) {
      final added = await Navigator.pushNamed(context, AppRoutes.addVendor);
      id = added is String && added.isNotEmpty ? added : null;
    }
    if (id == null || !mounted) return;
    final vendor = context.read<VendorProvider>().getVendorById(id);
    setState(() {
      _selectedVendorId = id;
      _selectedVendorName = vendor?.name ?? '';
    });
    _cursor.toGoods();
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createPurchaseOrders,
      featureName: 'Create Purchase Order',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final vendors = context.watch<VendorProvider>().activeVendors;
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);
    final count = _items.where((i) => i.productId != null).length;

    final total = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: OrderSum(
        // The button for low stock can bring in dozens.
        count > 1 ? 'Total of $count items' : 'Total',
        Money.withSymbol(symbol, _totalAmount),
        strong: true,
      ),
    );
    final send = ShimmerButton(
      label: _isLoading ? 'Sending…' : 'Send',
      icon: Icons.send_rounded,
      onPressed: _isLoading ? null : () => _saveOrder(asDraft: false),
    );
    final draft = OutlinedButton.icon(
      onPressed: _isLoading ? null : () => _saveOrder(asDraft: true),
      icon: const Icon(Icons.save_outlined),
      label: const Text('Save draft'),
    );
    final date = OrderDateField(
      label: 'Expected date *',
      date: _expectedDate,
      onTap: _pickDate,
    );
    final lowStock = TextButton.icon(
      onPressed: _fillWithLowStock,
      icon: const Icon(Icons.playlist_add_rounded, size: 20),
      label: const Text('Fill with low stock items'),
    );

    return AppScreenScaffold(
      icon: Icons.add_shopping_cart_rounded,
      title: 'New purchase order',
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
                    OrderFindField(
                      label: 'Supplier *',
                      icon: Icons.local_shipping_rounded,
                      hint: 'Type a name',
                      selected: _selectedVendorId,
                      name: _selectedVendorName,
                      autofocus: true,
                      items: [
                        ..._choices(vendors),
                        const PickerItem(
                          value: _addVendor,
                          label: 'Add a new supplier',
                          isAction: true,
                        ),
                      ],
                      onPicked: _setVendor,
                    ),
                    date,
                  ],
                ),
              ],
            ),
            OrderPanel(
              title: 'Items',
              trailing: lowStock,
              children: [_buildTable(symbol)],
            ),
          ]),
          side: orderApart([
            total,
            send,
            draft,
            OrderPanel(
              children: [
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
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
              title: 'Order details',
              icon: Icons.shopping_cart_rounded,
              children: [
                OrderPickField(
                  label: 'Supplier *',
                  icon: Icons.local_shipping_rounded,
                  name: _selectedVendorName,
                  hint: 'Choose a supplier',
                  onTap: () => _pickVendor(vendors),
                ),
                date,
                TextFormField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                  ),
                  minLines: 1,
                  maxLines: 3,
                ),
              ],
            ),
            FormSection(
              title: 'Items',
              icon: Icons.inventory_2_rounded,
              index: 1,
              children: [
                for (var i = 0; i < _items.length; i++) ...[
                  if (i > 0) const Divider(height: 9),
                  _buildItem(i, symbol),
                ],
                OutlinedButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add another item'),
                ),
                lowStock,
              ],
            ),
            total,
            const SizedBox(height: 20),
            send,
            const SizedBox(height: 12),
            draft,
          ],
        ),
      ),
    );
  }

  /// The goods as a table: a product by its name or its code, how many, Enter,
  /// and the next one.
  Widget _buildTable(String symbol) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final lines = _items.where((i) => i.productId != null).toList();
    final packed = lines.any((i) => i.unitsPerPack > 1);
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
        const OrderColumn('Cost of 1', width: 100),
        const OrderColumn('Amount', width: 108, from: 480),
      ],
      count: lines.length,
      keyOf: (i) => ObjectKey(lines[i]),
      onRemove: (i) => _take(lines[i]),
      cells: (context, i) {
        final item = lines[i];
        final product = products
            .where((p) => p.id == item.productId)
            .firstOrNull;
        final price = double.tryParse(item.priceController.text) ?? 0;
        return [
          GoodsName(
            item.productName,
            // What is left tells how many to buy.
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
          OrderCountFields(
            packs: item.qtyController,
            pieces: item.pieceController,
            packUnit: item.packUnit,
            baseUnit: item.baseUnit,
            inPacks: item.unitsPerPack > 1,
            besidePacks: packed,
            focusNode: _cursor.many(item),
            validator: (_) => item.baseQuantity <= 0 ? 'Required' : null,
            onChanged: () => setState(() {}),
            onDone: _cursor.toGoods,
          ),
          GoodsField(
            controller: item.priceController,
            label: 'Cost of 1 ${item.baseUnit}',
            decimal: true,
            onChanged: (_) => setState(() {}),
            onDone: _cursor.toGoods,
          ),
          FigureCell(Money.withSymbol(symbol, item.baseQuantity * price)),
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

  Widget _buildItem(int index, String symbol) {
    final item = _items[index];
    return Column(
      // So that a red "Required" goes away with its row, not to the next one.
      key: ObjectKey(item),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        OrderProductField(
          name: item.productName,
          onTap: () => _showProductPicker(index),
          onRemove: _items.length > 1 ? () => _removeItem(index) : null,
        ),
        if (item.productId != null)
          ResponsiveFormRow(
            spacing: 10,
            stackedSpacing: 10,
            children: [
              OrderQuantityFields(
                packs: item.qtyController,
                pieces: item.pieceController,
                packUnit: item.packUnit,
                baseUnit: item.baseUnit,
                inPacks: item.unitsPerPack > 1,
                validator: (v) {
                  final baseQty = toBaseQuantity(
                    packs: int.tryParse(v ?? '') ?? 0,
                    pieces: int.tryParse(item.pieceController.text) ?? 0,
                    unitsPerPack: item.unitsPerPack,
                  );
                  return baseQty <= 0 ? 'Required' : null;
                },
                onChanged: () => setState(() {}),
              ),
              TextFormField(
                controller: item.priceController,
                decoration: slimField(
                  'Cost of 1 ${item.baseUnit}',
                  before: '$symbol ',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
      ],
    );
  }
}
