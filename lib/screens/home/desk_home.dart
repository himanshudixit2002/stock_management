import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart' show InvoiceStatus;
import '../../models/product_model.dart';
import '../../providers/product_provider.dart';
import '../../utils/bill_words.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/khata.dart';
import '../../utils/shop_bills.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../buying/put_on_list.dart';
import '../reports/widgets/report_kit.dart' show exactMoney, reportMoney;

// What Home shows on a computer and not on a phone: there is room for the things
// themselves, and not only for how many there are.

/// Home in two halves: how the day goes, and what waits for somebody. With a bill
/// open beside it, one under the other.
class DeskHome extends StatelessWidget {
  const DeskHome({super.key, required this.day, required this.waiting});

  final List<Widget> day;
  final List<Widget> waiting;

  static const double fits = 860;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => box.maxWidth < fits
        ? _column([...day, ...waiting])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 20,
            children: [
              Expanded(flex: 63, child: _column(day)),
              Expanded(flex: 37, child: _column(waiting)),
            ],
          ),
  );

  static Widget _column(List<Widget> parts) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: parts);
}

/// A panel with a name, the way to all of them, and a line for each.
class DeskPanel extends StatelessWidget {
  const DeskPanel({
    super.key,
    required this.title,
    required this.lines,
    this.allLabel = 'See all',
    this.onAll,
  });

  final String title;
  final List<Widget> lines;
  final String allLabel;
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: GlassPanel(
      useContentVariant: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
                if (onAll != null)
                  TextButton(onPressed: onAll, child: Text(allLabel))
                else
                  const SizedBox(height: 40),
              ],
            ),
          ),
          for (final line in lines) ...[
            Divider(height: 1, color: AppTheme.dividerC(context)),
            line,
          ],
        ],
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line({
    required this.picture,
    required this.name,
    required this.words,
    this.wordsColor,
    this.middle,
    this.amount,
    this.end,
    required this.onTap,
  });

  final Widget picture;
  final String name;
  final String words;
  final Color? wordsColor;
  final Widget? middle;
  final String? amount;
  final Widget? end;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    hoverColor: AppTheme.hoverTint(context),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          picture,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  words,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: wordsColor ?? AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
          if (middle case final middle?) ...[const SizedBox(width: 12), middle],
          if (amount case final amount?) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 84),
              child: Text(
                amount,
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
          if (end case final end?) ...[const SizedBox(width: 8), end],
        ],
      ),
    ),
  );
}

/// The last bills made, the newest first. A click opens one beside Home.
class LastBills extends StatelessWidget {
  const LastBills({super.key});

  static bool shownTo(FeatureVisibility vis) => vis.allowsId('invoices');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: HiddenAmounts.instance,
    builder: (context, _, _) => _panel(context),
  );

  Widget _panel(BuildContext context) {
    // What the shop sold. A supplier's bill or a credit note among them read as
    // a sale too.
    final bills = [
      for (final bill in watchShopBills(context))
        if (bill.isSales) bill,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (bills.isEmpty) return const SizedBox.shrink();
    final symbol = Money.symbolOf(context);
    return DeskPanel(
      title: 'Last bills',
      onAll: () => Navigator.pushNamed(context, AppRoutes.invoices),
      lines: [
        for (final bill in bills.take(6))
          _Line(
            picture: LetterBlock(
              isWalkIn(bill) ? bill.invoiceNumber : billNameOf(bill),
              size: 32,
            ),
            name: billNameOf(bill),
            words:
                '${bill.invoiceNumber}, ${AppDates.day.format(bill.invoiceDate)}',
            middle: StatusBadge(
              bill.statusLabel,
              color: switch (bill.status) {
                InvoiceStatus.paid => AppTheme.success(context),
                InvoiceStatus.overdue => AppTheme.danger(context),
                InvoiceStatus.partiallyPaid => AppTheme.warning(context),
                InvoiceStatus.sent => AppTheme.info(context),
                _ => AppTheme.textSec(context),
              },
            ),
            amount: reportMoney(symbol, bill.grandTotal),
            onTap: () => openRecord(
              context,
              AppRoutes.invoiceDetail,
              arguments: bill.id,
              id: bill.id,
            ),
          ),
      ],
    );
  }
}

/// What ran out or soon will, the emptiest first, each with the next step: it goes
/// on the list to buy, as on the page Low stock.
class RunningLow extends StatelessWidget {
  const RunningLow({super.key});

  static bool shownTo(FeatureVisibility vis) =>
      vis.allowsId('lowStock') && vis.has(AppPermissions.viewProducts);

  @override
  Widget build(BuildContext context) {
    double full(ProductModel p) =>
        p.lowStockThreshold > 0 ? p.quantity / p.lowStockThreshold : 0;
    final low =
        context
            .watch<ProductProvider>()
            .analyticsProducts
            .where((p) => p.needsReorder)
            .toList()
          ..sort((a, b) => full(a).compareTo(full(b)));
    if (low.isEmpty) return const SizedBox.shrink();
    final canList =
        BuyRights.of(context).write &&
        pageIsOpen(context, AppRoutes.purchaseOrders);
    final canAdd =
        !canList && FeatureVisibility.watch(context).allowsId('stockIn');
    return DeskPanel(
      title: 'Running low',
      allLabel: low.length > 5 ? 'See all ${low.length}' : 'See all',
      onAll: () => Navigator.pushNamed(context, AppRoutes.lowStock),
      lines: [
        for (final p in low.take(5))
          _Line(
            picture: ProductAvatar.of(p, size: 32),
            name: p.name,
            words: p.isOutOfStock
                ? 'Finished'
                : '${p.formatQuantity(p.quantity)} left',
            wordsColor: p.isOutOfStock
                ? AppTheme.danger(context)
                : AppTheme.warning(context),
            end: canList || canAdd
                ? OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                    ),
                    onPressed: () => canList
                        ? putOnList(context, [p])
                        : Navigator.pushNamed(
                            context,
                            AppRoutes.stockIn,
                            arguments: p,
                          ),
                    child: Text(canList ? 'Put on the list' : 'Goods came in'),
                  )
                : null,
            onTap: () => openRecord(
              context,
              AppRoutes.productDetail,
              arguments: p,
              id: p.id,
            ),
          ),
      ],
    );
  }
}

/// Who still has to pay, the one who is late longest first.
class ToCollect extends StatelessWidget {
  const ToCollect({super.key});

  static bool shownTo(FeatureVisibility vis) =>
      vis.allowsId('invoices') && vis.allowsId('aging');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: HiddenAmounts.instance,
    builder: (context, _, _) => _panel(context),
  );

  Widget _panel(BuildContext context) {
    // The same people and the same sums as on "Who owes": with the balance of the
    // old book, and less what they gave before.
    final all = [
      for (final owed in oweBook(context).people)
        if (owed.owesUs) owed,
    ];
    if (all.isEmpty) return const SizedBox.shrink();
    final symbol = Money.symbolOf(context);
    void open(Owed owed) {
      final bill = owed.bills.firstOrNull;
      // A name without a record has no khata, only its bill.
      final known = bill == null || bill.customerId.isNotEmpty;
      openRecord(
        context,
        known ? AppRoutes.customerDetail : AppRoutes.invoiceDetail,
        arguments: known ? owed.partyId : bill.id,
        id: known ? owed.partyId : bill.id,
      );
    }

    return DeskPanel(
      title: 'Still to collect',
      allLabel: all.length > 5 ? 'See all ${all.length}' : 'See all',
      onAll: () => Navigator.pushNamed(context, AppRoutes.aging),
      lines: [
        for (final one in all.take(5))
          _Line(
            picture: LetterBlock(one.name, size: 32),
            name: one.name.trim().isEmpty ? 'No name' : one.name.trim(),
            words: one.ageWords(),
            wordsColor: one.daysLate > 0 ? AppTheme.danger(context) : null,
            amount: exactMoney(symbol, one.total),
            onTap: () => open(one),
          ),
      ],
    );
  }
}
