import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../services/shop_report.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/tax_name.dart';
import 'report_kit.dart';

/// Asks once whether tax is inside the buying prices.
///
/// Profit takes tax out of what customers paid. Without this answer it cannot
/// take it out of what the shop paid, and a biscuit bought at 8.50 and sold at
/// 10 looks like a loss. The question uses one of the shop's own products, since
/// "are your costs tax inclusive" means nothing to most people.
class GstQuestion extends StatefulWidget {
  const GstQuestion({super.key, required this.report});

  final ShopReport report;

  /// Whether it still has to be asked, of this person, for these bills.
  static bool isOpen(BuildContext context, ShopReport report) {
    final asked = context.select<BillingSettingsProvider, bool>(
      (b) => b.settings.costIncludesTax != null,
    );
    return !asked &&
        report.tax > 0.5 &&
        FeatureVisibility.watch(
          context,
        ).has(AppPermissions.manageCompanySettings);
  }

  @override
  State<GstQuestion> createState() => _GstQuestionState();
}

class _GstQuestionState extends State<GstQuestion> {
  bool _saving = false;

  Future<void> _answer(bool inside) async {
    setState(() => _saving = true);
    final billing = context.read<BillingSettingsProvider>();
    final ok = await billing.change(
      (now) => now.copyWith(costIncludesTax: inside),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) {
      showSuccessSnackBar(context, 'Thank you. The profit is right now.');
    } else {
      showErrorSnackBar(
        context,
        billing.errorMessage ?? 'Could not save. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!GstQuestion.isOpen(context, widget.report)) {
      return const SizedBox.shrink();
    }
    final tax = taxNameOf(context);
    final symbol = Money.symbolOf(context);
    final byId = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    // One that is sold a lot, so its price is known by heart.
    ProductModel? example;
    for (final row in widget.report.products) {
      final p = byId[row.id];
      if (p != null && p.costPrice > 0) {
        example = p;
        break;
      }
    }
    return ReportCard(
      title: 'One question, for the right profit',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            example == null
                ? 'Is $tax inside the buying prices you write down?'
                : 'You wrote that you buy ${example.name} at '
                      '${Money.short(symbol, example.costPrice)}. Is $tax inside '
                      'that price?',
            style: TextStyle(
              fontSize: 14.5,
              height: 1.45,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: FilledButton(
                  key: const Key('gst-inside'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed: _saving ? null : () => _answer(true),
                  child: const Text('Yes, inside'),
                ),
              ),
              Expanded(
                child: OutlinedButton(
                  key: const Key('gst-outside'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: _saving ? null : () => _answer(false),
                  child: const Text('No, added later'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'If you write the full amount you pay the supplier, it is inside. '
            'You can change this in Settings, Bills and $tax.',
            style: TextStyle(
              fontSize: 12.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
        ],
      ),
    );
  }
}
