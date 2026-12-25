// ignore_for_file: use_build_context_synchronously
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../models/vendor_model.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/metric_card.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/show_sheet.dart';
import '../../models/stock_transaction_model.dart';
import '../../models/product_model.dart';
import '../../providers/vendor_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../models/invoice_model.dart';
import '../../utils/responsive.dart';
import '../../utils/dialogs.dart';
import '../../config/app_navigation.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../inventory/widgets/panel_table.dart';
import 'vendor_list_screen.dart' show SupplierStars;

// Vendor routes registered in app.dart onGenerateRoute

class VendorDetailScreen extends StatefulWidget {
  final VendorModel vendor;
  const VendorDetailScreen({super.key, required this.vendor});

  @override
  State<VendorDetailScreen> createState() => _VendorDetailScreenState();
}

class _VendorDetailScreenState extends State<VendorDetailScreen> {
  bool _isProcessing = false;

  // Held here, so that a rebuild does not ask for it again and show it loading.
  late final Stream<List<StockTransactionModel>> _history = context
      .read<VendorProvider>()
      .getVendorTransactions(widget.vendor.id);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<ProductProvider>().loadAnalytics();
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final vendorProvider = context.watch<VendorProvider>();
    final productProvider = context.watch<ProductProvider>();
    final stockProvider = context.watch<StockProvider>();
    final billingOn = context.watch<BillingSettingsProvider>().billingEnabled;

    final vendor =
        vendorProvider.getVendorById(widget.vendor.id) ?? widget.vendor;
    final allProducts = productProvider.analyticsProducts;
    final isLoadingProducts = productProvider.isLoadingAnalytics;
    final allTransactions = stockProvider.allTransactions;

    final scorecard = vendorProvider.vendorScorecard(
      vendor.id,
      allTransactions,
    );
    final linkedProducts = allProducts
        .where((p) => p.preferredVendorId == vendor.id)
        .toList();
    final side = Responsive.horizontalPadding(context);

    final twoHalves = FormSides.fitsIn(context);

    return PageScaffold(
      maxWidth: FormSides.widest,
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const Text('Supplier'),
        actions: [
          if (user?.hasPermission(AppPermissions.editVendors) ?? false)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.editVendor, extra: vendor),
            ),
          if (user?.hasPermission(AppPermissions.deleteVendors) ?? false)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => _confirmDelete(context, vendor),
                  child: Row(
                    children: [
                      Icon(
                        Icons.delete_rounded,
                        size: 20,
                        color: AppTheme.danger(context),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'Delete supplier',
                        style: TextStyle(color: AppTheme.danger(context)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: twoHalves
                ? FormSides.widest
                : Responsive.contentMaxWidth(context),
          ),
          child: isLoadingProducts && allProducts.isEmpty
              ? const ShimmerLoading(layout: ShimmerLayout.detail)
              : twoHalves
              ? _buildHalves(
                  vendor,
                  allProducts: allProducts,
                  linkedProducts: linkedProducts,
                  scorecard: scorecard,
                  billingOn: billingOn,
                )
              : ListView(
                  padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                  children: [
                    _buildCards(
                      vendor,
                      allProducts: allProducts,
                      linkedProducts: linkedProducts,
                      scorecard: scorecard,
                      billingOn: billingOn,
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildCards(
    VendorModel vendor, {
    required List<ProductModel> allProducts,
    required List<ProductModel> linkedProducts,
    required Map<String, dynamic> scorecard,
    required bool billingOn,
  }) {
    final about = _stack([
      ScaleFadeIn(child: _buildInfoCard(vendor)),
      _buildTotals(vendor, scorecard, billingOn: billingOn),
    ]);
    final products = _stack([
      _buildPurchaseOrderSection(vendor, allProducts),
      _buildLinkedProductsSection(linkedProducts, allProducts, vendor),
    ]);
    final past = [
      if (billingOn) _buildBillingSection(vendor),
      _buildRecentTransactionsSection(scorecard['totalTransactions'] as int),
    ];
    if (!Responsive.isDesktop(context)) {
      return _stack([about, products, ...past]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 16,
      children: [
        Expanded(child: _stack([about, ...past])),
        Expanded(child: products),
      ],
    );
  }

  /// On a computer: what to order from them, their bills and their goods as
  /// tables, and beside them who they are, what they get and the buttons.
  Widget _buildHalves(
    VendorModel vendor, {
    required List<ProductModel> allProducts,
    required List<ProductModel> linkedProducts,
    required Map<String, dynamic> scorecard,
    required bool billingOn,
  }) {
    const gap = SizedBox(height: 12);
    final toOrder = context.read<VendorProvider>().generatePurchaseOrderDraft(
      vendor.id,
      allProducts,
    );
    final order = GlassSectionCard(
      title: toOrder.isEmpty
          ? 'Time to order'
          : 'Time to order (${toOrder.length})',
      child: toOrder.isEmpty
          ? _quiet('Nothing from this supplier is running low.')
          : _orderTable(toOrder),
    );
    return FormSides(
      main: [
        if (toOrder.isNotEmpty) ...[order, gap],
        if (billingOn) ...[_billsTable(vendor), gap],
        _productsTable(linkedProducts, allProducts, vendor),
        gap,
        if (toOrder.isEmpty) ...[order, gap],
        _buildRecentTransactionsSection(scorecard['totalTransactions'] as int),
      ],
      side: [
        _buildInfoCard(vendor),
        gap,
        _buildTotals(vendor, scorecard, billingOn: billingOn),
        if (toOrder.isNotEmpty) ...[
          const SizedBox(height: 14),
          _orderButton(vendor, allProducts),
          const SizedBox(height: 8),
          _saveListButton(vendor, toOrder),
        ],
        if (billingOn) ...[
          SizedBox(height: toOrder.isEmpty ? 14 : 4),
          _newBillButton(vendor),
        ],
      ],
    );
  }

  Widget _orderTable(List<Map<String, dynamic>> items) =>
      PanelTable<Map<String, dynamic>>(
        records: items,
        idOf: (item) => item['productId'] as String,
        columns: [
          RecordColumn(
            'Product',
            by: (item) => (item['productName'] as String).toLowerCase(),
            cell: (context, item) => NameCell(
              item['productName'] as String,
              picture: ProductAvatar(
                look: _lookOf(
                  item['productId'] as String,
                  item['productName'] as String,
                ),
                size: 34,
              ),
            ),
          ),
          RecordColumn(
            'Left',
            width: 90,
            end: true,
            by: (item) => item['currentQty'] as int,
            cell: (context, item) {
              final left = item['currentQty'] as int;
              return FigureCell(
                left <= 0 ? 'Finished' : '$left ${item['unit']}',
                color: left <= 0
                    ? AppTheme.danger(context)
                    : AppTheme.warning(context),
              );
            },
          ),
          RecordColumn(
            'Limit',
            width: 70,
            end: true,
            by: (item) => item['threshold'] as int,
            cell: (_, item) =>
                FigureCell('${item['threshold']}', strong: false),
          ),
          RecordColumn(
            'Buy',
            width: 90,
            end: true,
            by: (item) => item['suggestedOrderQty'] as int,
            cell: (_, item) =>
                FigureCell('${item['suggestedOrderQty']} ${item['unit']}'),
          ),
        ],
      );

  Widget _productsTable(
    List<ProductModel> linkedProducts,
    List<ProductModel> allProducts,
    VendorModel vendor,
  ) => GlassSectionCard(
    title: 'You buy from them (${linkedProducts.length})',
    trailing: TextButton(
      onPressed: () => _showBulkAssignSheet(context, allProducts, vendor),
      child: const Text('Choose'),
    ),
    child: linkedProducts.isEmpty
        ? _quiet('Nothing chosen yet. Click Choose to pick the products.')
        : PanelTable<ProductModel>(
            records: linkedProducts,
            idOf: (p) => p.id,
            onOpen: (p) => openFromPage(
              context,
              AppRoutes.productDetail,
              arguments: p,
              id: p.id,
            ),
            columns: [
              RecordColumn(
                'Product',
                by: (p) => p.name.toLowerCase(),
                cell: (_, p) =>
                    NameCell(p.name, picture: ProductAvatar.of(p, size: 34)),
              ),
              RecordColumn(
                'Left',
                width: 110,
                end: true,
                by: (p) => p.quantity,
                cell: (context, p) => FigureCell(
                  p.quantity <= 0 ? 'Finished' : p.formatQuantity(p.quantity),
                  color: p.stockLevel == StockLevel.good
                      ? null
                      : p.stockLevel.color(context),
                ),
              ),
              RecordColumn(
                'Limit',
                width: 70,
                end: true,
                by: (p) => p.lowStockThreshold,
                cell: (_, p) =>
                    FigureCell('${p.lowStockThreshold}', strong: false),
              ),
            ],
          ),
  );

  static double _dueOf(InvoiceModel bill) =>
      bill.isPaid || bill.isCancelled || bill.amountDue <= 0
      ? 0
      : bill.amountDue;

  Widget _billsTable(VendorModel vendor) {
    final bills = context.watch<BillingProvider>().invoicesForVendor(vendor.id);
    final symbol = Money.symbolOf(context);
    return GlassSectionCard(
      title: bills.isEmpty ? 'Bills' : 'Bills (${bills.length})',
      trailing: TextButton(
        onPressed: () => context.pushAppRoute(AppRoutes.vendorStatement),
        child: const Text('Statement'),
      ),
      child: bills.isEmpty
          ? _quiet('No bills yet.')
          : PanelTable<InvoiceModel>(
              records: bills,
              first: 8,
              idOf: (bill) => bill.id,
              onOpen: (bill) => openFromPage(
                context,
                AppRoutes.invoiceDetail,
                arguments: bill.id,
                id: bill.id,
              ),
              columns: [
                RecordColumn(
                  'Number',
                  by: (b) => b.invoiceNumber,
                  cell: (context, b) => TextCell(
                    b.invoiceNumber,
                    strong: true,
                    color: AppTheme.textPri(context),
                  ),
                ),
                RecordColumn(
                  'Date',
                  width: 96,
                  by: (b) => b.invoiceDate,
                  cell: (_, b) => TextCell(AppDates.day.format(b.invoiceDate)),
                ),
                RecordColumn(
                  'Pay by',
                  width: 96,
                  from: 600,
                  by: (b) => b.dueDate,
                  cell: (_, b) => TextCell(
                    b.isPaid || b.isCancelled
                        ? ''
                        : AppDates.day.format(b.dueDate),
                  ),
                ),
                RecordColumn(
                  'State',
                  width: 104,
                  by: (b) => b.statusLabel,
                  cell: (_, b) =>
                      StatusBadge(b.statusLabel, color: _billColor(b.status)),
                ),
                RecordColumn(
                  'Left to pay',
                  width: 100,
                  end: true,
                  by: _dueOf,
                  cell: (context, b) => FigureCell(
                    _dueOf(b) > 0 ? Money.short(symbol, _dueOf(b)) : null,
                    color: AppTheme.danger(context),
                  ),
                ),
                RecordColumn(
                  'Total',
                  width: 104,
                  end: true,
                  by: (b) => b.grandTotal,
                  cell: (_, b) => FigureCell(Money.short(symbol, b.grandTotal)),
                ),
              ],
            ),
    );
  }

  Widget _stack(List<Widget> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    children: cards,
  );

  Widget _buildInfoCard(VendorModel vendor) {
    final days = vendor.leadTimeDays;
    final stars = vendor.rating.round();
    final facts = [
      ('Talk to', vendor.contactName),
      ('Phone', vendor.phone),
      ('Email', vendor.email),
      ('Address', vendor.address),
      if (days > 0) ('Comes in', days == 1 ? '1 day' : '$days days'),
      ('Notes', vendor.notes),
    ].where((fact) => fact.$2.trim().isNotEmpty).toList();
    return GlassSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LetterBlock(vendor.name, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        vendor.name,
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    if (stars > 0 || !vendor.isActive)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (stars > 0) SupplierStars(stars, size: 17),
                            if (!vendor.isActive)
                              StatusBadge(
                                'Not active',
                                color: AppTheme.textMute(context),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (facts.isNotEmpty) const SizedBox(height: 12),
          for (final (label, value) in facts) _infoRow(label, value),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(76),
            child: Text(
              label,
              style: TextStyle(fontSize: 14, color: AppTheme.textTer(context)),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// What the shop owes them, and what came from them so far.
  Widget _buildTotals(
    VendorModel vendor,
    Map<String, dynamic> scorecard, {
    required bool billingOn,
  }) {
    final units = scorecard['totalQuantity'] as int;
    final last = scorecard['lastTransactionDate'] as DateTime?;
    final billing = context.watch<BillingProvider>();
    final due = billing.vendorOutstanding(vendor.id);
    final bills = billing.invoicesForVendor(vendor.id);
    final unpaid = bills.where((i) => i.outstanding > 0).length;
    final symbol = Money.symbolOf(context);
    final tiles = [
      if (billingOn)
        MetricCard(
          label: 'You owe',
          // To the paisa, as on the bills below.
          value: Money.short(symbol, due),
          icon: Icons.account_balance_wallet_rounded,
          color: due > 0 ? AppTheme.dangerColor : AppTheme.successColor,
          caption: switch (unpaid) {
            0 => bills.isEmpty ? 'No bills yet' : 'All paid',
            1 => '1 bill not paid',
            _ => '$unpaid bills not paid',
          },
        ),
      MetricCard(
        label: 'Units bought',
        value: Money.number(units, symbol: symbol, decimals: 0),
        icon: Icons.inventory_2_rounded,
        caption: last == null
            ? 'Nothing yet'
            : 'Last on ${AppDates.shortDay.format(last)}',
        index: 1,
      ),
    ];
    // With big letters on a small phone half a card has no room for the words.
    final narrow =
        MediaQuery.textScalerOf(context).scale(270) >
        MediaQuery.sizeOf(context).width;
    return narrow
        ? _stack(tiles)
        : Row(
            spacing: 12,
            children: [for (final tile in tiles) Expanded(child: tile)],
          );
  }

  /// With the product at hand its category helps to find the toy.
  ProductLook _lookOf(String productId, String name) {
    final product = context.read<ProductProvider>().productById(productId);
    return product == null ? ProductLook.named(name) : ProductLook.of(product);
  }

  /// One product in a panel: its toy, its name and something about it.
  Widget _productLine({
    required ProductLook look,
    required String name,
    required String about,
    Widget? end,
    Color? aboutColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          ProductAvatar(look: look, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  about,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: aboutColor == null
                        ? FontWeight.w400
                        : FontWeight.w600,
                    color: aboutColor ?? AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          if (end != null) ...[const SizedBox(width: 10), end],
        ],
      ),
    );
  }

  /// How much is left, in words: a colour alone says nothing to some eyes.
  String _leftOf(ProductModel p) {
    if (p.quantity <= 0) return 'Finished';
    final left = '${p.formatQuantity(p.quantity)} left';
    if (p.stockLevel == StockLevel.good) return left;
    return p.heldQuantity > 0
        ? '$left, ${p.formatQuantity(p.heldQuantity)} kept aside'
        : 'Only $left';
  }

  /// "Only 4 pcs left, limit 10".
  String _whyOrder(Map<String, dynamic> item) {
    final left = item['currentQty'] as int;
    final now = left <= 0 ? 'Finished' : 'Only $left ${item['unit']} left';
    return '$now, limit ${item['threshold']}';
  }

  Widget _quiet(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 14,
      height: 1.4,
      color: AppTheme.textSec(context),
    ),
  );

  Widget _buildLinkedProductsSection(
    List<ProductModel> linkedProducts,
    List<ProductModel> allProducts,
    VendorModel vendor,
  ) {
    final more = linkedProducts.length - 10;
    return GlassSectionCard(
      title: 'You buy from them (${linkedProducts.length})',
      trailing: TextButton(
        onPressed: () => _showBulkAssignSheet(context, allProducts, vendor),
        child: const Text('Choose'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (linkedProducts.isEmpty)
            _quiet('Nothing chosen yet. Tap Choose to pick the products.'),
          for (final (i, p) in linkedProducts.take(10).indexed) ...[
            if (i > 0) const Divider(height: 1),
            _productLine(
              look: ProductLook.of(p),
              name: p.name,
              about: _leftOf(p),
              aboutColor: p.stockLevel == StockLevel.good
                  ? null
                  : p.stockLevel.color(context),
            ),
          ],
          if (more > 0) ...[
            const SizedBox(height: 8),
            _quiet('and $more more'),
          ],
        ],
      ),
    );
  }

  Widget _buildPurchaseOrderSection(
    VendorModel vendor,
    List<ProductModel> allProducts,
  ) {
    final vendorProvider = context.read<VendorProvider>();
    final poItems = vendorProvider.generatePurchaseOrderDraft(
      vendor.id,
      allProducts,
    );
    if (poItems.isEmpty) {
      return GlassSectionCard(
        title: 'Time to order',
        child: _quiet('Nothing from this supplier is running low.'),
      );
    }

    final more = poItems.length - 10;
    return GlassSectionCard(
      title: 'Time to order (${poItems.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, item) in poItems.take(10).indexed) ...[
            if (i > 0) const Divider(height: 1),
            _productLine(
              look: _lookOf(
                item['productId'] as String,
                item['productName'] as String,
              ),
              name: item['productName'] as String,
              about: _whyOrder(item),
              aboutColor: (item['currentQty'] as int) <= 0
                  ? AppTheme.danger(context)
                  : AppTheme.warning(context),
              end: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Buy',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  Text(
                    '${item['suggestedOrderQty']} ${item['unit']}',
                    style: AppTheme.display(
                      15,
                      weight: FontWeight.w700,
                      height: 1.3,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (more > 0) ...[
            const SizedBox(height: 8),
            _quiet('and $more more'),
          ],
          const SizedBox(height: 14),
          _orderButton(vendor, allProducts),
          const SizedBox(height: 4),
          _saveListButton(vendor, poItems),
        ],
      ),
    );
  }

  Widget _orderButton(VendorModel vendor, List<ProductModel> allProducts) =>
      ShimmerButton(
        label: 'Order on WhatsApp',
        icon: Icons.chat_rounded,
        onPressed: () {
          final products = allProducts
              .where((p) => p.preferredVendorId == vendor.id && p.needsReorder)
              .toList();
          shareLowStockNudgeOnWhatsApp(
            context,
            products: products,
            phone: vendor.phone,
          );
        },
      );

  Widget _saveListButton(
    VendorModel vendor,
    List<Map<String, dynamic>> items,
  ) => Center(
    child: TextButton.icon(
      onPressed: () => _exportPurchaseOrder(vendor, items),
      icon: const Icon(Icons.file_download_rounded, size: 18),
      label: const Text('Save the list as a file'),
    ),
  );

  Widget _newBillButton(VendorModel vendor) => OutlinedButton.icon(
    onPressed: () => context.pushAppRoute(
      AppRoutes.createInvoice,
      extra: <String, dynamic>{
        'type': InvoiceType.purchase,
        'vendorId': vendor.id,
        'vendorName': vendor.name,
      },
    ),
    icon: const Icon(Icons.add_rounded, size: 20),
    label: const Text('New bill'),
  );

  Future<void> _exportPurchaseOrder(
    VendorModel vendor,
    List<Map<String, dynamic>> items,
  ) async {
    try {
      final buffer = StringBuffer();
      buffer.writeln('Purchase Order Draft - ${vendor.name}');
      buffer.writeln(
        'Made: ${DateFormat('yyyy-MM-dd HH:mm').format(DateTime.now())}',
      );
      buffer.writeln('');
      buffer.writeln('Product,Current Qty,Threshold,Suggested Order,Unit');
      for (final item in items) {
        buffer.writeln(
          '${item['productName']},${item['currentQty']},${item['threshold']},${item['suggestedOrderQty']},${item['unit']}',
        );
      }

      final fileName =
          'PO_${vendor.name.replaceAll(' ', '_')}_${DateFormat('yyyyMMdd').format(DateTime.now())}.csv';
      final bytes = utf8.encode(buffer.toString());
      if (!mounted) return;

      await file_helper.saveAndShareFile(fileName, bytes);
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(context, 'Could not export: $e');
      }
    }
  }

  Color _billColor(InvoiceStatus status) => switch (status) {
    InvoiceStatus.sent => AppTheme.info(context),
    InvoiceStatus.partiallyPaid => AppTheme.warning(context),
    InvoiceStatus.paid => AppTheme.success(context),
    InvoiceStatus.overdue => AppTheme.danger(context),
    InvoiceStatus.refunded => AppTheme.indigo(context),
    InvoiceStatus.draft ||
    InvoiceStatus.cancelled => Theme.of(context).colorScheme.outline,
  };

  Widget _buildBillingSection(VendorModel vendor) {
    final bills = context.watch<BillingProvider>().invoicesForVendor(vendor.id);
    return GlassSectionCard(
      title: bills.length > 5 ? 'Latest bills' : 'Bills',
      trailing: TextButton(
        onPressed: () => context.pushAppRoute(AppRoutes.vendorStatement),
        child: const Text('Statement'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bills.isEmpty) _quiet('No bills yet.'),
          for (final (i, bill) in bills.take(5).indexed) ...[
            if (i > 0) const Divider(height: 1),
            _billLine(bill),
          ],
          const SizedBox(height: 14),
          _newBillButton(vendor),
        ],
      ),
    );
  }

  Widget _billLine(InvoiceModel bill) {
    final symbol = Money.symbolOf(context);
    return Material(
      // The ripple is drawn on it. Without one it is hidden behind the panel.
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () =>
            context.pushAppRoute(AppRoutes.invoiceDetail, extra: bill.id),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bill.invoiceNumber,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppDates.day.format(bill.invoiceDate),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                    if (bill.amountDue > 0 && !bill.isPaid && !bill.isCancelled)
                      Text(
                        '${Money.short(symbol, bill.amountDue)} left to pay',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.danger(context),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 140),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        Money.short(symbol, bill.grandTotal),
                        style: AppTheme.display(
                          15,
                          weight: FontWeight.w700,
                          height: 1.3,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    StatusBadge(
                      bill.statusLabel,
                      color: _billColor(bill.status),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecentTransactionsSection(int total) {
    return GlassSectionCard(
      title: 'What came lately',
      trailing: total > 0 ? _quiet('$total in all') : null,
      child: StreamBuilder<List<StockTransactionModel>>(
        stream: _history,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const ShimmerLoading(
              itemCount: 3,
              layout: ShimmerLayout.listTile,
            );
          }
          if (snapshot.hasError) {
            return _quiet('This did not load. Check the internet.');
          }
          final txns = snapshot.data ?? [];
          if (txns.isEmpty) return _quiet('Nothing came from them yet.');
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in txns.take(15).indexed) ...[
                if (i > 0) const Divider(height: 1),
                _productLine(
                  look: _lookOf(t.productId, t.productName),
                  name: t.productName,
                  about: AppDates.day.format(t.date),
                  end: Text(
                    '${t.type == TransactionType.stockIn ? '+' : '−'}'
                    '${t.quantity}',
                    style: AppTheme.display(
                      16,
                      weight: FontWeight.w700,
                      color: t.type == TransactionType.stockIn
                          ? AppTheme.success(context)
                          : AppTheme.danger(context),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _showBulkAssignSheet(
    BuildContext parentCtx,
    List<ProductModel> allProducts,
    VendorModel vendor,
  ) {
    final originalIds = <String>{};
    final selectedIds = <String>{};
    for (final p in allProducts) {
      if (p.preferredVendorId == vendor.id) {
        originalIds.add(p.id);
        selectedIds.add(p.id);
      }
    }
    String search = '';

    Future<void> save(BuildContext ctx) async {
      Navigator.pop(ctx);

      final toAssign = selectedIds.difference(originalIds).toList();
      final toUnassign = originalIds.difference(selectedIds).toList();
      final unchanged = toAssign.isEmpty && toUnassign.isEmpty;

      if (unchanged) return;
      final vendorProvider = parentCtx.read<VendorProvider>();
      final productProvider = parentCtx.read<ProductProvider>();

      bool ok = true;
      if (toAssign.isNotEmpty) {
        ok = await vendorProvider.bulkAssignVendor(
          productIds: toAssign,
          vendorId: vendor.id,
          vendorName: vendor.name,
        );
      }
      if (toUnassign.isNotEmpty && ok) {
        ok = await vendorProvider.bulkAssignVendor(
          productIds: toUnassign,
          vendorId: '',
          vendorName: '',
        );
      }

      if (context.mounted) {
        productProvider
          ..invalidateAnalytics()
          ..loadAnalytics();

        final total = toAssign.length + toUnassign.length;
        if (ok) {
          showSuccessSnackBar(
            context,
            '$total product${total == 1 ? '' : 's'} updated',
          );
        } else {
          showErrorSnackBar(context, 'Could not update products');
        }
      }
    }

    showSheet(
      context: parentCtx,
      constraints: Responsive.sheetConstraints(parentCtx),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final filtered = search.isEmpty
                ? allProducts
                : allProducts
                      .where(
                        (p) =>
                            p.name.toLowerCase().contains(
                              search.toLowerCase(),
                            ) ||
                            p.categoryName.toLowerCase().contains(
                              search.toLowerCase(),
                            ),
                      )
                      .toList();

            return Padding(
              // The Save button stays above the keyboard.
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: SheetPages(
                initialChildSize: 0.7,
                minChildSize: 0.4,
                maxChildSize: 0.9,
                expand: false,
                builder: (_, controller) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
                        child: Text(
                          'What do you buy from ${vendor.name}?',
                          style: Theme.of(ctx).textTheme.titleLarge,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Search products',
                            prefixIcon: Icon(Icons.search_rounded),
                            isDense: true,
                          ),
                          onChanged: (v) => setSheetState(() => search = v),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.builder(
                          controller: controller,
                          itemCount: filtered.length,
                          itemBuilder: (_, i) {
                            final p = filtered[i];
                            final isSelected = selectedIds.contains(p.id);
                            return CheckboxListTile(
                              secondary: ProductAvatar.of(p, size: 40),
                              title: Text(
                                p.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                [
                                  p.kindLabel,
                                  if (p.company.isNotEmpty) p.company,
                                  p.formatQuantity(p.quantity),
                                ].join(' · '),
                              ),
                              value: isSelected,
                              onChanged: (v) {
                                setSheetState(() {
                                  if (v == true) {
                                    selectedIds.add(p.id);
                                  } else {
                                    selectedIds.remove(p.id);
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                      const Divider(height: 1),
                      SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          child: FilledButton(
                            onPressed: () => save(ctx),
                            child: Text('Save (${selectedIds.length})'),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  void _confirmDelete(BuildContext ctx, VendorModel vendor) async {
    if (_isProcessing) return;
    final confirmed = await showConfirmDialog(
      ctx,
      title: 'Delete Supplier',
      message: 'Delete "${vendor.name}"? You cannot undo this.',
      confirmLabel: 'Delete',
      icon: Icons.delete_forever_rounded,
    );
    if (!confirmed || !mounted) return;
    setState(() => _isProcessing = true);
    final ok = await context.read<VendorProvider>().deleteVendor(vendor.id);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    if (ok) {
      Navigator.pop(context);
      showSuccessSnackBar(context, 'Supplier deleted');
    } else {
      showErrorSnackBar(
        context,
        context.read<VendorProvider>().errorMessage ?? 'Could not delete',
      );
    }
  }
}
