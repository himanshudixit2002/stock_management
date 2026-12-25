import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/sales_order_model.dart';
import '../../models/stock_hold_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/database_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/records.dart';
import '../../widgets/searchable_picker.dart';
import 'stock_words.dart';

class StockReleaseScreen extends StatefulWidget {
  final ProductModel? product;
  final String? initialChallan;
  const StockReleaseScreen({super.key, this.product, this.initialChallan});

  @override
  State<StockReleaseScreen> createState() => _StockReleaseScreenState();
}

class _StockReleaseScreenState extends State<StockReleaseScreen> {
  String _search = '';
  bool _isLoading = false;
  String? _challanFilter;
  final Map<String, TextEditingController> _qtyControllers = {};

  @override
  void initState() {
    super.initState();
    final c = widget.initialChallan?.trim();
    if (c != null && c.isNotEmpty) _challanFilter = c;
  }

  @override
  void dispose() {
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// How many of [hold]. It starts anew when some of it was freed or sent: the
  /// old number stayed in the field and was then more than there is.
  TextEditingController _qtyCtrl(StockHoldModel hold) {
    final left = hold.remainingQuantity;
    return _qtyControllers.putIfAbsent(
      '${hold.id} $left',
      () => TextEditingController(text: '$left'),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.releaseStock,
      featureName: 'Free or send',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final stockProvider = context.watch<StockProvider>();
    final challans = stockProvider.activeChallans;
    final holds = stockProvider.activeHolds.where((hold) {
      if (widget.product != null && hold.productId != widget.product!.id) {
        return false;
      }
      if (_challanFilter != null &&
          hold.challanNumber.trim() != _challanFilter) {
        return false;
      }
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return hold.productName.toLowerCase().contains(q) ||
          hold.location.toLowerCase().contains(q) ||
          hold.challanNumber.toLowerCase().contains(q) ||
          hold.sourceId.toLowerCase().contains(q) ||
          // The name that stands on the card.
          customerOfHold(context, hold).toLowerCase().contains(q);
    }).toList();
    final manual = holds.where((h) => h.isManual).toList();
    final looking = _search.isNotEmpty || _challanFilter != null;
    final side = Responsive.horizontalPadding(context);

    final search = TextField(
      decoration: InputDecoration(
        hintText: 'Search by name, challan or place',
        prefixIcon: const Icon(Icons.search_rounded),
        isDense: Desk.of(context),
      ),
      onChanged: (value) => setState(() => _search = value.trim()),
    );
    final challan = FilterChip(
      label: Text(
        _challanFilter == null ? 'Choose a challan' : 'Challan $_challanFilter',
      ),
      selected: _challanFilter != null,
      onSelected: (_) => _pickChallan(challans),
    );
    final clear = _challanFilter == null
        ? null
        : IconButton(
            tooltip: 'Clear challan filter',
            onPressed: () => setState(() => _challanFilter = null),
            icon: const Icon(Icons.clear_rounded, size: 20),
          );
    final freeAll = _challanFilter != null && manual.length > 1
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: _isLoading ? null : () => _unholdEntireChallan(manual),
            child: Text('Free all in $_challanFilter'),
          )
        : null;

    return PageScaffold(
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.play_circle_rounded,
          color: AppTheme.successColor,
          title: 'Free or send',
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (Desk.of(context) &&
              MediaQuery.sizeOf(context).width >= Records.tableFrom)
            Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: Responsive.contentMaxWidth(context),
                ),
                child: ListTools(
                  search: search,
                  chips: [challan, ?clear],
                  end: freeAll,
                ),
              ),
            )
          else ...[
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 4),
              child: search,
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Row(
                children: [
                  Flexible(child: challan),
                  ?clear,
                ],
              ),
            ),
            if (freeAll != null)
              Padding(
                padding: EdgeInsets.fromLTRB(side, 4, side, 4),
                child: Align(alignment: Alignment.centerLeft, child: freeAll),
              ),
            const SizedBox(height: 6),
          ],
          Expanded(
            child: holds.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.lock_open_rounded,
                    title: looking ? 'Nothing found' : 'Nothing is kept aside',
                    subtitle: looking
                        ? 'Try another name or challan.'
                        : 'There is nothing here to free or to send.',
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: Responsive.contentMaxWidth(context),
                      ),
                      child: Records<StockHoldModel>(
                        records: holds,
                        idOf: (hold) => hold.id,
                        columns: _columns,
                        card: _buildHold,
                        top: 0,
                        bottom: 24,
                        rowHeight: 58,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// What can be done with a hold, and the order it belongs to.
  ({SalesOrderModel? order, bool send, bool gone, bool free}) _about(
    BuildContext context,
    StockHoldModel hold,
  ) {
    final order = hold.sourceType == StockHoldSourceType.salesOrder
        ? context.watch<SalesOrderProvider>().getOrderById(hold.sourceId)
        : null;
    // A sales-order hold whose order was deleted or cancelled is orphaned:
    // allow releasing it directly so its reservation can be cleaned up.
    final gone =
        order?.status == SOStatus.cancelled || orderIsGone(context, hold);
    return (
      order: order,
      send: _needsDispatchAction(hold, order),
      gone: gone,
      free: hold.isManual || gone,
    );
  }

  static String _whyFree(SalesOrderModel? order) => order == null
      ? 'Its order is gone. You can free this stock.'
      : 'Its order was cancelled. You can free this stock.';

  static StatusBadge _orderBadge(SalesOrderModel order, {required bool send}) =>
      StatusBadge(
        order.status == SOStatus.draft
            ? 'Order not confirmed'
            : 'Order ${order.statusLabel.toLowerCase()}',
        color: send ? AppTheme.warningColor : AppTheme.infoColor,
      );

  /// On a computer the number and the buttons stand in the row, so a whole
  /// challan is worked through from top to bottom.
  List<RecordColumn<StockHoldModel>> get _columns => [
    RecordColumn(
      'Product',
      flex: 5,
      by: (hold) =>
          hold.productName.isEmpty ? null : hold.productName.toLowerCase(),
      cell: (context, hold) {
        final about = _about(context, hold);
        return NameCell(
          hold.productName.isEmpty ? unknownProduct : hold.productName,
          picture: ProductAvatar(
            look: lookOf(context, hold.productId, hold.productName),
            size: 36,
          ),
          line: about.gone
              ? _whyFree(about.order)
              : [
                  if (!Records.roomFor(context, 900) &&
                      hold.challanNumber.isNotEmpty)
                    'Challan ${hold.challanNumber}',
                  hold.hasLocation ? hold.location : 'Any place',
                ].join(', '),
        );
      },
    ),
    RecordColumn(
      'For',
      flex: 3,
      from: 1100,
      cell: (context, hold) => TextCell(
        hold.sourceType == StockHoldSourceType.invoice
            ? 'A bill'
            : customerOfHold(context, hold),
      ),
    ),
    RecordColumn(
      'Challan',
      width: 130,
      from: 900,
      by: (hold) =>
          hold.challanNumber.isEmpty ? null : hold.challanNumber.toLowerCase(),
      cell: (context, hold) => TextCell(hold.challanNumber),
    ),
    RecordColumn(
      'Order',
      width: 170,
      from: 1250,
      cell: (context, hold) => switch (_about(context, hold)) {
        (:final order?, :final send, gone: _, free: _) => _orderBadge(
          order,
          send: send,
        ),
        _ => const TextCell(''),
      },
    ),
    RecordColumn(
      'Since',
      width: 90,
      from: 1400,
      by: (hold) => hold.createdAt,
      cell: (context, hold) =>
          TextCell(AppDates.shortDay.format(hold.createdAt)),
    ),
    RecordColumn(
      'Kept aside',
      width: 84,
      end: true,
      by: (hold) => hold.remainingQuantity,
      cell: (context, hold) => FigureCell(
        '${hold.remainingQuantity}',
        color: AppTheme.warning(context),
      ),
    ),
    RecordColumn('', width: 300, cell: _doCell),
  ];

  Widget _doCell(BuildContext context, StockHoldModel hold) {
    final about = _about(context, hold);
    final small = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 42),
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    if (!about.send && !about.free) {
      return Row(
        children: [
          Expanded(
            child: Text(
              'Cancel the order to free this stock.',
              maxLines: 2,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton(
            style: small,
            onPressed: hold.sourceId.isEmpty ? null : () => _openOrder(hold),
            child: const Text('Open the order'),
          ),
        ],
      );
    }
    final act = about.send
        ? () => _dispatchSalesOrderForHold(hold, about.order!)
        : () => _unholdHold(hold);
    return Row(
      spacing: 8,
      children: [
        SizedBox(
          width: 76,
          child: GoodsField(
            controller: _qtyCtrl(hold),
            label: 'How many',
            onDone: _isLoading ? null : act,
          ),
        ),
        OutlinedButton(
          style: small,
          onPressed: _isLoading ? null : act,
          child: Text(about.send ? 'Send' : 'Free'),
        ),
        if (!about.send)
          Expanded(
            child: TextButton(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: _isLoading ? null : () => _sendInstead(hold),
              child: const FittedBox(child: Text('Send it instead')),
            ),
          ),
      ],
    );
  }

  void _openOrder(StockHoldModel hold) => Navigator.pushNamed(
    context,
    AppRoutes.salesOrderDetail,
    arguments: hold.sourceId,
  );

  void _sendInstead(StockHoldModel hold) => Navigator.pushNamed(
    context,
    AppRoutes.stockOut,
    arguments: HoldActionArgs(hold: hold),
  );

  Widget _buildHold(BuildContext context, StockHoldModel hold) {
    final (:order, :send, :gone, :free) = _about(context, hold);
    final quiet = Theme.of(context).textTheme.bodySmall;

    return RecordCard(
      leading: ProductAvatar(
        look: lookOf(context, hold.productId, hold.productName),
      ),
      title: hold.productName.isEmpty ? unknownProduct : hold.productName,
      subtitle: [
        if (order != null && order.customerName.isNotEmpty)
          'For ${order.customerName}',
        hold.hasLocation ? hold.location : 'Any place',
        if (hold.sourceType == StockHoldSourceType.invoice) 'for a bill',
        if (hold.challanNumber.isNotEmpty) 'challan ${hold.challanNumber}',
      ].join(', '),
      amount: '${hold.remainingQuantity}',
      amountColor: AppTheme.warning(context),
      note: 'kept aside',
      badges: [if (order != null) _orderBadge(order, send: send)],
      footer: send
          ? _countAnd(
              hold,
              label: 'Send',
              onPressed: () => _dispatchSalesOrderForHold(hold, order!),
            )
          : free
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (gone) ...[
                  Text(
                    _whyFree(order),
                    style: quiet?.copyWith(
                      color: AppTheme.warning(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                _countAnd(
                  hold,
                  label: 'Free',
                  onPressed: () => _unholdHold(hold),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: _isLoading ? null : () => _sendInstead(hold),
                  child: const Text('Send it instead'),
                ),
              ],
            )
          : Row(
              children: [
                Expanded(
                  child: Text(
                    'Cancel the order to free this stock.',
                    style: quiet,
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                  ),
                  onPressed: hold.sourceId.isEmpty
                      ? null
                      : () => _openOrder(hold),
                  child: const Text('Open the order'),
                ),
              ],
            ),
    );
  }

  /// How many of the hold, and what to do with that many.
  Widget _countAnd(
    StockHoldModel hold, {
    required String label,
    required VoidCallback onPressed,
  }) => Row(
    children: [
      SizedBox(
        width: 96,
        child: TextField(
          controller: _qtyCtrl(hold),
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'How many',
            isDense: true,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: OutlinedButton(
          onPressed: _isLoading ? null : onPressed,
          child: Text(label),
        ),
      ),
    ],
  );

  Future<void> _pickChallan(List<String> challans) async {
    if (challans.isEmpty) {
      showInfoSnackBar(context, 'No active challans to filter.');
      return;
    }
    final picked = await showSearchablePicker(
      context: context,
      title: 'Select Challan',
      selectedValue: _challanFilter,
      items: challans
          .map(
            (c) => PickerItem(
              value: c,
              label: c,
              leading: const ToyBlock(
                icon: Icons.receipt_long_rounded,
                color: AppTheme.warningColor,
                size: 36,
              ),
            ),
          )
          .toList(),
    );
    if (picked != null && mounted) {
      setState(() => _challanFilter = picked);
    }
  }

  Future<void> _unholdHold(StockHoldModel hold) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final qty = int.tryParse(_qtyCtrl(hold).text.trim());
    if (qty == null || qty <= 0) {
      showErrorSnackBar(context, 'Enter a valid quantity.');
      return;
    }
    if (qty > hold.remainingQuantity) {
      showErrorSnackBar(
        context,
        'Cannot be more than what is kept aside (${hold.remainingQuantity}).',
      );
      return;
    }
    final stockProvider = context.read<StockProvider>();
    setState(() => _isLoading = true);
    final ok = await stockProvider.releaseStockHoldQuantity(
      holdId: hold.id,
      quantity: qty,
      userId: user.uid,
      userName: user.name,
      reason: hold.challanNumber.isEmpty
          ? 'Freed by hand'
          : 'Free challan ${hold.challanNumber}',
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (ok) {
      context.read<ProductProvider>().refreshProductsByIds([hold.productId]);
      showSuccessSnackBar(context, 'Freed $qty ${hold.productName}');
    } else {
      showErrorSnackBar(
        context,
        stockProvider.errorMessage ?? 'Could not free the stock.',
      );
    }
  }

  Future<void> _unholdEntireChallan(List<StockHoldModel> holds) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final confirm = await showConfirmDialog(
      context,
      title: 'Free the whole challan?',
      message:
          'Free all ${holds.length} kept-aside items on challan $_challanFilter? Do this when the '
          'order is cancelled.',
      confirmLabel: 'Free all',
    );
    if (!confirm || !mounted) return;
    final stockProvider = context.read<StockProvider>();
    setState(() => _isLoading = true);
    var failures = 0;
    for (final hold in holds) {
      final ok = await stockProvider.releaseStockHoldQuantity(
        holdId: hold.id,
        quantity: hold.remainingQuantity,
        userId: user.uid,
        userName: user.name,
        reason: 'Freed challan ${hold.challanNumber} (cancelled)',
      );
      if (!ok) failures++;
    }
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (failures == 0) {
      context.read<ProductProvider>().refreshProductsByIds(
        holds.map((h) => h.productId),
      );
      showSuccessSnackBar(context, 'All of challan $_challanFilter is free');
      setState(() => _challanFilter = null);
    } else {
      showErrorSnackBar(
        context,
        failures == 1
            ? '1 product could not be freed.'
            : '$failures products could not be freed.',
      );
    }
  }

  bool _needsDispatchAction(StockHoldModel hold, SalesOrderModel? order) {
    return hold.sourceType == StockHoldSourceType.salesOrder &&
        order != null &&
        (order.status == SOStatus.draft || order.status == SOStatus.confirmed);
  }

  Future<void> _dispatchSalesOrderForHold(
    StockHoldModel hold,
    SalesOrderModel order,
  ) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    if (!user.hasPermission(AppPermissions.dispatchSalesOrders)) {
      showErrorSnackBar(
        context,
        'You may not send sales orders. Ask your admin.',
      );
      return;
    }

    // How many units of this product line to dispatch now (capped at held).
    final qty = int.tryParse(_qtyCtrl(hold).text.trim());
    if (qty == null || qty <= 0) {
      showErrorSnackBar(context, 'Enter a valid quantity.');
      return;
    }
    if (qty > hold.remainingQuantity) {
      showErrorSnackBar(
        context,
        'Cannot be more than what is kept aside (${hold.remainingQuantity}).',
      );
      return;
    }

    // Map this product's hold qty onto the matching order line(s).
    final dispatchByIndex = <int, int>{};
    var toDispatch = qty;
    for (var i = 0; i < order.items.length; i++) {
      if (toDispatch <= 0) break;
      final item = order.items[i];
      if (item.productId != hold.productId) continue;
      final take = item.remainingToDispatch < toDispatch
          ? item.remainingToDispatch
          : toDispatch;
      if (take <= 0) continue;
      dispatchByIndex[i] = take;
      toDispatch -= take;
    }
    if (dispatchByIndex.isEmpty) {
      showErrorSnackBar(context, 'Nothing is left to send on this order.');
      return;
    }

    final locations = context.read<SettingsProvider>().locations;
    if (locations.isEmpty) {
      showErrorSnackBar(context, 'Add places in Settings first.');
      return;
    }
    // It leaves from where it was kept aside, so that place stands here already.
    String? selectedLocation = hold.hasLocation
        ? hold.location
        : locations.singleOrNull;
    final pickedLocation = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Where does it go from?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sends $qty ${hold.productName}. Anything else on the order '
                'stays kept aside.',
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () async {
                  final result = await showSearchablePicker(
                    context: context,
                    title: 'Location',
                    selectedValue: selectedLocation,
                    items: locations
                        .map(
                          (loc) => PickerItem(
                            value: loc,
                            label: loc,
                            leading: const ToyBlock(
                              icon: Icons.location_on_rounded,
                              color: AppTheme.infoColor,
                              size: 36,
                            ),
                          ),
                        )
                        .toList(),
                  );
                  if (result != null) {
                    setDialogState(() => selectedLocation = result);
                  }
                },
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Location',
                    prefixIcon: Icon(Icons.location_on_rounded),
                  ),
                  child: Text(
                    selectedLocation ?? 'Tap to select',
                    style: TextStyle(
                      color: selectedLocation == null
                          ? AppTheme.textSec(context)
                          : AppTheme.textPri(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: selectedLocation == null
                  ? null
                  : () => Navigator.pop(ctx, selectedLocation),
              child: const Text('Send'),
            ),
          ],
        ),
      ),
    );

    if (!mounted || pickedLocation == null) return;
    setState(() => _isLoading = true);
    final settings = context.read<SettingsProvider>();
    final ok = await context.read<SalesOrderProvider>().dispatchOrderItems(
      order: order,
      dispatchByItemIndex: dispatchByIndex,
      userId: user.uid,
      userName: user.name,
      location: pickedLocation,
      db: DatabaseService()..setCompanyId(settings.companyId),
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (ok) {
      context.read<ProductProvider>().invalidateAnalytics();
      context.read<ProductProvider>().refreshProductsByIds([hold.productId]);
      showSuccessSnackBar(
        context,
        'Sent $qty ${hold.productName} from kept-aside stock.',
      );
      return;
    }
    showErrorSnackBar(
      context,
      context.read<SalesOrderProvider>().errorMessage ??
          'Could not send the stock.',
    );
  }
}
