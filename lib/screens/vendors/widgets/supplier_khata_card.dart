import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/app_navigation.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/khata_model.dart';
import '../../../models/vendor_model.dart';
import '../../../services/khata_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/khata.dart';
import '../../../utils/khata_words.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/khata/khata_data.dart';
import '../../../widgets/khata/khata_paper.dart';
import '../../../widgets/khata/khata_sheets.dart';
import '../../../widgets/khata/take_money_sheet.dart';

/// The khata as it lies open on the page of a supplier: what the shop owes them,
/// the last lines, and "Pay". A tap opens the whole book.
class SupplierKhataCard extends StatelessWidget {
  const SupplierKhataCard({super.key, required this.vendor, this.onNewBill});

  final VendorModel vendor;

  /// Null for somebody who may not write bills.
  final VoidCallback? onNewBill;

  static const _shown = 3;

  @override
  Widget build(BuildContext context) {
    final party = KhataParty(
      id: vendor.id,
      name: vendor.name.trim(),
      phone: vendor.phone,
      side: KhataSide.supplier,
    );
    final view = khataView(context, vendor.id, side: KhataSide.supplier);
    final words = KhataWords(KhataSide.supplier, Money.symbolOf(context));
    final rights = KhataRights.of(context);
    final lines = view.lines;
    final from = math.max(0, lines.length - _shown);
    final owed = toPaise(view.owed);
    void open() =>
        context.pushAppRoute(AppRoutes.vendorKhata, extra: vendor.id);
    final pays =
        owed > 0 && rights.takeSide(KhataSide.supplier) && vendor.name != '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KhataBook(
          head: Semantics(
            button: true,
            child: InkWell(
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 4, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            owed == 0
                                ? 'Khata'
                                : owed > 0
                                ? 'You owe'
                                : 'They hold for you',
                            style: const TextStyle(
                              fontSize: 14,
                              height: 1.3,
                              fontWeight: FontWeight.w600,
                              color: KhataPaint.stitch,
                            ),
                          ),
                          Text(
                            owed == 0
                                ? lines.isEmpty
                                      ? 'Nothing written yet'
                                      : 'All paid'
                                : words.money(owed.abs()),
                            style: AppTheme.display(
                              owed == 0 ? 20 : 28,
                              color: AppTheme.cream,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: AppTheme.cream,
                    ),
                  ],
                ),
              ),
            ),
          ),
          child: KhataPaper(
            page: KhataPage(
              lines.skip(from).toList(),
              forward: from == 0 ? null : lines[from - 1].left,
            ),
            words: words,
            khata: view.khata,
            waiting: view.waiting,
            leastRows: 1,
            withHead: lines.isNotEmpty,
            onLine: (_) => open(),
            onOldBalance:
                lines.isEmpty &&
                    !(view.khata?.hasOld ?? false) &&
                    rights.writeOld(KhataSide.supplier)
                ? () => showOldBalance(context, party)
                : null,
          ),
        ),
        if (pays || onNewBill != null) ...[
          const SizedBox(height: 12),
          Row(
            spacing: 10,
            children: [
              if (onNewBill != null)
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 50),
                    ),
                    onPressed: onNewBill,
                    child: const Text('New bill'),
                  ),
                ),
              if (pays)
                Expanded(
                  child: ShimmerButton(
                    label: words.take,
                    icon: Icons.payments_rounded,
                    height: 50,
                    onPressed: () => showTakeMoney(context, party),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
