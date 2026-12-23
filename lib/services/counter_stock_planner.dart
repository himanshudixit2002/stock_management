import 'dart:math' as math;

import '../models/product_model.dart' show kUnassignedHoldLocation;
import '../utils/parse_helpers.dart';

/// Units of one product leaving one location.
class StockDemand {
  const StockDemand({required this.location, required this.quantity});

  final String location;
  final int quantity;
}

/// Why a product could not cover what the bill asked of it.
class StockShortage {
  const StockShortage({
    required this.productId,
    required this.productName,
    required this.location,
    required this.needed,
    required this.available,
  });

  final String productId;
  final String productName;
  final String location;
  final int needed;
  final int available;

  int get missing => needed - available;
}

/// One stock-out row to write, with any count correction that has to precede
/// it so the ledger still adds up.
class PlannedStockOut {
  const PlannedStockOut({
    required this.location,
    required this.quantity,
    this.correction = 0,
  });

  final String location;
  final int quantity;

  /// Units the shop turned out to have beyond its records. Zero unless the
  /// owner allows selling past the recorded stock.
  final int correction;
}

/// What one product's document looks like after the sale.
class ProductStockPlan {
  const ProductStockPlan({
    required this.locationQuantities,
    required this.movements,
    required this.shortages,
  });

  final Map<String, int> locationQuantities;
  final List<PlannedStockOut> movements;
  final List<StockShortage> shortages;

  int get quantity =>
      locationQuantities.values.fold(0, (total, value) => total + value);
}

/// Works out a product's stock after [demands] leave it.
///
/// Pure, so the rules a sale depends on can be tested without a database:
///
///  * units on hold are never touched. The counter used to consume manual
///    holds first, so a walk-in could be sold the piece kept aside for
///    somebody else while free stock sat next to it;
///  * stock recorded with no location at all counts as being at
///    [defaultLocation], and is written back that way. It used to be offered
///    for sale and then refused as out of stock;
///  * with [allowShort] the missing units are entered as a correction before
///    they leave, so a wrong count never makes stock negative.
ProductStockPlan planCounterStock({
  required String productId,
  required String productName,
  required Map<String, dynamic> productData,
  required List<StockDemand> demands,
  required String defaultLocation,
  bool allowShort = false,
}) {
  final onHand = _positiveCounts(productData['locationQuantities']);
  final held = _positiveCounts(productData['heldLocationQuantities']);

  if (onHand.isEmpty) {
    final unlocated = safeInt(productData['quantity']);
    final legacyLocation = safeString(productData['location']).trim();
    if (unlocated > 0) {
      onHand[legacyLocation.isEmpty ? defaultLocation : legacyLocation] =
          unlocated;
    }
  }

  // Two lines can name the same place (one discounted, one not).
  final wanted = <String, int>{};
  for (final demand in demands) {
    if (demand.quantity <= 0) continue;
    final location = demand.location.trim().isEmpty
        ? defaultLocation
        : demand.location.trim();
    wanted[location] = (wanted[location] ?? 0) + demand.quantity;
  }

  final movements = <PlannedStockOut>[];
  final shortages = <StockShortage>[];
  final heldAnywhere = held[kUnassignedHoldLocation] ?? 0;

  for (final MapEntry(key: location, value: needed) in wanted.entries) {
    final here = onHand[location] ?? 0;
    final freeHere = math.max(0, here - (held[location] ?? 0));
    // A hold with no location reserves units wherever they are, so what this
    // location may give up is also capped by the product as a whole.
    final totalOnHand = onHand.values.fold(0, (total, value) => total + value);
    final totalHeld = held.values.fold(0, (total, value) => total + value);
    final free = heldAnywhere > 0
        ? math.min(freeHere, math.max(0, totalOnHand - totalHeld))
        : freeHere;

    final missing = math.max(0, needed - free);
    if (missing > 0 && !allowShort) {
      shortages.add(
        StockShortage(
          productId: productId,
          productName: productName,
          location: location,
          needed: needed,
          available: free,
        ),
      );
      continue;
    }

    movements.add(
      PlannedStockOut(
        location: location,
        quantity: needed,
        correction: missing,
      ),
    );
    final left = here + missing - needed;
    if (left > 0) {
      onHand[location] = left;
    } else {
      onHand.remove(location);
    }
  }

  return ProductStockPlan(
    locationQuantities: onHand,
    movements: movements,
    shortages: shortages,
  );
}

Map<String, int> _positiveCounts(Object? raw) {
  if (raw is! Map) return {};
  final counts = <String, int>{};
  raw.forEach((key, value) {
    final count = safeInt(value);
    if (count > 0) counts[key.toString()] = count;
  });
  return counts;
}
