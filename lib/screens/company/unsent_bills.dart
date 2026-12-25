import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../providers/pos_sync_provider.dart';
import '../../services/offline_queue_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/json_timestamps.dart';
import '../../utils/parse_helpers.dart';
import '../../utils/responsive.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/animations.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/show_sheet.dart';

/// Nobody's settings are loaded for somebody who is in no shop.
String _rupees(double amount) => Money.withSymbol(Money.fallbackSymbol, amount);

/// Bills of the counter that lie on this device and can no longer be sent from
/// it, because the person is not in that shop any more.
class UnsentBills {
  const UnsentBills(this.bills);

  final List<InvoiceModel> bills;

  bool get isEmpty => bills.isEmpty;

  double get total => bills.fold(0, (sum, bill) => sum + bill.grandTotal);

  /// What is waiting for shops other than [mine].
  static Future<UnsentBills> load({
    required Set<String> mine,
    OfflineQueueService? queue,
  }) async {
    final waiting = await (queue ?? OfflineQueueService()).loadAll();
    return UnsentBills([
      for (final item in waiting)
        if (item.operation == PosSyncProvider.operation &&
            !mine.contains(item.companyId))
          InvoiceModel.fromMap(
            safeMap(documentFromJson(item.payload['invoice'])),
            item.id,
          ),
    ]);
  }

  static String _goods(InvoiceModel bill) => [
    for (final item in bill.items) '${item.quantity} × ${item.productName}',
  ].join(', ');

  static String _paid(InvoiceModel bill) {
    if (bill.payments.isEmpty) return 'not paid yet';
    return 'paid by ${{for (final p in bill.payments) p.methodLabel}.join(' and ')}';
  }

  /// For the owner, on WhatsApp.
  String get asText => [
    '${bills.length == 1 ? '1 bill was' : '${bills.length} bills were'} made '
        'on this phone and never reached the shop. Together '
        '${_rupees(total)}.',
    for (final bill in bills)
      '\n${AppDates.dayTime.format(bill.invoiceDate)}, '
          '${bill.customerName.isEmpty ? 'counter' : bill.customerName}\n'
          '${_goods(bill)}\n${_rupees(bill.grandTotal)}, ${_paid(bill)}',
  ].join('\n');
}

/// On the first page, where nobody is signed in: the person may be out of the
/// shop, or only logged out before the internet came back.
Future<void> showUnsentBills(BuildContext context, UnsentBills unsent) =>
    showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: Responsive.sheetConstraints(context),
      backgroundColor: Colors.transparent,
      builder: (_) => SlideUpSheet(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: UnsentBillsPanel(unsent, signedOut: true),
        ),
      ),
    );

/// The money of these bills is in the drawer and the goods are gone, and the
/// shop knows nothing of it. Nobody was told.
class UnsentBillsPanel extends StatelessWidget {
  const UnsentBillsPanel(this.unsent, {super.key, this.signedOut = false});

  final UnsentBills unsent;
  final bool signedOut;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    final count = unsent.bills.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              count == 1 ? '1 bill was not sent' : '$count bills were not sent',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              signedOut
                  ? '${count == 1 ? 'It was' : 'They were'} made here without '
                        'internet. Whoever made ${count == 1 ? 'it' : 'them'}: '
                        'sign in again, and ${count == 1 ? 'it goes' : 'they go'} '
                        'out by themselves. If you cannot, show this to the owner.'
                  : 'You made ${count == 1 ? 'it' : 'them'} here without '
                        'internet. Show this to the owner: the money and the '
                        'goods are missing in the shop’s book.',
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 12),
            for (final bill in unsent.bills) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            UnsentBills._goods(bill),
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.35,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              AppDates.dayTime.format(bill.invoiceDate),
                              if (bill.customerName.isNotEmpty)
                                bill.customerName,
                              UnsentBills._paid(bill),
                            ].join(' · '),
                            style: quiet,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _rupees(bill.grandTotal),
                      style: AppTheme.display(
                        17,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 1),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () =>
                  WhatsAppShare.shareText(phone: '', message: unsent.asText),
              child: const Text('Send the list on WhatsApp'),
            ),
          ],
        ),
      ),
    );
  }
}
