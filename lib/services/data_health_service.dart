import '../models/product_model.dart';
import '../models/stock_hold_model.dart';
import '../models/invoice_model.dart';
import '../models/sales_order_model.dart';
import '../utils/currency.dart';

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

  const DataHealthFinding({
    required this.checkId,
    required this.title,
    required this.detail,
    required this.remedy,
    required this.severity,
    this.entityType = '',
    this.entityId = '',
    this.entityName = '',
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
    String symbol = Money.fallbackSymbol,
  }) {
    return [
      _checkHeldExceedsOnHand(products),
      _checkQuantityMatchesLocations(products),
      _checkHeldWithoutStock(products),
      _checkSuspiciousLocationNames(products),
      _checkOrphanedHolds(holds, products, salesOrders),
      _checkInvoiceProductRefs(invoices, products),
      _checkHoldsWithoutReservation(holds, products),
      _checkOverCreditedInvoices(invoices, symbol),
    ];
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
      if (!note.isCreditNote || note.isCancelled || note.isDraft) continue;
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
            title: 'Total does not match its locations',
            detail:
                '${p.name}: total says ${p.quantity}, locations add up to '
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
      description: 'Each product total equals the sum of its locations.',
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

  /// Location names that Firestore would read as a field path. Stock written
  /// to these under the old dotted-path code silently vanished; a name like
  /// this surviving in the data means it needs renaming before it is used
  /// again.
  DataHealthCheck _checkSuspiciousLocationNames(List<ProductModel> products) {
    final findings = <DataHealthFinding>[];
    final seen = <String>{};
    const bad = ['.', '/', '~', '*', '[', ']'];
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
            title: 'Place name has a sign that cannot be used',
            detail:
                'The name "$loc" has a sign that cannot be used. Some stock saved '
                'here may be lost.',
            remedy:
                'Change the name of this place in Warehouse Zones, move its stock '
                'to the new name and count it again.',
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
      label: 'Location names are safe',
      description: 'No location name contains . / ~ * [ ]',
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
            remedy: 'Release this hold.',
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
              remedy: 'Release this hold.',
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
              remedy: 'Release this hold to free the stock.',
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
      if (!inv.stockDeducted || inv.isCancelled) continue;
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
