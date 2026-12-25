import '../models/goods_in.dart';
import 'whatsapp_share.dart';

/// What a supplier is told when something on their bill was not in the cart, or
/// broken. Empty when all was well.
///
/// Claims are taken within a day or two, and a list with numbers ends the quarrel
/// about them.
String goodsProblemsMessage({
  required String supplier,
  required String shop,
  required List<GoodsLine> lines,
  String billNumber = '',
  WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  String Function(GoodsLine line, int pieces)? amount,
}) {
  final hinglish = language == WhatsAppShareLanguage.hinglish;
  String count(GoodsLine line, int n) =>
      amount?.call(line, n) ?? '$n ${line.unit}';
  final rows = <String>[
    for (final line in lines) ...[
      if (line.missing > 0)
        '${line.name}: ${count(line, line.missing)} '
            '${hinglish ? 'nahi aaye' : 'did not come'}',
      if (line.broken > 0)
        '${line.name}: ${count(line, line.broken)} '
            '${hinglish ? 'toote hue' : 'broken'}',
    ],
  ];
  if (rows.isEmpty) return '';
  final bill = billNumber.isEmpty ? '' : ' (bill $billNumber)';
  return [
    if (hinglish) ...[
      'Namaste${supplier.isEmpty ? '' : ', $supplier'}.',
      'Aaj ke maal mein$bill yeh theek nahi tha:',
    ] else ...[
      supplier.isEmpty ? 'Hello.' : 'Hello $supplier.',
      'This was not right with the goods that came today$bill:',
    ],
    for (final (i, row) in rows.indexed) '${i + 1}. $row',
    hinglish
        ? 'Agli baar le aana, ya bill mein kam kar dena. Dhanyavaad!'
        : 'Bring it the next time, or take it off the bill. Thank you!',
    if (shop.isNotEmpty) shop,
  ].join('\n');
}
