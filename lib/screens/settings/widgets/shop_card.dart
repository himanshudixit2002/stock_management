import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../utils/gst_helpers.dart';
import '../../../utils/upi_payment_helper.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/product_visuals.dart';

/// What a bill needs from the shop, in the order that helps most.
enum ShopDetail {
  name('Add your shop\'s name', 'It goes on top of every bill'),
  phone('Add your phone number', 'So customers can call you'),
  upi('Add your UPI ID', 'Customers scan the bill and pay you'),
  address('Add your address', 'So people find the shop again'),
  taxNumber('Add your tax number', 'Business customers ask for it');

  const ShopDetail(this.ask, this.why);
  final String ask;
  final String why;

  /// The details this shop should have, and whether it has each.
  static Map<ShopDetail, bool> of(BillingSettings s) => {
    name: s.businessName.trim().isNotEmpty,
    phone: s.businessPhone.trim().isNotEmpty,
    upi: UpiPaymentHelper.isValidVpa(s.upiId),
    address: s.businessAddress.trim().isNotEmpty,
    if (s.enableTax)
      taxNumber:
          s.taxId.trim().isNotEmpty &&
          (s.taxLabel.toUpperCase() != 'GST' ||
              GstHelpers.gstinProblem(s.taxId) == null),
  };
}

/// The shop's own card: how much of it is filled in, and the next thing to add.
/// It goes away once everything is there.
class ShopCard extends StatelessWidget {
  const ShopCard({super.key, this.onOpen});

  /// Opens the settings of bills at the part with the next detail. Without it
  /// they open as a page over this one.
  final void Function(String anchor)? onOpen;

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingSettingsProvider>();
    final vis = FeatureVisibility.watch(context);
    if (!billing.isInitialized ||
        !billing.billingEnabled ||
        !vis.has(AppPermissions.manageCompanySettings)) {
      return const SizedBox.shrink();
    }
    final s = billing.settings;
    final details = ShopDetail.of(s);
    final done = details.values.where((v) => v).length;
    final next = details.entries.where((e) => !e.value).firstOrNull?.key;
    if (next == null) return const SizedBox.shrink();
    final tax = s.taxLabel.isEmpty ? 'tax' : s.taxLabel;
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingMD),
      child: GlassPanel(
        useContentVariant: true,
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const Key('shop-card'),
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            onTap: () {
              final anchor = switch (next) {
                ShopDetail.upi => 'billing.bank',
                ShopDetail.taxNumber => 'billing.tax',
                _ => 'billing.business',
              };
              if (onOpen case final onOpen?) return onOpen(anchor);
              Navigator.pushNamed(
                context,
                AppRoutes.billingSettings,
                arguments: anchor,
              );
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
              child: Row(
                children: [
                  ProgressRing(percent: (done / details.length * 100).round()),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          next == ShopDetail.taxNumber
                              ? 'Add your $tax number'
                              : next.ask,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        Text(
                          next.why,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.4,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.textTer(context),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
