import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/name_slip.dart';
import '../../../models/stock_hold_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/sales_order_provider.dart';
import '../../../providers/stock_provider.dart';
import '../../../utils/kept_words.dart';
import '../../../utils/slip_words.dart';

// Apart from what one does with a slip (slip_actions.dart): Home and the product
// page only read them, and need not load the sheets for money and bills.

/// All slips of the shop, with the names of those that belong to an order.
List<NameSlip> slipsOf(BuildContext context, {bool listen = true}) {
  final orders = Provider.of<SalesOrderProvider>(context, listen: listen);
  return NameSlip.of(
    Provider.of<StockProvider>(context, listen: listen).stockHolds,
    nameOfOrder: (id) => orders.getOrderById(id)?.customerName ?? '',
  );
}

/// The bundle that lies here for a customer, the soonest one. Null when there is
/// none, or when nobody may know it.
NameSlip? slipFor(BuildContext context, String customerId) {
  final user = context.watch<AuthProvider>().currentUser;
  if (customerId.isEmpty || !(user?.mayKnowForWhom ?? false)) return null;
  return slipsOf(
    context,
  ).where((s) => !s.isOrder && s.customerId == customerId).firstOrNull;
}

/// The slip whose tag was scanned, or whose four digits somebody reads off a paper.
/// Null when there is none, when two have that number, or when nobody may know it.
NameSlip? slipOfCode(BuildContext context, String code) {
  final user = context.read<AuthProvider>().currentUser;
  if (!(user?.mayKnowForWhom ?? false)) return null;
  final slips = slipsOf(context, listen: false);
  // Some scanners write everything in capitals.
  if (slipIdIn(code)?.toLowerCase() case final id?) {
    return slips.where((s) => s.id.toLowerCase() == id).firstOrNull;
  }
  final same = [
    for (final slip in slips)
      if (!slip.isOrder && slip.code == code.trim()) slip,
  ];
  return same.length == 1 ? same.single : null;
}

/// What is tied up for somebody whose name or number is typed where one looks for
/// products.
List<NameSlip> slipsLike(BuildContext context, String words) {
  final user = context.read<AuthProvider>().currentUser;
  final typed = words.trim().toLowerCase();
  if (typed.length < 3 || !(user?.mayKnowForWhom ?? false)) return const [];
  return [
    for (final slip in slipsOf(context, listen: false))
      if (!slip.isOrder &&
          (slip.code == typed || slip.name.toLowerCase().contains(typed)))
        slip,
  ];
}

/// "Tied up for them: Banarasi saree and 2 more". It is said as soon as they are
/// chosen, or the goods leave from the shelf and the bundle stays there.
String slipWaits(NameSlip slip) => 'Tied up for them: ${slip.goods}.';

/// Tells for whom pieces of a product are kept in a place, to a person who may
/// know it. Everything it needs is looked up now, so it can be asked later, when
/// the page may be gone.
List<KeptFor> Function(String productId, String place) whoKeeps(
  BuildContext context,
) {
  final may = context.read<AuthProvider>().currentUser?.mayKnowForWhom ?? false;
  final holds = may
      ? context.read<StockProvider?>()?.stockHolds ?? const []
      : const <StockHoldModel>[];
  final orders = context.read<SalesOrderProvider?>();
  return (productId, place) => keptForOf(
    holds,
    productId,
    place: place,
    nameOfOrder: (id) => orders?.getOrderById(id)?.customerName ?? '',
  );
}
