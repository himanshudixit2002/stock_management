import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../utils/responsive.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';

import '../../models/product_model.dart';
import '../../providers/billing_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../services/data_health_service.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/product_look.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/shimmer_loading.dart';
import '../transfers/widgets/settle_strays.dart';
import 'settings_page_shell.dart';

/// Admin diagnostic: scans workspace data for the inconsistencies that stock
/// and billing bugs can leave behind, and says what to do about each.
///
/// The scan must run over the whole catalog. It used to read
/// `analyticsProducts`, which falls back to a single 200-item page — so on a
/// larger workspace it checked a fraction of the products and then reported
/// "No problems found. Stock totals, reservations and invoice links all
/// reconcile." A diagnostic that clears data it never looked at is worse than
/// no diagnostic, so this waits for the full catalog before saying anything.
class DataHealthScreen extends StatefulWidget {
  const DataHealthScreen({super.key});

  @override
  State<DataHealthScreen> createState() => _DataHealthScreenState();
}

class _DataHealthScreenState extends State<DataHealthScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load({bool force = false}) async {
    if (!mounted) return;
    context.read<TransferOrderProvider>().watchOpen(
      companyId: context.read<SettingsProvider>().companyId,
    );
    await context.read<ProductProvider>().loadAnalytics(force: force);
  }

  @override
  Widget build(BuildContext context) {
    final productProvider = context.watch<ProductProvider>();
    final ready = productProvider.isFullCatalogLoaded;

    return PermissionGate(
      permission: AppPermissions.manageCompanySettings,
      featureName: 'Check the numbers',
      child: AppScreenScaffold(
        icon: Icons.health_and_safety_rounded,
        title: 'Check the numbers',
        subtitle: 'Do all your numbers match?',
        iconColor: AppTheme.infoColor,
        maxWidth: settingsWidth,
        constrainWidth: !Desk.of(context),
        isLoading: !ready,
        shimmerLayout: ShimmerLayout.detail,
        actions: [
          IconButton(
            tooltip: 'Re-run checks',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: ready ? () => _load(force: true) : null,
          ),
        ],
        body: ready
            ? _Results(products: productProvider.analyticsProducts)
            : const SizedBox.shrink(),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.products});

  final List<ProductModel> products;

  @override
  Widget build(BuildContext context) {
    final stock = context.watch<StockProvider>();
    final holds = stock.stockHolds;
    final invoices = context.watch<BillingProvider>().invoices;
    final orders = context.watch<SalesOrderProvider>().orders;
    final parcels = context.watch<TransferOrderProvider>();
    final khata = context.watch<KhataProvider?>();
    final knowsKhata = khata?.hasLoaded ?? false;

    final checks = const DataHealthService().scan(
      products: products,
      holds: holds,
      invoices: invoices,
      salesOrders: orders,
      parcels: parcels.knowsOpen ? parcels.orders : null,
      purchaseOrders: context.watch<PurchaseOrderProvider>().orders,
      history: stock.allTransactions,
      khatas: knowsKhata ? khata!.khatas : null,
      slips: knowsKhata ? khata!.receipts : null,
      symbol: Money.symbolOf(context),
    );

    final findings = [for (final c in checks) ...c.findings]
      ..sort((a, b) => a.severity.index.compareTo(b.severity.index));

    final critical = findings
        .where((f) => f.severity == DataHealthSeverity.critical)
        .length;

    final horizontal = Responsive.horizontalPadding(context);
    final found = [
      _Summary(
        total: findings.length,
        critical: critical,
        scanned: products.length,
      ),
      for (final finding in findings) ...[
        const SizedBox(height: 10),
        _FindingCard(finding: finding),
      ],
    ];
    final checked = [
      Text('What was checked', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 10),
      GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            for (final (i, check) in checks.indexed) ...[
              // From where the words begin, past the tick.
              if (i > 0) const Divider(indent: 34),
              _CheckRow(check: check),
            ],
          ],
        ),
      ),
    ];
    return FormSides(
      maxWidth: settingsWidth,
      padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 32),
      main: found,
      side: checked,
      narrow: [...found, const SizedBox(height: 22), ...checked],
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({
    required this.total,
    required this.critical,
    required this.scanned,
  });

  final int total;
  final int critical;
  final int scanned;

  static String _detail({
    required bool clean,
    required int critical,
    required int scanned,
  }) {
    final counted = '$scanned ${scanned == 1 ? 'product' : 'products'}';
    if (clean) {
      return 'Checked $counted. Stock, kept-aside stock, bills and money all match.';
    }
    if (critical == 0) return 'Nothing serious. Checked $counted.';
    return '$critical serious. Checked $counted.';
  }

  @override
  Widget build(BuildContext context) {
    final clean = total == 0;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          if (clean)
            const ToyElephant(width: 92, happy: true)
          else
            ToyBlock(
              icon: Icons.priority_high_rounded,
              color: critical > 0
                  ? AppTheme.dangerColor
                  : AppTheme.warningColor,
              size: 52,
            ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clean
                      ? 'No problems found'
                      : '$total problem${total == 1 ? '' : 's'} found',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  _detail(clean: clean, critical: critical, scanned: scanned),
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One thing that does not match: on what, what is wrong, and what to do.
class _FindingCard extends StatelessWidget {
  const _FindingCard({required this.finding});

  final DataHealthFinding finding;

  /// Where a money slip or a khata is put right.
  String? get _page => switch (finding.checkId) {
    DataHealthService.slipOnBills ||
    DataHealthService.khataAddsUp => switch (finding.entityType) {
      'Customer' => AppRoutes.customerDetail,
      'Vendor' => AppRoutes.vendorKhata,
      'Invoice' => AppRoutes.invoiceDetail,
      _ => null,
    },
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final (word, color) = switch (finding.severity) {
      DataHealthSeverity.critical => ('Serious', AppTheme.danger(context)),
      DataHealthSeverity.warning => ('Check this', AppTheme.warning(context)),
      DataHealthSeverity.info => ('Good to know', AppTheme.info(context)),
    };
    final said = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.textSec(context),
    );

    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (finding.entityType == 'Product' && finding.entityName.isNotEmpty)
            ProductAvatar(look: ProductLook.named(finding.entityName), size: 40)
          else
            ToyBlock(
              icon: switch (finding.entityType) {
                'Product' => Icons.inventory_2_rounded,
                'Location' => Icons.location_on_rounded,
                'StockHold' => Icons.pause_circle_rounded,
                'Customer' || 'Vendor' => Icons.menu_book_rounded,
                _ => Icons.receipt_long_rounded,
              },
              color: AppTheme.infoColor,
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  finding.title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(finding.detail, style: said),
                const SizedBox(height: 6),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'What to do: ',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      TextSpan(text: finding.remedy),
                    ],
                  ),
                  style: said,
                ),
                const SizedBox(height: 8),
                StatusBadge(word, color: color),
                if (finding.checkId == DataHealthService.inNoParcel) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => showSettleStrays(
                      context,
                      productId: finding.entityId,
                      many: finding.pieces,
                    ),
                    child: const Text('Say where they are'),
                  ),
                ],
                if (_page case final route?
                    when finding.entityId.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: () => Navigator.pushNamed(
                      context,
                      route,
                      arguments: finding.entityId,
                    ),
                    child: Text(
                      route == AppRoutes.invoiceDetail
                          ? 'Open the bill'
                          : 'Open the khata',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.check});

  final DataHealthCheck check;

  @override
  Widget build(BuildContext context) {
    final problems = check.findings.length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            check.passed ? Icons.check_circle_rounded : Icons.error_rounded,
            size: 22,
            color: check.passed
                ? AppTheme.success(context)
                : AppTheme.danger(context),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  check.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 1),
                Text(
                  check.passed
                      ? check.description
                      : problems == 1
                      ? '1 problem'
                      : '$problems problems',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    fontWeight: check.passed
                        ? FontWeight.w400
                        : FontWeight.w600,
                    color: check.passed
                        ? AppTheme.textSec(context)
                        : AppTheme.danger(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
