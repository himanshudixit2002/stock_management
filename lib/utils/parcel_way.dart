import '../models/product_model.dart';
import '../models/stock_transaction_model.dart';
import '../models/transfer_order_model.dart';
import 'main_place.dart';
import 'name_order.dart';

/// Goods to pack for whoever has a list of them already.
class ParcelStart {
  const ParcelStart({
    required this.from,
    required this.to,
    required this.lines,
  });

  final String from;
  final String to;
  final List<TransferOrderLine> lines;
}

/// Where the next load most likely leaves, and where it goes. Empty is a place
/// that nobody can guess.
///
/// Mostly it goes the way of the last one. But a phone that stands somewhere
/// sends from there, and a [product] can only leave where it lies.
///
/// [past] has the newest parcel first.
({String from, String to}) usualWay(
  List<String> places, {
  Iterable<TransferOrderModel> past = const [],
  String here = '',
  String main = '',
  ProductModel? product,
}) {
  final ways = [
    for (final p in past)
      if (p.status != TransferOrderStatus.cancelled &&
          places.contains(p.fromLocation) &&
          places.contains(p.toLocation))
        (from: p.fromLocation, to: p.toLocation),
  ];
  final from =
      (product == null ? null : _placeOf(product, places, here)) ??
      (here.isNotEmpty ? here : null) ??
      ways.firstOrNull?.from ??
      places
          .where((p) => p != main && placeKindOf(p) == PlaceKind.storeRoom)
          .firstOrNull ??
      (main.isNotEmpty ? main : places.firstOrNull ?? '');
  final others = places.where((p) => p != from).toList();
  final to =
      ways.where((w) => w.from == from).firstOrNull?.to ??
      (others.contains(main) ? main : null) ??
      others.singleOrNull ??
      '';
  return (from: from, to: to);
}

/// [here] when some of it can leave there, else where the most of it can.
String? _placeOf(ProductModel product, List<String> places, String here) {
  if (here.isNotEmpty && product.availableAtLocation(here) > 0) return here;
  String? most;
  for (final place in {...places, ...product.shelves.keys}) {
    final free = product.availableAtLocation(place);
    if (free <= 0) continue;
    if (most == null || free > product.availableAtLocation(most)) most = place;
  }
  return most;
}

/// What one would most likely pack in [from] for [to].
///
/// First what has run out there: that is why somebody walks to the godown. It
/// counts only when it was sold there or sent there before; most of what lies in
/// a godown is not missing in the shop, and what is packed for it or on its way
/// there comes without being asked for. Then what goes this way often.
({List<ProductModel> runOut, List<ProductModel> often}) likelyGoods(
  Iterable<ProductModel> products, {
  required String from,
  required String to,
  Iterable<TransferOrderModel> past = const [],
  Iterable<StockTransactionModel> history = const [],
  Set<String> packed = const {},
  int most = 8,
}) {
  if (from.isEmpty) return (runOut: const [], often: const []);
  final sent = <String, int>{};
  final coming = <String>{};
  for (final p in past) {
    if (p.toLocation == to &&
        (p.status == TransferOrderStatus.draft ||
            p.status == TransferOrderStatus.dispatched)) {
      coming.addAll([for (final line in p.lines) line.productId]);
    }
    if (p.fromLocation != from || p.toLocation != to) continue;
    if (p.status == TransferOrderStatus.cancelled) continue;
    for (final id in {for (final line in p.lines) line.productId}) {
      sent[id] = (sent[id] ?? 0) + 1;
    }
  }
  final sold = <String, int>{};
  for (final t in history) {
    if (t.wentOut > 0 && t.location == to) {
      sold[t.productId] = (sold[t.productId] ?? 0) + 1;
    }
  }
  final runOut = <ProductModel>[], often = <ProductModel>[];
  for (final p in products) {
    if (packed.contains(p.id) || p.availableAtLocation(from) <= 0) continue;
    final known = sent.containsKey(p.id) || sold.containsKey(p.id);
    if (to.isNotEmpty && known && (p.shelves[to] ?? 0) <= 0) {
      if (!coming.contains(p.id)) runOut.add(p);
    } else if (sent.containsKey(p.id)) {
      often.add(p);
    }
  }
  int busy(ProductModel p) => (sold[p.id] ?? 0) + (sent[p.id] ?? 0) * 3;
  int byUse(ProductModel a, ProductModel b) {
    final use = busy(b).compareTo(busy(a));
    return use != 0 ? use : compareNames(a.name, b.name);
  }

  runOut.sort(byUse);
  often.sort(byUse);
  final first = runOut.take(most).toList();
  return (runOut: first, often: often.take(most - first.length).toList());
}

/// How many one tap adds or takes: a box for what comes in boxes, as long as
/// there is a whole one. A cart is loaded with boxes, not with single pieces.
int stepFor(ProductModel? product, int packed, int free) {
  if (product == null || !product.hasPackUnit) return 1;
  final box = product.unitsPerPack;
  return packed % box == 0 && free >= box ? box : 1;
}

/// Who took the last parcels, the newest first, to pick with a tap.
List<String> usualCarriers(Iterable<TransferOrderModel> past, {int most = 4}) {
  final found = <String, String>{};
  for (final p in past) {
    final name = p.carrier.trim();
    if (name.isNotEmpty) found.putIfAbsent(name.toLowerCase(), () => name);
    if (found.length == most) break;
  }
  return found.values.toList();
}
