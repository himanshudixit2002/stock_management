import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/return_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/return_provider.dart';
import '../../utils/currency.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_list.dart';
import '../../config/app_navigation.dart';
import '../orders/widgets/order_kit.dart';

class ReturnsListScreen extends StatefulWidget {
  const ReturnsListScreen({super.key});

  @override
  State<ReturnsListScreen> createState() => _ReturnsListScreenState();
}

class _ReturnsListScreenState extends State<ReturnsListScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  ReturnStatus? _statusFilter;
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<ReturnModel> _filteredReturns(
    List<ReturnModel> returns,
    ReturnType type,
  ) {
    var result = returns.where((r) => r.type == type).toList();
    if (_statusFilter != null) {
      result = result.where((r) => r.status == _statusFilter).toList();
    }
    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      result = result
          .where(
            (r) =>
                r.customerName.toLowerCase().contains(q) ||
                r.vendorName.toLowerCase().contains(q) ||
                r.relatedOrderId.toLowerCase().contains(q) ||
                r.relatedOrderSummary.toLowerCase().contains(q) ||
                (r.relatedOrderId.isNotEmpty &&
                    ReturnCard.orderOf(r).toLowerCase().contains(q)) ||
                r.id.toLowerCase().contains(q) ||
                orderNumber('RET', r.id).toLowerCase().contains(q),
          )
          .toList();
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewReturns,
      featureName: 'Returns',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final canCreate =
        user?.hasPermission(AppPermissions.createReturns) ?? false;

    final allReturns = context.watch<ReturnProvider>().returns;
    final isLoading = context.watch<ReturnProvider>().isLoading;
    final errorMessage = context.watch<ReturnProvider>().errorMessage;
    final side = Responsive.horizontalPadding(context);

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.assignment_return_rounded,
          color: AppTheme.warningColor,
          title: 'Returns',
        ),
        bottom: TabBar(
          controller: _tabController,
          // "From customers" is wide for half a small phone.
          labelPadding: const EdgeInsets.symmetric(horizontal: 6),
          labelColor: AppTheme.primary(context),
          unselectedLabelColor: AppTheme.textSec(context),
          indicatorColor: AppTheme.primary(context),
          tabs: const [
            Tab(text: 'From customers'),
            Tab(text: 'To suppliers'),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.contentMaxWidth(context),
          ),
          child: Column(
            children: [
              if (errorMessage != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 0),
                  child: ProviderErrorBanner(
                    message: errorMessage,
                    onDismiss: () =>
                        context.read<ReturnProvider>().clearError(),
                    onRetry: () => context.read<ReturnProvider>().initialize(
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
                    hintText: 'Search returns...',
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
                  _buildFilterChip('Waiting', ReturnStatus.pending),
                  _buildFilterChip('Approved', ReturnStatus.approved),
                  _buildFilterChip('Done', ReturnStatus.processed),
                  _buildFilterChip('Rejected', ReturnStatus.rejected),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    for (final type in ReturnType.values)
                      _buildReturnList(
                        allReturns,
                        type,
                        isLoading: isLoading,
                        canCreate: canCreate,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: canCreate && allReturns.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.createReturn),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New return'),
            )
          : null,
    );
  }

  Widget _buildReturnList(
    List<ReturnModel> allReturns,
    ReturnType type, {
    required bool isLoading,
    required bool canCreate,
  }) {
    final filtered = _filteredReturns(allReturns, type);
    if (isLoading && allReturns.isEmpty) {
      return const ShimmerLoading(layout: ShimmerLayout.listTile);
    }
    if (filtered.isEmpty) {
      final hasFilters = _statusFilter != null || _searchQuery.isNotEmpty;
      final none = allReturns.isEmpty && canCreate;
      return EmptyStateWidget(
        icon: Icons.assignment_return_rounded,
        title: hasFilters
            ? 'Nothing found'
            : type == ReturnType.customerReturn
            ? 'No customer returns'
            : 'No supplier returns',
        subtitle: hasFilters
            ? 'Try other words, or tap All.'
            : type == ReturnType.customerReturn
            ? 'What customers bring back shows here.'
            : 'What you send back to suppliers shows here.',
        buttonText: none ? 'Create return' : null,
        onButtonPressed: none
            ? () => context.pushAppRoute(AppRoutes.createReturn)
            : null,
      );
    }
    final symbol = Money.symbolOf(context);
    return RefreshIndicator(
      color: AppTheme.primary(context),
      onRefresh: () async {
        final companyId = context.read<AuthProvider>().currentUser!.companyId;
        context.read<ReturnProvider>().initialize(companyId: companyId);
      },
      child: RecordList(
        count: filtered.length,
        top: 4,
        card: (_, index) => ReturnCard(
          ret: filtered[index],
          symbol: symbol,
          onTap: () => context.pushAppRoute(
            AppRoutes.returnDetail,
            extra: filtered[index].id,
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String label, ReturnStatus? status) => FilterChip(
    label: Text(label),
    selected: _statusFilter == status,
    onSelected: (_) => setState(() => _statusFilter = status),
  );
}

/// One return, summarised.
class ReturnCard extends StatelessWidget {
  const ReturnCard({
    super.key,
    required this.ret,
    required this.symbol,
    this.onTap,
  });

  final ReturnModel ret;
  final String symbol;
  final VoidCallback? onTap;

  static Color statusColor(BuildContext context, ReturnStatus status) =>
      switch (status) {
        ReturnStatus.pending => AppTheme.warning(context),
        ReturnStatus.approved => AppTheme.primary(context),
        ReturnStatus.processed => AppTheme.success(context),
        ReturnStatus.rejected => AppTheme.danger(context),
      };

  static String nameOf(ReturnModel ret) => switch (ret.type) {
    ReturnType.customerReturn =>
      ret.customerName.isNotEmpty ? ret.customerName : 'Unknown customer',
    ReturnType.vendorReturn =>
      ret.vendorName.isNotEmpty ? ret.vendorName : 'Unknown supplier',
  };

  /// The number of the order it came from.
  static String orderOf(ReturnModel ret) => orderNumber(
    ret.type == ReturnType.customerReturn ? 'SO' : 'PO',
    ret.relatedOrderId,
  );

  @override
  Widget build(BuildContext context) {
    final only = ret.items.length == 1 ? ret.items.first.productName : '';
    final what = only.isNotEmpty ? only : howMany(ret.items.length, 'item');
    return RecordCard(
      leading: LetterBlock(nameOf(ret)),
      title: nameOf(ret),
      // The name of a product may be long, so what must not be cut comes first.
      subtitle: [
        orderNumber('RET', ret.id),
        shortDate(ret.createdAt),
        what,
        if (ret.relatedOrderId.isNotEmpty) 'from ${orderOf(ret)}',
      ].join(', '),
      badges: [
        StatusBadge(ret.statusLabel, color: statusColor(context, ret.status)),
      ],
      amount: ret.refundAmount > 0
          ? Money.short(symbol, ret.refundAmount)
          : null,
      note: ret.refundAmount > 0 ? 'Refund' : null,
      onTap: onTap,
    );
  }
}
