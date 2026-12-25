import '../models/stock_transaction_model.dart';
import 'place_names.dart';
import 'stock_places.dart';

/// How many pieces lie under names that are none of the shop's [places], by that
/// name. The app put goods in a place called "Main" when a bill was cancelled,
/// whether there was one or not, and nobody could sell them from there.
///
/// In a shop without any place the goods say what its places are.
Map<String, int> goodsInNoPlace(
  List<String> places,
  Map<String, int> piecesByPlace,
) => places.isEmpty
    ? const {}
    : {
        for (final MapEntry(key: name, value: pieces) in piecesByPlace.entries)
          if (pieces > 0 && isShelf(name) && !places.contains(name))
            name: pieces,
      };

/// [said] the way the shop writes it: "godown" in a file or from a voice is its
/// "Godown", and not a second place beside it that no list shows.
String placeAsWritten(String said, Iterable<String> places) {
  String plain(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final name = plain(said);
  final there = places.where((p) => plain(p) == name).firstOrNull;
  // A file from before a place got its new name.
  return there ?? PlaceNames.now.meant(said) ?? said.trim();
}

/// Where bills most likely take goods from, in a shop that never said so.
///
/// The place most sales of the last month left from. Before there are sales, a
/// name that sounds like a counter rather than a store room. The alphabet used
/// to decide it, and "Godown" comes before "Shop".
///
/// `sure` when the sales say it so clearly that nobody has to be asked.
({String place, bool sure}) guessMainPlace(
  List<String> places,
  Iterable<StockTransactionModel> history, {
  DateTime? now,
}) {
  if (places.length < 2) {
    return (place: places.firstOrNull ?? '', sure: places.isNotEmpty);
  }
  final since = (now ?? DateTime.now()).subtract(const Duration(days: 30));
  final left = {for (final place in places) place: 0};
  for (final t in history) {
    // Lines, not pieces: one lorry to a customer is one sale, as a biscuit is.
    if (t.wentOut <= 0 || t.date.isBefore(since)) continue;
    final count = left[t.location];
    if (count != null) left[t.location] = count + 1;
  }
  final all = left.values.fold(0, (sum, n) => sum + n);
  if (all > 0) {
    var most = places.first;
    for (final place in places) {
      if (left[place]! > left[most]!) most = place;
    }
    return (place: most, sure: all >= 20 && left[most]! >= all * .75);
  }
  final place =
      places
          .where((p) => _counter.hasMatch(p) && !_storeRoom.hasMatch(p))
          .firstOrNull ??
      places.where((p) => !_storeRoom.hasMatch(p)).firstOrNull ??
      places.first;
  return (place: place, sure: false);
}

/// What a place is, going by its name: how it is drawn.
enum PlaceKind { counter, storeRoom, home }

PlaceKind placeKindOf(String name) => _home.hasMatch(name)
    ? PlaceKind.home
    : _storeRoom.hasMatch(name)
    ? PlaceKind.storeRoom
    : PlaceKind.counter;

final _home = RegExp(r'\bhome\b|\bhouse\b|\bghar\b|घर', caseSensitive: false);

final _counter = RegExp(
  r'shop|counter|showroom|duk[a]+n|outlet|front|dispensary|mart|दुकान|काउंटर',
  caseSensitive: false,
);

/// "Store" alone is in neither list: in one shop it is the counter, in the next
/// the room behind it.
final _storeRoom = RegExp(
  r'godown|gowdown|godam|warehouse|stock ?room|store ?room|\bback|upstairs|'
  r'depot|\bshed\b|attic|\bhome\b|\bhouse\b|\bghar\b|गोदाम|घर',
  caseSensitive: false,
);
