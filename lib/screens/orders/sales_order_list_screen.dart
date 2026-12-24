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
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_list.dart';
import '../../config/routes.dart';
import '../../utils/currency.dart';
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
                orderNumber('SO', o.id).toLowerCase().contains(q) ||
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
      featureName: 'Sales Orders',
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
      title: 'Sales Orders',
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
          Padding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 4),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search orders...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          OrderChips(
            children: [
              _buildFilterChip('All', null),
              _buildFilterChip('Draft', SOStatus.draft),
              _buildFilterChip('Confirmed', SOStatus.confirmed),
              _buildFilterChip('Dispatched', SOStatus.dispatched),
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
                        ? 'No sales orders yet'
                        : 'Nothing found',
                    subtitle: allOrders.isEmpty
                        ? 'When a customer orders goods for later, write it '
                              'down here. The stock is kept aside for them.'
                        : 'Try other words, or tap All.',
                    buttonText: allOrders.isEmpty && canCreate
                        ? 'Create order'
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
                    child: RecordList(
                      count: filtered.length,
                      top: 4,
                      card: (_, index) => SalesOrderCard(
                        order: filtered[index],
                        symbol: symbol,
                        keptAside: holdCountByOrder[filtered[index].id] ?? 0,
                        onTap: () => Navigator.pushNamed(
                          context,
                          AppRoutes.salesOrderDetail,
                          arguments: filtered[index].id,
                        ),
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
      order.customerName.isNotEmpty ? order.customerName : 'Walk-in customer';

  /// "2 items, 23 Dec".
  static String lineOf(SalesOrderModel order) =>
      '${howMany(order.items.length, 'item')}, ${shortDate(order.createdAt)}';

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
      howMany(order.items.length, 'item'),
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
              fontSize: 12.5,
              height: 1.35,
              color: AppTheme.textSec(context),
            ),
          ),
    onTap: onTap,
  );
}
