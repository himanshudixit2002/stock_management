import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../services/customer_sales.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/record_card.dart';
import '../../widgets/record_list.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../config/app_navigation.dart';
import '../../utils/currency.dart';
import '../../widgets/scroll_to_top_button.dart';

enum _CustomerSort {
  nameAsc('Name, A to Z'),
  nameDesc('Name, Z to A'),
  ordersHigh('Those who came most'),
  ordersLow('Those who came least'),
  spentHigh('Biggest buyers first'),
  spentLow('Smallest buyers first');

  const _CustomerSort(this.label);
  final String label;
}

enum _StatusFilter {
  all('All'),
  activeOnly('Active'),
  inactiveOnly('Not active');

  const _StatusFilter(this.label);
  final String label;
}

class CustomerListScreen extends StatefulWidget {
  const CustomerListScreen({super.key});

  @override
  State<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends State<CustomerListScreen> {
  String _searchQuery = '';
  final _searchController = TextEditingController();
  _CustomerSort _sort = _CustomerSort.nameAsc;
  _StatusFilter _statusFilter = _StatusFilter.all;
  bool _hasOrdersOnly = false;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
  }

  bool get _hasActiveFilters =>
      _statusFilter != _StatusFilter.all || _hasOrdersOnly;

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  /// What each of them bought, for whoever may see it.
  Map<String, CustomerSales> _salesOf(BuildContext context, bool billingOn) {
    final vis = FeatureVisibility.watch(context);
    if (!vis.allowsId(billingOn ? 'invoices' : 'salesOrders')) return const {};
    return billingOn
        ? CustomerSales.fromBills(context.watch<BillingProvider>().invoices)
        : CustomerSales.fromOrders(context.watch<SalesOrderProvider>().orders);
  }

  List<CustomerModel> _applyFiltersAndSort(
    List<CustomerModel> customers,
    Map<String, CustomerSales> sales,
  ) {
    CustomerSales of(CustomerModel c) => sales[c.id] ?? CustomerSales.none;
    var result = customers.where((c) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!c.name.toLowerCase().contains(q) &&
            !c.company.toLowerCase().contains(q) &&
            !c.email.toLowerCase().contains(q) &&
            !c.phone.toLowerCase().contains(q)) {
          return false;
        }
      }
      if (_statusFilter == _StatusFilter.activeOnly && !c.isActive) {
        return false;
      }
      if (_statusFilter == _StatusFilter.inactiveOnly && c.isActive) {
        return false;
      }
      if (_hasOrdersOnly && of(c).times == 0) return false;
      return true;
    }).toList();

    result.sort(
      (a, b) => switch (_sort) {
        _CustomerSort.nameAsc => a.name.toLowerCase().compareTo(
          b.name.toLowerCase(),
        ),
        _CustomerSort.nameDesc => b.name.toLowerCase().compareTo(
          a.name.toLowerCase(),
        ),
        _CustomerSort.ordersHigh => of(b).times.compareTo(of(a).times),
        _CustomerSort.ordersLow => of(a).times.compareTo(of(b).times),
        _CustomerSort.spentHigh => of(b).bought.compareTo(of(a).bought),
        _CustomerSort.spentLow => of(a).bought.compareTo(of(b).bought),
      },
    );

    return result;
  }

  void _showFilterSheet() {
    var tempStatus = _statusFilter;
    var tempHasOrders = _hasOrdersOnly;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: AppTheme.surface(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppTheme.dividerC(context),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Show only',
                            style: Theme.of(ctx).textTheme.titleLarge,
                          ),
                        ),
                        if (tempStatus != _StatusFilter.all || tempHasOrders)
                          TextButton(
                            onPressed: () {
                              setSheetState(() {
                                tempStatus = _StatusFilter.all;
                                tempHasOrders = false;
                              });
                            },
                            child: const Text('Reset'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final status in _StatusFilter.values)
                          ChoiceChip(
                            label: Text(status.label),
                            selected: tempStatus == status,
                            onSelected: (_) {
                              HapticFeedback.selectionClick();
                              setSheetState(() => tempStatus = status);
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      title: const Text('Only those who bought'),
                      contentPadding: EdgeInsets.zero,
                      value: tempHasOrders,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        setSheetState(() => tempHasOrders = v);
                      },
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () {
                          setState(() {
                            _statusFilter = tempStatus;
                            _hasOrdersOnly = tempHasOrders;
                          });
                          Navigator.pop(ctx);
                        },
                        child: const Text('Show customers'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewCustomers,
      featureName: 'Customers',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;

    final customerProvider = context.watch<CustomerProvider>();
    final allCustomers = customerProvider.customers;
    final billingOn = context.watch<BillingSettingsProvider>().billingEnabled;
    final sales = _salesOf(context, billingOn);
    final filtered = _applyFiltersAndSort(allCustomers, sales);
    final symbol = Money.symbolOf(context);
    final what = billingOn ? 'bill' : 'order';
    final loading = customerProvider.isLoading && allCustomers.isEmpty;
    final canAdd = user?.hasPermission(AppPermissions.addCustomers) ?? false;
    final nothingYet =
        filtered.isEmpty && _searchQuery.isEmpty && !_hasActiveFilters;
    final side = Responsive.horizontalPadding(context);

    return AppScreenScaffold(
      icon: Icons.people_rounded,
      title: 'Customers (${allCustomers.length})',
      actions: [
        PopupMenuButton<_CustomerSort>(
          icon: const Icon(Icons.swap_vert_rounded),
          tooltip: 'Sort',
          onSelected: (v) => setState(() => _sort = v),
          itemBuilder: (_) => [
            _sortMenuItem(_CustomerSort.nameAsc),
            _sortMenuItem(_CustomerSort.nameDesc),
            const PopupMenuDivider(),
            _sortMenuItem(_CustomerSort.ordersHigh),
            _sortMenuItem(_CustomerSort.ordersLow),
            const PopupMenuDivider(),
            _sortMenuItem(_CustomerSort.spentHigh),
            _sortMenuItem(_CustomerSort.spentLow),
          ],
        ),
        IconButton(
          icon: Badge(
            isLabelVisible: _hasActiveFilters,
            smallSize: 8,
            child: const Icon(Icons.tune_rounded),
          ),
          tooltip: 'Filter',
          onPressed: _showFilterSheet,
        ),
      ],
      body: Column(
        children: [
          if (customerProvider.errorMessage != null)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 0),
              child: ProviderErrorBanner(
                message: customerProvider.errorMessage!,
                onDismiss: () => context.read<CustomerProvider>().clearError(),
                onRetry: () => context.read<CustomerProvider>().initialize(
                  companyId: context
                      .read<AuthProvider>()
                      .currentUser!
                      .companyId,
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 8),
            child: TextField(
              controller: _searchController,
              decoration: InputDecoration(
                hintText: 'Search by name or phone',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
              onChanged: (v) => setState(() => _searchQuery = v),
            ),
          ),
          if (_hasActiveFilters || _sort != _CustomerSort.nameAsc)
            _ActiveFilterChips(
              statusFilter: _statusFilter,
              hasOrdersOnly: _hasOrdersOnly,
              sort: _sort,
              onClearStatus: () =>
                  setState(() => _statusFilter = _StatusFilter.all),
              onClearHasOrders: () => setState(() => _hasOrdersOnly = false),
              onClearSort: () => setState(() => _sort = _CustomerSort.nameAsc),
              onClearAll: () => setState(() {
                _statusFilter = _StatusFilter.all;
                _hasOrdersOnly = false;
                _sort = _CustomerSort.nameAsc;
              }),
            ),
          Expanded(
            child: loading
                ? const ShimmerLoading(layout: ShimmerLayout.listTile)
                : filtered.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.people_rounded,
                    title: nothingYet ? 'No customers yet' : 'Nobody found',
                    subtitle: nothingYet
                        ? 'Add the people you sell to, and see what each one buys.'
                        : 'Try other words, or take off the filters.',
                    buttonText: nothingYet && canAdd ? 'Add Customer' : null,
                    onButtonPressed: nothingYet && canAdd
                        ? () => context.pushAppRoute(AppRoutes.addCustomer)
                        : null,
                  )
                : RefreshIndicator(
                    color: AppTheme.primary(context),
                    onRefresh: () async {
                      context.read<CustomerProvider>().initialize(
                        companyId: context
                            .read<AuthProvider>()
                            .currentUser!
                            .companyId,
                      );
                    },
                    child: RecordList(
                      controller: _scrollController,
                      count: filtered.length,
                      card: (context, i) => _buildCustomerCard(
                        context,
                        filtered[i],
                        symbol,
                        sales[filtered[i].id] ??
                            (sales.isEmpty ? null : CustomerSales.none),
                        what,
                      ),
                    ),
                  ),
          ),
        ],
      ),
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ScrollToTopButton(controller: _scrollController),
          const SizedBox(height: 8),
          if (canAdd && (loading || !nothingYet))
            FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.addCustomer),
              icon: const Icon(Icons.person_add_rounded),
              label: const Text('Add Customer'),
            ),
        ],
      ),
    );
  }

  Widget _buildCustomerCard(
    BuildContext context,
    CustomerModel customer,
    String symbol,
    CustomerSales? sales,
    String what,
  ) {
    final company = customer.company.trim();
    return RecordCard(
      leading: LetterBlock(customer.name),
      title: customer.name,
      // The number first: a long company name takes both lines.
      subtitle: [
        customer.phone,
        // Often the shop's name was typed in both boxes.
        if (company.toLowerCase() != customer.name.trim().toLowerCase())
          company,
      ].where((s) => s.isNotEmpty).join('\n'),
      badges: [
        if (!customer.isActive)
          StatusBadge('Not active', color: AppTheme.textMute(context)),
      ],
      amount: sales != null && sales.bought > 0
          ? Money.withSymbol(symbol, sales.bought, decimals: 0)
          : null,
      note: switch (sales?.times) {
        null => null,
        0 => 'No ${what}s yet',
        1 => '1 $what',
        final n => '$n ${what}s',
      },
      onTap: () {
        HapticFeedback.lightImpact();
        context.pushAppRoute(AppRoutes.customerDetail, extra: customer.id);
      },
    );
  }

  PopupMenuEntry<_CustomerSort> _sortMenuItem(_CustomerSort sort) =>
      PopupMenuItem(
        value: sort,
        child: Row(
          children: [
            Expanded(child: Text(sort.label)),
            if (_sort == sort) ...[
              const SizedBox(width: 12),
              Icon(
                Icons.check_rounded,
                size: 18,
                color: AppTheme.primary(context),
              ),
            ],
          ],
        ),
      );
}

class _ActiveFilterChips extends StatelessWidget {
  final _StatusFilter statusFilter;
  final bool hasOrdersOnly;
  final _CustomerSort sort;
  final VoidCallback onClearStatus;
  final VoidCallback onClearHasOrders;
  final VoidCallback onClearSort;
  final VoidCallback onClearAll;

  const _ActiveFilterChips({
    required this.statusFilter,
    required this.hasOrdersOnly,
    required this.sort,
    required this.onClearStatus,
    required this.onClearHasOrders,
    required this.onClearSort,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    final chips = [
      if (statusFilter != _StatusFilter.all)
        (statusFilter.label, onClearStatus),
      if (hasOrdersOnly) ('Bought something', onClearHasOrders),
      if (sort != _CustomerSort.nameAsc) (sort.label, onClearSort),
    ];

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: Responsive.horizontalPadding(context),
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final (label, clear) in chips)
              InputChip(
                label: Text(label),
                onPressed: clear,
                onDeleted: clear,
                deleteButtonTooltipMessage: 'Take off',
              ),
            if (chips.length > 1)
              TextButton(onPressed: onClearAll, child: const Text('Clear all')),
          ],
        ),
      ),
    );
  }
}
