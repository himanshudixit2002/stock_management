import '../models/product_model.dart';
import '../models/transfer_order_model.dart';
import 'racks.dart';
import 'supplier_message.dart';

/// So many of a product, for whoever fetches it.
typedef ToFetch = ({ProductModel product, int quantity});

/// [goods] in the order one passes them in [place], when somebody has said on
/// which racks they stand.
List<ToFetch> asOneWalks(Iterable<ToFetch> goods, String place) =>
    inWalkingOrder(goods, (one) => one.product.rackAt(place));

/// [goods] as they are packed into a parcel in [place].
List<TransferOrderLine> asPacked(Iterable<ToFetch> goods, String place) => [
  for (final (:product, :quantity) in asOneWalks(goods, place))
    TransferOrderLine(
      productId: product.id,
      productName: product.name,
      unit: product.baseUnit,
      quantity: quantity,
    ),
];

/// The list for the helper who fetches the goods. Each line says where it stands,
/// when that is known, and has a number to answer with.
String bringText({
  required String from,
  required String to,
  required Iterable<ToFetch> goods,
  required ListLanguage language,
  required DateTime day,
}) {
  final date = '${day.day} ${monthIn(day, language)}';
  final head = switch (language) {
    ListLanguage.english => 'Bring from $from to $to, $date:',
    ListLanguage.hinglish => '$from se $to lana hai, $date:',
    ListLanguage.hindi => '$from से $to लाना है, $date:',
  };
  return [
    head,
    for (final (i, one) in asOneWalks(goods, from).indexed)
      [
        '${i + 1}. ${one.product.name} - ${amountIn(one, language)}',
        if (rackIn(one.product.rackAt(from), language) case final rack
            when rack.isNotEmpty)
          rack,
      ].join(', '),
    '',
    writeBackWords(language),
  ].join('\n');
}

/// `2 box (24 pcs)`, with the units in the letters of [language].
String amountIn(ToFetch one, [ListLanguage language = ListLanguage.english]) =>
    ListLine(
      name: one.product.name,
      quantity: one.quantity,
      unit: one.product.baseUnit,
      packUnit: one.product.packUnit,
      unitsPerPack: one.product.unitsPerPack,
    ).howMuch(language);

/// "rack B1", or in words "Behind the counter".
String rackIn(String rack, [ListLanguage language = ListLanguage.english]) =>
    !isRackCode(rack)
    ? rack
    : language == ListLanguage.hindi
    ? 'रैक $rack'
    : 'rack $rack';
