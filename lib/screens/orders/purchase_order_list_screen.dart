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
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_list.dart';
import '../../config/routes.dart';
import '../../utils/currency.dart';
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
                    child: RecordList(
                      count: filtered.length,
                      top: 4,
                      card: (_, index) => PurchaseOrderCard(
                        order: filtered[index],
                        symbol: symbol,
                        onTap: () => Navigator.pushNamed(
                          context,
                          AppRoutes.purchaseOrderDetail,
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
                  Navigator.pushNamed(context, AppRoutes.createPurchaseOrder),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New order'),
            )
          : null,
    );
  }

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
