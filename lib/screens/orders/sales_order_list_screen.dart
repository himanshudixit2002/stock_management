import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/sales_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/stock_provider.dart';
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
import '../../utils/bill_words.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/goods_count.dart';
import '../../utils/paper_code.dart';
import 'widgets/order_kit.dart';

class SalesOrderListScreen extends StatefulWidget {
  const SalesOrderListScreen({super.key});

  @override
  State<SalesOrderListScreen> createState() => _SalesOrderListScreenState();
}

class _SalesOrderListScreenState extends State<SalesOrderListScreen> {
  SOStatus? _statusFilter;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<SalesOrderModel> _filteredOrders(List<SalesOrderModel> orders) {
    var result = orders;
    if (_statusFilter != null) {
      result = result.where((o) => o.status == _statusFilter).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      result = result
          .where(
            (o) =>
                o.customerName.toLowerCase().contains(q) ||
                o.id.toLowerCase().contains(q) ||
                isPaperCode(orderNumber('SO', o.id), q) ||
                o.notes.toLowerCase().contains(q),
          )
          .toList();
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewSalesOrders,
      featureName: 'Customer orders',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final canCreate =
        user?.hasPermission(AppPermissions.createSalesOrders) ?? false;

    final allOrders = context.watch<SalesOrderProvider>().orders;
    final activeHolds = context.watch<StockProvider>().activeHolds;
    final isLoading = context.watch<SalesOrderProvider>().isLoading;
    final errorMessage = context.watch<SalesOrderProvider>().errorMessage;
    final holdCountByOrder = <String, int>{};
    for (final hold in activeHolds) {
      if (hold.sourceId.isEmpty) continue;
      holdCountByOrder[hold.sourceId] =
          (holdCountByOrder[hold.sourceId] ?? 0) + hold.remainingQuantity;
    }
    final filtered = _filteredOrders(allOrders);
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.receipt_long_rounded,
      title: 'Customer orders',
      body: Column(
        children: [
          if (errorMessage != null)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 0),
              child: ProviderErrorBanner(
                message: errorMessage,
                onDismiss: () =>
                    context.read<SalesOrderProvider>().clearError(),
                onRetry: () => context.read<SalesOrderProvider>().initialize(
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
              _buildFilterChip('Draft', SOStatus.draft),
              _buildFilterChip('Confirmed', SOStatus.confirmed),
              _buildFilterChip('Sent', SOStatus.dispatched),
              _buildFilterChip('Delivered', SOStatus.delivered),
              _buildFilterChip('Cancelled', SOStatus.cancelled),
            ],
          ),
          Expanded(
            child: isLoading && allOrders.isEmpty
                ? const ShimmerLoading(layout: ShimmerLayout.listTile)
                : filtered.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.receipt_long_rounded,
                    title: allOrders.isEmpty
                        ? 'No customer orders yet'
                        : 'Nothing found',
                    subtitle: allOrders.isEmpty
                        ? 'When a customer orders goods for later, write it '
                              'down here. The stock is kept aside for them.'
                        : 'Try other words, or tap All.',
                    buttonText: allOrders.isEmpty && canCreate
                        ? 'New customer order'
                        : null,
                    onButtonPressed: allOrders.isEmpty && canCreate
                        ? () => Navigator.pushNamed(
                            context,
                            AppRoutes.createSalesOrder,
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
                      context.read<SalesOrderProvider>().initialize(
                        companyId: companyId,
                      );
                    },
                    child: Records<SalesOrderModel>(
                      records: filtered,
                      columns: _columns(symbol, holdCountByOrder),
                      idOf: (order) => order.id,
                      opensFirst: true,
                      onOpen: _open,
                      top: 4,
                      card: (_, order) => SalesOrderCard(
                        order: order,
                        symbol: symbol,
                        keptAside: holdCountByOrder[order.id] ?? 0,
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
                  Navigator.pushNamed(context, AppRoutes.createSalesOrder),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New order'),
            )
          : null,
    );
  }

  void _open(SalesOrderModel order) => openRecord(
    context,
    AppRoutes.salesOrderDetail,
    arguments: order.id,
    id: order.id,
  );

  List<RecordColumn<SalesOrderModel>> _columns(
    String symbol,
    Map<String, int> keptAside,
  ) => [
    RecordColumn(
      'Customer',
      flex: 3,
      by: (o) => SalesOrderCard.nameOf(o).toLowerCase(),
      cell: (context, o) => NameCell(
        SalesOrderCard.nameOf(o),
        picture: LetterBlock(SalesOrderCard.nameOf(o), size: 40),
        line: [
          if (!Records.roomFor(context, 740)) orderNumber('SO', o.id),
          if (!Records.roomFor(context, 840) && o.isPartiallyDispatched)
            '${o.dispatchedUnits} of ${o.totalUnits} sent'
          else if (!Records.roomFor(context, 960) && (keptAside[o.id] ?? 0) > 0)
            '${keptAside[o.id]} kept aside',
        ].join(', '),
      ),
    ),
    RecordColumn(
      'Number',
      width: 104,
      from: 740,
      by: (o) => orderNumber('SO', o.id),
      cell: (_, o) => TextCell(orderNumber('SO', o.id)),
    ),
    RecordColumn(
      'Ordered',
      width: 100,
      from: 600,
      by: (o) => o.createdAt,
      cell: (_, o) => TextCell(AppDates.day.format(o.createdAt)),
    ),
    RecordColumn(
      'Sent',
      width: 100,
      from: 840,
      by: (o) => OrderProgressCell.part(
        o.dispatchedUnits,
        o.totalUnits,
        waiting: _isWaiting(o),
      ),
      cell: (_, o) => OrderProgressCell(
        done: o.dispatchedUnits,
        of: o.totalUnits,
        waiting: _isWaiting(o),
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
      width: 110,
      by: (o) => o.status.index,
      cell: (context, o) => SalesOrderCard.badgesOf(context, o, 0).first,
    ),
    RecordColumn(
      'Kept aside',
      width: 82,
      end: true,
      from: 960,
      by: (o) => keptAside[o.id],
      cell: (context, o) => FigureCell(
        keptAside[o.id]?.toString(),
        color: AppTheme.warning(context),
      ),
    ),
    RecordColumn(
      'Items',
      width: 56,
      end: true,
      from: 1100,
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

  /// Whether goods of it should still go out.
  static bool _isWaiting(SalesOrderModel order) =>
      order.status == SOStatus.confirmed || order.status == SOStatus.dispatched;

  Widget _buildFilterChip(String label, SOStatus? status) => FilterChip(
    label: Text(label),
    selected: _statusFilter == status,
    onSelected: (_) => setState(() => _statusFilter = status),
  );
}

/// One sales order, summarised.
class SalesOrderCard extends StatelessWidget {
  const SalesOrderCard({
    super.key,
    required this.order,
    required this.symbol,
    this.keptAside = 0,
    this.goods,
    this.onTap,
  });

  final SalesOrderModel order;
  final String symbol;

  /// Units held for this order.
  final int keptAside;

  /// What is on it, where it has to be told from others of the same customer.
  final String? goods;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, SOStatus status) =>
      switch (status) {
        SOStatus.draft => AppTheme.textTer(context),
        SOStatus.confirmed => AppTheme.primary(context),
        SOStatus.dispatched => AppTheme.indigo(context),
        SOStatus.delivered => AppTheme.success(context),
        SOStatus.cancelled => AppTheme.danger(context),
      };

  static String nameOf(SalesOrderModel order) =>
      buyerNameOf(order.customerName);

  /// "2 items, 23 Dec".
  static String lineOf(SalesOrderModel order) =>
      '${thingsOf(order.items.length)}, ${shortDate(order.createdAt)}';

  /// Its state, and what is kept aside for it: on its own page too.
  static List<Widget> badgesOf(
    BuildContext context,
    SalesOrderModel order,
    int keptAside,
  ) => [
    StatusBadge(order.statusLabel, color: statusColor(context, order.status)),
    if (keptAside > 0)
      StatusBadge('$keptAside kept aside', color: AppTheme.warning(context)),
  ];

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: LetterBlock(nameOf(order)),
    title: nameOf(order),
    // The count comes last: on a small phone the end is what gets cut.
    subtitle: [
      orderNumber('SO', order.id),
      shortDate(order.createdAt),
      thingsOf(order.items.length),
    ].join(', '),
    badges: badgesOf(context, order, keptAside),
    amount: Money.short(symbol, order.totalAmount),
    footer: goods == null
        ? null
        : Text(
            goods!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              height: 1.35,
              color: AppTheme.textSec(context),
            ),
          ),
    onTap: onTap,
  );
}
