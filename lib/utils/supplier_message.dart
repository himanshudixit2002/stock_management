import 'package:intl/intl.dart';

import '../models/product_model.dart';
import '../models/purchase_order_model.dart';
import 'give_back.dart' show BackWhy;
import 'unit_conversion.dart';

/// The languages a list for a supplier can be written in.
enum ListLanguage {
  english('English'),
  hinglish('Hinglish'),
  hindi('हिंदी');

  const ListLanguage(this.label);

  /// As the people who read it write it.
  final String label;

  /// Null when nothing was chosen yet.
  static ListLanguage? of(String stored) =>
      values.where((l) => l.name == stored).firstOrNull;
}

/// One thing on the list, counted the way the supplier sells it.
class ListLine {
  const ListLine({
    required this.name,
    required this.quantity,
    this.unit = 'pcs',
    this.packUnit = '',
    this.unitsPerPack = 1,
  });

  /// [line] of an order. Without its product nobody knows how many go in a box,
  /// so it is counted in pieces.
  factory ListLine.of(POItem line, ProductModel? product) => ListLine(
    name: line.productName.isNotEmpty
        ? line.productName
        : product?.name ?? 'Product',
    quantity: line.asked,
    unit: product?.baseUnit ?? 'pcs',
    packUnit: product?.packUnit ?? '',
    unitsPerPack: product?.unitsPerPack ?? 1,
  );

  final String name;

  /// In the smallest unit, as everywhere in the app.
  final int quantity;
  final String unit;
  final String packUnit;
  final int unitsPerPack;

  /// `2 box (24 pcs)`. Both numbers, because "box" is not the same number for
  /// everybody, and a wrong guess comes in a van.
  String howMuch([ListLanguage language = ListLanguage.english]) {
    String word(String unit) => _unitWord(unit, language);
    final each = normalizeUnitsPerPack(unitsPerPack);
    final pieces = '$quantity ${word(unit)}';
    if (each == 1 || packUnit.trim().isEmpty || quantity < each) return pieces;
    final split = splitBaseQuantity(baseQuantity: quantity, unitsPerPack: each);
    final loose = split.pieces == 0 ? '' : ' + ${split.pieces} ${word(unit)}';
    return '${split.packs} ${word(packUnit)}$loose ($pieces)';
  }
}

/// The list a supplier gets: every line with its number, in the units they sell.
///
/// No prices and nothing about our own stock, for a supplier who knows that the
/// shelf is empty does not give the best price. The numbers are for the answer:
/// "3 is not there" is quicker to write than a name, and can be read back.
String supplierListText({
  required String supplier,
  required String shop,
  required List<ListLine> lines,
  required ListLanguage language,
  required DateTime day,
  String note = '',
}) {
  final to = supplier.trim().isEmpty ? '' : ' ${supplier.trim()}';
  final from = shop.trim();
  final date = '${day.day} ${monthIn(day, language)}';
  final hello = switch (language) {
    ListLanguage.english =>
      from.isEmpty
          ? 'Namaste$to. Our list, $date:'
          : 'Namaste$to, this is $from. Our list, $date:',
    ListLanguage.hinglish =>
      from.isEmpty
          ? 'Namaste$to. Hamari list, $date:'
          : 'Namaste$to, $from se. Hamari list, $date:',
    ListLanguage.hindi =>
      from.isEmpty
          ? 'नमस्ते$to। हमारी लिस्ट, $date:'
          : 'नमस्ते$to, $from से। हमारी लिस्ट, $date:',
  };
  return [
    hello,
    for (final (i, line) in lines.indexed)
      '${i + 1}. ${line.name.trim()} - ${line.howMuch(language)}',
    if (note.trim().isNotEmpty) ...['', note.trim()],
    '',
    _writeBack[language]!,
  ].join('\n');
}

/// The last line of a list: how to say what is not there.
String writeBackWords(ListLanguage language) => _writeBack[language]!;

const _writeBack = {
  ListLanguage.english: 'If something is not there, write back its number.',
  ListLanguage.hinglish: 'Jo nahi hai, uska number likh dena.',
  ListLanguage.hindi: 'जो नहीं है, उसका नंबर लिख देना।',
};
final _ourHello = RegExp(
  r'(?:Our list|Hamari list|हमारी लिस्ट),\s+\d{1,2}\s.*:\s*$',
);

/// Whether [line] is the greeting or the last line of [supplierListText]. Somebody
/// who answers may copy all of it, and its words are not theirs.
bool isOurOwnLine(String line) =>
    _ourHello.hasMatch(line) || _writeBack.values.any(line.contains);

/// What goes back to a supplier, and what stands on their bill and never came, as
/// they get it. The numbers are for the answer here too.
String giveBackText({
  required String supplier,
  required String shop,
  required List<(ListLine, BackWhy?)> lines,
  required ListLanguage language,
}) {
  final to = supplier.trim().isEmpty ? '' : ' ${supplier.trim()}';
  final from = shop.trim();
  final (hello, goBack, notHere, bye) = switch (language) {
    ListLanguage.english => (
      from.isEmpty ? 'Namaste$to.' : 'Namaste$to, this is $from.',
      'These go back to you:',
      'On your bill, but they did not come:',
      'When will you come for them?',
    ),
    ListLanguage.hinglish => (
      from.isEmpty ? 'Namaste$to.' : 'Namaste$to, $from se.',
      'Ye wapas karna hai:',
      'Bill mein hai, par aaya nahi:',
      'Kab le jaoge?',
    ),
    ListLanguage.hindi => (
      from.isEmpty ? 'नमस्ते$to।' : 'नमस्ते$to, $from से।',
      'यह वापस करना है:',
      'बिल में है, पर आया नहीं:',
      'कब ले जाएंगे?',
    ),
  };
  var number = 0;
  String row((ListLine, BackWhy?) line) => [
    '${++number}. ${line.$1.name.trim()} - ${line.$1.howMuch(language)}',
    ?_whyWord(line.$2, language),
  ].join(', ');
  final here = lines.where((l) => l.$2 != BackWhy.missing).map(row).toList();
  final missing = lines.where((l) => l.$2 == BackWhy.missing).map(row).toList();
  return [
    hello,
    if (here.isNotEmpty) ...[goBack, ...here],
    if (missing.isNotEmpty) ...[notHere, ...missing],
    '',
    bye,
  ].join('\n');
}

String? _whyWord(BackWhy? why, ListLanguage language) {
  final words = switch (why) {
    BackWhy.broken => ('broken', 'toota hua', 'टूटा हुआ'),
    BackWhy.old => ('too old', 'purana', 'पुराना'),
    BackWhy.wrong => ('not what we asked for', 'galat aaya', 'गलत आया'),
    BackWhy.unsold => ('does not sell', 'bikta nahi', 'बिकता नहीं'),
    BackWhy.missing || null => null,
  };
  return switch (language) {
    ListLanguage.english => words?.$1,
    ListLanguage.hinglish => words?.$2,
    ListLanguage.hindi => words?.$3,
  };
}

/// The month of [day], short.
String monthIn(DateTime day, ListLanguage language) =>
    language == ListLanguage.hindi
    ? _hindiMonths[day.month - 1]
    : DateFormat('MMM').format(day);

/// Written out here, since the app loads its dates only for English.
const _hindiMonths = [
  'जनवरी',
  'फरवरी',
  'मार्च',
  'अप्रैल',
  'मई',
  'जून',
  'जुलाई',
  'अगस्त',
  'सितंबर',
  'अक्टूबर',
  'नवंबर',
  'दिसंबर',
];

/// A unit in Hindi letters. One nobody listed here stays as the shop typed it.
String _unitWord(String unit, ListLanguage language) {
  final word = unit.trim().isEmpty ? 'pcs' : unit.trim();
  return language == ListLanguage.hindi
      ? _hindiUnits[word.toLowerCase()] ?? word
      : word;
}

/// The units of the shop kinds in `shop_type_presets.dart`, and how people type
/// them.
const _hindiUnits = {
  'pcs': 'पीस',
  'pc': 'पीस',
  'piece': 'पीस',
  'pieces': 'पीस',
  'nos': 'पीस',
  'box': 'बॉक्स',
  'boxes': 'बॉक्स',
  'carton': 'कार्टन',
  'case': 'पेटी',
  'pack': 'पैकेट',
  'packet': 'पैकेट',
  'packets': 'पैकेट',
  'pkt': 'पैकेट',
  'bag': 'बैग',
  'sack': 'बोरी',
  'bottle': 'बोतल',
  'tube': 'ट्यूब',
  'vial': 'शीशी',
  'strip': 'पत्ता',
  'dozen': 'दर्जन',
  'pair': 'जोड़ी',
  'set': 'सेट',
  'bundle': 'बंडल',
  'roll': 'रोल',
  'sheet': 'शीट',
  'ream': 'रीम',
  'plate': 'प्लेट',
  'pallet': 'पैलेट',
  'kg': 'किलो',
  'g': 'ग्राम',
  'gm': 'ग्राम',
  'quintal': 'क्विंटल',
  'ltr': 'लीटर',
  'litre': 'लीटर',
  'liter': 'लीटर',
  'l': 'लीटर',
  'ml': 'मिली',
  'meter': 'मीटर',
  'metre': 'मीटर',
  'mtr': 'मीटर',
  'ft': 'फुट',
  'sqft': 'स्क्वेयर फुट',
};
