import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/khata_service.dart';
import '../../widgets/khata/khata_page.dart';
import '../../widgets/khata/khata_remind.dart' show KhataNote;
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';

/// The khata the other way round: what came from a supplier, what they got for it,
/// and what is still to be paid. The same page as for a customer.
class SupplierKhataScreen extends StatelessWidget {
  const SupplierKhataScreen({super.key, required this.vendorId});

  final String vendorId;

  @override
  Widget build(BuildContext context) {
    final vendor = context.watch<VendorProvider>().getVendorById(vendorId);
    if (vendor == null) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Supplier')),
        body: NotFoundState(
          icon: Icons.store_rounded,
          title: 'Supplier not found',
          message: 'This supplier is not here. Someone may have deleted them.',
          onGoBack: () => Navigator.of(context).pop(),
        ),
      );
    }
    final user = context.watch<AuthProvider>().currentUser;
    final mayEdit = user?.hasPermission(AppPermissions.editVendors) ?? false;
    return KhataPageView(
      notes: [
        if (!vendor.isActive)
          KhataNote(
            icon: Icons.visibility_off_rounded,
            text: '${vendor.name.trim()} is hidden.',
            actions: [
              if (mayEdit)
                (
                  'Bring them back',
                  () => context.read<VendorProvider>().setHidden(
                    vendor.id,
                    hidden: false,
                  ),
                ),
            ],
          ),
      ],
      party: KhataParty(
        id: vendor.id,
        name: vendor.name.trim(),
        phone: vendor.phone,
        side: KhataSide.supplier,
      ),
      onNewBill:
          pageIsOpen(context, AppRoutes.createInvoice) &&
              (user?.hasPermission(AppPermissions.createInvoices) ?? false)
          ? () => context.pushAppRoute(
              AppRoutes.createInvoice,
              extra: <String, dynamic>{
                'type': InvoiceType.purchase,
                'vendorId': vendor.id,
                'vendorName': vendor.name,
              },
            )
          : null,
      menu: [
        (
          icon: Icons.description_rounded,
          label: 'Statement on paper',
          onTap: () =>
              context.pushAppRoute(AppRoutes.vendorStatement, extra: vendor.id),
          danger: false,
        ),
      ],
    );
  }
}
