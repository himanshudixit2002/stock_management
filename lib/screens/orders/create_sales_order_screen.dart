import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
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
import '../../widgets/glass_panel.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/success_overlay.dart';
import '../../utils/currency.dart';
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
    if (!_formKey.currentState!.validate()) return;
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

    final locations = context.read<SettingsProvider>().locations;
    final defaultLoc = locations.isNotEmpty ? locations.first : 'Main';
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
        message: asDraft ? 'Draft saved' : 'Sales order confirmed',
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
    final products = context.read<ProductProvider>().allProducts;
    final p = await showProductPicker(
      context: context,
      products: products,
      selectedProductId: _items[itemIndex].productId,
    );
    if (p == null || !mounted) return;
    setState(() {
      _items[itemIndex].productId = p.id;
      _items[itemIndex].productName = p.name;
      _items[itemIndex].availableStock = p.availableQuantity;
      _items[itemIndex].unit = p.packUnit;
      _items[itemIndex].baseUnit = p.baseUnit;
      _items[itemIndex].packUnit = p.unitsPerPack > 1 ? p.packUnit : p.baseUnit;
      _items[itemIndex].unitsPerPack = p.unitsPerPack;
      if (p.sellingPrice > 0 &&
          _items[itemIndex].priceController.text.isEmpty) {
        _items[itemIndex].priceController.text = p.sellingPrice.toStringAsFixed(
          2,
        );
      }
    });
  }

  Future<void> _pickCustomer(List<CustomerModel> customers) async {
    final result = await showSearchablePicker(
      context: context,
      title: 'Customer',
      selectedValue: _selectedCustomerId,
      addNewLabel: 'Create new customer',
      addNewValue: '__create_new__',
      items: [
        for (final c in customers)
          PickerItem(
            value: c.id,
            label: c.name,
            subtitle: c.email.isNotEmpty ? c.email : null,
            leading: LetterBlock(c.name, size: 36),
          ),
      ],
    );
    if (!mounted) return;
    var id = result;
    if (result == '__create_new__') {
      final added = await Navigator.pushNamed(context, AppRoutes.addCustomer);
      id = added is String && added.isNotEmpty ? added : null;
    }
    if (id == null || !mounted) return;
    final customer = context.read<CustomerProvider>().getCustomerById(id);
    setState(() {
      _selectedCustomerId = id;
      _selectedCustomerName = customer?.name ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createSalesOrders,
      featureName: 'Create Sales Order',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final customers = context.watch<CustomerProvider>().activeCustomers;
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.add_chart_rounded,
      title: 'New sales order',
      body: Form(
        key: _formKey,
        child: ResponsiveBody(
          useFormWidth: true,
          child: ListView(
            padding: EdgeInsets.fromLTRB(side, 8, side, 32),
            children: [
              FormSection(
                title: 'Order details',
                icon: Icons.receipt_long_rounded,
                children: [
                  OrderPickField(
                    label: 'Customer *',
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
              GlassPanel(
                useContentVariant: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: OrderSum(
                  'Total',
                  Money.withSymbol(symbol, _totalAmount),
                  strong: true,
                ),
              ),
              const SizedBox(height: 20),
              ShimmerButton(
                label: _isLoading ? 'Confirming…' : 'Confirm',
                icon: Icons.check_rounded,
                onPressed: _isLoading ? null : () => _saveOrder(asDraft: false),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _isLoading ? null : () => _saveOrder(asDraft: true),
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save draft'),
              ),
            ],
          ),
        ),
      ),
    );
  }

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
          words: chosen
              ? '${formatQuantityWithUnits(baseQuantity: item.availableStock, baseUnit: item.baseUnit, packUnit: item.packUnit, unitsPerPack: item.unitsPerPack)} in stock'
              : null,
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
                validator: (v) {
                  final baseQty = toBaseQuantity(
                    packs: int.tryParse(v ?? '') ?? 0,
                    pieces: int.tryParse(item.pieceController.text) ?? 0,
                    unitsPerPack: item.unitsPerPack,
                  );
                  if (baseQty <= 0) return 'Required';
                  if (baseQty > item.availableStock) {
                    return 'Only ${item.availableStock} in stock';
                  }
                  return null;
                },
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
