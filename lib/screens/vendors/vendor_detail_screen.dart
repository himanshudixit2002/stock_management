import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/shimmer_loading.dart';
import 'widgets/supplier_buys.dart';
import 'widgets/supplier_head.dart';
import 'widgets/supplier_khata_card.dart';
import 'widgets/supplier_lists.dart';

/// Everything between the shop and one supplier: when they come, what is owed,
/// what is on their list, what goes back with their van, and what things cost here.
class VendorDetailScreen extends StatefulWidget {
  const VendorDetailScreen({super.key, required this.vendor});

  final VendorModel vendor;

  @override
  State<VendorDetailScreen> createState() => _VendorDetailScreenState();
}

class _VendorDetailScreenState extends State<VendorDetailScreen> {
  bool _isProcessing = false;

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
    final vendor =
        context.watch<VendorProvider>().getVendorById(widget.vendor.id) ??
        widget.vendor;
    final products = context.watch<ProductProvider>();
    // What they get says what the goods cost: not for every helper.
    final hasKhata =
        context.watch<BillingSettingsProvider>().billingEnabled &&
        KhataRights.of(context).seeSide(KhataSide.supplier);
    final mayEdit = user?.hasPermission(AppPermissions.editVendors) ?? false;
    final wide = FormSides.fitsIn(context);
    final side = Responsive.horizontalPadding(context);

    const gap = SizedBox(height: 14);
    final khata = hasKhata
        ? SupplierKhataCard(
            vendor: vendor,
            onNewBill:
                pageIsOpen(context, AppRoutes.createInvoice) &&
                    (user?.hasPermission(AppPermissions.createInvoices) ??
                        false)
                ? () => _newBill(vendor)
                : null,
          )
        : null;
    final open = OpenWithSupplier(vendor: vendor);
    final buys = BuysHere(vendor: vendor);
    final earlier = EarlierWithSupplier(vendor: vendor, first: wide ? 8 : 4);
    final facts = SupplierFacts.of(vendor).isEmpty
        ? null
        : SupplierFacts(vendor: vendor);

    return PageScaffold(
      maxWidth: wide ? FormSides.widest : PageWidths.one,
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const Text('Supplier'),
        actions: [
          if (mayEdit && pageIsOpen(context, AppRoutes.editVendor))
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_rounded),
              onPressed: () =>
                  context.pushAppRoute(AppRoutes.editVendor, extra: vendor),
            ),
          ?_menu(
            vendor,
            mayEdit: mayEdit,
            mayDelete:
                user?.hasPermission(AppPermissions.deleteVendors) ?? false,
            hasKhata: hasKhata,
          ),
        ],
      ),
      body: products.isLoadingAnalytics && products.analyticsProducts.isEmpty
          ? const ShimmerLoading(layout: ShimmerLayout.detail)
          : FormSides(
              padding: EdgeInsets.fromLTRB(side, 8, side, 32),
              sideWidth: 380,
              main: [buys, gap, earlier],
              side: [
                SupplierHead(vendor: vendor),
                const SizedBox(height: 18),
                if (khata != null) ...[khata, const SizedBox(height: 18)],
                open,
                if (facts != null) ...[gap, facts],
              ],
              narrow: [
                SupplierHead(vendor: vendor),
                const SizedBox(height: 18),
                if (khata != null) ...[khata, const SizedBox(height: 18)],
                open,
                gap,
                buys,
                gap,
                earlier,
                if (facts != null) ...[gap, facts],
              ],
            ),
    );
  }

  Widget? _menu(
    VendorModel vendor, {
    required bool mayEdit,
    required bool mayDelete,
    required bool hasKhata,
  }) {
    final bringBack = !vendor.isActive && mayEdit;
    PopupMenuItem<VoidCallback> item(
      IconData icon,
      String words,
      VoidCallback run, {
      Color? color,
    }) => PopupMenuItem(
      value: run,
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              words,
              style: color == null ? null : TextStyle(color: color),
            ),
          ),
        ],
      ),
    );
    final items = [
      if (hasKhata)
        item(
          Icons.description_rounded,
          'Statement on paper',
          () =>
              context.pushAppRoute(AppRoutes.vendorStatement, extra: vendor.id),
        ),
      if (bringBack)
        item(
          Icons.visibility_rounded,
          'Bring them back',
          () => _bringBack(vendor),
        )
      else if (mayDelete)
        item(
          Icons.delete_rounded,
          'Delete supplier',
          () => _confirmDelete(vendor),
          color: AppTheme.danger(context),
        ),
    ];
    return items.isEmpty
        ? null
        : PopupMenuButton<VoidCallback>(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (run) => run(),
            itemBuilder: (_) => items,
          );
  }

  void _newBill(VendorModel vendor) => context.pushAppRoute(
    AppRoutes.createInvoice,
    extra: <String, dynamic>{
      'type': InvoiceType.purchase,
      'vendorId': vendor.id,
      'vendorName': vendor.name,
    },
  );

  Future<void> _bringBack(VendorModel vendor) async {
    final vendors = context.read<VendorProvider>();
    final ok = await vendors.setHidden(vendor.id, hidden: false);
    if (!mounted) return;
    ok
        ? showSuccessSnackBar(context, '${vendor.name} is in the lists again')
        : showErrorSnackBar(
            context,
            vendors.errorMessage ?? 'This could not be saved.',
          );
  }

  /// With goods, bills or a debt they are hidden and not deleted: without their
  /// record nobody would find what the shop still owes them.
  Future<void> _confirmDelete(VendorModel vendor) async {
    if (_isProcessing) return;
    final vendors = context.read<VendorProvider>();
    final khata = khataView(
      context,
      vendor.id,
      side: KhataSide.supplier,
      listen: false,
    );
    final seesMoney = KhataRights.of(
      context,
      listen: false,
    ).seeSide(KhataSide.supplier);
    final hides =
        !seesMoney ||
        khata.papers.isNotEmpty ||
        khata.owed.abs() >= 0.005 ||
        context.read<StockProvider>().allTransactions.any(
          (t) => t.vendorId == vendor.id,
        );
    final symbol = Money.symbolOf(context, listen: false);
    final yes = await showConfirmDialog(
      context,
      title: seesMoney && khata.owed >= 0.005
          ? 'You still owe ${vendor.name} ${Money.short(symbol, khata.owed)}'
          : hides
          ? 'Hide ${vendor.name}?'
          : 'Delete ${vendor.name}?',
      message: hides
          ? 'They leave the lists. Their khata stays. To see them again, '
                'type their name.'
          : 'Nothing came from them yet. You cannot undo this.',
      confirmLabel: hides ? 'Hide' : 'Delete',
      icon: hides ? Icons.visibility_off_rounded : Icons.delete_forever_rounded,
      iconColor: hides ? AppTheme.warningColor : AppTheme.dangerColor,
    );
    if (!yes || !mounted) return;
    setState(() => _isProcessing = true);
    final ok = hides
        ? await vendors.setHidden(vendor.id, hidden: true)
        : await vendors.deleteVendor(vendor.id);
    if (!mounted) return;
    setState(() => _isProcessing = false);
    if (!ok) {
      showErrorSnackBar(
        context,
        vendors.errorMessage ?? 'This could not be saved.',
      );
      return;
    }
    final list = Navigator.of(context);
    list.pop();
    if (hides) {
      showUndoSnackBar(
        list.context,
        '${vendor.name} is hidden',
        () => unawaited(vendors.setHidden(vendor.id, hidden: false)),
      );
    } else {
      showSuccessSnackBar(list.context, '${vendor.name} is deleted');
    }
  }
}
