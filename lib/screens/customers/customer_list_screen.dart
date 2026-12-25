import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../models/sales_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../services/customer_sales.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../config/app_navigation.dart';
import '../../utils/currency.dart';
import '../../widgets/show_sheet.dart';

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

/// What a customer still has to pay, and the day of their last bill or order.
typedef _Standing = ({double due, DateTime? last});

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

  /// The same sums as on the page of a customer, for all of them in one go.
  Map<String, _Standing> _standingOf(BuildContext context, bool billingOn) {
    final all = <String, _Standing>{};
    void add(String id, double due, DateTime? day) {
      final (due: owed, :last) = all[id] ?? (due: 0, last: null);
      all[id] = (
        due: owed + due,
        last: day != null && (last == null || day.isAfter(last)) ? day : last,
      );
    }

    if (billingOn) {
      for (final bill in context.watch<BillingProvider>().invoices) {
        if (!bill.isSales) continue;
        final counts = !bill.isDraft && !bill.isCancelled;
        add(
          bill.customerId,
          bill.outstanding,
          counts ? bill.invoiceDate : null,
        );
      }
    } else {
      for (final order in context.watch<SalesOrderProvider>().orders) {
        if (order.status == SOStatus.draft ||
            order.status == SOStatus.cancelled) {
          continue;
        }
        add(order.customerId, 0, order.createdAt);
      }
    }
    return all;
  }

  List<CustomerModel> _applyFiltersAndSort(
    List<CustomerModel> customers,
    Map<String, CustomerSales> sales,
  ) {
    // A computer sorts with the headings of the table.
    final sort = Desk.of(context) ? _CustomerSort.nameAsc : _sort;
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
      (a, b) => switch (sort) {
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

    showSheet<void>(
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
                    Center(child: const SheetHandle(width: 36)),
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
    final desk = Desk.of(context);
    final search = TextField(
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
        isDense: desk,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
      onChanged: (v) => setState(() => _searchQuery = v),
    );

    return AppScreenScaffold(
      icon: Icons.people_rounded,
      title: 'Customers (${allCustomers.length})',
      // On a computer the headings sort, and the choices stand over the table.
      actions: desk
          ? null
          : [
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
          if (desk) ...[
            if (loading || !nothingYet) _tools(search),
          ] else
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 8),
              child: search,
            ),
          if (!desk && (_hasActiveFilters || _sort != _CustomerSort.nameAsc))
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
                    child: Records<CustomerModel>(
                      controller: _scrollController,
                      records: filtered,
                      idOf: (customer) => customer.id,
                      onOpen: (customer) => _open(context, customer),
                      columns: desk
                          ? _columns(context, sales, symbol, billingOn)
                          : const [],
                      card: (context, customer) => _buildCustomerCard(
                        context,
                        customer,
                        symbol,
                        sales[customer.id] ??
                            (sales.isEmpty ? null : CustomerSales.none),
                        what,
                      ),
                    ),
                  ),
          ),
        ],
      ),
      toTop: _scrollController,
      floatingActionButton: canAdd && (loading || !nothingYet)
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.addCustomer),
              icon: const Icon(Icons.person_add_rounded),
              label: const Text('Add Customer'),
            )
          : null,
    );
  }

  static void _open(BuildContext context, CustomerModel customer) => openRecord(
    context,
    AppRoutes.customerDetail,
    arguments: customer.id,
    id: customer.id,
  );

  /// What the sheet with the filters has, in one line beside the search.
  Widget _tools(Widget search) => ListTools(
    search: search,
    chips: [
      for (final status in _StatusFilter.values)
        ChoiceChip(
          label: Text(status.label),
          selected: _statusFilter == status,
          onSelected: (_) => setState(() => _statusFilter = status),
        ),
      FilterChip(
        label: const Text('Only those who bought'),
        selected: _hasOrdersOnly,
        onSelected: (on) => setState(() => _hasOrdersOnly = on),
      ),
    ],
  );

  /// The shop's name, when it is not the same as the name of the person.
  static String _companyOf(CustomerModel customer) {
    final company = customer.company.trim();
    return company.toLowerCase() == customer.name.trim().toLowerCase()
        ? ''
        : company;
  }

  List<RecordColumn<CustomerModel>> _columns(
    BuildContext context,
    Map<String, CustomerSales> sales,
    String symbol,
    bool billingOn,
  ) {
    // Whoever may not see bills gets the names and the numbers to call.
    final standing = sales.isEmpty
        ? const <String, _Standing>{}
        : _standingOf(context, billingOn);
    CustomerSales of(CustomerModel c) => sales[c.id] ?? CustomerSales.none;
    double due(CustomerModel c) => standing[c.id]?.due ?? 0;
    DateTime? last(CustomerModel c) => standing[c.id]?.last;
    String money(double amount) =>
        Money.withSymbol(symbol, amount, decimals: 0);
    return [
      RecordColumn(
        'Customer',
        flex: 3,
        by: (c) => c.name.trim().toLowerCase(),
        cell: (context, c) => NameCell(
          c.name.trim().isEmpty ? 'No name' : c.name,
          picture: LetterBlock(c.name, size: 36),
          line: [
            if (!c.isActive) 'Not active',
            if (!Records.roomFor(context, 700)) c.phone,
            _companyOf(c),
          ].where((s) => s.isNotEmpty).join(', '),
        ),
      ),
      RecordColumn(
        'Phone',
        width: 112,
        from: 700,
        by: (c) => c.phone.isEmpty ? null : c.phone,
        cell: (_, c) => TextCell(c.phone),
      ),
      RecordColumn(
        'Address',
        from: 1240,
        by: (c) => c.address.trim().isEmpty ? null : c.address.toLowerCase(),
        cell: (_, c) => TextCell(c.address.replaceAll('\n', ', ')),
      ),
      if (sales.isNotEmpty) ...[
        RecordColumn(
          billingOn ? 'Last bill' : 'Last order',
          width: 100,
          from: 900,
          by: last,
          cell: (_, c) => TextCell(switch (last(c)) {
            null => '',
            final day => AppDates.day.format(day),
          }),
        ),
        RecordColumn(
          billingOn ? 'Bills' : 'Orders',
          width: 60,
          end: true,
          from: 760,
          by: (c) => of(c).times,
          cell: (_, c) => FigureCell(
            of(c).times == 0 ? null : '${of(c).times}',
            strong: false,
          ),
        ),
        RecordColumn(
          'Bought so far',
          width: 112,
          end: true,
          from: billingOn ? 600 : 0,
          by: (c) => of(c).bought,
          cell: (_, c) => FigureCell(
            of(c).bought > 0 ? money(of(c).bought) : null,
            strong: !billingOn,
          ),
        ),
        if (billingOn)
          RecordColumn(
            'Left to pay',
            width: 112,
            end: true,
            by: due,
            cell: (context, c) => FigureCell(
              due(c) > 0 ? money(due(c)) : null,
              color: AppTheme.danger(context),
            ),
          ),
      ],
    ];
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
        _open(context, customer);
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
