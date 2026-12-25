import '../models/name_slip.dart';
import '../models/stock_hold_model.dart';
import 'error_helpers.dart';
import 'stock_places.dart';

/// Somebody a product is kept for, and how many of it.
typedef KeptFor = ({String name, int many, bool isOrder});

/// For whom pieces of [productId] are kept, the soonest first. With a [place]
/// only those that are kept there, and those that are kept wherever they lie.
List<KeptFor> keptForOf(
  Iterable<StockHoldModel> holds,
  String productId, {
  String place = '',
  String Function(String orderId)? nameOfOrder,
}) => [
  for (final slip in NameSlip.of(
    holds.where(
      (hold) =>
          hold.productId == productId &&
          (place.isEmpty || !hold.hasLocation || hold.location == place),
    ),
    nameOfOrder: nameOfOrder,
  ))
    (
      name: slip.hasName
          ? slip.name
          : slip.isOrder
          ? 'an order'
          : 'somebody',
      many: slip.remainingOf(productId),
      isOrder: slip.isOrder,
    ),
];

/// Somebody counted fewer than are kept aside there. Nothing was saved: one of
/// those that are kept is gone, and only a person can say whose.
class KeptShortException implements UserFacingException {
  const KeptShortException({
    required this.place,
    required this.kept,
    required this.left,
    required this.unit,
  });

  /// Empty for what is kept without a place, wherever it lies.
  final String place;
  final int kept;
  final int left;
  final String unit;

  /// What is wrong when the stock goes from [before] to [next] while [kept] is
  /// tied up in it. Null when enough is left everywhere.
  static KeptShortException? after(
    Map<String, int> before,
    Map<String, int> next,
    Map<String, int> kept, {
    required String unit,
  }) {
    var taken = 0;
    for (final MapEntry(key: place, value: had) in before.entries) {
      final left = next[place] ?? 0;
      if (left >= had) continue;
      taken += had - left;
      if (left < (kept[place] ?? 0)) {
        return KeptShortException(
          place: place,
          kept: kept[place]!,
          left: left,
          unit: unit,
        );
      }
    }
    return taken <= freeOnShelves(before, kept)
        ? null
        : KeptShortException(
            place: '',
            kept: keptOnShelves(before, kept),
            left: onShelves(next),
            unit: unit,
          );
  }

  @override
  String get message => wordsFor(const []);

  /// The same with the names of those it is kept for, for whoever may know them.
  String wordsFor(List<KeptFor> whose) {
    final at = place.isEmpty ? '' : ' in $place';
    final many = '$kept $unit ${kept == 1 ? 'is' : 'are'} kept aside';
    final gone = kept - left;
    final paper = whose.isNotEmpty && whose.every((w) => w.isOrder)
        ? 'the order'
        : whose.length > 1
        ? 'a slip'
        : 'the slip';
    return [
      switch (whose) {
        [] => '$many for somebody$at.',
        [final one] => '$many for ${one.name}$at.',
        _ =>
          '$many$at: ${whose.take(3).map((w) => '${w.many} for ${w.name}').join(', ')}'
              '${whose.length > 3 ? ', and more' : ''}.',
      },
      left <= 0
          ? 'If none is there, take ${gone == 1 ? 'it' : 'them'} off $paper '
                'first.'
          : 'If only $left ${left == 1 ? 'is' : 'are'} there, take $gone off '
                '$paper first.',
    ].join(' ');
  }

  @override
  String toString() => message;
}
