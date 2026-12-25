import 'dart:math' as math;

import '../models/invoice_model.dart';
import '../models/return_model.dart';
import 'credit_note_builder.dart';
import 'date_formats.dart';

// The pile that waits for a supplier's van: broken, old and wrong goods. What they
// are worth, and the words for them. Without a screen or a database.

/// Why goods wait to go back. [stored] is what stands in the database, where
/// returns of customers know some of the same words.
enum BackWhy {
  broken('broken', 'Broken'),
  old('expired', 'Too old'),
  wrong('wrong', 'Wrong one'),
  unsold('unsold', 'Does not sell'),

  /// It stands on their bill and never came. There is nothing to hand over, but
  /// they owe for it all the same.
  missing('missing', 'Did not come');

  const BackWhy(this.stored, this.label);

  final String stored;
  final String label;

  static BackWhy? of(String stored) =>
      values.where((why) => why.stored == stored).firstOrNull;

  /// What a person can say of goods that stand before them.
  static const onTheShelf = [broken, old, wrong, unsold];
}

/// The one pile of a supplier. A second phone that lays something down finds the
/// same one. [number] goes on only when an app from before finished it.
String pileIdOf(String supplierId, {int number = 1}) =>
    'pile_$supplierId${number == 1 ? '' : '~$number'}';

/// The line of a pile for what a delivery brought. The same delivery sent twice
/// finds it there.
String lineOfDelivery(String deliveryId, String productId, BackWhy why) =>
    '${_ofDelivery(deliveryId)}$productId:${why.stored}';
String _ofDelivery(String deliveryId) => 'g:$deliveryId:';

bool isOfDelivery(ReturnItem item, String deliveryId) =>
    item.lineId.startsWith(_ofDelivery(deliveryId));

extension PileLine on ReturnItem {
  bool get cameWithDelivery => lineId.startsWith('g:');
  bool get cameFromCustomer => lineId.startsWith('c:');
  bool get isMissing => condition == BackWhy.missing.stored;

  /// The delivery it came with, or was missing from.
  String get deliveryId => cameWithDelivery ? lineId.split(':')[1] : '';

  /// Why it lies there: `Broken when it came, 22 Dec`, `Too old, Raju, 20 Dec`.
  String whyWords({DateTime? now}) {
    final what = switch (BackWhy.of(condition)) {
      BackWhy.broken when cameWithDelivery => 'Broken when it came',
      BackWhy.broken when cameFromCustomer => 'A customer brought it back',
      BackWhy.missing => 'On their bill, but it did not come',
      final why? => why.label,
      null => reason.isEmpty ? 'Goes back' : '',
    };
    final day = since;
    return [
      if (what.isNotEmpty) what,
      if (reason.isNotEmpty && reason != what) reason,
      if (byName.isNotEmpty && !cameWithDelivery) byName,
      if (day != null)
        switch (AppDates.daysUntil(day, now: now)) {
          0 => 'today',
          -1 => 'yesterday',
          _ => AppDates.of('d MMM').format(day),
        },
    ].join(', ');
  }
}

/// `3 things`, `1 thing`: how a pile is counted, everywhere.
String pileThings(Iterable<ReturnItem> items) {
  final n = items.length;
  return n == 1 ? '1 thing' : '$n things';
}

/// What goods are worth at their supplier: what was charged for them, with the tax
/// and the discounts of that bill.
///
/// The bill they came with counts. Where nobody knows which that was, it is the
/// last one with the same thing on it, an open one before a paid one. Without any
/// bill it is what one costs.
class BackWorth {
  BackWorth({
    required Iterable<InvoiceModel> bills,
    required double Function(String productId) costOf,
  }) : this._(_inOrder(bills), costOf);

  BackWorth._(this._bills, this._costOf);

  final List<InvoiceModel> _bills;
  final double Function(String productId) _costOf;

  static List<InvoiceModel> _inOrder(Iterable<InvoiceModel> bills) =>
      [
        for (final bill in bills)
          if (bill.isPurchase && !bill.isDraft && !bill.isCancelled) bill,
      ]..sort((a, b) {
        final open = (b.outstanding > 0 ? 1 : 0) - (a.outstanding > 0 ? 1 : 0);
        return open != 0 ? open : b.invoiceDate.compareTo(a.invoiceDate);
      });

  static bool _has(InvoiceModel bill, String productId) =>
      bill.items.any((l) => l.productId == productId && l.quantity > 0);

  /// The bill that [item] was charged on, as far as anybody can tell.
  InvoiceModel? billOf(ReturnItem item) {
    final delivery = item.deliveryId;
    final own = delivery.isEmpty
        ? null
        : _bills
              .where((b) => b.id == delivery || b.deliveryId == delivery)
              .where((b) => _has(b, item.productId))
              .firstOrNull;
    return own ?? _bills.where((b) => _has(b, item.productId)).firstOrNull;
  }

  /// What [item] is worth, to the paisa. 0 when nobody knows what it cost.
  double of(ReturnItem item) {
    if (item.quantity <= 0) return 0;
    if (billOf(item) case final bill?) {
      final lines = billedLinesFor(bill, {item.productId: item.quantity});
      final on = lines.fold(0, (all, line) => all + line.quantity);
      final charged = billedFor(bill, lines);
      // More went back than stands on that one bill: the rest cost the same.
      if (on > 0 && charged > 0) return _paise(charged * item.quantity / on);
    }
    return _paise((item.price ?? _costOf(item.productId)) * item.quantity);
  }

  double sum(Iterable<ReturnItem> items) =>
      _paise(items.fold(0.0, (all, item) => all + of(item)));

  /// The bill a note for all of [items] belongs to: the one that most of the money
  /// is from. Null when they stand on none.
  InvoiceModel? billFor(Iterable<ReturnItem> items) {
    final byBill = <InvoiceModel, double>{};
    for (final item in items) {
      if (billOf(item) case final bill?) {
        byBill[bill] = (byBill[bill] ?? 0) + math.max(of(item), .01);
      }
    }
    if (byBill.isEmpty) return null;
    return byBill.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }
}

/// The note for goods that went back: for [amount], whatever the bill said they
/// cost. [offBill] of it comes off [bill]; the rest stays with the supplier, for
/// the next bill, and stands on the note as a payment that is no new money.
InvoiceModel noteForGoods({
  required String id,
  required InvoiceModel? bill,
  required ReturnModel visit,
  required double amount,
  required double offBill,
  required double Function(ReturnItem item) worthOf,
  required String number,
  required String userId,
  required String userName,
  required DateTime now,
}) {
  final many = <String, int>{};
  for (final item in visit.items) {
    many[item.productId] = (many[item.productId] ?? 0) + item.quantity;
  }
  final onBill = bill == null
      ? const <InvoiceItem>[]
      : billedLinesFor(bill, many);
  for (final line in onBill) {
    many[line.productId] = many[line.productId]! - line.quantity;
  }
  // What is not on that bill stands on the note at what it cost.
  final others = <InvoiceItem>[];
  for (final item in visit.items) {
    final left = math.min(many[item.productId]!, item.quantity);
    if (left <= 0) continue;
    many[item.productId] = many[item.productId]! - left;
    others.add(
      InvoiceItem(
        productId: item.productId,
        productName: item.productName,
        quantity: left,
        unit: item.unit.isEmpty ? 'pcs' : item.unit,
        unitPrice: worthOf(item) / item.quantity,
      ),
    );
  }
  final lines = [...onBill, ...others];
  final note = bill != null
      ? buildCreditNote(
          source: bill,
          amount: amount,
          returned: lines,
          number: number,
          reason: 'Goods went back',
          userId: userId,
          userName: userName,
          now: now,
        )
      : _noteWithoutBill(visit, lines, amount, number, userId, userName, now);
  final stays = _paise(amount - offBill);
  return note.copyWith(
    id: id,
    // Where the credit notes of customers have it; see
    // InvoiceModel.creditedInvoiceId.
    linkedSalesOrderId: bill?.id ?? '',
    amountPaid: stays,
    payments: [
      if (stays > 0)
        PaymentRecord(
          id: 'back-$id',
          amount: stays,
          date: now,
          method: 'advance',
        ),
    ],
  );
}

InvoiceModel _noteWithoutBill(
  ReturnModel visit,
  List<InvoiceItem> lines,
  double amount,
  String number,
  String userId,
  String userName,
  DateTime now,
) {
  final worth = lines.fold(0.0, (all, line) => all + line.lineSubtotal);
  return InvoiceModel(
    id: '',
    invoiceType: InvoiceType.debitNote,
    invoiceNumber: number,
    customerId: '',
    vendorId: visit.vendorId,
    vendorName: visit.vendorName,
    status: InvoiceStatus.sent,
    items: [
      for (final line in lines)
        line.copyWith(
          unitPrice: worth <= 0 ? 0 : line.unitPrice * amount / worth,
        ),
    ],
    taxEnabled: false,
    subtotal: amount,
    grandTotal: amount,
    amountDue: 0,
    notes: 'Goods went back',
    invoiceDate: now,
    dueDate: now,
    createdBy: userId,
    createdByName: userName,
    createdAt: now,
    updatedAt: now,
  );
}

double _paise(double value) => (value * 100).round() / 100;
