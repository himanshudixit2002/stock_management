import '../models/product_model.dart';
import 'category_tree.dart';
import 'parse_helpers.dart';

/// Where in a place a thing stands: rack A, the third board from the floor, is
/// "A3". Or in words: "Behind the counter".
///
/// Said once for a shelf, it holds for all that stands on it; a product that
/// stands elsewhere has its own. It is never asked for and stops nothing: a rack
/// that is not known is not shown.

/// As stored on a category and on a product: `{'Shop': 'A3'}`.
Map<String, String> racksFrom(Object? stored) => {
  for (final MapEntry(key: place, value: rack) in safeMap(stored).entries)
    if (safeString(rack).trim() case final rack when rack.isNotEmpty)
      place: rack,
};

final _code = RegExp(r'^([A-Z]{1,2})(\d{1,2})$');

/// "A3" and not "Behind the counter".
bool isRackCode(String rack) => _code.hasMatch(rack);

/// "Rack A3", "Behind the counter".
String rackSaid(String rack) => isRackCode(rack) ? 'Rack $rack' : rack;

/// "Shop, rack A3", "Shop, behind the counter".
String placeAndRack(String place, String rack) {
  if (rack.isEmpty) return place;
  final said = rackSaid(rack);
  return '$place, ${said[0].toLowerCase()}${said.substring(1)}';
}

/// [said] as it is kept: "a 3" is "A3", other words stay as they are.
String rackAsWritten(String said) {
  final words = said.trim().replaceAll(RegExp(r'\s+'), ' ');
  final code = words.replaceAll(RegExp(r'[\s\-]'), '').toUpperCase();
  return isRackCode(code) ? code : words;
}

/// As one walks through a shop: rack by rack, each from the floor up, then what
/// was said in words, then what nobody said.
int compareRacks(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty || b.isEmpty) return a.isEmpty ? 1 : -1;
  final (x, y) = (_code.firstMatch(a), _code.firstMatch(b));
  if (x == null || y == null) {
    if (x == null && y == null)
      return a.toLowerCase().compareTo(b.toLowerCase());
    return x == null ? 1 : -1;
  }
  final (p, q) = (x.group(1)!, y.group(1)!);
  // "AA" stands behind "Z".
  final order = p.length != q.length ? p.length - q.length : p.compareTo(q);
  return order != 0 ? order : int.parse(x.group(2)!) - int.parse(y.group(2)!);
}

/// [things] in the order one passes them, so that a list is walked once.
List<T> inWalkingOrder<T>(Iterable<T> things, String Function(T thing) rackOf) {
  final at = [for (final (i, t) in things.indexed) (rackOf(t), i, t)];
  at.sort((a, b) {
    final order = compareRacks(a.$1, b.$1);
    return order != 0 ? order : a.$2 - b.$2;
  });
  return [for (final (_, _, thing) in at) thing];
}

extension ProductRack on ProductModel {
  /// The rack it stands on in [place]: its own, or that of its shelf. Empty when
  /// nobody said it.
  String rackAt(String place) =>
      racks[place] ?? CategoryTree.now.rackOf(categoryId, place);
}
