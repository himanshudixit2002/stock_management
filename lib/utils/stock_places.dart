import 'dart:math' as math;

import 'place_names.dart';

/// Where the goods of a parcel are, from leaving one place until somebody takes
/// them in at the next.
const String roadPlace = 'In transit';

/// Where parts are while a worker outside the shop has them.
const String workerPlace = 'At vendor';

/// Places that are no shelf, with what a person reads for them.
///
/// Goods there belong to the shop: they count in its stock, in its value and in
/// what has to be bought. But nobody can sell them, count them, move them or put
/// more beside them. Only a parcel and a job do that. They used to be places like
/// any other, so the counter sold a parcel that nobody had opened, and then the
/// parcel could not be taken in.
///
/// The keys are stored in products and in the history. Never change them.
const Map<String, String> _away = {
  roadPlace: 'On the way',
  workerPlace: 'With a worker',
};

/// Whether goods can stand at [place], so that a person can take them there.
bool isShelf(String place) => !_away.containsKey(place.trim());

/// Whether a place cannot be called [name], because it means the road or the
/// worker, or would be read as one of them.
bool isNameOfAway(String name) {
  final typed = name.trim().toLowerCase();
  return _away.entries.any(
    (away) =>
        away.key.toLowerCase() == typed || away.value.toLowerCase() == typed,
  );
}

/// [place], when goods can stand there, else [otherwise]. For papers from
/// before, which can name the road, or a place by its old name: their goods come
/// back to a shelf there is.
String shelfOr(String place, String otherwise) {
  final named = PlaceNames.now.of(place.trim());
  return named.isEmpty || !isShelf(named) ? otherwise : named;
}

/// What a person reads for a stored place: "On the way", and "Godown → On the
/// way" for what left Godown.
String placeWords(String stored) =>
    stored.split(' → ').map((place) => _away[place] ?? place).join(' → ');

/// How many of [places] stand on a shelf. Given what is kept aside, how much of
/// that is not tied to goods that are away.
int onShelves(Map<String, int> places) {
  var sum = 0;
  places.forEach((place, count) {
    if (count > 0 && isShelf(place)) sum += count;
  });
  return sum;
}

/// How many of what stands on a shelf is kept aside for somebody.
///
/// An order could be promised goods while they were on the way. When they are
/// taken in, they are still promised, and now they stand on a shelf.
int keptOnShelves(Map<String, int> places, Map<String, int> kept) {
  var arrived = 0;
  for (final place in _away.keys) {
    arrived += math.max(0, (kept[place] ?? 0) - (places[place] ?? 0));
  }
  return onShelves(kept) + arrived;
}

/// How many can be taken now: on a shelf, and kept aside for nobody.
int freeOnShelves(Map<String, int> places, Map<String, int> kept) =>
    math.max(0, onShelves(places) - keptOnShelves(places, kept));

/// How many can be taken from [place].
///
/// What is kept aside without saying where stays too, wherever it lies.
int freeAtPlace(Map<String, int> places, Map<String, int> kept, String place) {
  if (!isShelf(place)) return 0;
  final here = (places[place] ?? 0) - (kept[place] ?? 0);
  return math.max(0, math.min(here, freeOnShelves(places, kept)));
}

/// Why nothing can be taken from [place] or put there, when it is no shelf.
String? whyNoShelf(String place) => switch (place.trim()) {
  roadPlace =>
    'These goods are on the way, not in your shop. Open the parcel first.',
  workerPlace =>
    'These goods are with a worker outside. They come back with the job work.',
  _ => null,
};

/// Where the stock of a product stands, for whoever is about to add to it.
///
/// `quantity` is written as the sum of the places. A product from an import can
/// have a quantity and no place at all, and adding 5 to its 20 would have left
/// 5. The 20 are then taken to stand where the new ones go: [bucket].
Map<String, int> placesBeforeAdding(
  Map<String, dynamic>? product,
  String bucket,
) {
  final places = countsOf(product?['locationQuantities']);
  final total = (product?['quantity'] as num?)?.toInt() ?? 0;
  return places.isEmpty && total > 0 ? {bucket: total} : places;
}
