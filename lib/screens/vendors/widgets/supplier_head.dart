import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../config/theme.dart';
import '../../../models/vendor_model.dart';
import '../../../providers/purchase_order_provider.dart';
import '../../../providers/stock_provider.dart';
import '../../../services/buy_day.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/gst_helpers.dart';
import '../../../utils/whatsapp_share.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/record_card.dart';
import '../vendor_list_screen.dart' show SupplierStars;

/// `Usually comes on Tuesday`, from the days on which their goods came. Else what
/// somebody wrote down about them, or null.
String? dayTheyUsuallyCome(BuildContext context, VendorModel vendor) {
  final days = usualVisitDays(
    visitsBySupplier(
          history: context.watch<StockProvider>().allTransactions,
          orders: context.watch<PurchaseOrderProvider>().orders,
        )[vendor.id] ??
        const [],
  );
  // 4 January 2027 is a Monday.
  final names = [
    for (final day in days)
      AppDates.of('EEEE').format(DateTime(2027, 1, 3 + day)),
  ];
  if (names.isNotEmpty) return 'Usually comes on ${names.join(' and ')}';
  return switch (vendor.leadTimeDays) {
    <= 0 => null,
    1 => 'Comes a day after you ask',
    final many => 'Comes $many days after you ask',
  };
}

/// Who it is, when they come, and one tap to talk to them.
class SupplierHead extends StatelessWidget {
  const SupplierHead({super.key, required this.vendor});

  final VendorModel vendor;

  @override
  Widget build(BuildContext context) {
    final day = dayTheyUsuallyCome(context, vendor);
    final person = vendor.contactName.trim();
    final phone = vendor.phone.trim();
    final stars = vendor.rating.round();
    final quiet = TextStyle(
      fontSize: 14,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return Column(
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
                    container: true,
                    header: true,
                    child: Text(
                      vendor.name,
                      style: AppTheme.display(
                        20,
                        height: 1.2,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  if (person.isNotEmpty && person != vendor.name.trim())
                    Text(person, style: quiet),
                  if (day != null) Text(day, style: quiet),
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
                              'Hidden',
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
        if (phone.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
                  icon: const Icon(Icons.call_rounded, size: 20),
                  label: const Text('Call'),
                ),
              ),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () =>
                      WhatsAppShare.shareText(phone: phone, message: ''),
                  icon: const Icon(Icons.chat_rounded, size: 20),
                  label: const Text('WhatsApp'),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// What else is written down about them. Nothing at all when nothing is.
class SupplierFacts extends StatelessWidget {
  const SupplierFacts({super.key, required this.vendor});

  final VendorModel vendor;

  static List<(String, String)> of(VendorModel vendor) => [
    for (final fact in [
      ('Phone', vendor.phone),
      ('Address', vendor.address),
      ('GST number', vendor.gstin),
      ('State', GstHelpers.stateLabel(vendor.state)),
      ('Email', vendor.email),
      ('Notes', vendor.notes),
    ])
      if (fact.$2.trim().isNotEmpty) fact,
  ];

  @override
  Widget build(BuildContext context) => GlassSectionCard(
    title: 'About them',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in of(vendor))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: MediaQuery.textScalerOf(context).scale(92),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    value.trim(),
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
          ),
      ],
    ),
  );
}
