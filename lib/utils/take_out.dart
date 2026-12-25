import 'dart:math' as math;

import 'bill_places.dart' show GoodsAtPlace;
import 'place_names.dart';
import 'stock_places.dart';

int piecesIn(Map<String, int> counts) =>
    counts.values.fold(0, (all, n) => all + n);

/// How many of [product] stand on a shelf, kept aside for nobody.
int freePiecesOf(Map<String, dynamic> product) => freeOnShelves(
  countsOf(product['locationQuantities']),
  countsOf(product['heldLocationQuantities']),
);

/// Takes goods that came in out of [product] again: first where they were put
/// ([moves]), then wherever there are some, because goods get carried to
/// another shelf. What is kept aside for somebody stays, and so does what is on
/// its way or with a worker.
///
/// Gives what is left by place and what left where, or null when not enough is
/// free. [startPlace] stands in for a place nobody wrote down.
({Map<String, int> counts, List<GoodsAtPlace> moves})? takeOut(
  Map<String, dynamic> product,
  List<GoodsAtPlace> moves, {
  required String startPlace,
}) {
  final counts = countsOf(product['locationQuantities']);
  final held = countsOf(product['heldLocationQuantities']);
  var left = moves.fold(0, (all, move) => all + move.quantity);
  if (freePiecesOf(product) < left) return null;

  final out = <String, int>{};
  void take(String place, int most) {
    if (!isShelf(place)) return;
    final free = (counts[place] ?? 0) - (held[place] ?? 0);
    final n = math.min(left, math.min(most, free));
    if (n <= 0) return;
    out[place] = (out[place] ?? 0) + n;
    counts[place] = counts[place]! - n;
    if (counts[place] == 0) counts.remove(place);
    left -= n;
  }

  for (final move in moves) {
    take(shelfOr(move.place, startPlace), move.quantity);
  }
  final rest = counts.keys.toList()
    ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  for (final place in rest) {
    take(place, left);
  }
  if (left > 0) return null;
  return (
    counts: counts,
    moves: [
      for (final MapEntry(key: place, value: n) in out.entries)
        (productId: moves.first.productId, place: place, quantity: n),
    ],
  );
}
