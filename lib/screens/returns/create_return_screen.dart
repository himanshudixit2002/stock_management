import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../models/return_model.dart';
import '../../models/sales_order_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/return_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/success_overlay.dart';
import '../../config/app_navigation.dart';
import '../../utils/unit_conversion.dart';
import '../../utils/date_formats.dart';
import '../../utils/currency.dart';
import '../orders/purchase_order_list_screen.dart' show PurchaseOrderCard;
import '../orders/sales_order_list_screen.dart' show SalesOrderCard;
import '../orders/widgets/order_kit.dart';
import '../../widgets/show_sheet.dart';

class CreateReturnScreen extends StatefulWidget {
  const CreateReturnScreen({super.key});

  @override
  State<CreateReturnScreen> createState() => _CreateReturnScreenState();
}

class _ReturnItemRow {
  String? productId;
  String productName = '';
  String baseUnit = 'pcs';
  String packUnit = 'box';
  int unitsPerPack = 1;
  final TextEditingController qtyController = TextEditingController(); // packs
  final TextEditingController pieceController = TextEditingController();
  final TextEditingController reasonController = TextEditingController();

  /// What state the goods came back in.
  ///
  /// [ReturnProvider] has always branched on this to write unsellable stock
  /// straight off again instead of letting it rejoin sellable inventory — but
  /// nothing in the app ever set the field, so that branch was unreachable and
  /// every return, including physically destroyed goods, went back on the shelf.
  String condition = _ReturnItemRow.resaleable;

  /// The empty string is what the model defaults to, and
  /// `ReturnProvider._isUnsellable` treats it as resaleable.
  static const String resaleable = '';

  /// Matches the vocabulary `_isUnsellable` already recognises.
  static const List<({String value, String label})> conditions = [
    (value: resaleable, label: 'Good, goes back to stock'),
    (value: 'damaged', label: 'Damaged'),
    (value: 'defective', label: 'Not working'),
    (value: 'expired', label: 'Expired'),
    (value: 'broken', label: 'Broken'),
  ];

  int get baseQuantity => toBaseQuantity(
    packs: int.tryParse(qtyController.text) ?? 0,
    pieces: int.tryParse(pieceController.text) ?? 0,
    unitsPerPack: unitsPerPack,
  );

  void dispose() {
    qtyController.dispose();
    pieceController.dispose();
    reasonController.dispose();
  }
}

/// An order that goods can come back from, as the form shows and saves it.
typedef _Order = ({
  String id,
  String summary,
  String words,
  String goods,
  String partyId,
  String partyName,
});

class _CreateReturnScreenState extends State<CreateReturnScreen> {
  final _formKey = GlobalKey<FormState>();
  ReturnType _returnType = ReturnType.customerReturn;
  String? _selectedPartyId;
  String _selectedPartyName = '';
  String _relatedOrderId = '';
  String _relatedOrderSummary = '';

  /// Whose order it is. Empty for a customer who was not written down.
  String _relatedPartyId = '';

  /// The chosen order as the form shows it, and what is on it.
  String _relatedOrderWords = '';
  String _relatedOrderGoods = '';
  final _notesController = TextEditingController();
  final _orderSearchController = TextEditingController();
  final List<_ReturnItemRow> _items = [_ReturnItemRow()];
  final _cursor = OrderCursor();
  bool _isLoading = false;

  @override
  void dispose() {
    _notesController.dispose();
    _orderSearchController.dispose();
    _cursor.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  void _addItem() => setState(() => _items.add(_ReturnItemRow()));

  void _removeItem(int index) {
    if (_items.length <= 1) return;
    setState(() {
      _items[index].dispose();
      _items.removeAt(index);
    });
  }

  void _switchReturnType(ReturnType type) {
    // A second tap on the same one must not take away what is chosen.
    if (type == _returnType) return;
    setState(() {
      _returnType = type;
      _selectedPartyId = null;
      _selectedPartyName = '';
      _forgetOrder();
    });
  }

  /// Finishing the return changes its order, so it must not be the order of
  /// somebody else.
  void _choose({required String id, required String name}) {
    setState(() {
      if (_relatedPartyId.isNotEmpty && _relatedPartyId != id) _forgetOrder();
      _selectedPartyId = id;
      _selectedPartyName = name;
    });
    _cursor.toGoods();
  }

  void _forgetOrder() {
    _relatedPartyId = '';
    _relatedOrderId = '';
    _relatedOrderSummary = '';
    _relatedOrderWords = '';
    _relatedOrderGoods = '';
  }

  void _setOrder(_Order order) => setState(() {
    _relatedPartyId = order.partyId;
    _relatedOrderId = order.id;
    _relatedOrderSummary = order.summary;
    _relatedOrderWords = order.words;
    _relatedOrderGoods = order.goods;
    if (_selectedPartyId == null && order.partyId.isNotEmpty) {
      _selectedPartyId = order.partyId;
      _selectedPartyName = order.partyName;
    }
  });

  Future<void> _saveReturn() async {
    if (!_formKey.currentState!.validate()) {
      // In a table a field turns red, and has no room to say why.
      if (FormSides.fitsIn(context)) {
        showErrorSnackBar(context, 'Write how many. The empty ones are red.');
      }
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
    final returnItems = validItems
        .map(
          (i) => ReturnItem(
            productId: i.productId!,
            productName: i.productName,
            quantity: i.baseQuantity,
            reason: i.reasonController.text.trim(),
            // Was omitted, so it defaulted to '' and ReturnProvider's
            // write-off branch never ran.
            condition: i.condition,
          ),
        )
        .toList();

    final returnModel = ReturnModel(
      id: '',
      type: _returnType,
      relatedOrderId: _relatedOrderId,
      relatedOrderSummary: _relatedOrderSummary,
      customerId: _returnType == ReturnType.customerReturn
          ? (_selectedPartyId ?? '')
          : '',
      customerName: _returnType == ReturnType.customerReturn
          ? _selectedPartyName
          : '',
      vendorId: _returnType == ReturnType.vendorReturn
          ? (_selectedPartyId ?? '')
          : '',
      vendorName: _returnType == ReturnType.vendorReturn
          ? _selectedPartyName
          : '',
      items: returnItems,
      status: ReturnStatus.pending,
      notes: _notesController.text.trim(),
      createdBy: user.uid,
      createdByName: user.name,
      createdAt: now,
      updatedAt: now,
    );

    final id = await context.read<ReturnProvider>().addReturn(returnModel);
    if (!mounted) return;
    setState(() => _isLoading = false);

    if (id != null) {
      HapticFeedback.mediumImpact();
      showSuccessOverlay(context, message: 'Return created');
    } else {
      showErrorSnackBar(
        context,
        context.read<ReturnProvider>().errorMessage ??
            'Could not create return',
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

  static void _fill(_ReturnItemRow item, ProductModel p) {
    item.productId = p.id;
    item.productName = p.name;
    item.baseUnit = p.baseUnit;
    item.packUnit = p.unitsPerPack > 1 ? p.packUnit : p.baseUnit;
    item.unitsPerPack = p.unitsPerPack;
  }

  /// Found by typing on a computer: a new line with one of it, or one more where
  /// it is on the return already. Then the cursor stands in how many.
  void _put(ProductModel p) {
    var item = _items.where((i) => i.productId == p.id).firstOrNull;
    setState(() {
      if (item == null) {
        item = _items.where((i) => i.productId == null).firstOrNull;
        if (item == null) _items.add(item = _ReturnItemRow());
        _fill(item!, p);
      }
      final many = item!.qtyController;
      many.text = '${(int.tryParse(many.text) ?? 0) + 1}';
    });
    _cursor.toMany(item!);
  }

  /// The table of a computer shows no empty line, but the form counts on one.
  void _take(_ReturnItemRow item) => setState(() {
    _items.remove(item);
    item.dispose();
    if (_items.isEmpty) _items.add(_ReturnItemRow());
  });

  void _showOrderLookup() {
    final isCustomer = _returnType == ReturnType.customerReturn;
    final party = _selectedPartyId;
    final symbol = Money.symbolOf(context, listen: false);
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (sheet) {
        void choose(_Order order) {
          _setOrder(order);
          Navigator.pop(sheet);
        }

        final cards = <Widget>[
          if (isCustomer)
            for (final o in context.read<SalesOrderProvider>().orders)
              if (party == null || o.customerId == party)
                SalesOrderCard(
                  order: o,
                  symbol: symbol,
                  goods: _goodsOfSale(o),
                  onTap: () => choose(_saleOf(o, symbol)),
                ),
          if (!isCustomer)
            for (final o in context.read<PurchaseOrderProvider>().orders)
              if (party == null || o.vendorId == party)
                PurchaseOrderCard(
                  order: o,
                  symbol: symbol,
                  goods: _goodsOfPurchase(o),
                  onTap: () => choose(_purchaseOf(o, symbol)),
                ),
        ];
        final who = isCustomer ? 'customer' : 'supplier';
        return SlideUpSheet(
          title: 'Which order?',
          subtitle: party == null
              ? 'These are all orders. Choose the $who first to see only '
                    'theirs.'
              : null,
          child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * 0.66,
            child: cards.isEmpty
                ? Center(
                    child: Text(
                      party == null
                          ? 'No orders yet.'
                          : 'No orders of this $who yet.',
                      style: Theme.of(sheet).textTheme.bodyMedium,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: cards.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => cards[i],
                  ),
          ),
        );
      },
    );
  }

  static _Order _saleOf(SalesOrderModel o, String symbol) => (
    id: o.id,
    summary: _summaryOfSale(o),
    words: _wordsOf('Sales order', o.createdAt, o.totalAmount, symbol),
    goods: '${orderNumber('SO', o.id)}: ${_goodsOfSale(o)}',
    partyId: o.customerId,
    partyName: o.customerName,
  );

  static _Order _purchaseOf(PurchaseOrderModel o, String symbol) => (
    id: o.id,
    summary: _summaryOfPurchase(o),
    words: _wordsOf('Purchase order', o.createdAt, o.totalAmount, symbol),
    goods: '${orderNumber('PO', o.id)}: ${_goodsOfPurchase(o)}',
    partyId: o.vendorId,
    partyName: o.vendorName,
  );

  static String _wordsOf(
    String kind,
    DateTime made,
    double total,
    String symbol,
  ) => '$kind, ${AppDates.day.format(made)}, ${Money.short(symbol, total)}';

  /// What is on an order. Two orders of one customer can differ in nothing else.
  static String _goodsOf(List<(String, String)> goods) => goods.isEmpty
      ? 'No items'
      : [
          for (final (name, many) in goods.take(4))
            '${name.isEmpty ? 'Product without a name' : name} ×$many',
          if (goods.length > 4) 'and ${goods.length - 4} more',
        ].join(', ');

  static String _goodsOfSale(SalesOrderModel o) =>
      _goodsOf([for (final i in o.items) (i.productName, '${i.quantity}')]);

  static String _goodsOfPurchase(PurchaseOrderModel o) => _goodsOf([
    for (final i in o.items)
      (
        i.productName,
        // Only what came can go back.
        i.receivedQuantity < i.quantity
            ? '${i.quantity} (${i.receivedQuantity} came)'
            : '${i.quantity}',
      ),
  ]);

  /// Saved with the return, so its words and the plain number of the total stay
  /// as they are.
  static String _summaryOfSale(SalesOrderModel o) {
    final preview = o.items
        .take(4)
        .map((i) {
          final name = i.productName.isNotEmpty ? i.productName : i.productId;
          return '$name ×${i.quantity}';
        })
        .join(', ');
    final more = o.items.length > 4 ? '… +${o.items.length - 4} more' : '';
    final detail =
        '${o.statusLabel} · ${AppDates.day.format(o.createdAt)} · ${o.items.length} line(s)';
    return [
      'Sales order · ${o.customerName.isNotEmpty ? o.customerName : 'Customer'} · ${o.statusLabel}',
      '$detail · Total ${o.totalAmount.toStringAsFixed(2)}',
      if (preview.isNotEmpty) 'Lines: $preview$more',
      'Document ID: ${o.id}',
    ].join('\n');
  }

  /// Saved with the return, as [_summaryOfSale] is.
  static String _summaryOfPurchase(PurchaseOrderModel o) {
    final preview = o.items
        .take(4)
        .map((i) {
          final name = i.productName.isNotEmpty ? i.productName : i.productId;
          return '$name ×${i.quantity} (rcvd ${i.receivedQuantity})';
        })
        .join(', ');
    final more = o.items.length > 4 ? '… +${o.items.length - 4} more' : '';
    final detail =
        '${o.statusLabel} · ${AppDates.day.format(o.createdAt)} · ${o.items.length} line(s)';
    return [
      'Purchase order · ${o.vendorName.isNotEmpty ? o.vendorName : 'Supplier'} · ${o.statusLabel}',
      '$detail · Total ${o.totalAmount.toStringAsFixed(2)}',
      if (preview.isNotEmpty) 'Lines: $preview$more',
      'Document ID: ${o.id}',
    ].join('\n');
  }

  static const _addNew = '__create_new__';

  static List<PickerItem> _customerChoices(List<CustomerModel> customers) => [
    for (final c in customers)
      PickerItem(
        value: c.id,
        label: c.name,
        subtitle: c.email.isNotEmpty ? c.email : null,
        leading: LetterBlock(c.name, size: 36),
      ),
  ];

  static List<PickerItem> _vendorChoices(List<VendorModel> vendors) => [
    for (final v in vendors)
      PickerItem(
        value: v.id,
        label: v.name,
        leading: LetterBlock(v.name, size: 36),
      ),
  ];

  Future<void> _pickCustomer(List<CustomerModel> customers) async =>
      _setCustomer(
        await showSearchablePicker(
          context: context,
          title: 'Customer',
          selectedValue: _selectedPartyId,
          addNewLabel: 'Create new customer',
          addNewValue: _addNew,
          items: _customerChoices(customers),
        ),
      );

  Future<void> _setCustomer(String? result) async {
    if (!mounted) return;
    var id = result;
    if (result == _addNew) {
      final added = await context.pushAppRoute(AppRoutes.addCustomer);
      id = added is String && added.isNotEmpty ? added : null;
    }
    if (id == null || !mounted) return;
    final customer = context.read<CustomerProvider>().getCustomerById(id);
    _choose(id: id, name: customer?.name ?? '');
  }

  Future<void> _pickVendor(List<VendorModel> vendors) async => _setVendor(
    await showSearchablePicker(
      context: context,
      title: 'Supplier',
      selectedValue: _selectedPartyId,
      addNewLabel: 'Add a new supplier',
      addNewValue: _addNew,
      items: _vendorChoices(vendors),
    ),
  );

  Future<void> _setVendor(String? result) async {
    if (!mounted) return;
    var id = result;
    if (result == _addNew) {
      final added = await context.pushAppRoute(AppRoutes.addVendor);
      id = added is String && added.isNotEmpty ? added : null;
    }
    if (id == null || !mounted) return;
    final vendor = context.read<VendorProvider>().getVendorById(id);
    _choose(id: id, name: vendor?.name ?? '');
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.createReturns,
      featureName: 'Create Return',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final customers = context.watch<CustomerProvider>().activeCustomers;
    final vendors = context.watch<VendorProvider>().activeVendors;
    final isCustomer = _returnType == ReturnType.customerReturn;
    final side = Responsive.horizontalPadding(context);

    final kinds = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _typeChip('From a customer', ReturnType.customerReturn),
        _typeChip('To a supplier', ReturnType.vendorReturn),
      ],
    );
    final save = ShimmerButton(
      label: _isLoading ? 'Saving…' : 'Save return',
      icon: Icons.check_rounded,
      onPressed: _isLoading ? null : _saveReturn,
    );
    const orderPicture = ToyBlock(
      icon: Icons.receipt_long_rounded,
      color: AppTheme.primaryColor,
      size: 30,
    );

    return AppScreenScaffold(
      icon: Icons.assignment_return_rounded,
      title: 'New return',
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides(
          sideWidth: orderSideWidth(context),
          main: [
            kinds,
            const SizedBox(height: 14),
            OrderPanel(
              children: [
                OrderFieldRow(
                  children: [
                    OrderFindField(
                      // Another kind of return is another list.
                      key: ValueKey(_returnType),
                      label: isCustomer ? 'Customer' : 'Supplier',
                      icon: isCustomer
                          ? Icons.person_rounded
                          : Icons.local_shipping_rounded,
                      hint: 'Type a name',
                      items: [
                        if (isCustomer)
                          ..._customerChoices(customers)
                        else
                          ..._vendorChoices(vendors),
                        PickerItem(
                          value: _addNew,
                          label: isCustomer
                              ? 'Create new customer'
                              : 'Add a new supplier',
                          isAction: true,
                        ),
                      ],
                      selected: _selectedPartyId,
                      name: _selectedPartyName,
                      autofocus: true,
                      onPicked: isCustomer ? _setCustomer : _setVendor,
                    ),
                    _buildOrderField(orderPicture),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            OrderPanel(
              title: 'Items',
              children: [..._goodsOfOrder(), _buildTable()],
            ),
          ],
          side: orderApart([
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: OrderSum(
                'In all',
                howMany(
                  _items
                      .where((i) => i.productId != null)
                      .fold(0, (sum, i) => sum + i.baseQuantity),
                  'unit',
                ),
                strong: true,
              ),
            ),
            save,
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
              title: 'Return details',
              icon: Icons.assignment_return_rounded,
              children: [
                kinds,
                OrderPickField(
                  label: isCustomer ? 'Customer' : 'Supplier',
                  icon: isCustomer
                      ? Icons.person_rounded
                      : Icons.local_shipping_rounded,
                  name: _selectedPartyName,
                  hint: isCustomer ? 'Choose a customer' : 'Choose a supplier',
                  onTap: () => isCustomer
                      ? _pickCustomer(customers)
                      : _pickVendor(vendors),
                ),
                OrderPickField(
                  label: 'Order it came from (optional)',
                  icon: Icons.receipt_long_rounded,
                  name: _relatedOrderWords,
                  detail: _relatedOrderGoods,
                  hint: 'Choose an order',
                  picture: orderPicture,
                  onTap: _showOrderLookup,
                  onClear: () => setState(_forgetOrder),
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
                  _buildItem(i),
                ],
                OutlinedButton.icon(
                  onPressed: _addItem,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add another item'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            save,
          ],
        ),
      ),
    );
  }

  /// On a computer the orders are found in the field itself: by their number, by
  /// whose they are, or by what is on them.
  Widget _buildOrderField(Widget picture) {
    final symbol = Money.symbolOf(context);
    final party = _selectedPartyId;
    final orders = _returnType == ReturnType.customerReturn
        ? [
            for (final o in context.watch<SalesOrderProvider>().orders)
              if (party == null || o.customerId == party) _saleOf(o, symbol),
          ]
        : [
            for (final o in context.watch<PurchaseOrderProvider>().orders)
              if (party == null || o.vendorId == party) _purchaseOf(o, symbol),
          ];
    // Its day and its amount. What kind it is, the field says already.
    String short(String words) => words.split(', ').skip(1).join(', ');
    return OrderFindField(
      key: ValueKey((_returnType, 'order')),
      label: 'Order it came from (optional)',
      icon: Icons.receipt_long_rounded,
      hint: 'Type a number or a product',
      picture: picture,
      items: [
        for (final o in orders)
          PickerItem(
            value: o.id,
            // Whose it is, until that is chosen.
            label: party == null && o.partyName.isNotEmpty
                ? o.partyName
                : short(o.words),
            subtitle: o.goods,
          ),
      ],
      selected: _relatedOrderId,
      name: short(_relatedOrderWords),
      detail: _relatedOrderGoods,
      onPicked: (id) {
        _setOrder(orders.firstWhere((o) => o.id == id));
        _cursor.toGoods();
      },
      onClear: () => setState(_forgetOrder),
    );
  }

  /// What is on the chosen order, to put on the return with one click.
  List<Widget> _goodsOfOrder() {
    if (_relatedOrderId.isEmpty) return const [];
    final ids = _returnType == ReturnType.customerReturn
        ? context
              .watch<SalesOrderProvider>()
              .getOrderById(_relatedOrderId)
              ?.items
              .map((i) => i.productId)
        : context
              .watch<PurchaseOrderProvider>()
              .getOrderById(_relatedOrderId)
              ?.items
              .map((i) => i.productId);
    final there = {for (final i in _items) i.productId};
    final products = [
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        if ((ids?.contains(p.id) ?? false) && !there.contains(p.id)) p,
    ];
    if (products.isEmpty) return const [];
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'On that order:',
            style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
          ),
          for (final p in products.take(8))
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 16),
              label: Text(p.name),
              onPressed: () => _put(p),
            ),
        ],
      ),
    ];
  }

  /// The goods as a table: a product by its name or its code, how many, why, and
  /// the next one.
  Widget _buildTable() {
    final lines = _items.where((i) => i.productId != null).toList();
    final packed = lines.any((i) => i.unitsPerPack > 1);
    // In the smallest window four fields leave no room for a name.
    final small = MediaQuery.sizeOf(context).width < 1000;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        OrderTable(
          columns: [
            const OrderColumn.name(),
            OrderCountFields.column(packed: packed),
            if (small)
              const OrderColumn('Reason, condition', width: 168, end: false)
            else ...[
              const OrderColumn('Reason', width: 150, end: false),
              const OrderColumn('Condition', width: 168, end: false),
            ],
          ],
          count: lines.length,
          keyOf: (i) => ObjectKey(lines[i]),
          onRemove: (i) => _take(lines[i]),
          cells: (context, i) {
            final item = lines[i];
            final reason = OrderWordsCell(
              label: 'Reason',
              hint: 'Why?',
              value: item.reasonController.text,
              onChanged: (words) => item.reasonController.text = words,
              onDone: _cursor.toGoods,
            );
            final condition = DropdownButtonFormField<String>(
              initialValue: item.condition,
              isDense: true,
              isExpanded: true,
              decoration: orderCellField(),
              // The open list says the rest: "goes back to stock".
              selectedItemBuilder: (_) => [
                for (final c in _ReturnItemRow.conditions)
                  Text(c.label.split(',').first),
              ],
              items: [
                for (final c in _ReturnItemRow.conditions)
                  DropdownMenuItem(
                    value: c.value,
                    child: Text(
                      c.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(
                () => item.condition = v ?? _ReturnItemRow.resaleable,
              ),
            );
            return [
              GoodsName(item.productName),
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
              if (small)
                Column(spacing: 6, children: [reason, condition])
              else ...[
                reason,
                condition,
              ],
            ];
          },
          foot: GoodsSearch(
            focusNode: _cursor.goods,
            products: context.watch<ProductProvider>().analyticsProducts,
            showPrice: false,
            onPicked: _put,
          ),
        ),
        if (lines.isNotEmpty)
          const OrderSmallPrint(
            'Only good items go back to stock. The rest is written off.',
          ),
      ],
    );
  }

  Widget _buildItem(int index) {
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
        if (item.productId != null) ...[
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
              ),
              TextFormField(
                controller: item.reasonController,
                decoration: const InputDecoration(
                  labelText: 'Reason',
                  isDense: true,
                ),
              ),
            ],
          ),
          // Decides whether these units rejoin sellable stock or are written off
          // on arrival.
          DropdownButtonFormField<String>(
            initialValue: item.condition,
            isDense: true,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Condition',
              isDense: true,
              helperText:
                  'Only good items go back to stock. The rest is written off.',
            ),
            items: [
              for (final c in _ReturnItemRow.conditions)
                DropdownMenuItem(value: c.value, child: Text(c.label)),
            ],
            onChanged: (v) =>
                setState(() => item.condition = v ?? _ReturnItemRow.resaleable),
          ),
        ],
      ],
    );
  }

  Widget _typeChip(String label, ReturnType type) => ChoiceChip(
    label: Text(label),
    selected: _returnType == type,
    onSelected: (_) => _switchReturnType(type),
  );
}
