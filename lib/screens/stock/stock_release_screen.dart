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
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';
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

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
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
          Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 4),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search by name, challan or place',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (value) => setState(() => _search = value.trim()),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: side),
            child: Row(
              children: [
                Flexible(
                  child: FilterChip(
                    label: Text(
                      _challanFilter == null
                          ? 'Choose a challan'
                          : 'Challan $_challanFilter',
                    ),
                    selected: _challanFilter != null,
                    onSelected: (_) => _pickChallan(challans),
                  ),
                ),
                if (_challanFilter != null)
                  IconButton(
                    tooltip: 'Clear challan filter',
                    onPressed: () => setState(() => _challanFilter = null),
                    icon: const Icon(Icons.clear_rounded, size: 20),
                  ),
              ],
            ),
          ),
          if (_challanFilter != null && manual.length > 1)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 4, side, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                  ),
                  onPressed: _isLoading
                      ? null
                      : () => _unholdEntireChallan(manual),
                  child: Text('Free all in $_challanFilter'),
                ),
              ),
            ),
          const SizedBox(height: 6),
          Expanded(
            child: holds.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.lock_open_rounded,
                    title: looking ? 'Nothing found' : 'Nothing is kept aside',
                    subtitle: looking
                        ? 'Try another name or challan.'
                        : 'There is nothing here to free or to send.',
                  )
                : RecordList(
                    count: holds.length,
                    top: 0,
                    bottom: 24,
                    card: (context, i) => _buildHold(context, holds[i]),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHold(BuildContext context, StockHoldModel hold) {
    final fromOrder = hold.sourceType == StockHoldSourceType.salesOrder;
    final order = fromOrder
        ? context.watch<SalesOrderProvider>().getOrderById(hold.sourceId)
        : null;
    final needsDispatch = _needsDispatchAction(hold, order);
    // A sales-order hold whose order was deleted or cancelled is orphaned:
    // allow releasing it directly so its reservation can be cleaned up.
    final orderOrphaned =
        order?.status == SOStatus.cancelled || orderIsGone(context, hold);
    final canFree = hold.isManual || orderOrphaned;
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
      badges: [
        if (order != null)
          StatusBadge(
            order.status == SOStatus.draft
                ? 'Order not confirmed'
                : 'Order ${order.statusLabel.toLowerCase()}',
            color: needsDispatch ? AppTheme.warningColor : AppTheme.infoColor,
          ),
      ],
      footer: needsDispatch
          ? _countAnd(
              hold,
              label: 'Send',
              onPressed: () => _dispatchSalesOrderForHold(hold, order!),
            )
          : canFree
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (orderOrphaned) ...[
                  Text(
                    order == null
                        ? 'Its order is gone. You can free this stock.'
                        : 'Its order was cancelled. You can free this stock.',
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
                  onPressed: _isLoading
                      ? null
                      : () => Navigator.pushNamed(
                          context,
                          AppRoutes.stockOut,
                          arguments: HoldActionArgs(hold: hold),
                        ),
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
                      : () => Navigator.pushNamed(
                          context,
                          AppRoutes.salesOrderDetail,
                          arguments: hold.sourceId,
                        ),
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
