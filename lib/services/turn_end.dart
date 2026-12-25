/// When somebody has finished speaking.
///
/// People leave about a fifth of a second between one speaker and the next. A
/// machine that always waits the same time is wrong both ways: 1.3 seconds is
/// slow after "haan", and cuts off whoever is thinking after "aur…". So the last
/// words set the wait, as they do between people. The times come from studies of
/// talking machines, listed in the design note of 26 December 2026.
library;

import 'nova_voices.dart';

/// Time to think of what to ask.
const beforeTheFirstWord = Duration(seconds: 5);

const _yes = Duration(milliseconds: 350);
const _finished = Duration(milliseconds: 600);
const _aNo = Duration(milliseconds: 800);
const _unsure = Duration(milliseconds: 1000);
const _mayGoOn = Duration(milliseconds: 1300);
const _goesOn = Duration(milliseconds: 2200);

/// How long a silence after [words] means that there is no more to come.
///
/// [whole] says that they answer all that was asked. [careful] is for a yes that
/// changes something: "haan… lekin 20" has to be heard to the end.
Duration waitAfter(String words, {bool whole = false, bool careful = false}) {
  final said = words
      .toLowerCase()
      .replaceAll(RegExp(r'[.,!?।"“”]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (said.isEmpty) return beforeTheFirstWord;
  final last = said.last;
  final before = said.length > 1 ? said[said.length - 2] : '';
  // Since the last "aur". What was finished before it is another matter.
  final part = said.sublist(said.lastIndexWhere(_joins.contains) + 1);
  // "Kitna udhaar hai Sharma ka": all has been said, and then whose.
  final hasVerb = [
    for (var n = 0; n < part.length - 1; n++) _isVerb(part, n),
  ].contains(true);

  // "Aur Sharma ka?" asks the last question about somebody else.
  final again = said.length <= 6 && said.take(2).any(_and.contains);

  final open = switch (last) {
    'matlab' || 'मतलब' => !_whose.contains(before),
    // "Kitne customer the" is थे.
    'the' => !isHindi(words) && !_isNumber(before),
    'liye' || 'लिए' || 'लिये' => !hasVerb && (before == 'ke' || before == 'के'),
    'in' when before == 'came' || before == 'come' => false,
    _ when _joins.contains(last) || _articles.contains(last) => true,
    _ when _whose.contains(last) =>
      !hasVerb && !again && !_whichOnes.contains(before),
    _ when _prepositions.contains(last) => !_questions.contains(part.first),
    _ => false,
  };
  if (open) return _goesOn;
  if (careful) return _mayGoOn;
  // "Nahi" is often the start of a correction: "nahi, tees".
  if (_no.contains(last) && said.length <= 2) return _aNo;
  if (whole) return _yes;
  // "Mujhe batao…", "ek kaam karo…"
  if (said.length <= 4 && said.every(_opening.contains)) return _goesOn;
  // "Maggi do" are two of them.
  if ((last == 'do' || last == 'दो') && !_isVerb(said, said.length - 1)) {
    return _subjects.contains(before) ? _unsure : _mayGoOn;
  }
  // "Bees…" may become "bees packet", and a phone number comes in two halves.
  if (_isNumber(last)) return _mayGoOn;
  // "Yeh kitne ka", "godown mein": it can be all.
  if (_whose.contains(last) && _whichOnes.contains(before) ||
      _where.contains(last) && !hasVerb) {
    return _mayGoOn;
  }
  if (said.length < 2) return _unsure;
  if (_isHalf(said)) return _mayGoOn;
  // "Maggi hai kya" asks all of it, "aaj kya" does not.
  final asks = last == 'kya' || last == 'क्या';
  final verb = _isVerb(said, said.length - (asks ? 2 : 1)) || last == 'the';
  return verb ? _finished : _unsure;
}

/// Whether [said] can end with its word [at]. "Kar do" can.
bool _isVerb(List<String> said, int at) => switch (said[at]) {
  'do' || 'दो' => at > 0 && _stems.contains(said[at - 1]),
  final word => _ends.contains(word),
};

/// "Agar stock kam hai…", "jo khatam ho raha hai…": what about it is still to
/// come. Unless it came first: "batao agar stock kam hai".
bool _isHalf(List<String> said) {
  final at = said.indexWhere(_halves.contains);
  return at >= 0 &&
      !said.take(at).any((w) => _ends.contains(w) || _rest.contains(w)) &&
      !said.skip(at + 1).any(_rest.contains);
}

Set<String> _set(String words) => words.split(' ').toSet();

/// Nobody ends on these.
final Set<String> _joins = _set(
  'aur lekin magar kyunki kyonki agar jaise phir ya '
  'और लेकिन मगर क्योंकि अगर जैसे फिर या '
  'and but or because so if than um uh',
);
final Set<String> _and = _set('aur और');
final Set<String> _articles = _set('a an my your');

/// Nor on these, unless the sentence was turned round or asks for it.
final Set<String> _whose = _set(
  'ka ke ki ko ne iska iske iski uska uske uski '
  'का के की को ने इसका इसके इसकी उसका उसके उसकी',
);
final Set<String> _where = _set('se par pe mein tak से पर पे में तक');
final Set<String> _whichOnes = _set('kis kitne किस कितने');
final Set<String> _prepositions = _set('of to for with from in on about');
final Set<String> _questions = _set('what who whom which where how');
final Set<String> _subjects = _set('i we you they to');

final Set<String> _no = _set('nahi nahin nhi no nope na नहीं नही ना');

/// Hindi puts the verb last.
final Set<String> _ends = _set(
  'hai hain hoon hun tha thi hua hui hue raha rahi rahe gaya gayi gaye '
  'aaya aayi aaye bacha bachi bache bika bike biki hoga hogi milega chahiye '
  'karo kardo dedo dijiye kijiye batao bataiye bolo sunao dikhao dikhaiye '
  'kholo hatao jodo likho bhejo banao lagao nikalo rakho daalo dalo badlo '
  'badhao ghatao chhodo mangao mangwao mangwa lo loon doon karna lena dena '
  'diya diye liya liye kiya kiye mila mile mili becha beche hota hoti jayega '
  'jayegi please '
  'है हैं हूँ हूं था थे थी हुआ हुई हुए रहा रही रहे गया गयी गई गए आया आयी आई आए '
  'बचा बची बचे बिका बिके बिकी होगा होगी मिलेगा चाहिए करो दीजिए कीजिए बताओ '
  'बताइए बोलो सुनाओ दिखाओ दिखाइए खोलो हटाओ जोड़ो लिखो भेजो बनाओ लगाओ निकालो '
  'रखो डालो बदलो बढ़ाओ घटाओ छोड़ो मंगाओ मंगवाओ मँगवाओ लो लूँ दूँ करना लेना देना '
  'दिया दिए दिये दी लिया लिए लिये किया किए मिला मिले मिली बेचा बेचे होता होती '
  'जाएगा जाएगी प्लीज',
);

/// With "do" after them they are a wish, not a number.
final Set<String> _stems = _set(
  'kar de bata dikha bana hata laga jod nikal nikaal bhej likh rakh khol daal '
  'dal badal badha ghata chhod band bech mangwa manga bol suna '
  'कर दे बता दिखा बना हटा लगा जोड़ निकाल भेज लिख रख खोल डाल बदल बढ़ा घटा छोड़ बेच '
  'मंगवा मंगा बोल सुना',
);

/// They begin a sentence of two halves, and the other half begins with these.
final Set<String> _halves = _set(
  'agar jo jab jis jisne jiska jisko jitna jitne jitni jahan jaisa '
  'अगर जो जब जिस जिसने जिसका जिसको जितना जितने जितनी जहाँ जहां जैसा if',
);
final Set<String> _rest = _set(
  'to toh tab wo woh voh us un uska uski uske usko use usse unka unki unke '
  'unko unse utna utne utni wahan waisa sab '
  'तो तब वो वह उस उन उसका उसकी उसके उसको उसे उससे उनका उनकी उनके उनको उनसे '
  'उतना उतने उतनी वहाँ वहां वैसा सब '
  'then tell remind order buy show let call',
);

/// Of these alone nothing can be answered.
final Set<String> _opening = _set(
  'mujhe ye yeh ek baat kaam zara jara accha acha achha ab batao bataiye karo '
  'kijiye theek thik hai suno suniye dekho dekhiye ok okay haan nova hey '
  'can you tell show give me i want '
  'मुझे ये यह एक बात काम ज़रा जरा अच्छा अब बताओ बताइए करो कीजिए ठीक है सुनो '
  'सुनिए देखो देखिए ओके हाँ हां नोवा',
);

final Set<String> _numbers = _set(
  'one two three four five six seven eight nine ten twenty thirty forty fifty '
  'hundred thousand lakh crore dozen ek teen char chaar paanch panch chhe saat '
  'aath nau das gyarah barah pandrah bees pachees tees chalis pachas saath '
  'sattar assi nabbe sau hazaar hazar darjan dhai dedh '
  'एक तीन चार पांच पाँच छह सात आठ नौ दस ग्यारह बारह पंद्रह बीस पच्चीस तीस '
  'चालीस पचास साठ सत्तर अस्सी नब्बे सौ हज़ार हजार लाख करोड़ दर्जन ढाई डेढ़',
);

bool _isNumber(String word) =>
    _numbers.contains(word) || RegExp(r'^[₹\d०-९]').hasMatch(word);
