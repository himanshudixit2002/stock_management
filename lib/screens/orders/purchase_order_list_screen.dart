import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/purchase_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../config/routes.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import 'widgets/order_kit.dart';

class PurchaseOrderListScreen extends StatefulWidget {
  const PurchaseOrderListScreen({super.key});

  @override
  State<PurchaseOrderListScreen> createState() =>
      _PurchaseOrderListScreenState();
}

class _PurchaseOrderListScreenState extends State<PurchaseOrderListScreen> {
  POStatus? _statusFilter;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<PurchaseOrderModel> _filteredOrders(List<PurchaseOrderModel> orders) {
    var result = orders;
    if (_statusFilter != null) {
      result = result.where((o) => o.status == _statusFilter).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      result = result
          .where(
            (o) =>
                o.vendorName.toLowerCase().contains(q) ||
                o.id.toLowerCase().contains(q) ||
                orderNumber('PO', o.id).toLowerCase().contains(q) ||
                o.notes.toLowerCase().contains(q),
          )
          .toList();
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewPurchaseOrders,
      featureName: 'Purchase Orders',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final canCreate =
        user?.hasPermission(AppPermissions.createPurchaseOrders) ?? false;

    final allOrders = context.watch<PurchaseOrderProvider>().orders;
    final isLoading = context.watch<PurchaseOrderProvider>().isLoading;
    final errorMessage = context.watch<PurchaseOrderProvider>().errorMessage;
    final filtered = _filteredOrders(allOrders);
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.shopping_cart_rounded,
      title: 'Purchase Orders',
      body: Column(
        children: [
          if (errorMessage != null)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 0),
              child: ProviderErrorBanner(
                message: errorMessage,
                onDismiss: () =>
                    context.read<PurchaseOrderProvider>().clearError(),
                onRetry: () => context.read<PurchaseOrderProvider>().initialize(
                  companyId: context
                      .read<AuthProvider>()
                      .currentUser!
                      .companyId,
                ),
              ),
            ),
          OrderListTools(
            searchOnPhone: true,
            search: OrderSearch(
              controller: _searchController,
              hint: 'Search orders...',
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
            chips: [
              _buildFilterChip('All', null),
              _buildFilterChip('Draft', POStatus.draft),
              _buildFilterChip('Sent', POStatus.sent),
              _buildFilterChip('Some received', POStatus.partial),
              _buildFilterChip('Received', POStatus.received),
              _buildFilterChip('Cancelled', POStatus.cancelled),
            ],
          ),
          Expanded(
            child: isLoading && allOrders.isEmpty
                ? const ShimmerLoading(layout: ShimmerLayout.listTile)
                : filtered.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.shopping_cart_rounded,
                    title: allOrders.isEmpty
                        ? 'No purchase orders yet'
                        : 'Nothing found',
                    subtitle: allOrders.isEmpty
                        ? 'Write down what you order from a supplier, and tick '
                              'it off when it comes.'
                        : 'Try other words, or tap All.',
                    buttonText: allOrders.isEmpty && canCreate
                        ? 'Create order'
                        : null,
                    onButtonPressed: allOrders.isEmpty && canCreate
                        ? () => Navigator.pushNamed(
                            context,
                            AppRoutes.createPurchaseOrder,
                          )
                        : null,
                  )
                : RefreshIndicator(
                    color: AppTheme.primary(context),
                    onRefresh: () async {
                      final companyId = context
                          .read<AuthProvider>()
                          .currentUser!
                          .companyId;
                      context.read<PurchaseOrderProvider>().initialize(
                        companyId: companyId,
                      );
                    },
                    child: Records<PurchaseOrderModel>(
                      records: filtered,
                      columns: _columns(symbol),
                      idOf: (order) => order.id,
                      onOpen: _open,
                      top: 4,
                      card: (_, order) => PurchaseOrderCard(
                        order: order,
                        symbol: symbol,
                        onTap: () => _open(order),
                      ),
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: canCreate && allOrders.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.createPurchaseOrder),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New order'),
            )
          : null,
    );
  }

  void _open(PurchaseOrderModel order) => openRecord(
    context,
    AppRoutes.purchaseOrderDetail,
    arguments: order.id,
    id: order.id,
  );

  List<RecordColumn<PurchaseOrderModel>> _columns(String symbol) => [
    RecordColumn(
      'Supplier',
      flex: 3,
      by: (o) => PurchaseOrderCard.nameOf(o).toLowerCase(),
      cell: (context, o) => NameCell(
        PurchaseOrderCard.nameOf(o),
        picture: LetterBlock(PurchaseOrderCard.nameOf(o), size: 36),
        line: [
          if (!Records.roomFor(context, 740)) orderNumber('PO', o.id),
          if (!Records.roomFor(context, 900) && o.status == POStatus.partial)
            '${_came(o)} of ${_asked(o)} came',
        ].join(', '),
      ),
    ),
    RecordColumn(
      'Number',
      width: 104,
      from: 740,
      by: (o) => orderNumber('PO', o.id),
      cell: (_, o) => TextCell(orderNumber('PO', o.id)),
    ),
    RecordColumn(
      'Ordered',
      width: 100,
      from: 1180,
      by: (o) => o.createdAt,
      cell: (_, o) => TextCell(AppDates.day.format(o.createdAt)),
    ),
    RecordColumn(
      'Expected',
      width: 100,
      from: 600,
      by: (o) => o.expectedDate,
      // Red when it should be here and is not.
      cell: (context, o) => TextCell(
        AppDates.day.format(o.expectedDate),
        color:
            PurchaseOrderCard.isAwaited(o) &&
                AppDates.daysUntil(o.expectedDate) < 0
            ? AppTheme.danger(context)
            : null,
      ),
    ),
    RecordColumn(
      'Came',
      width: 100,
      from: 900,
      by: (o) => OrderProgressCell.part(
        _came(o),
        _asked(o),
        waiting: PurchaseOrderCard.isAwaited(o),
      ),
      cell: (_, o) => OrderProgressCell(
        done: _came(o),
        of: _asked(o),
        waiting: PurchaseOrderCard.isAwaited(o),
      ),
    ),
    RecordColumn(
      'Made by',
      width: 130,
      from: 1400,
      by: (o) => o.createdByName.toLowerCase(),
      cell: (_, o) => TextCell(o.createdByName),
    ),
    RecordColumn(
      'State',
      width: 126,
      by: (o) => o.status.index,
      cell: (context, o) => StatusBadge(
        o.statusLabel,
        color: PurchaseOrderCard.statusColor(context, o.status),
      ),
    ),
    RecordColumn(
      'Items',
      width: 56,
      end: true,
      from: 1040,
      by: (o) => o.items.length,
      cell: (_, o) => FigureCell('${o.items.length}', strong: false),
    ),
    RecordColumn(
      'Amount',
      width: 112,
      end: true,
      by: (o) => o.totalAmount,
      cell: (_, o) => FigureCell(Money.withSymbol(symbol, o.totalAmount)),
    ),
  ];

  static int _asked(PurchaseOrderModel order) =>
      order.items.fold(0, (sum, i) => sum + i.quantity);
  static int _came(PurchaseOrderModel order) =>
      order.items.fold(0, (sum, i) => sum + i.receivedQuantity);

  Widget _buildFilterChip(String label, POStatus? status) => FilterChip(
    label: Text(label),
    selected: _statusFilter == status,
    onSelected: (_) => setState(() => _statusFilter = status),
  );
}

/// One purchase order, summarised.
class PurchaseOrderCard extends StatelessWidget {
  const PurchaseOrderCard({
    super.key,
    required this.order,
    required this.symbol,
    this.goods,
    this.onTap,
  });

  final PurchaseOrderModel order;
  final String symbol;

  /// What is on it, where it has to be told from others of the same supplier.
  final String? goods;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, POStatus status) =>
      switch (status) {
        POStatus.draft => AppTheme.textTer(context),
        POStatus.sent => AppTheme.info(context),
        POStatus.partial => AppTheme.warning(context),
        POStatus.received => AppTheme.success(context),
        POStatus.cancelled => AppTheme.danger(context),
      };

  static String nameOf(PurchaseOrderModel order) =>
      order.vendorName.isNotEmpty ? order.vendorName : 'Unknown supplier';

  /// Whether goods of it should still come.
  static bool isAwaited(PurchaseOrderModel order) =>
      order.status == POStatus.sent || order.status == POStatus.partial;

  /// "due 30 Dec". When there is nothing left to wait for, the day it came or
  /// was ordered.
  static String whenOf(PurchaseOrderModel order) => switch (order.status) {
    POStatus.draft ||
    POStatus.sent ||
    POStatus.partial => 'due ${shortDate(order.expectedDate)}',
    POStatus.received when order.receivedDate != null =>
      'received ${shortDate(order.receivedDate!)}',
    _ => 'ordered ${shortDate(order.createdAt)}',
  };

  /// "3 items, due 30 Dec".
  static String lineOf(PurchaseOrderModel order) =>
      '${howMany(order.items.length, 'item')}, ${whenOf(order)}';

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: LetterBlock(nameOf(order)),
    title: nameOf(order),
    // The count comes last: on a small phone the end is what gets cut.
    subtitle: [
      orderNumber('PO', order.id),
      whenOf(order),
      howMany(order.items.length, 'item'),
    ].join(', '),
    badges: [
      StatusBadge(order.statusLabel, color: statusColor(context, order.status)),
    ],
    amount: Money.short(symbol, order.totalAmount),
    footer: goods == null
        ? null
        : Text(
            goods!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: AppTheme.textSec(context),
            ),
          ),
    onTap: onTap,
  );
}
