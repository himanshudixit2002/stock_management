/// Prices and counts, the way a shopkeeper says them.
///
/// "Das rupaye, do darjan" answers two questions at once, "dhai sau" is 250,
/// and a Hindi recogniser writes all of it as "दस रुपये, दो दर्जन". This works
/// it out on the device: a short answer should not wait for, or pay for, a
/// round trip.
library;

/// What was understood from one short answer.
class SpokenReply {
  const SpokenReply({this.price, this.count, this.cost, this.dontKnow = false});

  /// The selling price.
  final double? price;

  /// How many, in units: "do darjan" is 24.
  final int? count;

  /// The buying price.
  final double? cost;

  /// "Pata nahi", "baad mein": leave it for now.
  final bool dontKnow;

  bool get isEmpty =>
      price == null && count == null && cost == null && !dontKnow;
}

/// Which question a bare number answers.
enum SpokenField { price, count, cost }

const Map<int, String> _spellings = {
  0: 'zero shunya sifar शून्य जीरो',
  1: 'one ek एक वन',
  2: 'two do दो टू',
  3: 'three teen tin तीन थ्री',
  4: 'four char chaar चार फोर',
  5: 'five paanch panch पांच पाँच पाच फाइव',
  6: 'six che chhe chhah cheh छह छः छे सिक्स',
  7: 'seven saat सात सेवन',
  8: 'eight aath ath आठ एट',
  9: 'nine nau नौ नाइन',
  10: 'ten das dus dass दस टेन',
  11: 'eleven gyarah gyara ग्यारह',
  12: 'twelve barah baarah bara baara बारह',
  13: 'thirteen terah tera तेरह',
  14: 'fourteen chaudah chauda chodah choda chaudha चौदह',
  15: 'fifteen pandrah pandra pandhra pandrh पंद्रह पन्द्रह',
  16: 'sixteen solah sola solha सोलह',
  17: 'seventeen satrah satra सत्रह',
  18: 'eighteen atharah athara attharah अठारह',
  19: 'nineteen unnis unees उन्नीस',
  20: 'twenty bees bis beess बीस ट्वेंटी',
  21: 'ikkis ikkees ikis इक्कीस',
  22: 'bais baais बाईस बाइस',
  23: 'teis teyis तेईस तेइस',
  24: 'chaubis chaubees chobis चौबीस',
  25: 'pachees pachis pacchis पच्चीस',
  26: 'chabbis chhabbis छब्बीस',
  27: 'sattais सत्ताईस सत्ताइस',
  28: 'atthais atthaees अट्ठाईस अठ्ठाईस अट्ठाइस',
  29: 'untis unatis उनतीस',
  30: 'thirty tees tis tiis तीस',
  31: 'ikattis इकतीस',
  32: 'battis बत्तीस',
  33: 'taintis tentis तैंतीस',
  34: 'chauntis चौंतीस',
  35: 'paintis paintees पैंतीस',
  36: 'chhattis chattis छत्तीस',
  37: 'saintis सैंतीस',
  38: 'adtis अड़तीस',
  39: 'untalis उनतालीस',
  40: 'forty fourty chalis chaalis chalees chaalees चालीस',
  41: 'iktalis इकतालीस',
  42: 'bayalis बयालीस',
  43: 'taintalis तैंतालीस',
  44: 'chauvalis चौवालीस चवालीस',
  45: 'paintalis paintalees पैंतालीस',
  46: 'chhiyalis छियालीस',
  47: 'saintalis सैंतालीस',
  48: 'adtalis अड़तालीस',
  49: 'unchas उनचास',
  50: 'fifty pachaas pachas pachass pachhas पचास',
  51: 'ikyavan इक्यावन',
  52: 'bavan बावन',
  53: 'tirpan तिरपन',
  54: 'chauvan चौवन',
  55: 'pachpan पचपन',
  56: 'chhappan छप्पन',
  57: 'sattavan सत्तावन',
  58: 'atthavan अट्ठावन अठावन',
  59: 'unsath उनसठ',
  60: 'sixty saath saanth साठ',
  61: 'iksath इकसठ',
  62: 'basath बासठ',
  63: 'tirsath तिरसठ',
  64: 'chausath चौंसठ चौसठ',
  65: 'painsath पैंसठ',
  66: 'chhiyasath छियासठ',
  67: 'sadsath सड़सठ',
  68: 'adsath अड़सठ',
  69: 'unhattar उनहत्तर',
  70: 'seventy sattar sattarr सत्तर',
  71: 'ikhattar इकहत्तर',
  72: 'bahattar बहत्तर',
  73: 'tihattar तिहत्तर',
  74: 'chauhattar चौहत्तर',
  75: 'pachhattar pichattar pachattar pichhattar पचहत्तर',
  76: 'chhihattar छिहत्तर',
  77: 'satattar सतहत्तर',
  78: 'athhattar अठहत्तर',
  79: 'unasi उनासी उन्यासी',
  80: 'eighty assi asi अस्सी',
  81: 'ikyasi इक्यासी',
  82: 'bayasi बयासी',
  83: 'tirasi तिरासी',
  84: 'chaurasi चौरासी',
  85: 'pachasi पचासी',
  86: 'chhiyasi छियासी',
  87: 'sattasi सत्तासी सतासी',
  88: 'atthasi अट्ठासी अठासी',
  89: 'navasi नवासी',
  90: 'ninety nabbe nabbey नब्बे',
  91: 'ikyanve इक्यानवे इक्यानबे',
  92: 'banve बानवे बानबे',
  93: 'tiranve तिरानवे तिरानबे',
  94: 'chauranve चौरानवे चौरानबे',
  95: 'pachanve पचानवे पंचानवे पचानबे',
  96: 'chhiyanve छियानवे छियानबे',
  97: 'sattanve सत्तानवे सत्तानबे',
  98: 'atthanve अट्ठानवे अठानवे अट्ठानबे',
  99: 'ninyanve निन्यानवे निन्यानबे',
};

Set<String> _set(String words) => words.split(' ').toSet();

final Map<String, int> _small = {
  for (final MapEntry(:key, :value) in _spellings.entries)
    for (final word in value.split(' ')) _plain(word): key,
};
final Set<String> _hundred = _set('hundred sau so सौ हंड्रेड');
final Set<String> _thousand = _set(
  'thousand hazaar hazar hajar हज़ार हजार थाउजेंड',
).map(_plain).toSet();
final Set<String> _dozen = _set(
  'dozen dozens darjan darzan darjun दर्जन दरजन डजन',
);

/// Fractions that come before a bigger number: "dhai sau", "sava sau".
final Map<String, double> _fractions = {
  for (final MapEntry(:key, :value) in {
    1.5: 'dedh ded derh डेढ़ डेढ',
    2.5: 'dhai adhai dhaai ढाई अढ़ाई ढ़ाई',
    1.25: 'sava savaa सवा',
    0.5: 'half aadha adha aadhi आधा आधी हाफ',
  }.entries)
    for (final word in value.split(' ')) _plain(word): key,
};
final Set<String> _plusHalf = _set(
  'saadhe sadhe sarhe saade sade साढ़े साढे',
).map(_plain).toSet();
final Set<String> _lessQuarter = _set('paune pone pauney पौने');

final Set<String> _rupees = _set(
  'rs rupee rupees rupaye rupay rupaya rupiya rupya rupiye rupaiya rupaiye '
  'rupe bucks रुपये रुपए रूपये रुपया रुपय रु रूपए',
);
final Set<String> _pieces = _set(
  'pc pcs piece pieces pis nos nag packet packets paket pack packs pouch '
  'pouches bottle bottles botal strip strips box boxes dabba dabbe peti '
  'petiyan carton cartons kg kgs kilo kilos litre litres liter liters bori '
  'bag bags jar jars tin tins unit units stock maal '
  'पीस पैकेट पाकेट पैक पाउच बोतल डिब्बा डिब्बे पेटी पेटियां किलो केजी लीटर '
  'बोरी नग कार्टन स्टॉक माल पत्ता पत्ते',
);
final Set<String> _buying = _set(
  'kharid khareed kharida khareeda kharidi cost buying bought lagat aata '
  'खरीद ख़रीद खरीदा खरीदी लागत कॉस्ट आता',
).map(_plain).toSet();
final Set<String> _selling = _set(
  'price rate daam dam bhav bhaav bechte bechta sell selling mrp '
  'दाम भाव रेट प्राइस बेचते बेचता कीमत',
);

/// "do" is two, unless it is the end of "kar do".
final Set<String> _beforeGive = _set(
  'kar de rehne jaane chhod chhor rakh likh daal dal bata हटा कर दे रहने जाने '
  'छोड़ छोड रख लिख डाल बता',
).map(_plain).toSet();

final RegExp _notKnown = RegExp(
  r"pata nah?i|maloom nah?i|yaad nah?i|baad me|baad mein|chhodo|chodo|skip|"
  r"don'?t know|dont know|not sure|later|"
  r'पता नहीं|पता नही|मालूम नहीं|याद नहीं|बाद में|बाद मे|छोड़ो|छोड़ो|स्किप',
);

/// Hindi letters that recognisers write in more than one way, made one.
String _plain(String word) =>
    word.toLowerCase().replaceAll('\u093C', '').replaceAll('ँ', 'ं');

/// Digits of any Indian script as 0-9.
String latinDigits(String text) =>
    String.fromCharCodes([for (final rune in text.runes) _digit(rune) ?? rune]);

int? _digit(int rune) {
  // Devanagari, Bengali, Gurmukhi, Gujarati, Odia, Tamil, Telugu, Kannada,
  // Malayalam: each block has its digits at the same offset.
  if (rune < 0x0966 || rune > 0x0D6F) return null;
  final offset = (rune - 0x0900) % 0x80;
  return offset >= 0x66 && offset <= 0x6F ? 0x30 + offset - 0x66 : null;
}

class _Number {
  _Number(this.value, this.start, this.end, {this.dozens = false});
  final double value;

  /// First word of it, and the word after its last.
  final int start;
  final int end;
  final bool dozens;
}

List<String> _words(String said) {
  final spaced = latinDigits(said)
      .toLowerCase()
      .replaceAllMapped(RegExp(r'(\d),(?=\d)'), (m) => m[1]!)
      .replaceAll('₹', ' rs ')
      // "10rs", "24pcs"
      .replaceAllMapped(RegExp(r'(\d)([^\d.\s])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([^\d.\s])(\d)'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'[,;!?।/|()"-]|\.(?!\d)'), ' ');
  return [
    for (final word in spaced.split(RegExp(r'\s+')))
      if (word.isNotEmpty) _plain(word),
  ];
}

/// The number that starts at [at], if one does.
_Number? _numberAt(List<String> words, int at) {
  String word(int i) => i < words.length ? words[i] : '';
  double? scaleOf(String w) => _hundred.contains(w)
      ? 100
      : _thousand.contains(w)
      ? 1000
      : _dozen.contains(w)
      ? 12
      : null;

  final first = word(at);

  // "saadhe teen sau" 350, "paune do sau" 175, "saadhe baarah" 12.5
  final half = _plusHalf.contains(first);
  if (half || _lessQuarter.contains(first)) {
    final base = _simple(words, at + 1);
    if (base == null) return null;
    final scale = scaleOf(word(at + 2)) ?? 1;
    final value = (base + (half ? 0.5 : -0.25)) * scale;
    return _Number(
      value,
      at,
      scale == 1 ? at + 2 : at + 3,
      dozens: scale == 12,
    );
  }

  // "dhai sau" 250, "sava sau" 125, "aadha darjan" 6
  final fraction = _fractions[first];
  if (fraction != null) {
    final scale = scaleOf(word(at + 1));
    if (scale == null) {
      return fraction >= 1.5 ? _Number(fraction, at, at + 1) : null;
    }
    return _Number(fraction * scale, at, at + 2, dozens: scale == 12);
  }

  var i = at;
  var total = 0.0;
  double? current;
  var any = false;
  var dozens = false;
  while (i < words.length) {
    final w = words[i];
    final n = _simple(words, i);
    if (n != null) {
      final open = current;
      if (open == null) {
        current = n;
      } else if (open % 100 == 0 && open > 0 && n < 100) {
        current = open + n; // "ek sau pachees"
      } else if (open >= 20 && open < 100 && open % 10 == 0 && n < 10) {
        current = open + n; // "twenty five"
      } else if (open >= 1 && open < 10 && n >= 20 && n < 100) {
        // "one fifty" at a counter is 150. In Hindi it takes a "sau".
        if (!_english.contains(words[i - 1])) break;
        current = open * 100 + n;
      } else {
        break;
      }
    } else if (_hundred.contains(w) && (w != 'so' || current != null)) {
      if (current != null && current >= 100) break;
      current = (current ?? 1) * 100;
    } else if (_thousand.contains(w)) {
      if (total > 0) break;
      total = (current ?? 1) * 1000;
      current = null;
    } else if (_dozen.contains(w)) {
      current = (current ?? 1) * 12;
      dozens = true;
      any = true;
      i++;
      break;
    } else {
      break;
    }
    any = true;
    i++;
  }
  return any ? _Number(total + (current ?? 0), at, i, dozens: dozens) : null;
}

final Set<String> _english = _set(
  'one two three four five six seven eight nine',
);

double? _simple(List<String> words, int at) {
  if (at >= words.length) return null;
  final word = words[at];
  final figure = double.tryParse(word);
  if (figure != null) return figure.isFinite && figure >= 0 ? figure : null;
  if ((word == 'do' || word == 'दो') &&
      at > 0 &&
      _beforeGive.contains(words[at - 1])) {
    return null;
  }
  return _small[word]?.toDouble();
}

/// Reads [said]. A number with no word to say what it is answers [asking].
SpokenReply readSpoken(String said, {SpokenField? asking}) {
  final words = _words(said);
  final numbers = <_Number>[];
  for (var i = 0; i < words.length;) {
    final number = _numberAt(words, i);
    if (number == null) {
      i++;
    } else {
      numbers.add(number);
      i = number.end;
    }
  }

  double? price, cost;
  int? count;
  final loose = <double>[];
  var from = 0;
  for (var n = 0; n < numbers.length; n++) {
    final number = numbers[n];
    final next = n + 1 < numbers.length ? numbers[n + 1].start : words.length;
    // Words between the last number and this one lead into it; a few after it
    // say what it counted.
    final before = words.sublist(from, number.start);
    final after = words.sublist(number.end, next);

    final unit = after.isEmpty ? '' : after.first;
    final near = after.take(3);
    // "das rupaye, do darjan": the rupees belong to the ten.
    from = _rupees.contains(unit) || _pieces.contains(unit)
        ? number.end + 1
        : number.end;
    final bool money =
        _rupees.contains(unit) ||
        (before.isNotEmpty && _rupees.contains(before.last));
    final isCount = number.dozens || !money && _pieces.contains(unit);
    final buying = before.any(_buying.contains) || near.any(_buying.contains);

    if (isCount) {
      if (number.value == number.value.roundToDouble()) {
        count ??= number.value.round();
      }
    } else if (buying) {
      cost ??= number.value;
    } else if (money ||
        before.any(_selling.contains) ||
        const {
          'ka',
          'ki',
          'ke',
          'wala',
          'wali',
          'का',
          'की',
          'के',
          'वाला',
        }.contains(unit)) {
      price ??= number.value;
    } else {
      loose.add(number.value);
    }
  }

  // Numbers nothing was said about: the question first, then the other one.
  for (final value in loose) {
    final whole = value == value.roundToDouble();
    switch (asking) {
      case SpokenField.price when price == null:
        price = value;
      case SpokenField.count when count == null && whole:
        count = value.round();
      case SpokenField.cost when cost == null:
        cost = value;
      case SpokenField.price when count == null && whole:
        count = value.round();
      default:
        break;
    }
  }

  bool usable(double? n) => n != null && n > 0 && n <= 1000000;
  return SpokenReply(
    price: usable(price) ? price : null,
    count: count != null && count >= 0 && count <= 1000000 ? count : null,
    cost: usable(cost) ? cost : null,
    dontKnow:
        numbers.isEmpty && _notKnown.hasMatch(words.map(_plain).join(' ')),
  );
}
