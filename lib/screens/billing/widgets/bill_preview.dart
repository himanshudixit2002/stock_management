import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/product_model.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/invoice_totals.dart';
import '../../../utils/upi_payment_helper.dart';
import '../../pos/widgets/pos_ui.dart' show plainNumber;

/// What the next bill will look like, made with the shop's own products.
///
/// Changes as the settings below it change, so "prices have GST inside" can be
/// seen and need not be explained.
class BillPreview extends StatelessWidget {
  const BillPreview({
    super.key,
    required this.settings,
    required this.products,
    this.sample = const ('Tata Salt 1kg', 28),
  });

  final BillingSettings settings;
  final List<ProductModel> products;

  /// On the bill while the shop has no products with a price.
  final (String, double) sample;

  @override
  Widget build(BuildContext context) {
    final bs = settings;
    final symbol = Money.symbolOrFallback(bs.currencySymbol);
    final own = [
      for (final p in products)
        if (p.sellingPrice > 0) p,
    ].take(2).toList();
    final lines = own.isEmpty
        ? [(sample.$1, 2, sample.$2, bs.defaultTaxRate)]
        : [
            for (final (i, p) in own.indexed)
              (
                p.name,
                i == 0 ? 2 : 1,
                p.sellingPrice,
                p.taxRate ?? bs.defaultTaxRate,
              ),
          ];
    final totals = calculateInvoiceTotals(
      lines: [
        for (final l in lines)
          InvoiceTotalsLineInput(
            quantity: l.$2,
            unitPrice: l.$3,
            lineTaxRate: l.$4,
          ),
      ],
      taxEnabled: bs.enableTax,
      taxInclusive: bs.taxInclusive,
      enableRoundOff: bs.enableRoundOff,
    );
    // Paper stays paper in dark mode.
    const ink = Color(0xFF1F2933);
    const quiet = Color(0xFF52606D);
    TextStyle small([FontWeight w = FontWeight.w400]) =>
        TextStyle(fontSize: 12, height: 1.45, fontWeight: w, color: quiet);
    Widget line(String a, String b, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              a,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: strong ? 15 : 13,
                fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                color: ink,
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 170),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                b,
                style: TextStyle(
                  fontSize: strong ? 15 : 13,
                  fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                  fontFeatures: AppTheme.tabular,
                  color: ink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    String money(double v) => Money.withSymbol(symbol, v);
    final tax = bs.taxLabel.isEmpty ? 'Tax' : bs.taxLabel;
    return Semantics(
      label:
          'How your bill looks. ${bs.businessName.isEmpty ? 'Your shop '
                    'name' : bs.businessName}, total '
          '${money(totals.grandTotal)}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            child: Text(
              'Your bill looks like this',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: _Grow(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFEFB),
                    borderRadius: BorderRadius.circular(AppTheme.radiusXS),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x22000000),
                        blurRadius: 16,
                        offset: Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          bs.businessName.trim().isEmpty
                              ? 'Your shop name'
                              : bs.businessName,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: bs.businessName.trim().isEmpty
                                ? quiet.withValues(alpha: 0.6)
                                : ink,
                          ),
                        ),
                        if (bs.businessAddress.trim().isNotEmpty)
                          Text(
                            bs.businessAddress,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: small(),
                          ),
                        if (bs.businessPhone.trim().isNotEmpty)
                          Text(
                            'Phone ${bs.businessPhone}',
                            textAlign: TextAlign.center,
                            style: small(),
                          ),
                        if (bs.enableTax && bs.taxId.trim().isNotEmpty)
                          Text(
                            '${tax == 'GST' ? 'GSTIN' : '$tax no.'} '
                            '${bs.taxId}',
                            textAlign: TextAlign.center,
                            style: small(FontWeight.w600),
                          ),
                        const SizedBox(height: 10),
                        const _Dashes(),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                BillingSettings.documentNumber(
                                  bs.invoicePrefix,
                                  bs.nextInvoiceNumber,
                                ),
                                style: small(FontWeight.w600),
                              ),
                            ),
                            Text(
                              AppDates.of('d MMM yyyy').format(DateTime.now()),
                              style: small(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        for (final l in lines)
                          line('${l.$1} × ${l.$2}', money(l.$2 * l.$3)),
                        const SizedBox(height: 4),
                        const _Dashes(),
                        const SizedBox(height: 4),
                        if (bs.enableTax && totals.totalTax > 0)
                          line(
                            bs.taxInclusive ? '$tax inside' : '$tax added',
                            money(totals.totalTax),
                          ),
                        if (totals.roundOff.abs() > 0.004)
                          line('Rounded', money(totals.roundOff)),
                        line('To pay', money(totals.grandTotal), strong: true),
                        if (UpiPaymentHelper.isValidVpa(bs.upiId)) ...[
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 8,
                            children: [
                              const Icon(
                                Icons.qr_code_2_rounded,
                                size: 34,
                                color: ink,
                              ),
                              Flexible(
                                child: Text(
                                  'Scan to pay\n${bs.upiId}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: small(),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 10),
                        Text(
                          bs.invoiceFooter.trim().isEmpty
                              // What the printer puts there by itself.
                              ? 'Thank you!'
                              : bs.invoiceFooter,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: small(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (bs.enableTax && lines.first.$4 > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${lines.first.$1} has ${plainNumber(lines.first.$4)}% $tax',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textTer(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Dashes extends StatelessWidget {
  const _Dashes();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (var i = 0; i < (box.maxWidth / 7).floor(); i++)
          const SizedBox(
            width: 4,
            height: 1,
            child: ColoredBox(color: Color(0xFF9AA5B1)),
          ),
      ],
    ),
  );
}

/// Grows smoothly, or at once for somebody who has turned movement off. An
/// [AnimatedSize] with no time to move in fails while it is laid out.
class _Grow extends StatelessWidget {
  const _Grow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: child,
        );
}
