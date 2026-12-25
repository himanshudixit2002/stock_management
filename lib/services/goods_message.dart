import '../models/goods_draft.dart' show packWords;
import 'lists/list_cells.dart' show countUnitOf;
import 'lists/typed_list.dart';
import 'shop_scan/spoken_value.dart' show latinDigits;

/// What a supplier wrote, or somebody typed for him, taken apart: the goods, and
/// what stands around them.
///
/// "Namaste ji", ten lines of goods, "Total 7,500", "Thank you": the greeting is
/// no product, and the total is what the ten lines have to come to.
class GoodsMessage {
  const GoodsMessage._({
    required this.list,
    required this.lines,
    this.free = const {},
    this.total,
    this.billNumber = '',
  });

  factory GoodsMessage.of(String text) {
    final lines = text.split(RegExp(r'\r?\n'));
    // Whoever types one line means goods with it.
    final isMessage = lines.where((l) => l.trim().isNotEmpty).length > 1;
    final free = <int, FreeOnes>{};
    double? total;
    var billNumber = '';
    final goods = <String>[];
    for (final (i, typed) in lines.indexed) {
      final line = latinDigits(typed);
      if (isMessage) {
        final foot = _total.firstMatch(line);
        final bill = _billNumber.firstMatch(line);
        if (foot != null || bill != null || _isTalk(line)) {
          // The last one counts: before the grand total there is a small one.
          if (foot != null) {
            total = double.tryParse(foot[1]!.replaceAll(',', '')) ?? total;
          }
          if (bill != null) billNumber = bill[1]!;
          // An empty line in its place, so that the others keep their number.
          goods.add('');
          continue;
        }
      }
      final (rest, ones) = _withoutFree(line);
      if (ones != null) free[i + 1] = ones;
      goods.add(rest);
    }
    return GoodsMessage._(
      list: readTyped(goods.join('\n')),
      lines: lines,
      free: free,
      total: (total ?? 0) > 0 ? total : null,
      billNumber: billNumber,
    );
  }

  final TypedList list;

  /// As it was typed, to look at.
  final List<String> lines;

  /// The free ones, by [TypedLine.number].
  final Map<int, FreeOnes> free;

  /// What stands at the foot of it.
  final double? total;
  final String billNumber;

  /// The same without the lines with these [numbers].
  GoodsMessage without(Set<int> numbers) => GoodsMessage._(
    list: TypedList([
      for (final line in list.lines)
        if (!numbers.contains(line.number)) line,
    ]),
    lines: lines,
    free: free,
    total: total,
    billNumber: billNumber,
  );

  /// How [line] was typed, with all that is in it.
  String saidIn(TypedLine line) => lines[line.number - 1].trim();

  /// A single name says nothing yet. Somebody is on the way to typing more, or
  /// looks for it.
  bool get saysGoods =>
      list.lines.length > 1 ||
      list.lines.any(
        (line) =>
            line.count != null ||
            line.loose.isNotEmpty ||
            free.containsKey(line.number),
      );
}

/// So many for nothing. [inBoxes] is null where nothing says what of: then they
/// are of what was paid.
typedef FreeOnes = ({int count, bool? inBoxes});

const _money = r'(?:rs\.?|inr|₹|रु\.?)?\s*(\d[\d,]*(?:\.\d{1,2})?)';
const _after = r'\s*(?:/-|/=|rs\.?|rupees?|only)?[^\p{L}\d]*$';

/// "Total 7,500", "Grand total: ₹7500/-", "कुल 7500".
final _total = RegExp(
  r'^[^\p{L}\d]*(?:grand|net|bill|sub|final|total|kul)?\s*'
  r'(?:total|amount|amt|net|kul|कुल|टोटल)\s*(?:amount|amt|bill)?'
  '[^\\p{L}\\d₹]*$_money$_after',
  unicode: true,
  caseSensitive: false,
);

/// "Bill no. 4471", "Invoice #GST/26-27/118".
final _billNumber = RegExp(
  r'^[^\p{L}\d]*(?:tax\s*)?(?:bill|invoice|inv|challan|chalan)\s*'
  r'(?:no|num|number|nos)?\s*[.:#\-]*\s*'
  r'((?:[A-Z]+[/\-]?)*\d[\w/\-]*)[^\p{L}\d]*$',
  unicode: true,
  caseSensitive: false,
);

/// A day, a phone, what is owed from before: numbers that are not goods. Narrow,
/// because "Pan masala", "Date syrup" and "Tel 5 ltr" are.
final _aboutThem = RegExp(
  r'^[^\p{L}\d]*(?:'
  r'(?:date|dated|dt|tarikh|दिनांक|तारीख)[^\p{L}\d]*\d.*'
  r'|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4}'
  r'|(?:ph|phone|mob|mobile|contact|call|whatsapp)\b[^\p{L}\d]*(?:no\b)?'
  r'[^\p{L}\d]*\d[\d\s+\-]{5,}'
  r'|\+?\d[\d\s\-]{8,}\d'
  r'|(?:gst|gstin|cgst|sgst|igst|fssai)\b.*'
  r'|(?:order|po|lr|vehicle|gadi|truck|pan|eway|e-way)\s*(?:bill\s*)?'
  r'(?:no|num|number|card)\b.*'
  r'|total\s*(?:items?|qty|quantity|pcs|pieces|box|boxes|nos|peti|cartons?)\b.*'
  r'|(?:old|previous|prev|purana|last|opening|closing)?\s*'
  r'(?:balance|bal|baki|baaki|bakaya|advance|discount|disc|freight|transport|'
  r'bhada|cartage|round\s*off)[^\p{L}\d]*\d.*'
  r')[^\p{L}\d]*$',
  unicode: true,
  caseSensitive: false,
);

/// Words between people. A line of nothing else is no thing.
const _talk = {
  'namaste', 'namaskar', 'namaskaram', 'pranam', 'salam', 'salaam', 'hello', //
  'hi', 'hii', 'hey', 'dear', 'sir', 'madam', 'mam', 'ji', 'jee', 'bhai',
  'bhaiya', 'bhaiyaji', 'bhaisahab', 'sahab', 'saheb', 'seth', 'good',
  'morning', 'afternoon', 'evening', 'jai', 'shree', 'shri', 'ram', 'krishna',
  'mata', 'di', 'radhe', 'thank', 'thanks', 'thanku', 'thankyou', 'you', 'u',
  'so', 'much', 'dhanyavad', 'dhanyawad', 'shukriya', 'regards', 'with',
  'warm', 'welcome', 'please', 'plz', 'pls', 'kindly', 'kripya', 'ok', 'okay',
  'check',
  'dekh',
  'dekhiye',
  'lena',
  'lijiye',
  'kar',
  'karna',
  'kare',
  'karein',
  'today', 'todays', 'today’s', 'aaj', 'ka', 'ki', 'ke', 'ko', 'hai', 'hain',
  'he', 'h', 'maal', 'mal', 'saman', 'samaan', 'saamaan', 'aapka', 'aapke',
  'aapki', 'apka', 'your', 'the', 'this', 'is', 'are', 'of', 'for', 'and',
  'aur', 'from', 'to', 'we', 'have', 'has', 'been', 'sent', 'bheja', 'bhej',
  'bheji', 'diya', 'gaya', 'raha', 'rahe', 'aa', 'aaya', 'order', 'orders',
  'list', 'goods', 'items', 'item', 'details', 'detail', 'material', 'bill',
  'challan', 'invoice', 'delivery', 'dispatch', 'despatch', 'dispatched',
  'नमस्ते', 'नमस्कार', 'जी', 'भाई', 'धन्यवाद', 'शुक्रिया', 'आज', 'का', 'की',
  'के', 'माल', 'सामान', 'है', 'लिस्ट', 'ऑर्डर', 'बिल', 'आपका', 'और', 'जय',
};

bool _isTalk(String line) {
  if (_aboutThem.hasMatch(line)) return true;
  if (RegExp(r'\d').hasMatch(line)) return false;
  final words = [
    for (final m in RegExp(
      r'[\p{L}\p{M}’]+',
      unicode: true,
    ).allMatches(line.toLowerCase()))
      m[0]!,
  ];
  // A row of flowers and folded hands has no words at all.
  return line.trim().isNotEmpty && words.every(_talk.contains);
}

/// "+ 1 free", "1 pc free".
final _freeSaid = RegExp(
  r'[+&,]?\s*(?<![\d.])(\d{1,5})\s*([\p{L}]{1,10})?\.?\s*'
  r'(?:free|muft|फ्री|मुफ्त)(?![\p{L}\p{M}])',
  unicode: true,
  caseSensitive: false,
);

/// "10+1".
final _freePlus = RegExp(r'(?<=\d)\s*\+\s*(\d{1,4})(?![\d.%])');

(String, FreeOnes?) _withoutFree(String line) {
  // "2 sugar free biscuits" are no present.
  final said = _freeSaid.allMatches(line).where((m) {
    final word = m[2]?.toLowerCase() ?? '';
    return word.isEmpty ||
        packWords.contains(word) ||
        countUnitOf(word) != null;
  }).firstOrNull;
  final found = said ?? _freePlus.firstMatch(line);
  final count = int.tryParse(found?[1] ?? '') ?? 0;
  if (found == null || count <= 0) return (line, null);
  final unit = said?[2]?.toLowerCase() ?? '';
  return (
    line.replaceRange(found.start, found.end, said == null ? '' : ' '),
    (count: count, inBoxes: unit.isEmpty ? null : packWords.contains(unit)),
  );
}
