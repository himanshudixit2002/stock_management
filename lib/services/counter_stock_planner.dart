import 'dart:math' as math;

import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/stock_places.dart';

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
    this.kept = 0,
    this.elsewhere = const {},
  });

  final String productId;
  final String productName;
  final String location;
  final int needed;
  final int available;

  /// How many more stand there with the name of somebody else on them.
  final int kept;

  /// Where else some are free, the most first.
  final Map<String, int> elsewhere;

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
    this.kept = const {},
    this.keptUsed = const {},
    this.lentUsed = const {},
  });

  final Map<String, int> locationQuantities;
  final List<PlannedStockOut> movements;
  final List<StockShortage> shortages;

  /// What is still kept aside afterwards, by the place it is kept at.
  final Map<String, int> kept;

  /// How many of those kept aside for this very bill were taken, by the place
  /// they were kept at.
  final Map<String, int> keptUsed;

  /// The same for those that are kept for somebody else and go all the same.
  final Map<String, int> lentUsed;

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
///  * goods on the way are not sold: they are not at the counter. See
///    [isShelf];
///  * stock recorded with no location at all counts as being at
///    [defaultLocation], and is written back that way. It used to be offered
///    for sale and then refused as out of stock;
///  * with [allowShort] the missing units are entered as a correction before
///    they leave, so a wrong count never makes stock negative;
///  * [own] is what is kept aside for this very bill, by the place it is kept at:
///    the goods of its order, or of a name slip. They go first, from where they
///    were put, and only then what is free;
///  * [lent] is kept for others who have to wait: somebody with the right to
///    decide said it may go. It goes last, and only for what is missing.
ProductStockPlan planCounterStock({
  required String productId,
  required String productName,
  required Map<String, dynamic> productData,
  required List<StockDemand> demands,
  required String defaultLocation,
  bool allowShort = false,
  Map<String, int> own = const {},
  Map<String, int> lent = const {},
}) {
  final onHand = countsOf(productData['locationQuantities']);
  final held = countsOf(productData['heldLocationQuantities']);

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
    final location = PlaceNames.now.of(
      demand.location.trim().isEmpty ? defaultLocation : demand.location.trim(),
    );
    wanted[location] = (wanted[location] ?? 0) + demand.quantity;
  }

  final shortages = <StockShortage>[];
  final leaving = <String, int>{};
  final corrected = <String, int>{};
  void leave(String place, int many) {
    leaving[place] = (leaving[place] ?? 0) + many;
    final left = (onHand[place] ?? 0) - many;
    if (left > 0) {
      onHand[place] = left;
    } else {
      onHand.remove(place);
    }
  }

  /// Takes up to [most] of [kept] for a line that leaves [location], and gives
  /// back how many it were.
  int takeKept(
    Map<String, int> kept,
    Map<String, int> used,
    String location,
    int most,
  ) {
    var open = most;
    void take(String bucket, String place, int most) {
      // Never more than really stands there, or than the product says is kept.
      final many = math.min(
        math.min(most, kept[bucket] ?? 0),
        math.min(held[bucket] ?? 0, onHand[place] ?? 0),
      );
      if (many <= 0) return;
      kept[bucket] = kept[bucket]! - many;
      used[bucket] = (used[bucket] ?? 0) + many;
      final rest = held[bucket]! - many;
      rest > 0 ? held[bucket] = rest : held.remove(bucket);
      leave(place, many);
      open -= many;
    }

    final buckets = kept.keys.toList();
    take(location, location, open);
    for (final place in buckets) {
      if (place != location && isShelf(place) && onHand.containsKey(place)) {
        take(place, place, open);
      }
    }
    // Kept without a place, or promised on the road and taken in since. They
    // leave from where the bill says, as far as nobody else's stand there.
    for (final bucket in buckets) {
      if (isShelf(bucket) && onHand.containsKey(bucket)) continue;
      final here = (onHand[location] ?? 0) - (held[location] ?? 0);
      if (!isShelf(location) || here <= 0) break;
      final onTheRoad = isShelf(bucket) ? 0 : onHand[bucket] ?? 0;
      final arrived = (held[bucket] ?? 0) - onTheRoad;
      take(bucket, location, math.min(open, math.min(here, arrived)));
    }
    return most - open;
  }

  final mine = countsOf(own);
  final theirs = countsOf(lent);
  final used = <String, int>{};
  final lentUsed = <String, int>{};

  for (final MapEntry(key: location, value: needed) in wanted.entries) {
    var open = needed;
    open -= takeKept(mine, used, location, open);
    if (open == 0) continue;

    if (theirs.isNotEmpty) {
      final short = open - freeAtPlace(onHand, held, location);
      if (short > 0) open -= takeKept(theirs, lentUsed, location, short);
      if (open == 0) continue;
    }

    final here = onHand[location] ?? 0;
    // A counter from before could sell out of a parcel nobody had opened. When
    // its bill comes in later, those goods are gone from the parcel.
    final free = allowShort && !isShelf(location)
        ? here
        : freeAtPlace(onHand, held, location);

    final missing = math.max(0, open - free);
    if (missing > 0 && !allowShort) {
      final others = {
        for (final place in onHand.keys)
          if (place != location && freeAtPlace(onHand, held, place) > 0)
            place: freeAtPlace(onHand, held, place),
      }.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      shortages.add(
        StockShortage(
          productId: productId,
          productName: productName,
          location: location,
          needed: needed,
          available: needed - open + free,
          kept: isShelf(location) ? math.max(0, here - free) : 0,
          elsewhere: Map.fromEntries(others),
        ),
      );
      continue;
    }

    if (missing > 0) {
      corrected[location] = (corrected[location] ?? 0) + missing;
      onHand[location] = here + missing;
    }
    leave(location, open);
  }

  return ProductStockPlan(
    locationQuantities: onHand,
    movements: [
      for (final MapEntry(key: place, value: many) in leaving.entries)
        PlannedStockOut(
          location: place,
          quantity: many,
          correction: corrected[place] ?? 0,
        ),
    ],
    shortages: shortages,
    kept: held,
    keptUsed: used,
    lentUsed: lentUsed,
  );
}
