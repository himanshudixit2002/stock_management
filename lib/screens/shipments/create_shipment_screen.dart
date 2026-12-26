import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/sales_order_model.dart';
import '../../models/shipment_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/shipment_provider.dart';
import '../../utils/default_location.dart';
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
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/searchable_picker.dart';
import '../orders/sales_order_list_screen.dart' show SalesOrderCard;
import '../orders/widgets/order_kit.dart';

/// Raises a pick list against a sales order.
class CreateShipmentScreen extends StatefulWidget {
  const CreateShipmentScreen({super.key, this.salesOrderId});

  /// Pre-selects an order when the screen is opened from one.
  final String? salesOrderId;

  @override
  State<CreateShipmentScreen> createState() => _CreateShipmentScreenState();
}

class _CreateShipmentScreenState extends State<CreateShipmentScreen> {
  final _formKey = GlobalKey<FormState>();
  final _shipmentNumber = TextEditingController();
  final _carrier = TextEditingController();
  final _tracking = TextEditingController();
  final _packages = TextEditingController(text: '1');
  final _weight = TextEditingController();
  final _notes = TextEditingController();

  SalesOrderModel? _order;
  String _location = '';
  List<ShipmentLine> _lines = [];
  final _cursor = OrderCursor();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<ShipmentProvider>().initialize(companyId: companyId);
      }
      setState(() {
        _location = defaultStockLocation(context.read<SettingsProvider>());
      });
      final preselected = widget.salesOrderId;
      if (preselected != null && preselected.isNotEmpty) {
        final order = context.read<SalesOrderProvider>().getOrderById(
          preselected,
        );
        if (order != null) _selectOrder(order);
      }
    });
  }

  @override
  void dispose() {
    _shipmentNumber.dispose();
    _carrier.dispose();
    _tracking.dispose();
    _packages.dispose();
    _weight.dispose();
    _notes.dispose();
    _cursor.dispose();
    super.dispose();
  }

  /// Orders with something still to send.
  static List<SalesOrderModel> _shippable(SalesOrderProvider sales) => sales
      .orders
      .where(
        (o) =>
            (o.status == SOStatus.confirmed ||
                o.status == SOStatus.dispatched) &&
            o.remainingUnits > 0,
      )
      .toList();

  /// Tells it from another order of the same customer.
  static String _orderWords(SalesOrderModel order) =>
      '${orderNumber('SO', order.id)}, '
      '${piecesSaid(order.remainingUnits)} left to send, '
      'ordered ${shortDate(order.createdAt)}';

  void _selectOrder(SalesOrderModel order) {
    final shipments = context.read<ShipmentProvider>();
    setState(() {
      _order = order;
      _lines = [
        for (var i = 0; i < order.items.length; i++)
          if (order.items[i].remainingToDispatch -
                  shipments.committedForOrderLine(order.id, i) >
              0)
            ShipmentLine(
              productId: order.items[i].productId,
              productName: order.items[i].productName,
              orderItemIndex: i,
              // What is left after any other open shipment has already claimed
              // its share, so two pick lists cannot promise the same units.
              orderedQuantity:
                  order.items[i].remainingToDispatch -
                  shipments.committedForOrderLine(order.id, i),
              pickedQuantity:
                  order.items[i].remainingToDispatch -
                  shipments.committedForOrderLine(order.id, i),
              location: _location,
            ),
      ];
    });
  }

  static List<PickerItem> _choices(List<SalesOrderModel> orders) => [
    for (final order in orders)
      PickerItem(
        value: order.id,
        label: SalesOrderCard.nameOf(order),
        subtitle: _orderWords(order),
        leading: LetterBlock(SalesOrderCard.nameOf(order), size: 40),
      ),
  ];

  void _setPlace(String place) => setState(() {
    _location = place;
    _lines = [for (final line in _lines) line.copyWith(location: place)];
  });

  void _setLine(int at, ShipmentLine line) =>
      setState(() => _lines = [..._lines]..[at] = line);

  Future<void> _pickOrder() async {
    final orders = _shippable(context.read<SalesOrderProvider>());
    if (orders.isEmpty) {
      showInfoSnackBar(
        context,
        'No confirmed customer orders have anything left to send.',
      );
      return;
    }
    final selected = await showSearchablePicker(
      context: context,
      title: 'Which order?',
      selectedValue: _order?.id,
      items: _choices(orders),
    );
    if (selected == null || !mounted) return;
    final order = orders.firstWhere((o) => o.id == selected);
    _selectOrder(order);
  }

  Future<void> _save() async {
    if (!checkForm(_formKey)) return;
    final order = _order;
    if (order == null) {
      showErrorSnackBar(context, 'Choose the customer order being shipped.');
      return;
    }
    final lines = _lines.where((l) => l.orderedQuantity > 0).toList();
    if (lines.isEmpty) {
      showErrorSnackBar(
        context,
        'There is nothing left to pick on this order.',
      );
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<ShipmentProvider>();
    final now = DateTime.now();
    final anythingPicked = lines.any((l) => l.pickedQuantity > 0);

    final shipment = ShipmentModel(
      id: '',
      shipmentNumber: _shipmentNumber.text.trim(),
      salesOrderId: order.id,
      customerId: order.customerId,
      customerName: order.customerName,
      status: anythingPicked ? ShipmentStatus.picking : ShipmentStatus.draft,
      lines: [for (final line in lines) line.copyWith(location: _location)],
      location: _location,
      packageCount: int.tryParse(_packages.text.trim()) ?? 1,
      weightKg: double.tryParse(_weight.text.trim()) ?? 0,
      carrier: _carrier.text.trim(),
      trackingReference: _tracking.text.trim(),
      notes: _notes.text.trim(),
      pickedBy: anythingPicked ? (user?.uid ?? '') : '',
      pickedByName: anythingPicked ? (user?.name ?? '') : '',
      pickedAt: anythingPicked ? now : null,
      createdBy: user?.uid ?? '',
      createdByName: user?.name ?? '',
      createdAt: now,
      updatedAt: now,
    );

    final id = await provider.addShipment(shipment);
    if (!mounted) return;
    if (id != null) {
      Navigator.of(context).pop();
      showSuccessSnackBar(context, 'Shipment made.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageShipments,
      featureName: 'Shipments',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final locations = context.watch<SettingsProvider>().locations;
    final busy = context.watch<ShipmentProvider>().isBusy;
    final products = context.watch<ProductProvider>().analyticsProducts;
    final side = Responsive.horizontalPadding(context);
    final order = _order;

    final place = DropdownButtonFormField<String>(
      icon: const Icon(Icons.expand_more_rounded),
      initialValue: locations.contains(_location) ? _location : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Picking from'),
      items: [
        for (final location in locations)
          DropdownMenuItem(
            value: location,
            child: Text(location, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) {
        if (value != null) _setPlace(value);
      },
    );
    final create = ShimmerButton(
      onPressed: busy ? null : _save,
      icon: Icons.check_rounded,
      label: busy ? 'Saving…' : 'Save',
    );
    const about = OrderSmallPrint(
      'Making a shipment does not change stock. Stock goes out when '
      'you send the packed shipment.',
    );
    int? onShelf(ShipmentLine line) => products
        .where((p) => p.id == line.productId)
        .map((p) => p.availableAtLocation(_location))
        .firstOrNull;

    return AppScreenScaffold(
      icon: Icons.inventory_rounded,
      title: 'New shipment',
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
                  children: [_buildOrderField(order), place],
                ),
              ],
            ),
            OrderPanel(
              title: 'Pick list',
              children: [_buildTable(order, onShelf)],
            ),
          ]),
          side: orderApart([
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              child: OrderSum(
                'Picked',
                '${_lines.fold(0, (sum, l) => sum + l.pickedQuantity)} of '
                    '${_lines.fold(0, (sum, l) => sum + l.orderedQuantity)}',
                strong: true,
              ),
            ),
            create,
            about,
            OrderPanel(
              title: 'Packing and carrier',
              children: [
                OrderFieldRow(
                  children: [
                    TextField(
                      controller: _packages,
                      decoration: const InputDecoration(
                        labelText: 'Packages',
                        helperText: 'Optional',
                      ),
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                    TextField(
                      controller: _weight,
                      decoration: const InputDecoration(
                        labelText: 'Weight (kg)',
                        helperText: 'Optional',
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ],
                ),
                TextField(
                  controller: _carrier,
                  decoration: const InputDecoration(
                    labelText: 'Carrier (optional)',
                    hintText: 'Who takes it there',
                  ),
                ),
                TextField(
                  controller: _tracking,
                  decoration: const InputDecoration(
                    labelText: 'Tracking number (optional)',
                  ),
                ),
                TextField(
                  controller: _shipmentNumber,
                  decoration: const InputDecoration(
                    labelText: 'Shipment number (optional)',
                    hintText: 'Your own docket or challan number',
                  ),
                ),
                TextField(
                  controller: _notes,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optional)',
                    alignLabelWithHint: true,
                  ),
                  maxLines: 2,
                ),
              ],
            ),
          ]),
          padding: EdgeInsets.fromLTRB(side, 8, side, 32),
          button: create,
          narrow: [
            FormSection(
              title: 'What is being sent',
              icon: Icons.receipt_long_rounded,
              index: 0,
              children: [
                OrderPickField(
                  label: 'Customer order',
                  icon: Icons.receipt_long_rounded,
                  name: order == null ? '' : SalesOrderCard.nameOf(order),
                  detail: order == null ? '' : _orderWords(order),
                  hint: 'Choose an order',
                  onTap: _pickOrder,
                ),
                place,
                CustomTextField(
                  controller: _shipmentNumber,
                  label: 'Shipment number (optional)',
                  hint: 'Your own docket or challan number',
                ),
              ],
            ),
            FormSection(
              title: 'Pick list',
              icon: Icons.playlist_add_check_rounded,
              index: 1,
              children: [
                if (_lines.isEmpty)
                  Text(
                    _noLines(order),
                    style: Theme.of(context).textTheme.bodyMedium,
                  )
                else
                  for (var i = 0; i < _lines.length; i++) ...[
                    if (i > 0) const Divider(height: 1, indent: 56),
                    _PickLineEditor(
                      key: ValueKey('${_lines[i].productId}-$i'),
                      line: _lines[i],
                      available: onShelf(_lines[i]),
                      onChanged: (line) => _setLine(i, line),
                    ),
                  ],
              ],
            ),
            FormSection(
              title: 'Packing and carrier',
              icon: Icons.local_shipping_rounded,
              index: 2,
              children: [
                OrderFieldRow(
                  under: 340,
                  children: [
                    CustomTextField(
                      controller: _packages,
                      label: 'Packages',
                      hint: 'Optional',
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    ),
                    CustomTextField(
                      controller: _weight,
                      label: 'Weight (kg)',
                      hint: 'Optional',
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                    ),
                  ],
                ),
                CustomTextField(
                  controller: _carrier,
                  label: 'Carrier (optional)',
                  hint: 'Who takes it there',
                ),
                CustomTextField(
                  controller: _tracking,
                  label: 'Tracking number (optional)',
                ),
                CustomTextField(
                  controller: _notes,
                  label: 'Notes (optional)',
                  maxLines: 2,
                ),
              ],
            ),
            about,
          ],
        ),
      ),
    );
  }

  static String _noLines(SalesOrderModel? order) => order == null
      ? 'Choose an order. What it needs shows here.'
      : 'Everything on this order is already on a shipment.';

  Widget _buildOrderField(SalesOrderModel? order) {
    final orders = _shippable(context.watch<SalesOrderProvider>());
    return OrderFindField(
      label: 'Customer order',
      icon: Icons.receipt_long_rounded,
      hint: orders.isEmpty
          ? 'No confirmed order has anything left to send'
          : 'Type a name or a number',
      items: _choices(orders),
      selected: order?.id,
      name: order == null ? '' : SalesOrderCard.nameOf(order),
      detail: order == null ? '' : _orderWords(order),
      autofocus: widget.salesOrderId == null,
      onPicked: (id) {
        _selectOrder(orders.firstWhere((o) => o.id == id));
        _cursor.toMany(0);
      },
    );
  }

  /// All that the order needs is filled in. With Enter the cursor goes down the
  /// list, to write where less was found.
  Widget _buildTable(
    SalesOrderModel? order,
    int? Function(ShipmentLine line) onShelf,
  ) => OrderTable(
    empty: _noLines(order),
    columns: const [
      OrderColumn.name(),
      OrderColumn('Ordered', width: 72),
      OrderColumn('On the shelf', width: 88),
      OrderColumn('Picked', width: 96),
      OrderColumn('Missing', width: 64),
    ],
    count: _lines.length,
    keyOf: (i) => ValueKey('${_lines[i].productId}-$i'),
    cells: (context, i) {
      final line = _lines[i];
      final there = onShelf(line);
      final short = line.orderedQuantity - line.pickedQuantity;
      return [
        GoodsName(line.productName),
        FigureCell('${line.orderedQuantity}'),
        FigureCell(
          there?.toString(),
          strong: false,
          color: there != null && there < line.orderedQuantity
              ? AppTheme.danger(context)
              : null,
        ),
        OrderCountCell(
          quantity: line.pickedQuantity,
          product: null,
          unit: line.unit,
          besidePacks: false,
          focusNode: _cursor.many(i),
          onChanged: (picked) => _setLine(
            i,
            line.copyWith(pickedQuantity: picked, packedQuantity: picked),
          ),
          onDone: i + 1 < _lines.length ? () => _cursor.toMany(i + 1) : null,
        ),
        FigureCell(
          short > 0 ? '$short' : null,
          color: AppTheme.warning(context),
        ),
      ];
    },
  );
}

class _PickLineEditor extends StatefulWidget {
  const _PickLineEditor({
    super.key,
    required this.line,
    required this.available,
    required this.onChanged,
  });

  final ShipmentLine line;
  final int? available;
  final ValueChanged<ShipmentLine> onChanged;

  @override
  State<_PickLineEditor> createState() => _PickLineEditorState();
}

class _PickLineEditorState extends State<_PickLineEditor> {
  late final TextEditingController _picked = TextEditingController(
    text: '${widget.line.pickedQuantity}',
  );

  @override
  void didUpdateWidget(_PickLineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another order with the same product: the number of the first one stood
    // here, and the number of the second was saved.
    final picked = widget.line.pickedQuantity;
    if (picked != (int.tryParse(_picked.text) ?? 0)) _picked.text = '$picked';
  }

  @override
  void dispose() {
    _picked.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final available = widget.available;
    final short = widget.line.orderedQuantity - widget.line.pickedQuantity;

    return OrderLine(
      name: widget.line.productName,
      words: [
        'Ordered ${widget.line.orderedQuantity}',
        if (available != null) '$available on the shelf',
      ].join(', '),
      note: short > 0 ? '$short missing' : null,
      noteColor: AppTheme.warning(context),
      trailing: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: SizedBox(
          width: 88,
          child: TextField(
            controller: _picked,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            textAlign: TextAlign.center,
            decoration: slimField('Picked'),
            onChanged: (value) {
              final picked = int.tryParse(value) ?? 0;
              widget.onChanged(
                widget.line.copyWith(
                  pickedQuantity: picked,
                  packedQuantity: picked,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
