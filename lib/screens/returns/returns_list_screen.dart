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
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/give_back.dart';
import '../../utils/back_rights.dart';
import '../../utils/give_back_ui.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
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
    var result = [
      for (final r in returns)
        if (r.type == type &&
            // An empty pile is nothing to look at, and neither is what somebody
            // wrote down and took back.
            !(r.isPile &&
                (r.items.isEmpty || r.status == ReturnStatus.rejected)))
          r,
    ];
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

    final desk = Desk.of(context);

    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.assignment_return_rounded,
          color: AppTheme.warningColor,
          title: 'Returns',
        ),
        bottom: TabBar(
          controller: _tabController,
          // On a computer they stand over the first column, not each in the
          // middle of half the window.
          isScrollable: desk,
          tabAlignment: desk ? TabAlignment.start : null,
          // "From customers" is wide for half a small phone.
          labelPadding: EdgeInsets.symmetric(horizontal: desk ? 16 : 6),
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
              OrderListTools(
                searchOnPhone: true,
                search: OrderSearch(
                  controller: _searchController,
                  hint: 'Search returns...',
                  onChanged: (v) => setState(() => _searchQuery = v),
                ),
                chips: [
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
      floatingActionButton: AnimatedBuilder(
        animation: _tabController,
        builder: (context, _) {
          final toSuppliers = _tabController.index == 1;
          final may = toSuppliers ? BackRights.of(context).lay : canCreate;
          return may && allReturns.isNotEmpty
              ? FloatingActionButton.extended(
                  onPressed: () => _new(toSuppliers: toSuppliers),
                  icon: const Icon(Icons.add_rounded),
                  label: Text(
                    toSuppliers ? 'Give something back' : 'New return',
                  ),
                )
              : const SizedBox.shrink();
        },
      ),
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
      final toSuppliers = type == ReturnType.vendorReturn;
      final none =
          allReturns.isEmpty &&
          (toSuppliers ? BackRights.of(context).lay : canCreate);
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
            : 'Broken, old or wrong goods wait here for the van of their '
                  'supplier.',
        buttonText: !none
            ? null
            : toSuppliers
            ? 'Give something back'
            : 'Create return',
        onButtonPressed: none ? () => _new(toSuppliers: toSuppliers) : null,
      );
    }
    final symbol = Money.symbolOf(context);
    return RefreshIndicator(
      color: AppTheme.primary(context),
      onRefresh: () async {
        final companyId = context.read<AuthProvider>().currentUser!.companyId;
        context.read<ReturnProvider>().initialize(companyId: companyId);
      },
      child: Records<ReturnModel>(
        records: filtered,
        columns: _columns(symbol, type),
        idOf: (ret) => ret.id,
        onOpen: _open,
        top: 4,
        card: (_, ret) =>
            ReturnCard(ret: ret, symbol: symbol, onTap: () => _open(ret)),
      ),
    );
  }

  void _open(ReturnModel ret) => ret.isPile && ret.takenAt == null
      ? openRecord(
          context,
          AppRoutes.giveBack,
          arguments: ret.vendorId,
          id: ret.id,
        )
      : openRecord(
          context,
          AppRoutes.returnDetail,
          arguments: ret.id,
          id: ret.id,
        );

  void _new({required bool toSuppliers}) => toSuppliers
      ? chooseWhoseVan(context)
      : context.pushAppRoute(AppRoutes.createReturn);

  static int _units(ReturnModel ret) =>
      ret.items.fold(0, (sum, i) => sum + i.quantity);

  List<RecordColumn<ReturnModel>> _columns(String symbol, ReturnType type) => [
    RecordColumn(
      type == ReturnType.customerReturn ? 'Customer' : 'Supplier',
      flex: 3,
      by: (r) => ReturnCard.nameOf(r).toLowerCase(),
      cell: (context, r) => NameCell(
        ReturnCard.nameOf(r),
        picture: LetterBlock(ReturnCard.nameOf(r), size: 36),
        line: [
          if (!Records.roomFor(context, 740) && !r.isPile)
            orderNumber('RET', r.id),
          if (!Records.roomFor(context, 900)) ReturnCard.goodsOf(r),
        ].join(', '),
      ),
    ),
    RecordColumn(
      'Number',
      width: 108,
      from: 740,
      by: (r) => r.isPile ? null : orderNumber('RET', r.id),
      cell: (_, r) => TextCell(r.isPile ? '' : orderNumber('RET', r.id)),
    ),
    RecordColumn(
      'Items',
      flex: 3,
      from: 900,
      by: (r) => ReturnCard.goodsOf(r).toLowerCase(),
      cell: (_, r) => TextCell(ReturnCard.goodsOf(r)),
    ),
    RecordColumn(
      'Reason',
      from: 1300,
      by: (r) => _reasonOf(r).toLowerCase(),
      cell: (_, r) => TextCell(_reasonOf(r)),
    ),
    RecordColumn(
      'Order',
      width: 104,
      from: 1000,
      by: (r) => r.relatedOrderId.isEmpty ? null : ReturnCard.orderOf(r),
      cell: (_, r) =>
          TextCell(r.relatedOrderId.isEmpty ? '' : ReturnCard.orderOf(r)),
    ),
    RecordColumn(
      'Date',
      width: 100,
      from: 600,
      by: (r) => r.createdAt,
      cell: (_, r) => TextCell(AppDates.day.format(r.createdAt)),
    ),
    RecordColumn(
      'State',
      width: 100,
      by: (r) => r.status.index,
      cell: (context, r) => StatusBadge(
        r.statusLabel,
        color: ReturnCard.statusColor(context, r.status),
      ),
    ),
    RecordColumn(
      'How many',
      width: 72,
      end: true,
      from: 1100,
      by: _units,
      cell: (_, r) => FigureCell('${_units(r)}', strong: false),
    ),
    RecordColumn(
      'Refund',
      width: 104,
      end: true,
      from: 640,
      by: (r) => r.refundAmount > 0 ? r.refundAmount : null,
      cell: (_, r) => FigureCell(
        r.refundAmount > 0 ? Money.withSymbol(symbol, r.refundAmount) : null,
      ),
    ),
  ];

  /// Why the first of the goods came back. Mostly it is the only one.
  static String _reasonOf(ReturnModel ret) => ret.isPile
      ? ret.items.firstOrNull?.whyWords() ?? ''
      : ret.items.map((i) => i.reason).where((r) => r.isNotEmpty).firstOrNull ??
            '';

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

  /// The product when it is only one, else how many there are.
  static String goodsOf(ReturnModel ret) {
    final only = ret.items.length == 1 ? ret.items.first.productName : '';
    return only.isNotEmpty ? only : howMany(ret.items.length, 'item');
  }

  @override
  Widget build(BuildContext context) {
    return RecordCard(
      leading: LetterBlock(nameOf(ret)),
      title: nameOf(ret),
      // The name of a product may be long, so what must not be cut comes first.
      subtitle: [
        if (!ret.isPile) orderNumber('RET', ret.id),
        shortDate(ret.takenAt ?? (ret.isPile ? ret.updatedAt : ret.createdAt)),
        goodsOf(ret),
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
