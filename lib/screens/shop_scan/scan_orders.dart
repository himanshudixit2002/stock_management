/// Things said instead of an answer: "hatao", "wapas", "daam galat hai".
///
/// Someone checking a shop by voice has both hands full. Whatever a button
/// does, a word has to do as well.
library;

import '../ai/actions/nova_yes_no.dart';
import '../../services/shop_scan/spoken_value.dart';

enum ScanOrder {
  yes,
  no,

  /// This is not a product to list.
  skip,

  /// Ask about this one at the end.
  later,
  undo,
  repeat,
  stop,
  fixName,
  fixPrice,
  fixStock,
  fixCost,
}

String _fold(String said) => foldedWords(said).join(' ');

/// Any of [phrases], comma separated, as whole words.
RegExp _any(String phrases) => RegExp(
  '(^| )(${phrases.split(',').map((p) => _fold(p.trim())).join('|')})(?= |\$)',
);

final RegExp _stop = _any(
  'ruko, ruk jao, band karo, band kar do, bas, bas karo, bas karo ab, stop, '
  'stop it, enough, chup, chup karo, finish, रुको, रुक जाओ, बंद करो, '
  'बंद कर दो, बस, बस करो, स्टॉप, चुप',
);
final RegExp _undo = _any(
  'undo, wapas, wapas jao, wapis, pichla, peeche, peeche jao, go back, back, '
  'previous, last one, वापस, वापिस, वापस जाओ, पिछला, पीछे, पीछे जाओ, बैक, अनडू',
);
final RegExp _repeat = _any(
  'phir se, phir se bolo, fir se, fir se bolo, dobara, dobara bolo, repeat, '
  'again, say again, say it again, kya bola, kya kaha, kya bole, '
  'sunai nahi diya, suna nahi, samajh nahi aaya, what, pardon, '
  'फिर से, फिर से बोलो, दोबारा, दुबारा, क्या बोला, क्या कहा, सुनाई नहीं दिया, '
  'सुना नहीं, समझ नहीं आया, रिपीट',
);
final RegExp _later = _any(
  'baad mein, baad me, baad mein puchna, later, ask later, not now, '
  'abhi nahi, pata nahi, nahi pata, maloom nahi, yaad nahi, no idea, '
  "don't know, dont know, i don't know, not sure, "
  'बाद में, बाद मे, अभी नहीं, पता नहीं, नहीं पता, मालूम नहीं, याद नहीं',
);
final RegExp _skip = _any(
  'skip, skip it, skip this, agla, aage, aage badho, next, next one, hatao, '
  'hata do, hatado, nikalo, nikal do, chhodo, chhod do, chodo, chod do, '
  'rehne do, nahi chahiye, not this, remove, remove it, delete, delete it, '
  'leave it, yeh nahi chahiye, स्किप, अगला, आगे, आगे बढ़ो, नेक्स्ट, हटाओ, '
  'हटा दो, निकालो, निकाल दो, छोड़ो, छोड़ दो, रहने दो, नहीं चाहिए, डिलीट',
);

final RegExp _nameWord = _any('naam, nam, name, spelling, नाम, नेम');
final RegExp _priceWord = _any(
  'daam, dam, price, rate, bhav, bhaav, keemat, kimat, rupaye, '
  'दाम, प्राइस, रेट, भाव, कीमत, रुपये',
);
final RegExp _stockWord = _any(
  'ginti, stock, count, quantity, maal, kitne, piece, number, '
  'गिनती, स्टॉक, माल, कितने, पीस, क्वांटिटी, नंबर',
);
final RegExp _costWord = _any(
  'kharid, kharid daam, khareed, cost, buying price, खरीद, खरीद दाम, लागत',
);

/// What [said] asks to be done, or null when it is an answer or nothing known.
ScanOrder? readOrder(String said) {
  final words = foldedWords(said);
  if (words.isEmpty || words.length > 7) return null;
  final text = words.join(' ');

  // A number is an answer, whatever is said around it: "nahi, bees rupaye".
  if (!readSpoken(said, asking: SpokenField.count).isAnswerless) return null;

  if (_costWord.hasMatch(text)) return ScanOrder.fixCost;
  if (_nameWord.hasMatch(text)) return ScanOrder.fixName;
  if (_later.hasMatch(text)) return ScanOrder.later;
  if (_repeat.hasMatch(text)) return ScanOrder.repeat;
  if (_undo.hasMatch(text)) return ScanOrder.undo;
  if (_skip.hasMatch(text)) return ScanOrder.skip;
  if (_stockWord.hasMatch(text)) return ScanOrder.fixStock;
  if (_priceWord.hasMatch(text)) return ScanOrder.fixPrice;
  if (_stop.hasMatch(text)) return ScanOrder.stop;
  if (novaSaidYes(said)) return ScanOrder.yes;
  if (novaSaidNo(said)) return ScanOrder.no;
  return null;
}
