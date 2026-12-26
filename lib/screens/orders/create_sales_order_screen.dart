import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/product_model.dart';
import '../../models/sales_order_model.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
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
import '../../utils/default_location.dart';
import 'widgets/order_kit.dart';

class CreateSalesOrderScreen extends StatefulWidget {
  const CreateSalesOrderScreen({super.key});

  @override
  State<CreateSalesOrderScreen> createState() => _CreateSalesOrderScreenState();
}

class _SOItemRow {
  String? productId;
  String productName = '';
  int availableStock = 0;
  String unit = 'pcs'; // Pack/display unit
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

class _CreateSalesOrderScreenState extends State<CreateSalesOrderScreen> {
  final _formKey = GlobalKey<FormState>();
  String? _selectedCustomerId;
  String _selectedCustomerName = '';
  final _notesController = TextEditingController();
  final List<_SOItemRow> _items = [_SOItemRow()];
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

  void _addItem() => setState(() => _items.add(_SOItemRow()));

  void _removeItem(int index) {
    if (_items.length <= 1) return;
    setState(() {
      _items[index].dispose();
      _items.removeAt(index);
    });
  }

  Future<void> _saveOrder({required bool asDraft}) async {
    if (!checkForm(_formKey)) {
      // In a table a field turns red, and has no room to say why.
      if (FormSides.fitsIn(context)) {
        showErrorSnackBar(
          context,
          'Check how many. The red ones are empty or more than you have.',
        );
      }
      return;
    }
    if (_selectedCustomerId == null) {
      showErrorSnackBar(context, 'Choose a customer first.');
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
    final productsById = {
      for (final p in context.read<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final soItems = validItems
        .map(
          (i) => SOItem(
            productId: i.productId!,
            productName: i.productName,
            quantity: i.baseQuantity,
            unitPrice: double.tryParse(i.priceController.text) ?? 0,
            unitCostAtSale: productsById[i.productId!]?.costPrice,
          ),
        )
        .toList();

    final order = SalesOrderModel(
      id: '',
      customerId: _selectedCustomerId!,
      customerName: _selectedCustomerName,
      status: asDraft ? SOStatus.draft : SOStatus.confirmed,
      items: soItems,
      totalAmount: _totalAmount,
      notes: _notesController.text.trim(),
      createdBy: user.uid,
      createdByName: user.name,
      createdAt: now,
      updatedAt: now,
    );

    final defaultLoc = defaultStockLocation(context.read<SettingsProvider>());
    final id = await context.read<SalesOrderProvider>().addOrder(
      order,
      defaultLocation: defaultLoc,
    );
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (id != null) {
      // A confirmed order reserves (holds) stock, so refresh those products
      // immediately; drafts hold nothing.
      if (!asDraft) {
        context.read<ProductProvider>().refreshProductsByIds(
          soItems.map((e) => e.productId),
        );
      }
      HapticFeedback.mediumImpact();
      showSuccessOverlay(
        context,
        message: asDraft ? 'Draft saved' : 'Customer order confirmed',
      );
      Navigator.pop(context);
    } else {
      showErrorSnackBar(
        context,
        context.read<SalesOrderProvider>().errorMessage ??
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

  void _fill(_SOItemRow item, ProductModel p) {
    item.productId = p.id;
    item.productName = p.name;
    // Its goods are kept aside from the shelves, not from a parcel on the way.
    item.availableStock = p.sellableQuantity;
    item.unit = p.packUnit;
    item.baseUnit = p.baseUnit;
    item.packUnit = p.unitsPerPack > 1 ? p.packUnit : p.baseUnit;
    item.unitsPerPack = p.unitsPerPack;
    if (p.sellingPrice > 0 && item.priceController.text.isEmpty) {
      item.priceController.text = p.sellingPrice.toStringAsFixed(2);
    }
  }

  /// Found by typing on a computer: a new line with one of it, or one more where
  /// it is on the order already. Then the cursor stands in how many.
  void _put(ProductModel p) {
    var item = _items.where((i) => i.productId == p.id).firstOrNull;
    setState(() {
      if (item == null) {
        item = _items.where((i) => i.productId == null).firstOrNull;
        if (item == null) _items.add(item = _SOItemRow());
        _fill(item!, p);
      }
      final many = item!.qtyController;
      many.text = '${(int.tryParse(many.text) ?? 0) + 1}';
    });
    _cursor.toMany(item!);
  }

  /// The table of a computer shows no empty line, but the form counts on one.
  void _take(_SOItemRow item) => setState(() {
    _items.remove(item);
    item.dispose();
    if (_items.isEmpty) _items.add(_SOItemRow());
  });

  static const _addCustomer = '__create_new__';

  static List<PickerItem> _choices(List<CustomerModel> customers) => [
    for (final c in customers)
      PickerItem(
        value: c.id,
        label: c.name,
        subtitle: c.phone.isNotEmpty ? c.phone : null,
        leading: LetterBlock(c.name, size: 40),
      ),
  ];

  Future<void> _pickCustomer(List<CustomerModel> customers) async =>
      _setCustomer(
        await showSearchablePicker(
          context: context,
          title: 'Customer',
          selectedValue: _selectedCustomerId,
          addNewLabel: pageIsOpen(context, AppRoutes.addCustomer, listen: false)
              ? 'Add a customer'
              : null,
          addNewValue: _addCustomer,
          items: _choices(customers),
        ),
      );

  Future<void> _setCustomer(String? result) async {
    if (!mounted) return;
    var id = result;
    if (result == _addCustomer) {
      final added = await Navigator.pushNamed(context, AppRoutes.addCustomer);
      id = added is String && added.isNotEmpty ? added : null;
    }
    if (id == null || !mounted) return;
    final customer = context.read<CustomerProvider>().getCustomerById(id);
    setState(() {
      _selectedCustomerId = id;
      _selectedCustomerName = customer?.name ?? '';
    });
    _cursor.toGoods();
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createSalesOrders,
      featureName: 'New customer order',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final customers = context.watch<CustomerProvider>().activeCustomers;
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);

    final total = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: OrderSum(
        'Total',
        Money.withSymbol(symbol, _totalAmount),
        strong: true,
      ),
    );
    final confirm = ShimmerButton(
      label: _isLoading ? 'Saving…' : 'Save',
      icon: Icons.check_rounded,
      onPressed: _isLoading ? null : () => _saveOrder(asDraft: false),
    );
    final draft = OutlinedButton.icon(
      onPressed: _isLoading ? null : () => _saveOrder(asDraft: true),
      icon: const Icon(Icons.save_outlined),
      label: const Text('Save draft'),
    );

    return AppScreenScaffold(
      icon: Icons.add_chart_rounded,
      title: 'New customer order',
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides(
          sideWidth: orderSideWidth(context),
          main: orderApart([
            OrderPanel(
              children: [
                OrderFindField(
                  label: 'Customer',
                  icon: Icons.person_rounded,
                  hint: 'Type a name',
                  selected: _selectedCustomerId,
                  name: _selectedCustomerName,
                  detail:
                      customers
                          .where((c) => c.id == _selectedCustomerId)
                          .firstOrNull
                          ?.phone ??
                      '',
                  autofocus: true,
                  items: [
                    ..._choices(customers),
                    if (pageIsOpen(context, AppRoutes.addCustomer))
                      const PickerItem(
                        value: _addCustomer,
                        label: 'Add a customer',
                        isAction: true,
                      ),
                  ],
                  onPicked: _setCustomer,
                ),
              ],
            ),
            OrderPanel(title: 'Items', children: [_buildTable(symbol)]),
          ]),
          side: orderApart([
            total,
            confirm,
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
          button: confirm,
          narrow: [
            FormSection(
              title: 'Order details',
              icon: Icons.receipt_long_rounded,
              children: [
                OrderPickField(
                  label: 'Customer',
                  icon: Icons.person_rounded,
                  name: _selectedCustomerName,
                  hint: 'Choose a customer',
                  onTap: () => _pickCustomer(customers),
                ),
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
              ],
            ),
            total,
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
    final lines = _items.where((i) => i.productId != null).toList();
    final packed = lines.any((i) => i.unitsPerPack > 1);
    return OrderTable(
      columns: [
        const OrderColumn.name(),
        OrderCountFields.column(packed: packed),
        const OrderColumn('Price of 1', width: 100),
        const OrderColumn('Amount', width: 108, from: 480),
      ],
      count: lines.length,
      keyOf: (i) => ObjectKey(lines[i]),
      onRemove: (i) => _take(lines[i]),
      cells: (context, i) {
        final item = lines[i];
        final there = _stockWords(item);
        final over = item.baseQuantity > item.availableStock;
        final price = double.tryParse(item.priceController.text) ?? 0;
        return [
          GoodsName(
            item.productName,
            line: over ? 'Only $there' : there,
            lineColor: over
                ? AppTheme.danger(context)
                : AppTheme.stockColorFor(context, item.availableStock),
          ),
          OrderCountFields(
            packs: item.qtyController,
            pieces: item.pieceController,
            packUnit: item.packUnit,
            baseUnit: item.baseUnit,
            inPacks: item.unitsPerPack > 1,
            besidePacks: packed,
            focusNode: _cursor.many(item),
            validator: (_) => _wrong(item),
            onChanged: () => setState(() {}),
            onDone: _cursor.toGoods,
          ),
          GoodsField(
            controller: item.priceController,
            label: 'Price of 1 ${item.baseUnit}',
            decimal: true,
            onChanged: (_) => setState(() {}),
            onDone: _cursor.toGoods,
          ),
          FigureCell(Money.withSymbol(symbol, item.baseQuantity * price)),
        ];
      },
      foot: GoodsSearch(
        focusNode: _cursor.goods,
        products: context.watch<ProductProvider>().analyticsProducts,
        onPicked: _put,
      ),
    );
  }

  static String _stockWords(_SOItemRow item) =>
      '${formatQuantityWithUnits(baseQuantity: item.availableStock, baseUnit: item.baseUnit, packUnit: item.packUnit, unitsPerPack: item.unitsPerPack)} in stock';

  /// Why how many cannot be right, or null.
  static String? _wrong(_SOItemRow item) => item.baseQuantity <= 0
      ? 'Required'
      : item.baseQuantity > item.availableStock
      ? 'Only ${item.availableStock} in stock'
      : null;

  Widget _buildItem(int index, String symbol) {
    final item = _items[index];
    final chosen = item.productId != null;
    return Column(
      // So that a red "Required" goes away with its row, not to the next one.
      key: ObjectKey(item),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        OrderProductField(
          name: item.productName,
          words: chosen ? _stockWords(item) : null,
          wordsColor: AppTheme.stockColorFor(context, item.availableStock),
          onTap: () => _showProductPicker(index),
          onRemove: _items.length > 1 ? () => _removeItem(index) : null,
        ),
        if (chosen)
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
                validator: (_) => _wrong(item),
                onChanged: () => setState(() {}),
              ),
              TextFormField(
                controller: item.priceController,
                decoration: slimField(
                  'Price of 1 ${item.baseUnit}',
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
