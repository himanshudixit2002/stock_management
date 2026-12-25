import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../models/invoice_model.dart';
import '../providers/billing_provider.dart';
import '../providers/pos_sync_provider.dart';

/// Every bill of the shop, with those that were made without internet and still
/// wait on this device.
///
/// A sale is a sale when the goods and the money have changed hands. Home said
/// "No sale yet today" after a morning of selling, because the bills had not been
/// sent yet.
List<InvoiceModel> watchShopBills(BuildContext context) => withWaiting(
  context.watch<BillingProvider>().invoices,
  context.watch<PosSyncProvider?>()?.waiting ?? const [],
);

/// The same for a button, once.
List<InvoiceModel> readShopBills(BuildContext context) => withWaiting(
  context.read<BillingProvider>().invoices,
  context.read<PosSyncProvider?>()?.waiting ?? const [],
);

/// How many bills still wait on this device.
int watchWaitingBills(BuildContext context) =>
    context.watch<PosSyncProvider?>()?.waiting.length ?? 0;

(List<InvoiceModel>, List<WaitingSale>, List<InvoiceModel>)? _last;

/// [bills] with the [waiting] ones, each once: a bill keeps its id when it is
/// sent, and for a moment it is in both.
///
/// The reports know by the list itself that nothing has changed, so the same two
/// lists give the same list again.
@visibleForTesting
List<InvoiceModel> withWaiting(
  List<InvoiceModel> bills,
  List<WaitingSale> waiting,
) {
  if (waiting.isEmpty) return bills;
  if (_last case (
    final b,
    final w,
    final all,
  ) when identical(b, bills) && identical(w, waiting)) {
    return all;
  }
  final sent = {for (final b in bills) b.id};
  final all = [
    for (final w in waiting.reversed)
      if (!sent.contains(w.id)) w.invoice,
    ...bills,
  ];
  _last = (bills, waiting, all);
  return all;
}
