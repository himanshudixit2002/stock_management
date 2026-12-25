import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/purchase_order_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/stock_calculations.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/show_sheet.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../config/app_navigation.dart';
import '../../utils/currency.dart';
import 'stock_forecast_screen.dart' show StockLasts;
import 'widgets/panel_table.dart';

class _ReorderItem {
  final ProductModel product;
  final double avgDailyUsage;
  final int daysUntilStockout;
  final int suggestedQty;
  bool selected = false;

  _ReorderItem({
    required this.product,
    required this.avgDailyUsage,
    required this.daysUntilStockout,
    required this.suggestedQty,
  });
}

class ReorderSuggestionsScreen extends StatefulWidget {
  const ReorderSuggestionsScreen({super.key});

  @override
  State<ReorderSuggestionsScreen> createState() =>
      _ReorderSuggestionsScreenState();
}

class _ReorderSuggestionsScreenState extends State<ReorderSuggestionsScreen> {
  /// Wider than this, the number to buy is too far from the name to read across.
  static const double _width = 860;

  String? _categoryFilter;
  bool _creatingPO = false;

  /// On a computer: only what comes from this supplier, since an order goes to
  /// one of them. Empty for goods nobody has a supplier for.
  String? _supplierFilter;
  final Set<String> _selectedIds = {};
  final Map<String, int> _editedQty = {};

  /// The fields for how many, by product, so that Enter finds the next one.
  final Map<String, FocusNode> _fields = {};

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ProductProvider>().loadAnalytics();
    });
  }

  List<_ReorderItem> _compute(
    List<ProductModel> products,
    List<StockTransactionModel> transactions,
    List<VendorModel> vendors,
  ) {
    final now = DateTime.now();
    // The oldest movement on record, so a workspace younger than the window
    // gets its burn divided by the days it has actually existed rather than a
    // flat 30 — which used to understate a new workspace's demand tenfold.
    DateTime? firstAt;
    for (final t in transactions) {
      if (firstAt == null || t.date.isBefore(firstAt)) firstAt = t.date;
    }

    final leadTimeByVendor = {
      for (final v in vendors)
        if (v.leadTimeDays > 0) v.id: v.leadTimeDays,
    };

    final items = <_ReorderItem>[];
    for (final p in products) {
      if (!p.needsReorder) continue;

      // One shared definition, so this screen, the forecast, the reports and
      // the AI dashboard finally agree about the same product.
      final avgDaily = StockCalculations.dailyBurnRate(
        transactions,
        p.id,
        now: now,
        firstTransactionAt: firstAt,
      );
      final supply = StockCalculations.daysOfSupply(p, avgDaily);
      final daysLeft = supply.isFinite ? supply.floor() : 999;

      items.add(
        _ReorderItem(
          product: p,
          avgDailyUsage: avgDaily,
          daysUntilStockout: daysLeft,
          suggestedQty: StockCalculations.suggestedReorderQuantity(
            p,
            avgDaily,
            // The supplier's own figure, which the user already entered on the
            // vendor. Ignoring it was how a 21-day lead time got an order sized
            // for three days of cover.
            leadTimeDays: leadTimeByVendor[p.preferredVendorId] ?? 7,
          ),
        ),
      );
    }

    items.sort((a, b) => a.daysUntilStockout.compareTo(b.daysUntilStockout));
    return items;
  }

  int _getQty(_ReorderItem item) =>
      _editedQty[item.product.id] ?? item.suggestedQty;

  Future<void> _showEditQtyDialog(_ReorderItem item) async {
    final result = await showDialog<int>(
      context: context,
      builder: (_) => _EditReorderQtyDialog(
        product: item.product,
        initialQty: _getQty(item),
        suggestedQty: item.suggestedQty,
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (result <= 0) {
        _editedQty.remove(item.product.id);
      } else {
        _editedQty[item.product.id] = result;
      }
    });
  }

  Future<void> _createPO(List<_ReorderItem> selected) async {
    final vendors = context.read<VendorProvider>().activeVendors;

    if (vendors.isEmpty) {
      showInfoSnackBar(context, 'Add at least one supplier in Settings first.');
      return;
    }

    final vendorResult = await showSheet<Map<String, String>>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VendorPickerSheet(vendors: vendors),
    );
    if (vendorResult == null || !mounted) return;

    final symbol = Money.symbolOf(context, listen: false);
    final totalAmount = selected.fold<double>(
      0,
      (sum, i) => sum + _getQty(i) * i.product.costPrice,
    );

    final confirmed = await showSheet<bool>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ConfirmOrderSheet(
        vendorName: vendorResult['name']!,
        symbol: symbol,
        total: totalAmount,
        items: [
          for (final i in selected) (product: i.product, qty: _getQty(i)),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _creatingPO = true);

    final user = context.read<AuthProvider>().currentUser;
    final now = DateTime.now();
    final poItems = selected
        .map(
          (item) => POItem(
            productId: item.product.id,
            productName: item.product.name,
            quantity: _getQty(item),
            receivedQuantity: 0,
            unitPrice: item.product.costPrice,
          ),
        )
        .toList();

    final order = PurchaseOrderModel(
      id: '',
      vendorId: vendorResult['id']!,
      vendorName: vendorResult['name']!,
      status: POStatus.draft,
      items: poItems,
      totalAmount: totalAmount,
      expectedDate: now.add(const Duration(days: 7)),
      notes: 'Made from what you should buy again',
      createdBy: user?.uid ?? '',
      createdByName: user?.name ?? '',
      createdAt: now,
      updatedAt: now,
    );

    final poId = await context.read<PurchaseOrderProvider>().addOrder(order);

    if (!mounted) return;
    setState(() {
      _creatingPO = false;
      if (poId != null) {
        _selectedIds.clear();
        _editedQty.clear();
      }
    });

    if (poId != null) {
      showSuccessOverlay(
        context,
        message:
            'Order saved with ${selected.length == 1 ? '1 item' : '${selected.length} items'}',
        popAfter: false,
      );
      await Future.delayed(const Duration(milliseconds: 600));
      if (mounted) {
        context.pushAppRoute(AppRoutes.purchaseOrderDetail, extra: poId);
      }
    } else {
      showErrorSnackBar(
        context,
        context.read<PurchaseOrderProvider>().errorMessage ??
            'Could not make the order',
      );
    }
  }

  /// A number was typed in the table. Whoever types how many wants them, so the
  /// line is ticked as well. Null goes back to what we suggest.
  void _typed(_ReorderItem item, int? quantity) => setState(() {
    final id = item.product.id;
    if (quantity == null) {
      _editedQty.remove(id);
    } else {
      _editedQty[id] = quantity;
      _selectedIds.add(id);
    }
  });

  /// To the field below, whatever the table is sorted by.
  void _nextField(String id) {
    final from = _fields[id]!;
    FocusNode? next;
    for (final field in _fields.values) {
      if (field.context == null || field.rect.top <= from.rect.top) continue;
      if (next == null || field.rect.top < next.rect.top) next = field;
    }
    if (next == null) {
      from.unfocus();
    } else {
      next.requestFocus();
    }
  }

  void _toggle(_ReorderItem item) => setState(() {
    final id = item.product.id;
    if (!_selectedIds.remove(id)) _selectedIds.add(id);
  });

  void _chooseSupplier(String? name) => setState(() => _supplierFilter = name);

  @override
  Widget build(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final products = productProvider.analyticsProducts;
    final isLoading = productProvider.isLoadingAnalytics;
    final transactions = context.watch<StockProvider>().allTransactions;
    final vendors = context.watch<VendorProvider>().vendors;
    final items = _compute(products, transactions, vendors);
    final desk = Desk.of(context);
    final supplierNames = {for (final v in vendors) v.id: v.name};
    // By its name now, and by the one kept with the product when it is gone.
    String supplierOf(_ReorderItem item) =>
        supplierNames[item.product.preferredVendorId] ??
        item.product.preferredVendorName;
    final suppliers = {for (final item in items) supplierOf(item)}.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final supplier = desk && suppliers.contains(_supplierFilter)
        ? _supplierFilter
        : null;

    final filtered = _categoryFilter == null && supplier == null
        ? items
        : items
              .where(
                (i) =>
                    (_categoryFilter == null ||
                        i.product.categoryName == _categoryFilter) &&
                    (supplier == null || supplierOf(i) == supplier),
              )
              .toList();

    final categories = <String>{};
    for (final item in items) {
      if (item.product.categoryName.isNotEmpty) {
        categories.add(item.product.categoryName);
      }
    }
    final sortedCategories = categories.toList()..sort();

    for (final item in items) {
      item.selected = _selectedIds.contains(item.product.id);
    }

    final visibleSelected = filtered.where((i) => i.selected).toList();
    final visibleSelectedCount = visibleSelected.length;
    final allVisibleSelected =
        filtered.isNotEmpty && filtered.every((i) => i.selected);
    final side = desk
        ? Responsive.horizontalPadding(context)
        : math.max(
            Responsive.horizontalPadding(context),
            (MediaQuery.sizeOf(context).width - _width) / 2,
          );
    final order = _creatingPO
        ? 'Making the order...'
        : visibleSelectedCount == 1
        ? 'Order 1 item'
        : 'Order $visibleSelectedCount items';
    final orderNow = _creatingPO ? null : () => _createPO(visibleSelected);

    return Container(
      decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
      child: PageScaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const AppBarTitleRow(
            icon: Icons.shopping_cart_checkout_rounded,
            color: AppTheme.warningColor,
            title: 'Buy again',
          ),
        ),
        // On a computer at the top, where it stays in view.
        floatingActionButton: desk && visibleSelectedCount > 0
            ? ShimmerButton(
                label: order,
                fullWidth: false,
                height: 42,
                onPressed: orderNow,
              )
            : null,
        bottomNavigationBar: !desk && visibleSelectedCount > 0
            ? SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 16),
                  child: ShimmerButton(label: order, onPressed: orderNow),
                ),
              )
            : null,
        body: DeskBody(
          child: _buildBody(
            side: side,
            isLoading: isLoading,
            items: items,
            filtered: filtered,
            sortedCategories: sortedCategories,
            allVisibleSelected: allVisibleSelected,
            chosen: visibleSelected,
            suppliers: suppliers,
            supplier: supplier,
            supplierOf: supplierOf,
          ),
        ),
      ),
    );
  }

  Widget _buildBody({
    required double side,
    required bool isLoading,
    required List<_ReorderItem> items,
    required List<_ReorderItem> filtered,
    required List<String> sortedCategories,
    required bool allVisibleSelected,
    required List<_ReorderItem> chosen,
    required List<String> suppliers,
    required String? supplier,
    required String Function(_ReorderItem) supplierOf,
  }) {
    if (isLoading && items.isEmpty) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: side - 16),
        child: const ShimmerLoading(layout: ShimmerLayout.card),
      );
    }

    final desk = Desk.of(context);
    final symbol = Money.symbolOf(context);
    final sum = chosen.fold(
      0.0,
      (sum, i) => sum + _getQty(i) * i.product.costPrice,
    );
    final chips = [
      FilterChip(
        label: const Text('All'),
        selected: _categoryFilter == null,
        onSelected: (_) => setState(() => _categoryFilter = null),
      ),
      for (final cat in sortedCategories)
        FilterChip(
          label: Text(cat),
          selected: _categoryFilter == cat,
          onSelected: (_) => setState(() => _categoryFilter = cat),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (desk) ...[
          if (items.isNotEmpty)
            ListTools(
              chips: sortedCategories.isEmpty ? const [] : chips,
              end: suppliers.length < 2
                  ? null
                  : _supplierChoice(suppliers, supplier),
            ),
        ] else if (sortedCategories.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
            child: Row(spacing: 8, children: chips),
          ),
        if (filtered.isNotEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        filtered.length == 1
                            ? '1 item to buy'
                            : '${filtered.length} items to buy',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        desk
                            ? 'Going by what was sold in the last 30 days. '
                                  'Tick what you want to order.'
                            : 'Going by what was sold in the last 30 days.',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (desk && chosen.isNotEmpty) ...[
                  Text(
                    sum > 0
                        ? '${chosen.length} chosen, '
                              '${Money.withSymbol(symbol, sum, decimals: 0)}'
                        : '${chosen.length} chosen',
                    style: AppTheme.display(
                      16,
                      weight: FontWeight.w700,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () => setState(() {
                    final ids = filtered.map((i) => i.product.id);
                    if (allVisibleSelected) {
                      _selectedIds.removeAll(ids);
                    } else {
                      _selectedIds.addAll(ids);
                    }
                  }),
                  child: Text(
                    allVisibleSelected ? 'Select none' : 'Select all',
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: filtered.isEmpty
              ? const EmptyStateWidget(
                  icon: Icons.shopping_basket_rounded,
                  title: 'Nothing to buy now',
                  subtitle: 'Everything is above its low stock limit.',
                )
              : desk
              ? Records<_ReorderItem>(
                  top: 0,
                  records: filtered,
                  idOf: (item) => item.product.id,
                  onOpen: _toggle,
                  columns: _columns(symbol, supplierOf),
                  card: (_, item) => _ReorderCard(
                    item: item,
                    quantity: _getQty(item),
                    changed: _editedQty.containsKey(item.product.id),
                    onToggle: () => _toggle(item),
                    onQuantity: () => _showEditQtyDialog(item),
                  ),
                )
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 24),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final item = filtered[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AnimatedListItem(
                        index: index,
                        child: _ReorderCard(
                          item: item,
                          quantity: _getQty(item),
                          changed: _editedQty.containsKey(item.product.id),
                          onToggle: () => _toggle(item),
                          onQuantity: () => _showEditQtyDialog(item),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

extension on _ReorderSuggestionsScreenState {
  Widget _supplierChoice(List<String> suppliers, String? chosen) {
    String label(String? name) => name == null
        ? 'All suppliers'
        : name.isEmpty
        ? 'No supplier yet'
        : name;
    return PopupMenuButton<(String?,)>(
      tooltip: 'Which supplier',
      onSelected: (choice) => _chooseSupplier(choice.$1),
      itemBuilder: (_) => [
        for (final name in <String?>[null, ...suppliers])
          CheckedPopupMenuItem(
            value: (name,),
            checked: name == chosen,
            child: Text(label(name)),
          ),
      ],
      child: MenuChoice(label(chosen)),
    );
  }

  /// To go down the list with the keys: a number, Enter, the next one.
  List<RecordColumn<_ReorderItem>> _columns(
    String symbol,
    String Function(_ReorderItem) supplierOf,
  ) => [
    RecordColumn(
      '',
      width: 30,
      cell: (_, item) => Checkbox(
        value: item.selected,
        onChanged: (_) => _toggle(item),
        semanticLabel: item.product.name,
      ),
    ),
    RecordColumn(
      'Product',
      flex: 3,
      by: (item) => item.product.name.toLowerCase(),
      cell: (context, item) => NameCell(
        item.product.name,
        picture: ProductAvatar.of(item.product, size: 36),
        line: [
          if (!Records.roomFor(context, 760) && item.avgDailyUsage > 0)
            StockLasts(item.product, item.avgDailyUsage, null).speed,
          if (!Records.roomFor(context, 900)) supplierOf(item),
        ].where((w) => w.isNotEmpty).join(', '),
      ),
    ),
    RecordColumn(
      'Supplier',
      from: 900,
      by: (item) =>
          supplierOf(item).isEmpty ? null : supplierOf(item).toLowerCase(),
      cell: (_, item) => TextCell(supplierOf(item)),
    ),
    RecordColumn(
      'Lasts',
      width: 122,
      by: (item) => item.product.availableQuantity <= 0
          ? -1
          : item.avgDailyUsage <= 0
          ? null
          : item.daysUntilStockout,
      cell: (context, item) => _stateOf(context, item),
    ),
    RecordColumn(
      'Sells',
      width: 118,
      from: 760,
      by: (item) => -item.avgDailyUsage,
      cell: (_, item) => TextCell(
        item.avgDailyUsage <= 0
            ? ''
            : StockLasts(item.product, item.avgDailyUsage, null).speed,
      ),
    ),
    RecordColumn(
      'Left',
      width: 60,
      end: true,
      by: (item) => item.product.availableQuantity,
      cell: (_, item) =>
          FigureCell('${math.max(0, item.product.availableQuantity)}'),
    ),
    RecordColumn(
      'Limit',
      width: 54,
      end: true,
      from: 640,
      by: (item) => item.product.lowStockThreshold,
      cell: (_, item) =>
          FigureCell('${item.product.lowStockThreshold}', strong: false),
    ),
    RecordColumn(
      'Price each',
      width: 90,
      end: true,
      from: 1300,
      by: (item) => item.product.costPrice,
      cell: (_, item) => FigureCell(
        item.product.costPrice > 0
            ? Money.short(symbol, item.product.costPrice)
            : null,
        strong: false,
      ),
    ),
    RecordColumn(
      'To buy',
      width: 146,
      end: true,
      by: _getQty,
      cell: (_, item) {
        final id = item.product.id;
        return _BuyField(
          name: item.product.name,
          unit: item.product.baseUnit,
          quantity: _getQty(item),
          suggested: _editedQty.containsKey(id) ? item.suggestedQty : null,
          focusNode: _fields[id] ??= FocusNode(debugLabel: 'to buy'),
          onTyped: (quantity) => _typed(item, quantity),
          onDone: () => _nextField(id),
        );
      },
    ),
    RecordColumn(
      'Comes to',
      width: 100,
      end: true,
      from: 1200,
      by: (item) => _getQty(item) * item.product.costPrice,
      cell: (_, item) => FigureCell(
        item.product.costPrice > 0
            ? Money.withSymbol(
                symbol,
                _getQty(item) * item.product.costPrice,
                decimals: 0,
              )
            : null,
      ),
    ),
  ];
}

/// How many to order, typed right in the table.
class _BuyField extends StatefulWidget {
  const _BuyField({
    required this.name,
    required this.unit,
    required this.quantity,
    required this.suggested,
    required this.focusNode,
    required this.onTyped,
    required this.onDone,
  });

  final String name;
  final String unit;
  final int quantity;

  /// What we would order, while there is another number in the field.
  final int? suggested;
  final FocusNode focusNode;

  /// Null takes the suggested number again.
  final ValueChanged<int?> onTyped;
  final VoidCallback onDone;

  @override
  State<_BuyField> createState() => _BuyFieldState();
}

class _BuyFieldState extends State<_BuyField> {
  late final _number = TextEditingController(text: '${widget.quantity}');

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_settle);
  }

  @override
  void didUpdateWidget(_BuyField old) {
    super.didUpdateWidget(old);
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_settle);
      widget.focusNode.addListener(_settle);
    }
    _settle();
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_settle);
    _number.dispose();
    super.dispose();
  }

  /// An empty field, once it is left, shows what is ordered in fact.
  void _settle() {
    if (!mounted || widget.focusNode.hasFocus) return;
    if (_number.text != '${widget.quantity}') {
      _number.text = '${widget.quantity}';
    }
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      if (widget.suggested case final suggested?)
        ExcludeFocus(
          child: IconButton(
            tooltip: 'Use $suggested',
            visualDensity: VisualDensity.compact,
            onPressed: () {
              widget.onTyped(null);
              _number.text = '$suggested';
            },
            icon: const Icon(Icons.undo_rounded, size: 18),
          ),
        ),
      SizedBox(
        width: 100 * MediaQuery.textScalerOf(context).scale(1),
        child: GoodsField(
          controller: _number,
          focusNode: widget.focusNode,
          label: 'To buy, ${widget.name}',
          unit: widget.unit,
          onChanged: (text) {
            final number = int.tryParse(text) ?? 0;
            widget.onTyped(number > 0 ? number : null);
          },
          onDone: widget.onDone,
        ),
      ),
    ],
  );
}

/// The same colours as on "How long stock will last".
StatusBadge _stateOf(BuildContext context, _ReorderItem item) {
  final days = item.daysUntilStockout;
  if (item.product.availableQuantity <= 0) {
    return StatusBadge('Finished', color: AppTheme.danger(context));
  }
  if (item.avgDailyUsage <= 0) {
    return StatusBadge('Not selling now', color: AppTheme.textSec(context));
  }
  return StatusBadge(
    days == 0
        ? 'Finishes today'
        : days == 1
        ? 'Lasts 1 day'
        : 'Lasts $days days',
    color: days <= 7
        ? AppTheme.danger(context)
        : days <= 30
        ? AppTheme.warning(context)
        : AppTheme.success(context),
  );
}

/// One product to buy: how long what is there will last, and how many to order.
class _ReorderCard extends StatelessWidget {
  const _ReorderCard({
    required this.item,
    required this.quantity,
    required this.changed,
    required this.onToggle,
    required this.onQuantity,
  });

  final _ReorderItem item;
  final int quantity;

  /// The number is the user's own, not the suggested one.
  final bool changed;
  final VoidCallback onToggle;
  final VoidCallback onQuantity;

  /// What is left, the limit that put it on this list, and how fast it goes.
  String get _why {
    final p = item.product;
    final left = p.availableQuantity;
    final limit = p.lowStockThreshold;
    final speed = StockLasts(p, item.avgDailyUsage, null).speed;
    return [
      if (left > 0)
        limit > 0 ? '$left left, limit $limit.' : '$left left.'
      else if (limit > 0)
        'Your limit is $limit.',
      if (item.avgDailyUsage > 0) 'Sells ${speed.toLowerCase()}.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final howMany = _HowMany(
      quantity: quantity,
      changed: changed,
      onTap: onQuantity,
    );
    // On a small phone, or with big letters, the name would be left with a
    // word's width. Then the number stands under it.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;
    return RecordCard(
      leading: ProductAvatar.of(item.product),
      title: item.product.name,
      subtitle: _why,
      badges: [_stateOf(context, item), if (under) howMany],
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!under) ...[const SizedBox(width: 10), howMany],
          Checkbox(
            value: item.selected,
            onChanged: (_) => onToggle(),
            semanticLabel: item.product.name,
          ),
        ],
      ),
      onTap: onToggle,
    );
  }
}

/// How many to order, in a box like a field, because it can be changed.
class _HowMany extends StatelessWidget {
  const _HowMany({
    required this.quantity,
    required this.changed,
    required this.onTap,
  });

  final int quantity;
  final bool changed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: changed
        ? AppTheme.primaryTint(context)
        : AppTheme.inputFill(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(
        color: changed
            ? AppTheme.primary(context)
            : AppTheme.inputBorder(context),
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minWidth: 64, minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$quantity',
              style: AppTheme.display(
                18,
                weight: FontWeight.w700,
                color: AppTheme.textPri(context),
              ),
            ),
            Text(
              'to buy',
              style: TextStyle(
                fontSize: 12,
                height: 1.25,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What is about to be ordered, from whom, and what it comes to.
class _ConfirmOrderSheet extends StatelessWidget {
  const _ConfirmOrderSheet({
    required this.vendorName,
    required this.symbol,
    required this.total,
    required this.items,
  });

  final String vendorName;
  final String symbol;
  final double total;
  final List<({ProductModel product, int qty})> items;

  @override
  Widget build(BuildContext context) {
    final small = TextStyle(
      fontSize: 12.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return SlideUpSheet(
      title: 'Is this right?',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(
              children: [
                LetterBlock(vendorName),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        vendorName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        items.length == 1 ? '1 item' : '${items.length} items',
                        style: small,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Not a share of the row: the name gets what is over, and the
                // sum stands at the edge, above the figures of the items.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * .4,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      Money.withSymbol(symbol, total),
                      style: AppTheme.display(
                        20,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: AppTheme.dividerC(context)),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.4,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final (:product, :qty) = items[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        ProductAvatar.of(product, size: 38),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                product.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.25,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPri(context),
                                ),
                              ),
                              Text(
                                product.costPrice > 0
                                    ? '${Money.withSymbol(symbol, product.costPrice)} each'
                                    : 'No buying price yet',
                                style: small,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          '$qty',
                          style: AppTheme.display(
                            16,
                            weight: FontWeight.w700,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          Divider(height: 1, color: AppTheme.dividerC(context)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'It is saved as a draft. You can change it before you send it.',
                  style: small,
                ),
                const SizedBox(height: 12),
                ShimmerButton(
                  label: 'Make the order',
                  onPressed: () => Navigator.pop(context, true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _VendorPickerSheet extends StatelessWidget {
  const _VendorPickerSheet({required this.vendors});

  final List<VendorModel> vendors;

  @override
  Widget build(BuildContext context) => SlideUpSheet(
    title: 'Buy from which supplier?',
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      // The ripple of a row lands on the nearest Material, which without this
      // one is behind the sheet's own colour.
      child: Material(
        type: MaterialType.transparency,
        child: ListView.builder(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
          itemCount: vendors.length,
          itemBuilder: (context, index) {
            final v = vendors[index];
            return ListTile(
              leading: LetterBlock(v.name, size: 42),
              title: Text(v.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: v.contactName.isNotEmpty ? Text(v.contactName) : null,
              onTap: () => Navigator.pop<Map<String, String>>(
                context,
                <String, String>{'id': v.id, 'name': v.name},
              ),
            );
          },
        ),
      ),
    ),
  );
}

class _EditReorderQtyDialog extends StatefulWidget {
  final ProductModel product;
  final int initialQty;
  final int suggestedQty;

  const _EditReorderQtyDialog({
    required this.product,
    required this.initialQty,
    required this.suggestedQty,
  });

  @override
  State<_EditReorderQtyDialog> createState() => _EditReorderQtyDialogState();
}

class _EditReorderQtyDialogState extends State<_EditReorderQtyDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQty.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final val = int.tryParse(_controller.text.trim());
    Navigator.pop(context, (val != null && val > 0) ? val : null);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      title: const Text('How many to buy?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ProductAvatar.of(widget.product),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 100),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: AppTheme.display(
              22,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
            decoration: InputDecoration(
              labelText: 'Quantity',
              suffixText: widget.product.baseUnit,
              helperText: 'We suggest ${widget.suggestedQty}',
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, 0),
          child: Text('Use ${widget.suggestedQty}'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
