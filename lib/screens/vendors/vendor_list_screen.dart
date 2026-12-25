import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/permission_gate.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../models/vendor_model.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/provider_error_banner.dart';
import '../../config/app_navigation.dart';
import '../../widgets/show_sheet.dart';

// Vendor routes registered in app.dart onGenerateRoute

enum _VendorSort {
  nameAsc('Name, A to Z'),
  nameDesc('Name, Z to A'),
  ratingHigh('Most stars first'),
  ratingLow('Fewest stars first'),
  leadShort('Quickest first'),
  leadLong('Slowest first');

  const _VendorSort(this.label);
  final String label;
}

enum _StatusFilter {
  all('All'),
  hidden('Hidden');

  const _StatusFilter(this.label);
  final String label;
}

String _starsOrMore(int stars) =>
    stars == 1 ? '1 star or more' : '$stars stars or more';

class VendorListScreen extends StatefulWidget {
  const VendorListScreen({super.key});

  @override
  State<VendorListScreen> createState() => _VendorListScreenState();
}

class _VendorListScreenState extends State<VendorListScreen> {
  String _searchQuery = '';
  _VendorSort _sort = _VendorSort.nameAsc;
  _StatusFilter _statusFilter = _StatusFilter.all;
  int _minRating = 0;
  final _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _statusFilter != _StatusFilter.all || _minRating > 0;

  List<VendorModel> _applyFiltersAndSort(List<VendorModel> vendors) {
    // A computer sorts with the headings of the table.
    final sort = Desk.of(context) ? _VendorSort.nameAsc : _sort;
    var result = vendors.where((v) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!v.name.toLowerCase().contains(q) &&
            !v.contactName.toLowerCase().contains(q) &&
            !v.email.toLowerCase().contains(q) &&
            !v.phone.contains(q)) {
          return false;
        }
      }
      // Whoever is hidden is there for those who look for them.
      if (_statusFilter == _StatusFilter.hidden) {
        if (v.isActive) return false;
      } else if (!v.isActive && _searchQuery.trim().isEmpty) {
        return false;
      }
      if (_minRating > 0 && v.rating < _minRating) return false;
      return true;
    }).toList();

    result.sort(
      (a, b) => switch (sort) {
        _VendorSort.nameAsc => a.name.toLowerCase().compareTo(
          b.name.toLowerCase(),
        ),
        _VendorSort.nameDesc => b.name.toLowerCase().compareTo(
          a.name.toLowerCase(),
        ),
        _VendorSort.ratingHigh => b.rating.compareTo(a.rating),
        _VendorSort.ratingLow => a.rating.compareTo(b.rating),
        _VendorSort.leadShort => a.leadTimeDays.compareTo(b.leadTimeDays),
        _VendorSort.leadLong => b.leadTimeDays.compareTo(a.leadTimeDays),
      },
    );

    return result;
  }

  void _showFilterSheet() {
    var tempStatus = _statusFilter;
    var tempRating = _minRating;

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
                        if (tempStatus != _StatusFilter.all || tempRating > 0)
                          TextButton(
                            onPressed: () {
                              setSheetState(() {
                                tempStatus = _StatusFilter.all;
                                tempRating = 0;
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
                    const SizedBox(height: 16),
                    Text(
                      tempRating == 0
                          ? 'With any number of stars'
                          : 'With ${_starsOrMore(tempRating)}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    Row(
                      children: [
                        for (var star = 1; star <= 5; star++)
                          IconButton(
                            tooltip: _starsOrMore(star),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setSheetState(() {
                                tempRating = tempRating == star ? 0 : star;
                              });
                            },
                            icon: Icon(
                              star <= tempRating
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 30,
                              color: star <= tempRating
                                  ? AppTheme.warning(ctx)
                                  : AppTheme.iconMute(context),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () {
                          setState(() {
                            _statusFilter = tempStatus;
                            _minRating = tempRating;
                          });
                          Navigator.pop(ctx);
                        },
                        child: const Text('Show suppliers'),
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
      permission: AppPermissions.viewVendors,
      featureName: 'Suppliers',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;

    final vendorProvider = context.watch<VendorProvider>();
    final vendors = vendorProvider.vendors;
    final filtered = _applyFiltersAndSort(vendors);
    final canAdd = user?.hasPermission(AppPermissions.addVendors) ?? false;
    final nothingYet =
        filtered.isEmpty && _searchQuery.isEmpty && !_hasActiveFilters;
    final side = Responsive.horizontalPadding(context);
    final desk = Desk.of(context);
    final search = TextField(
      decoration: InputDecoration(
        hintText: 'Search by name or phone',
        prefixIcon: const Icon(Icons.search_rounded),
        isDense: desk,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
      onChanged: (v) => setState(() => _searchQuery = v),
    );

    return AppScreenScaffold(
      icon: Icons.store_rounded,
      title: 'Suppliers (${vendors.where((v) => v.isActive).length})',
      // On a computer the headings sort, and the choices stand over the table.
      actions: desk
          ? null
          : [
              PopupMenuButton<_VendorSort>(
                icon: const Icon(Icons.swap_vert_rounded),
                tooltip: 'Sort',
                onSelected: (v) => setState(() => _sort = v),
                itemBuilder: (_) => [
                  _sortMenuItem(_VendorSort.nameAsc),
                  _sortMenuItem(_VendorSort.nameDesc),
                  const PopupMenuDivider(),
                  _sortMenuItem(_VendorSort.ratingHigh),
                  _sortMenuItem(_VendorSort.ratingLow),
                  const PopupMenuDivider(),
                  _sortMenuItem(_VendorSort.leadShort),
                  _sortMenuItem(_VendorSort.leadLong),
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
          if (vendorProvider.errorMessage != null)
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 0),
              child: ProviderErrorBanner(
                message: vendorProvider.errorMessage!,
                onDismiss: () => context.read<VendorProvider>().clearError(),
                onRetry: () => context.read<VendorProvider>().initialize(
                  companyId: context
                      .read<AuthProvider>()
                      .currentUser!
                      .companyId,
                ),
              ),
            ),
          if (desk) ...[
            if (vendorProvider.isLoading || !nothingYet) _tools(search),
          ] else
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, side, 8),
              child: search,
            ),
          if (!desk && (_hasActiveFilters || _sort != _VendorSort.nameAsc))
            _ActiveFilterChips(
              statusFilter: _statusFilter,
              minRating: _minRating,
              sort: _sort,
              onClearStatus: () =>
                  setState(() => _statusFilter = _StatusFilter.all),
              onClearRating: () => setState(() => _minRating = 0),
              onClearSort: () => setState(() => _sort = _VendorSort.nameAsc),
              onClearAll: () => setState(() {
                _statusFilter = _StatusFilter.all;
                _minRating = 0;
                _sort = _VendorSort.nameAsc;
              }),
            ),
          Expanded(
            child: vendorProvider.isLoading
                ? const ShimmerLoading(layout: ShimmerLayout.listTile)
                : filtered.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.local_shipping_rounded,
                    title: nothingYet ? 'No suppliers yet' : 'Nobody found',
                    subtitle: nothingYet
                        ? 'Add the people you buy from, and order from them here.'
                        : 'Try other words, or take off the filters.',
                    buttonText: nothingYet && canAdd ? 'Add Supplier' : null,
                    onButtonPressed: nothingYet && canAdd
                        ? () => context.pushAppRoute(AppRoutes.addVendor)
                        : null,
                  )
                : RefreshIndicator(
                    color: AppTheme.primary(context),
                    onRefresh: () async {
                      context.read<VendorProvider>().initialize(
                        companyId: context
                            .read<AuthProvider>()
                            .currentUser!
                            .companyId,
                      );
                    },
                    child: Records<VendorModel>(
                      controller: _scrollController,
                      records: filtered,
                      idOf: (vendor) => vendor.id,
                      onOpen: (vendor) => _open(context, vendor),
                      columns: desk ? _columns(context) : const [],
                      card: (_, vendor) => _VendorCard(vendor: vendor),
                    ),
                  ),
          ),
        ],
      ),
      toTop: _scrollController,
      floatingActionButton: canAdd && (vendorProvider.isLoading || !nothingYet)
          ? FloatingActionButton.extended(
              onPressed: () => context.pushAppRoute(AppRoutes.addVendor),
              tooltip: 'Add Supplier',
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Supplier'),
            )
          : null,
    );
  }

  static void _open(BuildContext context, VendorModel vendor) => openRecord(
    context,
    AppRoutes.vendorDetail,
    arguments: vendor,
    id: vendor.id,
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
    ],
    end: PopupMenuButton<int>(
      tooltip: 'How good they are',
      onSelected: (stars) => setState(() => _minRating = stars),
      itemBuilder: (_) => [
        for (var stars = 0; stars <= 5; stars++)
          CheckedPopupMenuItem(
            value: stars,
            checked: stars == _minRating,
            child: Text(_starsLabel(stars)),
          ),
      ],
      child: MenuChoice(_starsLabel(_minRating)),
    ),
  );

  static String _starsLabel(int stars) =>
      stars == 0 ? 'Any number of stars' : _starsOrMore(stars);

  List<RecordColumn<VendorModel>> _columns(BuildContext context) {
    // What is owed to each, and when they last sent something with a bill.
    final last = <String, DateTime>{};
    final bills =
        context.watch<BillingSettingsProvider>().billingEnabled &&
        FeatureVisibility.watch(context).allowsId('invoices') &&
        KhataRights.of(context).seeSide(KhataSide.supplier);
    final khatas = oweBook(context, side: KhataSide.supplier);
    if (bills) {
      for (final bill in context.watch<BillingProvider>().invoices) {
        if (!bill.isPurchase || bill.isDraft || bill.isCancelled) continue;
        final id = bill.vendorId;
        final before = last[id];
        if (before == null || bill.invoiceDate.isAfter(before)) {
          last[id] = bill.invoiceDate;
        }
      }
    }
    // Of their goods, how many are at their limit.
    final low = <String, int>{};
    for (final p in context.watch<ProductProvider>().analyticsProducts) {
      if (p.preferredVendorId.isEmpty || !p.needsReorder) continue;
      low[p.preferredVendorId] = (low[p.preferredVendorId] ?? 0) + 1;
    }
    final symbol = Money.symbolOf(context);
    return [
      RecordColumn(
        'Supplier',
        flex: 3,
        by: (v) => v.name.trim().toLowerCase(),
        cell: (context, v) => NameCell(
          v.name.trim().isEmpty ? 'No name' : v.name,
          picture: LetterBlock(v.name, size: 36),
          line: [
            if (!v.isActive) 'Hidden',
            if (!Records.roomFor(context, 1000)) v.contactName,
            if (!Records.roomFor(context, 720)) v.phone,
          ].where((s) => s.trim().isNotEmpty).join(', '),
        ),
      ),
      RecordColumn(
        'Talk to',
        from: 1000,
        by: (v) => v.contactName.isEmpty ? null : v.contactName.toLowerCase(),
        cell: (_, v) => TextCell(v.contactName),
      ),
      RecordColumn(
        'Phone',
        width: 112,
        from: 720,
        by: (v) => v.phone.isEmpty ? null : v.phone,
        cell: (_, v) => TextCell(v.phone),
      ),
      RecordColumn(
        'Address',
        flex: 3,
        from: 1400,
        by: (v) => v.address.trim().isEmpty ? null : v.address.toLowerCase(),
        cell: (_, v) => TextCell(v.address.replaceAll('\n', ', ')),
      ),
      RecordColumn(
        'Stars',
        width: 84,
        from: 860,
        by: (v) => v.rating <= 0 ? null : -v.rating,
        cell: (_, v) => v.rating.round() <= 0
            ? const TextCell('')
            : SupplierStars(v.rating.round(), size: 15),
      ),
      RecordColumn(
        'Comes in',
        width: 74,
        from: 600,
        by: (v) => v.leadTimeDays <= 0 ? null : v.leadTimeDays,
        cell: (_, v) => TextCell(switch (v.leadTimeDays) {
          <= 0 => '',
          1 => '1 day',
          final days => '$days days',
        }),
      ),
      if (bills)
        RecordColumn(
          'Last bill',
          width: 96,
          from: 1100,
          by: (v) => last[v.id],
          cell: (_, v) => TextCell(switch (last[v.id]) {
            null => '',
            final day => AppDates.day.format(day),
          }),
        ),
      if (low.isNotEmpty)
        RecordColumn(
          'Running low',
          width: 86,
          end: true,
          by: (v) => low[v.id] ?? 0,
          cell: (context, v) => FigureCell(
            low[v.id] == null ? null : '${low[v.id]}',
            color: AppTheme.warning(context),
          ),
        ),
      if (bills)
        RecordColumn(
          'You owe',
          width: 108,
          end: true,
          by: (v) => khatas.of(v.id),
          cell: (context, v) => FigureCell(
            khatas.of(v.id) >= 0.005
                ? Money.short(symbol, khatas.of(v.id))
                : null,
            color: AppTheme.danger(context),
          ),
        ),
    ];
  }

  PopupMenuEntry<_VendorSort> _sortMenuItem(_VendorSort sort) => PopupMenuItem(
    value: sort,
    child: Row(
      children: [
        Expanded(child: Text(sort.label)),
        if (_sort == sort) ...[
          const SizedBox(width: 12),
          Icon(Icons.check_rounded, size: 18, color: AppTheme.primary(context)),
        ],
      ],
    ),
  );
}

class _ActiveFilterChips extends StatelessWidget {
  final _StatusFilter statusFilter;
  final int minRating;
  final _VendorSort sort;
  final VoidCallback onClearStatus;
  final VoidCallback onClearRating;
  final VoidCallback onClearSort;
  final VoidCallback onClearAll;

  const _ActiveFilterChips({
    required this.statusFilter,
    required this.minRating,
    required this.sort,
    required this.onClearStatus,
    required this.onClearRating,
    required this.onClearSort,
    required this.onClearAll,
  });

  @override
  Widget build(BuildContext context) {
    final chips = [
      if (statusFilter != _StatusFilter.all)
        (statusFilter.label, onClearStatus),
      if (minRating > 0) (_starsOrMore(minRating), onClearRating),
      if (sort != _VendorSort.nameAsc) (sort.label, onClearSort),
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

class _VendorCard extends StatelessWidget {
  final VendorModel vendor;
  const _VendorCard({required this.vendor});

  @override
  Widget build(BuildContext context) {
    final days = vendor.leadTimeDays;
    final stars = vendor.rating.round();
    return RecordCard(
      leading: LetterBlock(vendor.name),
      title: vendor.name,
      subtitle: vendor.contactName,
      badges: [
        if (stars > 0 || days > 0)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (stars > 0) ...[
                SupplierStars(stars, size: 15),
                const SizedBox(width: 8),
              ],
              if (days > 0)
                Flexible(
                  child: Text(
                    days == 1 ? 'Comes in 1 day' : 'Comes in $days days',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
            ],
          ),
        if (!vendor.isActive)
          StatusBadge('Hidden', color: AppTheme.textMute(context)),
      ],
      onTap: () {
        HapticFeedback.lightImpact();
        _VendorListScreenState._open(context, vendor);
      },
    );
  }
}

/// How good a supplier is, from one star to five.
class SupplierStars extends StatelessWidget {
  const SupplierStars(this.stars, {super.key, required this.size});

  final int stars;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$stars of 5 stars',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          Icon(
            i <= stars ? Icons.star_rounded : Icons.star_outline_rounded,
            size: size,
            color: i <= stars
                ? AppTheme.warning(context)
                : AppTheme.iconMute(context),
          ),
      ],
    ),
  );
}
