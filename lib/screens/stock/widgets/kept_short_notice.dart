import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/app_navigation.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/routes.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/stock_provider.dart';
import '../../../utils/kept_words.dart';
import '../../../utils/slip_words.dart';
import '../../pos/widgets/pos_ui.dart';
import 'slips_here.dart';

/// Said while somebody writes a count that is lower than what is kept aside
/// there: for whom it is kept, and what to do first.
///
/// Such a count could never be saved. The answer was "Only 0 pcs are free there",
/// and nobody knew what that had to do with counting.
class KeptShortNotice extends StatelessWidget {
  const KeptShortNotice(
    this.product, {
    super.key,
    required this.place,
    required this.counted,
    this.padding = EdgeInsets.zero,
  });

  final ProductModel product;
  final String place;
  final int counted;

  /// Around it, and nowhere when there is nothing to say.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    // Whoever takes some off the slip comes back here with another number.
    context.watch<StockProvider>();
    final now =
        context.watch<ProductProvider>().productById(product.id) ?? product;
    final short = KeptShortException.after(
      now.locationQuantities,
      {...now.locationQuantities, place: counted},
      now.heldLocationQuantities,
      unit: now.baseUnit,
    );
    if (short == null) return const SizedBox.shrink();
    final sees =
        (context.read<AuthProvider>().currentUser?.maySeeSlips ?? false) &&
        pageIsOpen(context, AppRoutes.stockHolds);
    return Padding(
      padding: padding,
      child: PosNotice(
        short.wordsFor(whoKeeps(context)(now.id, short.place)),
        tone: PosTone.warning,
        actionLabel: sees ? 'Look' : null,
        onAction: sees
            ? () => context.pushAppRoute(AppRoutes.stockHolds, extra: now)
            : null,
      ),
    );
  }
}
