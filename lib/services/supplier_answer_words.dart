/// The words of an answer to a list, and the names of goods in it. For
/// `supplier_answer.dart`, which makes sense of them.
library;

import '../utils/goods_words.dart';
import 'shop_scan/spoken_name.dart' show inEnglishLetters, soundsAlike;
import 'shop_scan/spoken_value.dart' show latinDigits;
import 'supplier_answer.dart' show AskedThing;

// --- Words -------------------------------------------------------------------

/// A word as it sounds in short: "nahee", "नही" and "nahi" are one.
String plainWord(String word) => inEnglishLetters(word)
    .toLowerCase()
    .replaceAll('ee', 'i')
    .replaceAll('oo', 'u')
    .replaceAll('w', 'v')
    .replaceAll('ph', 'f')
    .replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);

enum Means {
  no(
    'nahi nahin nahe nhi nhin nai nehi nope no not nil khatam khatm khatum '
    'unavailable oos short shortage band bandh cancel cancelled missing '
    'finish finished absent',
  ),
  yes(
    'ok okay okey k yes yep ha haa han haan done confirm confirmed available '
    'avail avl avbl theek thik thk thek sahi ready pakka milega milegi milenge '
    'miljayega jayega jaega jayegi jaegi jayenge jaenge aayega aega ayega '
    'aayegi aegi aayenge aenge aaunga aayenge dunga dungi denge bhejunga bhejenge bhejta '
    'bhejte hojayega hojaega uplabdh',
  ),

  /// Is. It says that a thing is there only where nothing else says more.
  hai('hai h hain he'),
  only('sirf sirph srf only bas keval kewal just max maximum upto'),
  rate(
    'rate rates ret rat price prices prize bhav bhaw bhaav daam dam keemat '
    'kimat cost @ ₹ rs inr',
  ),
  mrp('mrp'),
  rupees('rs rupee rupees rupaye rupay rupye rupae rupya rupaya ₹'),

  /// "110 lagega": then 110 is money.
  willCost('lagega lagenga padega parega lagegi'),
  dearer('badh badha badhega bada mehnga mehenga mahanga badhgaya change'),
  all('sab sabhi sara saara saare sare all everything every full'),
  rest('baki baaki baqi rest other others remaining'),
  except(
    'chhod chod chhodkar chodkar chhodke chodke except siwa siva sivay '
    'siway siwaye sivaye alawa alava excluding without minus hata hatakar '
    'bina',
  ),
  instead(
    'jagah badle badla badal instead replace replacement alternative '
    'dusra dusri doosra doosri extra free scheme offer',
  ),
  notAll('pura poora puri poori kam less aadha adha half'),
  number('number nambar nanbar num nbr item sr srno line sl serial'),
  sum('total bill amount balance payment purana'),
  unitOfTime('baje baje min minute minutes ghante ghanta hour hours am pm'),
  days('din dino day days'),
  date('tarikh tareekh tarik tareek'),
  soon('later baad bad next agle agla hafte hafta week abhi'),
  little(
    'ka ke ki ko se me mein mai men mei hi bhi to toh ab par pe per and aur '
    'n or ya the is are has have there it its of for in we i you your u hum '
    'hamare humare hamara mere mera apna aap aapka aapke aapki ye yeh vo wo '
    'woh jo this that these karke kar karo kr diya dia de do dena dedo le lo '
    'lena raha rahe rahi rha hu hoon hun hai ho gaya gya gaye gayi hua hue '
    'hoga hogi honge tak subah sham shaam dopahar raat morning evening ek '
    'wala wale wali vala vale vali each new naya nai mal maal saman samaan '
    'stock mil mila milta bhej bhejo bheja bhejna rakha rakhi pack packed '
    'gadi gaadi van list order abhi filhal please plz pls kindly liye lie '
    'aati bacha bache bachi will send sending sent on delivery deliver delivered coming '
    'come comes dispatch shall can get give th rd st nd uska uski unka iska '
    'iski tha thi',
  ),
  polite(
    'namaste namaskar pranam salam salaam hello hi hii hey dear sir madam ji '
    'jee g bhai bhaiya bhaiyya bhaisahab sahab saheb seth good jai shree shri '
    'ram krishna mata radhe thank thanks thanku thankyou dhanyavad dhanyawad '
    'shukriya welcome regards bro boss uncle aunty',
  );

  const Means(this.words);

  final String words;
}

/// Every word that says something here, and never the name of goods.
final Map<String, Set<Means>> answerWords = () {
  final all = <String, Set<Means>>{};
  for (final means in Means.values) {
    for (final word in means.words.split(' ')) {
      (all[plainWord(word)] ??= {}).add(means);
    }
  }
  return all;
}();

final sentWords = {
  for (final word in ['bhej', 'bheja', 'bhejo', 'mil', 'mila', 'rakha', 'pack'])
    plainWord(word),
};
final freeWords = {
  for (final word in ['free', 'extra', 'muft', 'scheme']) plainWord(word),
};
final insteadWords = {
  for (final word in ['jagah', 'badle', 'badla', 'instead']) plainWord(word),
};

const _figures = {
  'ek': 1, 'one': 1, 'do': 2, 'two': 2, 'tin': 3, 'teen': 3, 'three': 3, //
  'char': 4, 'chaar': 4, 'four': 4, 'panch': 5, 'paanch': 5, 'five': 5,
  'chhe': 6, 'che': 6, 'chah': 6, 'six': 6, 'sat': 7, 'saat': 7, 'seven': 7,
  'ath': 8, 'aath': 8, 'eight': 8, 'nau': 9, 'nine': 9, 'das': 10, 'ten': 10,
  'barah': 12, 'bara': 12, 'twelve': 12, 'pandrah': 15, 'bis': 20, 'bees': 20,
  'twenty': 20, 'pachis': 25, 'tis': 30, 'tees': 30, 'pachas': 50, 'sau': 100,
};
final Map<String, int> numberWords = {
  for (final MapEntry(:key, :value) in _figures.entries) plainWord(key): value,
};

/// How many days from now, and the days of the week from 1.
final Map<String, int> dayWords = {
  for (final (words, days) in const [
    ('aaj today', 0),
    ('kal tomorrow tomorow tommorow tmrw tmw', 1),
    ('parso parson', 2),
  ])
    for (final word in words.split(' ')) plainWord(word): days,
};
final Map<String, int> weekDays = {
  for (final (i, words) in const [
    'monday mon somvar somwar',
    'tuesday tue mangalvar mangalwar mangal',
    'wednesday wed budhvar budhwar budh',
    'thursday thu guruvar guruwar brihaspativar veervar',
    'friday fri shukravar shukrawar shukra',
    'saturday sat shanivar shaniwar',
    'sunday sun ravivar raviwar itvar itwar',
  ].indexed)
    for (final word in words.split(' '))
      // "Sat" is seven as well, and "sun" listens.
      if (word.length > 3) plainWord(word): i + 1,
};
final Map<String, int> monthWords = {
  for (final (i, words) in const [
    'jan january janvari', 'feb february farvari', 'mar march', //
    'apr april', 'may mai', 'jun june', 'jul july julai', 'aug august agast',
    'sep sept september sitambar', 'oct october aktubar',
    'nov november navambar', 'dec december disambar',
  ].indexed)
    for (final word in words.split(' ')) plainWord(word): i + 1,
};

/// What goods are called in Hindi, as [plainWord] has it.
final Map<String, List<String>> otherNames = {
  for (final MapEntry(:key, :value) in goodsWords.entries)
    if (!key.contains(' '))
      plainWord(key): [
        for (final name in value)
          if (!name.contains(' ')) plainWord(name),
      ],
};

// --- Taking it apart ---------------------------------------------------------

enum TokenKind { word, number, sign, comma, stop, line }

class AnswerToken {
  AnswerToken(this.kind, this.at, this.end, this.plain, [this.value = 0]);

  final TokenKind kind;
  final int at;
  final int end;
  final String plain;
  final double value;

  /// No space before it: "4box".
  bool isGlued = false;

  Set<Means> get means => answerWords[plain] ?? const {};
  bool isA(Means what) => means.contains(what);
  bool get isNumber => kind == TokenKind.number;
  bool get isWord => kind == TokenKind.word;

  /// It ends what was being said.
  bool get isEnd => kind == TokenKind.stop || kind == TokenKind.line;
}

/// "[25/12, 10:31 am] Ramesh:" and "25/12/26, 10:31 am - Ramesh:", which a copied
/// message has in front.
final RegExp chatHead = RegExp(
  r'^[\s\u200e]*\[?\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?,?\s+\d{1,2}:\d{2}'
  r'(?::\d{2})?\s*(?:[ap]\.?m\.?)?\]?\s*(?:-\s*)?[^:\n]{1,40}:',
  caseSensitive: false,
  multiLine: true,
);
final RegExp _tokens = RegExp(
  r'(\n)|([✅✔☑👍👌🆗✓💯])|([❌✖✗✘🚫⛔❎])|'
  r'((?:\d{1,2}(?:,\d{2})*,\d{3}|\d+)(?:\.\d+)?)|'
  r"([\p{L}\p{M}]+(?:['’]\p{L}+)?)|([;|।]|\.+)|(,)|([₹@#/\-–—=:()+*?&%→>×])",
  unicode: true,
);

/// Words with a point that ends nothing.
const _shortened = {'no', 'rs', 'pcs', 'pkt', 'sr', 'nos', 'kg', 'pc', 'qty'};

List<AnswerToken> takeApart(String text) {
  final out = <AnswerToken>[];
  for (final m in _tokens.allMatches(text)) {
    final last = out.lastOrNull;
    AnswerToken token(TokenKind kind, String plain, [double value = 0]) =>
        AnswerToken(kind, m.start, m.end, plain, value)
          ..isGlued = last != null && last.end == m.start;
    if (m[1] != null) {
      out.add(token(TokenKind.line, ''));
    } else if (m[2] != null) {
      out.add(token(TokenKind.word, 'ok'));
    } else if (m[3] != null) {
      out.add(token(TokenKind.word, 'nahi'));
    } else if (m[4] case final figure?) {
      out.add(
        token(
          TokenKind.number,
          figure,
          double.parse(figure.replaceAll(',', '')),
        ),
      );
    } else if (m[5] case final word?) {
      // "N/A" and "NA" in capitals.
      out.add(token(TokenKind.word, word == 'NA' ? 'nahi' : plainWord(word)));
    } else if (m[6] case final stop?) {
      if (stop == '.' &&
          last != null &&
          last.end == m.start &&
          (_shortened.contains(last.plain) || last.isNumber)) {
        out.add(token(TokenKind.sign, '.'));
      } else {
        out.add(token(TokenKind.stop, ''));
      }
    } else if (m[7] != null) {
      out.add(token(TokenKind.comma, ''));
    } else {
      out.add(token(TokenKind.sign, m[8]!));
    }
  }
  return out;
}

/// The words of one product, to find it by.
class NamedGoods {
  NamedGoods(this.thing)
    : whole = [
        for (final token in takeApart(latinDigits(thing.product.name)))
          if (token.isWord || token.isNumber) token.plain,
      ] {
    final name = latinDigits(
      '${thing.product.name} ${thing.product.size}',
    ).toLowerCase();
    sizes = {for (final m in _size.allMatches(name)) _sizeOf(m[1]!, m[2]!)};
    figures = {
      for (final m in RegExp(r'\d+(?:\.\d+)?').allMatches(name))
        double.parse(m[0]!),
    };
    final inSizes = {for (final m in _size.allMatches(name)) plainWord(m[2]!)};
    words = {
      for (final word in whole)
        if (word.length > 1 &&
            !RegExp(r'^\d').hasMatch(word) &&
            !inSizes.contains(word))
          word,
    };
    others = {
      for (final token in takeApart(thing.product.company))
        if (token.isWord && token.plain.length > 1) token.plain,
    }.difference(words);
  }

  final AskedThing thing;

  /// Its name, word for word.
  final List<String> whole;
  late final Set<String> words;
  late final Set<String> others;
  late final Set<String> sizes;
  late final Set<double> figures;

  static final _size = RegExp(
    r'(\d+(?:\.\d+)?)\s*(kgs?|kilo|gms?|g|grams?|ltrs?|litres?|lt|l|ml|mm|cm|'
    r'inch|mtr|meter|mg|watts?|w)\b',
  );

  static String _sizeOf(String amount, String unit) {
    final n = double.parse(amount);
    final (times, base) = switch (unit.toLowerCase()) {
      'kg' || 'kgs' || 'kilo' => (1000, 'g'),
      'g' || 'gm' || 'gms' || 'gram' || 'grams' => (1, 'g'),
      'l' || 'lt' || 'ltr' || 'ltrs' || 'litre' || 'litres' => (1000, 'ml'),
      'watt' || 'watts' => (1, 'w'),
      'meter' => (1, 'mtr'),
      final other => (1, other),
    };
    return '${n * times}$base';
  }

  /// "250g" out of two tokens, if they are a size.
  static String? sizeIn(AnswerToken number, AnswerToken? unit) =>
      unit != null &&
          _size.matchAsPrefix('${number.plain}${unit.plain}')?.end ==
              '${number.plain}${unit.plain}'.length
      ? _sizeOf(number.plain.replaceAll(',', ''), unit.plain)
      : null;

  /// Whether these two stand in its name, one behind the other.
  bool has(String word, String next) {
    for (var i = 1; i < whole.length; i++) {
      if (whole[i - 1] == word && whole[i] == next) return true;
    }
    return false;
  }

  bool isCalled(String word) {
    if (words.contains(word) || others.contains(word)) return true;
    if (otherNames[word]?.any(words.contains) ?? false) return true;
    if (word.length < 3) return false;
    return words.any(
      (w) =>
          word.length > 3 && w.startsWith(word) ||
          w.length > 3 && soundsAlike(word, w) >= (word.length < 5 ? .97 : .9),
    );
  }

  /// Whether every word of its name is one of [said].
  bool isAllIn(Set<String> said) => words.every(
    (w) => said.any(
      (s) =>
          s == w ||
          (otherNames[s]?.contains(w) ?? false) ||
          soundsAlike(s, w) >= .9,
    ),
  );
}
