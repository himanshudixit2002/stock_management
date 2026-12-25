import 'dart:math' as math;

import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import '../models/stock_hold_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/invoice_model.dart';
import '../models/khata_model.dart';
import '../models/sales_order_model.dart';
import '../models/transfer_order_model.dart';
import 'parcel_service.dart';
import '../utils/bill_places.dart';
import '../utils/currency.dart';
import '../utils/khata.dart';
import '../utils/khata_words.dart' show shortDay;
import 'supplier_order_service.dart' show shortOrderId;

/// How bad a finding is. Drives ordering and colour in the UI.
enum DataHealthSeverity { critical, warning, info }

/// One thing wrong with the data, and enough context to act on it.
class DataHealthFinding {
  final String checkId;
  final String title;

  /// What is wrong, in the user's terms.
  final String detail;

  /// What to do about it.
  final String remedy;
  final DataHealthSeverity severity;

  /// Entity this points at, so the UI can deep-link.
  final String entityType;
  final String entityId;
  final String entityName;

  /// How many pieces it is about, where that can be settled right there.
  final int pieces;

  const DataHealthFinding({
    required this.checkId,
    required this.title,
    required this.detail,
    required this.remedy,
    required this.severity,
    this.entityType = '',
    this.entityId = '',
    this.entityName = '',
    this.pieces = 0,
  });
}

/// A single check's outcome, so the UI can show checks that passed too —
/// "0 problems" is only reassuring if you can see what was actually looked at.
class DataHealthCheck {
  final String id;
  final String label;
  final String description;
  final List<DataHealthFinding> findings;

  const DataHealthCheck({
    required this.id,
    required this.label,
    required this.description,
    required this.findings,
  });

  bool get passed => findings.isEmpty;
}

/// Scans loaded workspace data for the corruption classes that the stock and
/// billing bugs in this codebase were capable of producing.
///
/// Deliberately pure: it takes already-loaded lists and returns findings, so it
/// can be unit tested without Firebase and re-run cheaply from the UI.
class DataHealthService {
  const DataHealthService();

  List<DataHealthCheck> scan({
    required List<ProductModel> products,
    required List<StockHoldModel> holds,
    required List<InvoiceModel> invoices,
    required List<SalesOrderModel> salesOrders,

    /// Null while nobody knows which ones are on the way.
    Iterable<TransferOrderModel>? parcels,
    List<PurchaseOrderModel> purchaseOrders = const [],
    List<StockTransactionModel> history = const [],

    /// The khatas and their money slips. Null while they have not come: half of
    /// them would look like money that is lost.
    Iterable<KhataModel>? khatas,
    Iterable<ReceiptModel>? slips,
    String symbol = Money.fallbackSymbol,
  }) {
    return [
      if (parcels != null) _checkInNoParcel(products, parcels),
      _checkHeldExceedsOnHand(products),
      _checkQuantityMatchesLocations(products),
      _checkHeldWithoutStock(products),
      _checkSuspiciousLocationNames(products),
      _checkOrphanedHolds(holds, products, salesOrders),
      _checkInvoiceProductRefs(invoices, products),
      _checkHoldsWithoutReservation(holds, products),
      _checkOverCreditedInvoices(invoices, symbol),
      if (slips != null) _checkSlipsOnBills(invoices, slips, symbol),
      if (slips != null && khatas != null)
        _checkKhatasAddUp(invoices, khatas, slips, symbol),
      _checkGoodsCountedTwice(invoices, purchaseOrders, history),
    ];
  }

  static const String inNoParcel = 'in_no_parcel';

  /// Pieces that count as on the way although no parcel has them. "No more will
  /// come" used to close a parcel and leave them there: in the stock and in its
  /// value, and on no shelf.
  DataHealthCheck _checkInNoParcel(
    List<ProductModel> products,
    Iterable<TransferOrderModel> parcels,
  ) {
    final strays = ParcelService.strays({
      for (final p in products)
        if (p.onTheRoad > 0) p.id: p.onTheRoad,
    }, parcels);
    return DataHealthCheck(
      id: inNoParcel,
      label: 'Goods on the way are in a parcel',
      description: 'Every piece on the way belongs to a parcel.',
      findings: [
        for (final p in products)
          if (strays[p.id] case final many?)
            DataHealthFinding(
              checkId: inNoParcel,
              title: 'On the way, but in no parcel',
              detail:
                  '${p.name}: ${p.formatQuantity(many)} did not come with their '
                  'parcel, and nobody said what became of them. They still '
                  'count as your stock.',
              remedy: 'Look for them, then say here where they are.',
              severity: DataHealthSeverity.warning,
              entityType: 'Product',
              entityId: p.id,
              entityName: p.name,
              pieces: many,
            ),
      ],
    );
  }

  /// Goods of a supplier that came in with their order and again with its bill.
  ///
  /// When only a part of an order had been received, a bill made from it added
  /// all its goods once more. That is repaired; this finds the products it
  /// happened to. One that was counted since is right again and left out.
  DataHealthCheck _checkGoodsCountedTwice(
    List<InvoiceModel> invoices,
    List<PurchaseOrderModel> orders,
    List<StockTransactionModel> history,
  ) {
    final findings = <DataHealthFinding>[];
    final byId = {for (final o in orders) o.id: o};
    for (final bill in invoices) {
      if (!bill.isPurchase || bill.isCancelled || !bill.stockDeducted) continue;
      final order = byId[bill.linkedPurchaseOrderId];
      if (order == null || order.originInvoiceId == bill.id) continue;
      final ofOrder = 'PO #${shortOrderId(order.id)}';
      for (final id in {for (final line in bill.items) line.productId}) {
        if (id.isEmpty) continue;
        var withOrder = 0;
        var withBill = 0;
        DateTime? last;
        DateTime? counted;
        for (final row in history) {
          if (row.productId != id) continue;
          if (row.type == TransactionType.adjustment) {
            if (counted == null || row.date.isAfter(counted)) {
              counted = row.date;
            }
            continue;
          }
          if (row.type != TransactionType.stockIn) continue;
          final own = isStockReasonOf(bill, row.reason);
          if (!own && row.reason != ofOrder) continue;
          own ? withBill += row.quantity : withOrder += row.quantity;
          if (last == null || row.date.isAfter(last)) last = row.date;
        }
        final twice = math.min(withOrder, withBill);
        if (twice <= 0) continue;
        if (counted != null && counted.isAfter(last!)) continue;
        final name = bill.items.firstWhere((l) => l.productId == id);
        findings.add(
          DataHealthFinding(
            checkId: 'goods_counted_twice',
            title: 'Goods counted twice',
            detail:
                '${name.productName}: $twice came in with an order of '
                '${bill.vendorName}, and again with its bill '
                '${bill.invoiceNumber}.',
            remedy: 'Count this product and write down how many there are.',
            severity: DataHealthSeverity.critical,
            entityType: 'Product',
            entityId: id,
            entityName: name.productName,
          ),
        );
      }
    }
    return DataHealthCheck(
      id: 'goods_counted_twice',
      label: 'Goods came in only once',
      description: 'No delivery is counted with its order and with its bill.',
      findings: findings,
    );
  }

  /// Hold documents that still reserve stock the product no longer records.
  ///
  /// The signature of two now-fixed bugs. Editing a product wrote the whole
  /// model back, and the edit form never populated `heldQuantity` — so a
  /// threshold change set it to 0 while the hold documents stayed `active`,
  /// releasing reserved stock for someone else to sell. Renaming a location
  /// migrated `locationQuantities` but not `heldLocationQuantities`, stranding
  /// every reservation at a name that held nothing.
  ///
  /// Both write paths are fixed; this finds workspaces already carrying the
  /// damage, where the fix cannot tell what the right figure was.
  DataHealthCheck _checkHoldsWithoutReservation(
    List<StockHoldModel> holds,
    List<ProductModel> products,
  ) {
    final findings = <DataHealthFinding>[];
    final byId = {for (final p in products) p.id: p};

    // What the hold documents say is reserved, per product.
    final reservedByProduct = <String, int>{};
    for (final h in holds) {
      final active =
          h.status == StockHoldStatus.active ||
          h.status == StockHoldStatus.partiallyConsumed;
      if (!active || h.remainingQuantity <= 0) continue;
      reservedByProduct[h.productId] =
          (reservedByProduct[h.productId] ?? 0) + h.remainingQuantity;
    }

    reservedByProduct.forEach((productId, reserved) {
      final p = byId[productId];
      // A hold on a deleted product is already reported by _checkOrphanedHolds.
      if (p == null) return;
      if (p.heldQuantity >= reserved) return;
      findings.add(
        DataHealthFinding(
          checkId: 'hold_not_reserved',
          title: 'Kept-aside stock the product does not show',
          detail:
              '${p.name}: $reserved unit(s) are kept aside, but the product shows only ${p.heldQuantity}. '
              'Someone could sell them twice.',
          remedy:
              'Free that kept-aside stock and keep it aside again. Then count '
              'this product.',
          severity: DataHealthSeverity.critical,
          entityType: 'Product',
          entityId: p.id,
          entityName: p.name,
        ),
      );
    });

    return DataHealthCheck(
      id: 'hold_not_reserved',
      label: 'Kept-aside stock matches',
      description: 'Every product shows its kept-aside stock correctly.',
      findings: findings,
    );
  }

  /// Invoices credited or paid beyond their total.
  ///
  /// Recording a payment ignored `creditedAmount`, so a credited invoice could
  /// be paid in full as well — the workspace over-collected and the credit note
  /// was silently annihilated. The payment path now subtracts it; this reports
  /// documents where that already happened, because the money has to be
  /// reconciled by hand.
  DataHealthCheck _checkOverCreditedInvoices(
    List<InvoiceModel> invoices,
    String symbol,
  ) {
    final findings = <DataHealthFinding>[];
    // Money handed back for returned goods. The bill keeps what was paid at
    // first, so without this every refund looked like money taken twice.
    final givenBack = <String, double>{};
    for (final note in invoices) {
      if (!(note.isCreditNote || note.isDebitNote)) continue;
      if (note.isCancelled || note.isDraft) continue;
      final paid = note.payments.fold(0.0, (sum, p) => sum + p.amount);
      givenBack[note.creditedInvoiceId] =
          (givenBack[note.creditedInvoiceId] ?? 0) + paid;
    }
    for (final inv in invoices) {
      if (inv.isCancelled || inv.isDraft) continue;
      final settled =
          inv.amountPaid + inv.creditedAmount - (givenBack[inv.id] ?? 0);
      if (settled <= inv.grandTotal + 0.01) continue;
      findings.add(
        DataHealthFinding(
          checkId: 'invoice_over_settled',
          title: 'Invoice paid more than its total',
          detail:
              '${inv.invoiceNumber}: ${Money.withSymbol(symbol, inv.amountPaid)} paid '
              'plus ${Money.withSymbol(symbol, inv.creditedAmount)} credited against a '
              'total of ${Money.withSymbol(symbol, inv.grandTotal)}.',
          remedy:
              'Refund the extra money, or cancel the credit note that was made twice.',
          severity: DataHealthSeverity.critical,
          entityType: 'Invoice',
          entityId: inv.id,
          entityName: inv.invoiceNumber,
        ),
      );
    }
    return DataHealthCheck(
      id: 'invoice_over_settled',
      label: 'No invoice is paid too much',
      description: 'No invoice has more paid than its total.',
      findings: findings,
    );
  }

  static const String slipOnBills = 'slip_on_bills';
  static const String khataAddsUp = 'khata_adds_up';

  /// A money slip and the bills it paid are written in one step. A copy of the app
  /// from before there were slips can still write the payments of a bill as it
  /// knew them, and leave one out or bring one back.
  DataHealthCheck _checkSlipsOnBills(
    List<InvoiceModel> invoices,
    Iterable<ReceiptModel> slips,
    String symbol,
  ) {
    final bills = {for (final bill in invoices) bill.id: bill};
    final findings = <DataHealthFinding>[];
    final letGo = <String, int>{};
    void add(
      ReceiptModel slip,
      ReceiptPart part, {
      required String title,
      required String detail,
      required String remedy,
    }) {
      final known = slip.partyId.isNotEmpty;
      final customer = slip.side == KhataSide.customer;
      findings.add(
        DataHealthFinding(
          checkId: slipOnBills,
          title: title,
          detail: detail,
          remedy: remedy,
          severity: DataHealthSeverity.critical,
          entityType: known
              ? customer
                    ? 'Customer'
                    : 'Vendor'
              : 'Invoice',
          entityId: known ? slip.partyId : part.billId,
          entityName: known ? slip.partyName : part.number,
        ),
      );
    }

    for (final slip in slips) {
      final what =
          '${Money.short(symbol, slip.amount)} of ${shortDay(slip.date)}';
      const again =
          'tap that line, press "This was wrong", and write the money again.';
      for (final part in slip.spread) {
        if (part.isOld) continue;
        final bill = bills[part.billId];
        final stands = <String, int>{
          for (final p in bill?.payments ?? const <PaymentRecord>[])
            if (part.paymentIds.contains(p.id)) p.id: toPaise(p.amount),
        };
        final there = stands.values.fold(0, (all, paise) => all + paise);
        if (!slip.stands) {
          if (there == 0) continue;
          add(
            slip,
            part,
            title: 'Money that was taken back still counts',
            detail:
                '${slip.partyName}: the slip of $what is struck through, but '
                'bill ${part.number} still counts '
                '${Money.short(symbol, fromPaise(there))} of it as paid.',
            remedy:
                'Add ${Money.short(symbol, fromPaise(there))} to the old '
                'balance in their khata, so that it is asked for.',
          );
          continue;
        }
        letGo[part.billId] = (letGo[part.billId] ?? 0) + toPaise(part.letGo);
        if (bill == null) {
          add(
            slip,
            part,
            title: 'Money for a bill that is gone',
            detail:
                '${slip.partyName}: ${Money.short(symbol, part.paid)} from the '
                'slip of $what was for bill ${part.number}, and that bill is '
                'not there any more.',
            remedy: 'Look at the slip in their khata and at your paper bill.',
          );
          continue;
        }
        final missing = toPaise(part.paid) - there;
        if (missing <= 0) continue;
        add(
          slip,
          part,
          title: 'Money that is not on its bill',
          detail:
              '${slip.partyName}: ${Money.short(symbol, fromPaise(missing))} '
              'from the slip of $what is not on bill ${part.number}. The bill '
              'asks for it again.',
          remedy: 'Open their khata, $again',
        );
      }
    }
    for (final MapEntry(key: id, value: paise) in letGo.entries) {
      final bill = bills[id];
      if (bill == null || paise <= toPaise(bill.letGoAmount)) continue;
      // Goods came back since then. It is settled, and asks for nothing.
      if (bill.outstanding <= 0) continue;
      final more = Money.short(
        symbol,
        fromPaise(paise - toPaise(bill.letGoAmount)),
      );
      findings.add(
        DataHealthFinding(
          checkId: slipOnBills,
          title: 'Let go, but the bill still asks for it',
          detail:
              'Bill ${bill.invoiceNumber} of ${bill.partyName}: $more was let '
              'go on a slip, and the bill does not know of it.',
          remedy: 'Open the bill, take the money, and let it go once more.',
          severity: DataHealthSeverity.warning,
          entityType: 'Invoice',
          entityId: bill.id,
          entityName: bill.invoiceNumber,
        ),
      );
    }
    return DataHealthCheck(
      id: slipOnBills,
      label: 'Money slips are on their bills',
      description: 'Every bill has the money that its slips say.',
      findings: findings,
    );
  }

  /// What a khata says is left of the old balance and what is kept must follow from
  /// its slips. When it does not, the page begins with a line "From before" that
  /// nobody can explain to the customer.
  DataHealthCheck _checkKhatasAddUp(
    List<InvoiceModel> invoices,
    Iterable<KhataModel> khatas,
    Iterable<ReceiptModel> slips,
    String symbol,
  ) {
    final papers = <(KhataSide, String), List<InvoiceModel>>{};
    for (final paper in invoices) {
      final side = paper.isVendorSide
          ? KhataSide.supplier
          : paper.isSales || paper.isCreditNote
          ? KhataSide.customer
          : null;
      if (side == null) continue;
      (papers[(side, OweBook.keyOf(paper))] ??= []).add(paper);
    }
    final own = <(KhataSide, String), List<ReceiptModel>>{};
    for (final slip in slips) {
      // A name without a record has no khata, and its slips are on its bills.
      if (slip.partyId.isEmpty) continue;
      (own[(slip.side, slip.partyId)] ??= []).add(slip);
    }
    final books = {for (final k in khatas) (k.side, k.partyId): k};
    final findings = <DataHealthFinding>[];
    for (final key in {...books.keys, ...own.keys}) {
      final book = books[key];
      final receipts = own[key] ?? const <ReceiptModel>[];
      final gap = khataLines(
        papers: papers[key] ?? const [],
        receipts: receipts,
        khata: book,
      ).where((line) => line.kind == KhataLineKind.forward).firstOrNull;
      if (gap == null) continue;
      final (side, id) = key;
      final name = (book?.partyName ?? '').isNotEmpty
          ? book!.partyName
          : receipts.firstOrNull?.partyName ?? '';
      final amount = Money.short(symbol, fromPaise(gap.counts.abs()));
      final customer = side == KhataSide.customer;
      findings.add(
        DataHealthFinding(
          checkId: khataAddsUp,
          title: 'A khata that does not add up',
          detail: gap.counts > 0
              ? '$name: $amount of what is left to pay has no bill and no slip '
                    'behind it.'
              : '$name: $amount less is left to pay than the bills and slips '
                    'say.',
          remedy: customer
              ? 'Go through the khata with them, then put the old balance '
                    'right.'
              : 'Compare it with their paper, then put the old balance right.',
          severity: DataHealthSeverity.warning,
          entityType: customer ? 'Customer' : 'Vendor',
          entityId: id,
          entityName: name,
        ),
      );
    }
    return DataHealthCheck(
      id: khataAddsUp,
      label: 'Every khata adds up',
      description: 'Every rupee in a khata has its bill or its slip.',
      findings: findings,
    );
  }

  /// heldQuantity above the on-hand count means availableQuantity clamps to 0
  /// and the product looks unsellable. Damage/transfer/adjustment used to skip
  /// the held guard, which is how this arises.
  DataHealthCheck _checkHeldExceedsOnHand(List<ProductModel> products) {
    final findings = <DataHealthFinding>[];
    for (final p in products) {
      if (p.heldQuantity > p.quantity) {
        findings.add(
          DataHealthFinding(
            checkId: 'held_exceeds_on_hand',
            title: 'More stock kept aside than you have',
            detail:
                '${p.name}: ${p.heldQuantity} kept aside, but you have only ${p.quantity}.',
            remedy:
                'Free the extra kept-aside stock, then count this product in each place.',
            severity: DataHealthSeverity.critical,
            entityType: 'Product',
            entityId: p.id,
            entityName: p.name,
          ),
        );
      }
    }
    return DataHealthCheck(
      id: 'held_exceeds_on_hand',
      label: 'Kept-aside stock is within your stock',
      description: 'Kept-aside stock is never more than what you have.',
      findings: findings,
    );
  }

  /// The headline total must equal the sum of the per-location buckets. A
  /// mismatch is the signature of a write that updated one and not the other.
  DataHealthCheck _checkQuantityMatchesLocations(List<ProductModel> products) {
    final findings = <DataHealthFinding>[];
    for (final p in products) {
      final summed = p.locationQuantities.values.fold<int>(0, (a, b) => a + b);
      if (summed != p.quantity) {
        findings.add(
          DataHealthFinding(
            checkId: 'quantity_location_mismatch',
            title: 'Total does not match its places',
            detail:
                '${p.name}: total says ${p.quantity}, its places add up to '
                '$summed.',
            remedy: 'Count this product again to fix both numbers.',
            severity: DataHealthSeverity.critical,
            entityType: 'Product',
            entityId: p.id,
            entityName: p.name,
          ),
        );
      }
    }
    return DataHealthCheck(
      id: 'quantity_location_mismatch',
      label: 'Totals match the places',
      description: 'Each product total equals the sum of its places.',
      findings: findings,
    );
  }

  /// A reservation booked against a location that holds no stock. The
  /// unassigned (product-level) bucket is legitimately location-less and is
  /// checked against the product total instead.
  DataHealthCheck _checkHeldWithoutStock(List<ProductModel> products) {
    final findings = <DataHealthFinding>[];
    for (final p in products) {
      for (final entry in p.heldLocationQuantities.entries) {
        if (entry.value <= 0) continue;
        if (entry.key == kUnassignedHoldLocation) {
          if (entry.value > p.quantity) {
            findings.add(
              DataHealthFinding(
                checkId: 'held_without_stock',
                title:
                    'Kept-aside stock without a place is more than your stock',
                detail:
                    '${p.name}: ${entry.value} kept aside without a place, but you have only ${p.quantity}.',
                remedy: 'Free the kept-aside stock that has no place.',
                severity: DataHealthSeverity.critical,
                entityType: 'Product',
                entityId: p.id,
                entityName: p.name,
              ),
            );
          }
          continue;
        }
        final onHand = p.locationQuantities[entry.key] ?? 0;
        if (entry.value > onHand) {
          findings.add(
            DataHealthFinding(
              checkId: 'held_without_stock',
              title: 'Stock is kept aside where there is none',
              detail:
                  '${p.name} at ${entry.key}: ${entry.value} kept aside, but only $onHand there.',
              remedy:
                  'Free the kept-aside stock at ${entry.key}, or move stock there.',
              severity: DataHealthSeverity.critical,
              entityType: 'Product',
              entityId: p.id,
              entityName: p.name,
            ),
          );
        }
      }
    }
    return DataHealthCheck(
      id: 'held_without_stock',
      label: 'Kept-aside stock is really there',
      description: 'Stock is kept aside only where you have it.',
      findings: findings,
    );
  }

  /// Names of places with a sign in them that an Excel file needs for itself:
  /// "Shop:12, Godown:3" is one box there. Written out and read back in, such a
  /// place would come back as another one.
  DataHealthCheck _checkSuspiciousLocationNames(List<ProductModel> products) {
    final findings = <DataHealthFinding>[];
    final seen = <String>{};
    const bad = [',', ';', ':'];
    for (final p in products) {
      for (final loc in {
        ...p.locationQuantities.keys,
        ...p.heldLocationQuantities.keys,
      }) {
        if (loc == kUnassignedHoldLocation) continue;
        if (!bad.any(loc.contains)) continue;
        if (!seen.add(loc)) continue;
        findings.add(
          DataHealthFinding(
            checkId: 'unsafe_location_name',
            title: 'A place has a sign in its name that Excel needs',
            detail:
                'The name "$loc" has , ; or : in it. In an Excel file these signs '
                'part one place from the next, so its stock could come back under '
                'another name.',
            remedy:
                'Open Your shelves, Places, and give it a name without them.',
            severity: DataHealthSeverity.warning,
            entityType: 'Location',
            entityId: loc,
            entityName: loc,
          ),
        );
      }
    }
    return DataHealthCheck(
      id: 'unsafe_location_name',
      label: 'Names of places fit into Excel',
      description: 'No place has , ; or : in its name.',
      findings: findings,
    );
  }

  /// Active reservations whose product or originating order is gone or
  /// cancelled. These quietly subtract from available stock forever.
  DataHealthCheck _checkOrphanedHolds(
    List<StockHoldModel> holds,
    List<ProductModel> products,
    List<SalesOrderModel> salesOrders,
  ) {
    final findings = <DataHealthFinding>[];
    final productIds = {for (final p in products) p.id};
    final orderById = {for (final o in salesOrders) o.id: o};

    for (final h in holds) {
      final active =
          h.status == StockHoldStatus.active ||
          h.status == StockHoldStatus.partiallyConsumed;
      if (!active || h.remainingQuantity <= 0) continue;

      if (!productIds.contains(h.productId)) {
        findings.add(
          DataHealthFinding(
            checkId: 'orphaned_hold',
            title: 'Stock kept aside for a deleted product',
            detail:
                '${h.remainingQuantity} unit(s) still kept aside for "${h.productName}", which is deleted.',
            remedy: 'Free this stock.',
            severity: DataHealthSeverity.warning,
            entityType: 'StockHold',
            entityId: h.id,
            entityName: h.productName,
          ),
        );
        continue;
      }

      if (h.sourceType == StockHoldSourceType.salesOrder &&
          h.sourceId.isNotEmpty) {
        final order = orderById[h.sourceId];
        if (order == null) {
          findings.add(
            DataHealthFinding(
              checkId: 'orphaned_hold',
              title: 'Stock kept aside for a deleted order',
              detail:
                  '${h.productName}: ${h.remainingQuantity} unit(s) kept aside for an order that is deleted.',
              remedy: 'Free this stock.',
              severity: DataHealthSeverity.warning,
              entityType: 'StockHold',
              entityId: h.id,
              entityName: h.productName,
            ),
          );
        } else if (order.status == SOStatus.cancelled) {
          findings.add(
            DataHealthFinding(
              checkId: 'orphaned_hold',
              title: 'Stock kept aside for a cancelled order',
              detail:
                  '${h.productName}: ${h.remainingQuantity} unit(s) still kept aside for a cancelled order.',
              remedy: 'Free this stock.',
              severity: DataHealthSeverity.warning,
              entityType: 'StockHold',
              entityId: h.id,
              entityName: h.productName,
            ),
          );
        }
      }
    }
    return DataHealthCheck(
      id: 'orphaned_hold',
      label: 'No kept-aside stock is left behind',
      description: 'All kept-aside stock belongs to a real product and order.',
      findings: findings,
    );
  }

  /// Invoices that moved stock for a product that has since been deleted —
  /// cancelling one can no longer reverse it.
  DataHealthCheck _checkInvoiceProductRefs(
    List<InvoiceModel> invoices,
    List<ProductModel> products,
  ) {
    final findings = <DataHealthFinding>[];
    final productIds = {for (final p in products) p.id};
    for (final inv in invoices) {
      if (!inv.stockDeducted || inv.isCancelled || inv.isCreditNote) continue;
      final missing = inv.items
          .where(
            (i) => i.productId.isNotEmpty && !productIds.contains(i.productId),
          )
          .map((i) => i.productName.isNotEmpty ? i.productName : i.productId)
          .toSet();
      if (missing.isEmpty) continue;
      findings.add(
        DataHealthFinding(
          checkId: 'invoice_missing_product',
          title: 'Invoice references a deleted product',
          detail:
              '${inv.invoiceNumber} moved stock of ${missing.join(', ')}, but that product is deleted. If you '
              'cancel it, the stock cannot come back.',
          remedy:
              'Add the product again, or change stock by hand if you cancel this '
              'invoice.',
          severity: DataHealthSeverity.warning,
          entityType: 'Invoice',
          entityId: inv.id,
          entityName: inv.invoiceNumber,
        ),
      );
    }
    return DataHealthCheck(
      id: 'invoice_missing_product',
      label: 'Invoice products are all there',
      description: 'The products on every invoice are still in your list.',
      findings: findings,
    );
  }
}
