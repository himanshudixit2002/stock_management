/// Prices and counts, the way a shopkeeper says them.
///
/// "Das rupaye, do darjan" answers two questions at once, "dhai sau" is 250,
/// and a Hindi recogniser writes all of it as "दस रुपये, दो दर्जन". This works
/// it out on the device: a short answer should not wait for, or pay for, a
/// round trip.
///
/// People also correct themselves ("bees, nahi tees"), name the pack size
/// ("sau gram wala"), count in boxes ("do peti, ek mein chaubees") and price
/// several together ("das ke do"). Where a sentence can mean two things, both
/// are given back to be asked about: a wrong price kept quietly is worse than
/// one more question.
library;

/// What was understood from one short answer.
class SpokenReply {
  const SpokenReply({
    this.price,
    this.count,
    this.cost,
    this.priceSure = true,
    this.countSure = true,
    this.prices = const [],
    this.counts = const [],
    this.dontKnow = false,
  });

  /// The selling price of one.
  final double? price;

  /// How many, in units: "do darjan" is 24. "Khatam" is 0.
  final int? count;

  /// The buying price of one.
  final double? cost;

  /// False when [price] was worked out ("das ke do" is 5 each), so it should
  /// be said back before it is used.
  final bool priceSure;
  final bool countSure;

  /// Two or more it could be: "das barah rupaye". Empty when there is no doubt.
  final List<double> prices;
  final List<int> counts;

  /// "Pata nahi", "baad mein": leave it for now.
  final bool dontKnow;

  /// No number in it, and not "none left" either.
  bool get isAnswerless =>
      price == null &&
      count == null &&
      cost == null &&
      prices.isEmpty &&
      counts.isEmpty;

  bool get isEmpty => isAnswerless && !dontKnow;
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
  11: 'eleven gyarah gyara ग्यारह इलेवन',
  12: 'twelve barah baarah bara baara बारह बारा ट्वेल्व',
  13: 'thirteen terah tera तेरह थर्टीन',
  14: 'fourteen chaudah chauda chodah choda chaudha चौदह फोर्टीन',
  15: 'fifteen pandrah pandra pandhra pandrh पंद्रह पन्द्रह फिफ्टीन',
  16: 'sixteen solah sola solha सोलह सिक्सटीन',
  17: 'seventeen satrah satra सत्रह सेवेंटीन',
  18: 'eighteen atharah athara attharah अठारह एटीन',
  19: 'nineteen unnis unees उन्नीस नाइंटीन',
  20: 'twenty bees bis beess बीस ट्वेंटी ट्वेन्टी',
  21: 'ikkis ikkees ikis इक्कीस ikees',
  22: 'bais baais बाईस बाइस bayis',
  23: 'teis teyis तेईस तेइस',
  24: 'chaubis chaubees chobis चौबीस',
  25: 'pachees pachis pacchis पच्चीस',
  26: 'chabbis chhabbis छब्बीस chabees chhabees',
  27: 'sattais सत्ताईस सत्ताइस sattaees',
  28: 'atthais atthaees अट्ठाईस अठ्ठाईस अट्ठाइस athais atthaais',
  29: 'untis unatis उनतीस उन्तीस untees',
  30: 'thirty tees tis tiis तीस थर्टी',
  31: 'ikattis इकतीस ikattees iktees',
  32: 'battis बत्तीस battees',
  33: 'taintis tentis तैंतीस tentees',
  34: 'chauntis चौंतीस chautees chautis',
  35: 'paintis paintees पैंतीस पैतीस',
  36: 'chhattis chattis छत्तीस chhattees',
  37: 'saintis सैंतीस saintees saitis',
  38: 'adtis अड़तीस adtees artis',
  39: 'untalis उनतालीस untaalees',
  40: 'forty fourty chalis chaalis chalees chaalees चालीस फोर्टी फॉर्टी',
  41: 'iktalis इकतालीस iktalees',
  42: 'bayalis बयालीस bayalees byalis',
  43: 'taintalis तैंतालीस tetalis',
  44: 'chauvalis चौवालीस चवालीस chavalis',
  45: 'paintalis paintalees पैंतालीस पैतालीस paitalis',
  46: 'chhiyalis छियालीस chiyalis',
  47: 'saintalis सैंतालीस saitalis',
  48: 'adtalis अड़तालीस artalis',
  49: 'unchas उनचास unchaas',
  50: 'fifty pachaas pachas pachass pachhas पचास फिफ्टी',
  51: 'ikyavan इक्यावन ikyawan ikyaavan',
  52: 'bavan बावन baawan bawan',
  53: 'tirpan तिरपन tirepan',
  54: 'chauvan चौवन chauwan',
  55: 'pachpan पचपन pachapan',
  56: 'chhappan छप्पन',
  57: 'sattavan सत्तावन sattawan',
  58: 'atthavan अट्ठावन अठावन atthawan',
  59: 'unsath उनसठ',
  60: 'sixty saath saanth साठ सिक्सटी',
  61: 'iksath इकसठ iksat',
  62: 'basath बासठ',
  63: 'tirsath तिरसठ tiresath',
  64: 'chausath चौंसठ चौसठ',
  65: 'painsath पैंसठ paisath',
  66: 'chhiyasath छियासठ chiyasath',
  67: 'sadsath सड़सठ sarsath',
  68: 'adsath अड़सठ arsath',
  69: 'unhattar उनहत्तर unhatar',
  70: 'seventy sattar sattarr सत्तर सेवेंटी',
  71: 'ikhattar इकहत्तर ikahattar',
  72: 'bahattar बहत्तर bahatar',
  73: 'tihattar तिहत्तर tihatar',
  74: 'chauhattar चौहत्तर chauhatar',
  75: 'pachhattar pichattar pachattar pichhattar पचहत्तर',
  76: 'chhihattar छिहत्तर chihattar',
  77: 'satattar सतहत्तर satatar',
  78: 'athhattar अठहत्तर athattar',
  79: 'unasi उनासी उन्यासी unyasi',
  80: 'eighty assi asi अस्सी एटी',
  81: 'ikyasi इक्यासी ikyaasi',
  82: 'bayasi बयासी bayaasi',
  83: 'tirasi तिरासी',
  84: 'chaurasi चौरासी chauraasi',
  85: 'pachasi पचासी',
  86: 'chhiyasi छियासी chiyasi',
  87: 'sattasi सत्तासी सतासी',
  88: 'atthasi अट्ठासी अठासी athasi',
  89: 'navasi नवासी',
  90: 'ninety nabbe nabbey नब्बे नाइंटी',
  91: 'ikyanve इक्यानवे इक्यानबे ikyanbe',
  92: 'banve बानवे बानबे baanve baanbe banbe',
  93: 'tiranve तिरानवे तिरानबे',
  94: 'chauranve चौरानवे चौरानबे',
  95: 'pachanve पचानवे पंचानवे पचानबे panchanve pachanbe',
  96: 'chhiyanve छियानवे छियानबे',
  97: 'sattanve सत्तानवे सत्तानबे',
  98: 'atthanve अट्ठानवे अठानवे अट्ठानबे',
  99: 'ninyanve निन्यानवे निन्यानबे ninyanbe nyanve',
};

Set<String> _set(String words) => {for (final w in words.split(' ')) _plain(w)};

final Map<String, int> _small = {
  for (final MapEntry(:key, :value) in _spellings.entries)
    for (final word in value.split(' ')) _plain(word): key,
};
final Set<String> _hundred = _set('hundred sau so सौ हंड्रेड');
final Set<String> _thousand = _set(
  'thousand hazaar hazar hajar hajaar हज़ार हजार थाउजेंड',
);
final Set<String> _dozen = _set(
  'dozen dozens darjan darzan darjun दर्जन दरजन डजन',
);

/// Fractions that come before a bigger number: "dhai sau", "sava sau".
final Map<String, double> _fractions = {
  for (final MapEntry(:key, :value) in {
    1.5: 'dedh ded derh डेढ़ डेढ',
    2.5: 'dhai adhai dhaai ढाई अढ़ाई ढ़ाई',
    1.25: 'sava savaa sawa सवा',
    0.5: 'half aadha adha aadhi आधा आधी हाफ',
  }.entries)
    for (final word in value.split(' ')) _plain(word): key,
};
final Set<String> _plusHalf = _set('saadhe sadhe sarhe saade sade साढ़े साढे');
final Set<String> _lessQuarter = _set('paune pone pauney pauna पौने पौना');

final Set<String> _rupees = _set(
  'rs rupee rupees rupaye rupay rupaya rupiya rupya rupiye rupaiya rupaiye '
  'rupiah rupe bucks inr रुपये रुपए रूपये रुपया रुपय रु रूपए रुपैया रुपे',
);
final Set<String> _paise = _set('paise paisa paisey पैसे पैसा');
final Set<String> _annas = _set('aana aane anna annas आना आने');

/// Boxes that hold a number of something: "do peti, ek mein chaubees".
final Set<String> _boxes = _set(
  'box boxes dabba dabbe peti petiyan carton cartons case cases crate crates '
  'bundle bundles bora bori bag bags katta katte strip strips patta patte '
  'patti pattiyan ladi ladiyan outer tray trays jar jars '
  'डिब्बा डिब्बे बॉक्स पेटी पेटियां कार्टन बंडल बोरा बोरी कट्टा कट्टे स्ट्रिप '
  'पत्ता पत्ते पट्टी लड़ी ट्रे',
);
final Set<String> _singles = _set(
  'pc pcs piece pieces pis nos nag packet packets paket pack packs pouch '
  'pouches bottle bottles botal tins unit units '
  'पीस पैकेट पाकेट पैक पाउच बोतल नग',
);
final Set<String> _weights = _set(
  'kg kgs kilo kilos litre litres liter liters ltr meter metre किलो केजी लीटर '
  'मीटर',
);

/// Never how a shop counts a product: always which pack it is.
final Set<String> _sizes = _set(
  'g gm gms gram grams ml mili inch inches number size saiz ग्राम एमएल मिली इंच '
  'नंबर साइज',
);

final Set<String> _of = _set('ke ka ki of per a an का की के पर प्रति');
final Set<String> _perBox = _set('ke ki के की');
final Set<String> _in = _set('mein me main in में मे');
final Set<String> _for = _set('ke mein me main for के में मे');
final Set<String> _wala = _set('wala wali wale vala vali vale वाला वाली वाले');
final Set<String> _each = _set('har each every हर');
final Set<String> _times = _set('x into guna gunaa times गुणा इंटू');
final Set<String> _plus = _set('aur and plus और एंड प्लस');
final Set<String> _either = _set('to se ya or से या');
final Set<String> _places = _set(
  'upar uper neeche niche andar bahar yahan yaha wahan waha idhar udhar godown '
  'dukaan dukan counter peeche piche aage ghar shelf '
  'ऊपर नीचे अंदर बाहर यहां वहां इधर उधर गोदाम दुकान काउंटर पीछे आगे घर',
);
final Set<String> _is = _set(
  'hai hain he h is are ho honge hoga hoge हैं है होंगे होगा',
);

/// "Bees, nahi tees": what came before it was a slip.
final Set<String> _slip = _set(
  'nahi nahin nai no not sorry galti galat matlab actually नहीं नही सॉरी गलत '
  'गलती मतलब नो',
);

enum _Role { price, count, cost, mrp }

/// Names of a value, said before it: "cost 80", "daam das".
final Map<String, _Role> _names = {
  for (final w in _set(
    'price rate daam dam bhav bhaav selling kimat keemat '
    'दाम भाव रेट प्राइस कीमत',
  ))
    w: _Role.price,
  for (final w in _set(
    'kharid khareed kharidi cost buying lagat purchase '
    'खरीद ख़रीद खरीदी लागत कॉस्ट',
  ))
    w: _Role.cost,
  for (final w in _set(
    'stock ginti quantity qty count maal total स्टॉक गिनती माल टोटल',
  ))
    w: _Role.count,
  for (final w in _set('mrp एमआरपी एमआरपि')) w: _Role.mrp,
};

/// Doing words, said after it or before it: "aath ka kharida", "bechte das".
final Map<String, _Role> _doing = {
  for (final w in _set(
    'bech bechte bechta bechti bechna bikta bikti bikte sell dete deta deti '
    'denge dunga बेच बेचते बेचता बेचती बिकता बिकती देते देता देती',
  ))
    w: _Role.price,
  for (final w in _set(
    'kharida khareeda kharide kharidte kharidta bought liya laya laye lete '
    'खरीदा खरीदे खरीदते खरीदता लिया लाया लाए',
  ))
    w: _Role.cost,
  for (final w in _set(
    'bacha bache bachi pada pade padi rakha rakhe rakhi left remaining baki '
    'baaki available बचा बचे बची पड़ा पड़े पड़ी रखा रखे रखी बाकी',
  ))
    w: _Role.count,
  for (final w in _set('likha chhapa printed लिखा छपा')) w: _Role.mrp,
};

/// "Aath mein aata hai" is a buying price, but "aata" is also flour. Only ever
/// about the number before it.
final Set<String> _comesFor = _set('aata aati aate padta padti आता आती पड़ता');

/// "do" is two, unless it is the end of "kar do", or "do na".
final Set<String> _beforeGive = _set(
  'kar de rehne jaane chhod chhor rakh likh daal dal bata hata bana laga jod '
  'nikaal nikal bhej bech mangwa manga badha ghata dikha khol chadha utha '
  'i you we they to can could please how '
  'कर दे रहने जाने छोड़ छोड रख लिख डाल बता हटा बना लगा जोड़ '
  'निकाल भेज बेच मंगवा मंगा बढ़ा घटा दिखा खोल चढ़ा उठा',
);
final Set<String> _afterGive = _set(
  'na naa ना not you i we it this that have know',
);

final RegExp _notKnown = _anyOf([
  for (final not in ['nahi', 'nahin', 'nai', 'नहीं', 'नही']) ...[
    for (final know in ['pata', 'maloom', 'yaad', 'पता', 'मालूम', 'याद']) ...[
      '$know $not',
      '$not $know',
    ],
  ],
  'baad me', 'baad mein', 'बाद में', 'बाद मे', 'chhodo', 'छोड़ो', 'skip', //
  'स्किप', "don't know", 'dont know', 'do not know', 'no idea', 'not sure', //
  'later',
]);

/// None left, said on its own terms.
final RegExp _noneLeft = _anyOf([
  'khatam', 'khatm', 'khali', 'finished', 'empty', 'out of stock', //
  'sold out', 'no stock', 'खत्म', 'खतम', 'खाली',
  for (final stock in ['stock', 'maal', 'स्टॉक', 'माल'])
    for (final not in ['nahi', 'nahin', 'नहीं', 'नही']) ...[
      '$stock $not',
      '$stock abhi $not',
      '$stock अभी $not',
    ],
]);

/// None left, when that is what was asked.
final RegExp _noneHere = _anyOf([
  'nil', 'none', 'nothing', 'निल', //
  for (final not in ['nahi', 'nahin', 'नहीं', 'नही'])
    for (final said in ['hai', 'hain', 'he', 'है', 'हैं']) '$not $said',
  for (final any in ['ek bhi', 'kuch', 'koi', 'एक भी', 'कुछ', 'कोई'])
    for (final not in ['nahi', 'nahin', 'नहीं', 'नही']) '$any $not',
]);

/// One spelling for what people and recognisers write in several: "chaalees"
/// and "chalis", "पच्चीस" and "पचीस". `shop_scan.py` folds words the same way.
String _plain(String word) {
  var w = word.toLowerCase();
  for (final (from, to) in const [
    ('\u093C', ''), ('ँ', 'ं'), ('ी', 'ि'), ('ू', 'ु'), ('ई', 'इ'), //
    ('ऊ', 'उ'), ('न्', 'ं'), ('ट्ठ', 'ठ'), ('च्छ', 'छ'), //
    ('aa', 'a'), ('ee', 'i'), ('oo', 'u'), ('chh', 'ch'), ('chch', 'ch'),
  ]) {
    w = w.replaceAll(from, to);
  }
  return w
      .replaceAllMapped(RegExp('([क-ह])्\\1'), (m) => m[1]!)
      .replaceAllMapped(RegExp(r'([a-z])\1+'), (m) => m[1]!);
}

/// Any of [phrases], as whole words, in the one spelling of [_plain].
RegExp _anyOf(List<String> phrases) => RegExp(
  '(^| )(${phrases.map((p) => p.split(' ').map(_plain).join(' ')).join('|')})'
  r'( |$)',
);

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
  double value;

  /// First word of it, and the word after its last.
  final int start;
  int end;
  final bool dozens;

  _Role? role;

  /// Said to be money, which is a price unless it is called something else.
  bool money = false;

  /// What it was counted in: a member of [_boxes], [_singles] or [_weights].
  String unit = '';

  /// Told by name what it is, so nothing after it may change that.
  bool named = false;

  /// Worked out from what was said, or not quite clear.
  bool sure = true;

  /// The other number it might have been.
  double? orElse;

  bool get isWhole => value == value.roundToDouble();
  bool get isCount => role == _Role.count;
  bool get isLoose => role == null && !money;
}

/// Everything said, as words. What has been understood is blanked, so that
/// what is left between two numbers is only what still means something.
List<String> _words(String said) {
  final spaced = latinDigits(said)
      .toLowerCase()
      .replaceAllMapped(RegExp(r'(\d),(?=\d)'), (m) => m[1]!)
      .replaceAll('₹', ' rs ')
      .replaceAll('/-', ' rs ')
      .replaceAll('½', ' half ')
      .replaceAll(RegExp(r'(?<!\d)1/2(?!\d)'), ' half ')
      .replaceAll(RegExp('[×*]'), ' x ')
      .replaceAll('+', ' plus ')
      // "10rs", "24pcs"
      .replaceAllMapped(RegExp(r'(\d)([^\d.\s])'), (m) => '${m[1]} ${m[2]}')
      .replaceAllMapped(RegExp(r'([^\d.\s])(\d)'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'[,;:!?।/|()"-]|(?<!\d)\.|\.(?!\d)'), ' ');
  return [
    for (final word in spaced.split(RegExp(r'\s+')))
      if (word.isNotEmpty) _plain(word),
  ];
}

/// The words of [said] in one spelling, for comparing with others from here.
List<String> foldedWords(String said) => _words(said);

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

  // "saadhe teen sau" 350, "paune do sau" 175, "saadhe baarah" 12.5,
  // "pauna sau" 75
  final half = _plusHalf.contains(first);
  if (half || _lessQuarter.contains(first)) {
    final base = _simple(words, at + 1);
    if (base == null) {
      final scale = half ? null : scaleOf(word(at + 1));
      return scale == null ? null : _Number(0.75 * scale, at, at + 2);
    }
    final scale = scaleOf(word(at + 2)) ?? 1;
    final value = (base + (half ? 0.5 : -0.25)) * scale;
    return _Number(
      value,
      at,
      scale == 1 ? at + 2 : at + 3,
      dozens: scale == 12,
    );
  }

  // "dhai sau" 250, "sava sau" 125, "aadha darjan" and "half a dozen" 6
  final fraction = _fractions[first];
  if (fraction != null) {
    final skip = word(at + 1) == 'a' ? 2 : 1;
    final scale = scaleOf(word(at + skip));
    if (scale == null) {
      return fraction >= 1.5 ? _Number(fraction, at, at + 1) : null;
    }
    return _Number(fraction * scale, at, at + skip + 1, dozens: scale == 12);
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
        // "twenty five". In Hindi each is a word of its own, so "bees paanch"
        // is two numbers.
        if (!_englishTens.contains(words[i - 1])) break;
        current = open + n;
      } else if (open >= 1 &&
          open < 10 &&
          n >= (open <= 2 ? 10 : 20) &&
          n < 100) {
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
    } else if (w == 'and' && current != null) {
      // "a hundred and twenty", "two and a half"
      if (word(i + 1) == 'a' && word(i + 2) == 'half') {
        current += 0.5;
        i += 3;
        continue;
      }
      final more = _simple(words, i + 1);
      final joins =
          _englishScales.contains(words[i - 1]) && more != null && more < 100;
      if (!joins) break;
    } else {
      break;
    }
    any = true;
    i++;
  }
  return any ? _Number(total + (current ?? 0), at, i, dozens: dozens) : null;
}

final Set<String> _english = _set(
  'one two three four five six seven eight nine '
  'वन टू थ्री फोर फाइव सिक्स सेवन एट नाइन',
);
final Set<String> _englishScales = _set('hundred thousand');
final Set<String> _englishTens = _set(
  'twenty thirty forty fourty fifty sixty seventy eighty ninety '
  'ट्वेंटी ट्वेन्टी थर्टी फोर्टी फॉर्टी फिफ्टी सिक्सटी सेवेंटी एटी नाइंटी',
);

double? _simple(List<String> words, int at) {
  if (at >= words.length) return null;
  final word = words[at];
  final figure = double.tryParse(word);
  if (figure != null) return figure.isFinite && figure >= 0 ? figure : null;
  if ((word == 'do' || word == 'दो') &&
      (at > 0 && _beforeGive.contains(words[at - 1]) ||
          at + 1 < words.length && _afterGive.contains(words[at + 1]))) {
    return null;
  }
  return _small[word]?.toDouble();
}

/// Reads [said]. A number with no word to say what it is answers [asking];
/// without a question, only numbers that say what they are count.
SpokenReply readSpoken(String said, {SpokenField? asking}) =>
    _Reading(_words(said), asking).reply();

/// The part of [said] that can be a name: everything before the price or the
/// count. "Maggi masala, chaudah rupaye, bees packet" is "Maggi masala".
String nameWords(String said) {
  final raw = said
      .replaceAll(RegExp(r'[,;।|]+'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final words = [for (final w in raw) _words(w).join(' ')];
  for (var i = 1; i < words.length; i++) {
    if (_names.containsKey(words[i])) return raw.take(i).join(' ');
    final number = _numberAt(words, i);
    if (number == null || number.end > words.length) continue;
    final next = number.end < words.length ? words[number.end] : '';
    // "100 gram" is part of what a thing is called.
    if (_sizes.contains(next)) {
      i = number.end;
      continue;
    }
    if (_rupees.contains(next) ||
        _singles.contains(next) ||
        _boxes.contains(next) ||
        number.dozens ||
        const {'ka', 'ki', 'ke', 'का', 'के'}.contains(next) ||
        _names.containsKey(next)) {
      return raw.take(i).join(' ');
    }
    i = number.end - 1;
  }
  return raw.join(' ');
}

class _Reading {
  _Reading(this.words, this.asking) : whole = words.join(' ') {
    for (var i = 0; i < words.length;) {
      final number = _numberAt(words, i);
      if (number == null) {
        i++;
      } else {
        numbers.add(number);
        i = number.end;
      }
    }
  }

  final List<String> words;
  final String whole;
  final SpokenField? asking;
  final List<_Number> numbers = [];

  String _word(int i) => i >= 0 && i < words.length ? words[i] : '';

  /// The words still unexplained between number [n] and the next.
  Iterable<String> _after(int n) => words
      .sublist(
        n < 0 ? 0 : numbers[n].end,
        n + 1 < numbers.length ? numbers[n + 1].start : words.length,
      )
      .where((w) => w.isNotEmpty);

  static bool _only(Iterable<String> gap, List<Set<String>> allowed) =>
      gap.every((w) => allowed.any((set) => set.contains(w)));

  void _blank(int from, int to) {
    for (var i = from; i < to && i < words.length; i++) {
      words[i] = '';
    }
  }

  void _drop(int n) {
    final gone = numbers.removeAt(n);
    _blank(gone.start, gone.end);
  }

  SpokenReply reply() {
    _notOne();
    _units();
    _eachOf();
    _slips();
    _repeats();
    _roles();
    _onePiece();
    _boxesOf();
    _sums();
    _several();
    _ranges();
    return _answer();
  }

  /// "das rupaye", "bees packet", "sau gram wala", "pachaas paise".
  void _units() {
    for (var n = 0; n < numbers.length; n++) {
      final number = numbers[n];
      final next = _word(number.end);
      if (_word(number.start - 1).isNotEmpty &&
          _rupees.contains(_word(number.start - 1))) {
        number.money = true;
        _blank(number.start - 1, number.start);
      }
      if (number.dozens) number.role = _Role.count;
      if (next.isEmpty) continue;
      if (_paise.contains(next) || _annas.contains(next)) {
        // Sixteen annas to the rupee: "aath aane" is still half of one.
        number
          ..value = number.value / (_paise.contains(next) ? 100 : 16)
          ..money = true;
        _blank(number.end, number.end + 1);
        final rupees = n > 0 ? numbers[n - 1] : null;
        if (rupees != null && rupees.money && _after(n - 1).isEmpty) {
          rupees.value += number.value;
          _drop(n--);
        }
      } else if (_sizes.contains(next) ||
          _weights.contains(next) && _wala.contains(_word(number.end + 1))) {
        _blank(number.end, number.end + 1);
        if (_wala.contains(_word(number.end + 1))) {
          _blank(number.end + 1, number.end + 2);
        }
        _drop(n--);
      } else if (_rupees.contains(next)) {
        number.money = true;
        _blank(number.end, number.end + 1);
      } else if (_boxes.contains(next) ||
          _singles.contains(next) ||
          _weights.contains(next)) {
        number
          ..unit = next
          ..role = _Role.count;
        _blank(number.end, number.end + 1);
      }
    }
    // "Atta paanch kilo, do sau assi rupaye, das packet": the five is the bag.
    if (numbers.any((n) => _singles.contains(n.unit))) {
      for (var n = numbers.length - 1; n >= 0; n--) {
        if (_weights.contains(numbers[n].unit)) _drop(n);
      }
    }
  }

  /// "ek bhi nahi": not even one.
  void _notOne() {
    for (var n = numbers.length - 1; n >= 0; n--) {
      final one = numbers[n];
      if (one.value == 1 && const {'bhi', 'भि'}.contains(_word(one.end))) {
        _drop(n);
      }
    }
  }

  /// "ek mein chaubees", "ek peti mein chaubees": one is a word here, not a
  /// number.
  void _eachOf() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final one = numbers[n];
      final gap = _after(n);
      if (one.value == 1 &&
          !one.money &&
          gap.length == 1 &&
          _in.contains(gap.first)) {
        final at = one.start;
        _drop(n);
        words[at] = 'har';
      }
    }
  }

  /// "Bees, nahi tees" is thirty.
  void _slips() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final gap = _after(n).toList();
      // "das rupaye, stock nahi hai" says something else.
      if (!gap.any(_slip.contains) || gap.any(_names.containsKey)) continue;
      final (wrong, right) = (numbers[n], numbers[n + 1]);
      right.money = right.money || wrong.money && right.role == null;
      if (!right.money) right.role ??= wrong.role;
      _blank(wrong.end, right.start);
      _drop(n);
    }
    // "Das nahi": not that, and nothing said instead.
    if (numbers.isNotEmpty) {
      final last = _after(numbers.length - 1).toList();
      if (last.isNotEmpty &&
          _slip.contains(last.first) &&
          !_noneLeft.hasMatch(whole)) {
        _drop(numbers.length - 1);
      }
    }
  }

  /// "Paanch paanch wala", "das rupaye, das rupaye": said twice, meant once.
  final Set<_Number> _twice = {};
  void _repeats() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final (a, b) = (numbers[n], numbers[n + 1]);
      if (a.value != b.value || _after(n).isNotEmpty) continue;
      if (a.unit.isNotEmpty && b.unit.isNotEmpty && a.unit != b.unit) continue;
      if (a.money && b.isCount || a.isCount && b.money) continue;
      b
        ..money = a.money || b.money
        ..role = b.role ?? a.role
        ..unit = b.unit.isEmpty ? a.unit : b.unit;
      _twice.add(b);
      _drop(n);
    }
  }

  /// "Cost 80 selling 100", "aath mein aata hai, das mein bechte hain".
  void _roles() {
    void name(_Number number, _Role role) {
      if (number.named || number.isCount && role != _Role.count) return;
      if (number.money && role == _Role.count) return;
      number
        ..role = role
        ..named = true;
    }

    for (var n = -1; n < numbers.length; n++) {
      final before = n < 0 ? null : numbers[n];
      final next = n + 1 < numbers.length ? numbers[n + 1] : null;
      final gap = _after(n).toList();
      for (var i = 0; i < gap.length; i++) {
        final word = gap[i];
        // Nothing but "mein", "ka", "hum" between the number and the word.
        final linked =
            before != null &&
            !before.named &&
            _only(gap.take(i), [_of, _in, _wala, _is]);
        if (_names[word] case final role?) {
          if (next != null) {
            name(next, role);
          } else if (before != null) {
            name(before, role);
          }
        } else if (_comesFor.contains(word)) {
          if (linked && i > 0) name(before, _Role.cost);
        } else if (_doing[word] case final role?) {
          if (linked) {
            name(before, role);
          } else if (next != null) {
            name(next, role);
          }
        }
      }
      // "das ka hai", "das wala": a thing is known by its price.
      if (before != null &&
          before.role == null &&
          gap.isNotEmpty &&
          (_wala.contains(gap.first) ||
              _of.contains(gap.first) &&
                  !const {'a', 'per'}.contains(gap.first))) {
        before.money = true;
      }
    }
  }

  /// "Ek kilo saath rupaye", "teen ka ek", "sau rupaye darjan": the price of
  /// one, or of twelve.
  void _onePiece() {
    for (var n = numbers.length - 1; n >= 0; n--) {
      final one = numbers[n];
      if (one.money || one.named) continue;
      final before = n > 0 ? numbers[n - 1] : null;
      final after = n + 1 < numbers.length ? numbers[n + 1] : null;
      final follows =
          before != null && before.money && _only(_after(n - 1), [_of, _each]);
      if (one.value == 1) {
        final leads =
            one.unit.isNotEmpty &&
            after != null &&
            after.money &&
            _only(_after(n), [_of]);
        if (follows || leads) _drop(n);
      } else if (follows && one.dozens && one.end == one.start + 1) {
        before
          ..value = before.value / 12
          ..sure = false;
        _drop(n);
      }
    }
  }

  /// "Do peti, ek mein chaubees" is 48, and so is "2 x 24".
  void _boxesOf() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final (boxes, inside) = (numbers[n], numbers[n + 1]);
      final gap = _after(n).toList();
      if (gap.length == 1 && _times.contains(gap.single)) {
        if (boxes.money || inside.money) continue;
      } else {
        if (!_boxes.contains(boxes.unit) ||
            inside.named ||
            _boxes.contains(inside.unit)) {
          continue;
        }
        final then = _after(n + 1).firstOrNull ?? '';
        final perBox = _perBox.contains(then);
        if (inside.money && !perBox) continue;
        if (!_only(gap, [_of, _in, _each, _wala])) continue;
        inside.sure =
            gap.isNotEmpty ||
            perBox ||
            _each.contains(then) ||
            _twice.contains(inside);
      }
      boxes
        ..value *= inside.value
        ..sure = inside.sure
        ..unit = ''
        ..role = _Role.count
        ..end = inside.end;
      _drop(n + 1);
    }
  }

  /// "Do darjan aur paanch", "das upar, bees neeche".
  void _sums() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final (a, b) = (numbers[n], numbers[n + 1]);
      bool counts(_Number x) =>
          x.isCount || x.isLoose && asking == SpokenField.count;
      final gap = _after(n).toList();
      final joined =
          gap.isNotEmpty &&
          _only(gap, [_plus, _places, _is, _in]) &&
          (gap.any(_plus.contains) || gap.any(_places.contains));
      final few = a.dozens && b.isLoose && b.value < 12;
      final adds =
          counts(a) && counts(b) && joined ||
          few && (joined || gap.isEmpty && asking == SpokenField.count);
      if (!adds) continue;
      a
        ..value += b.value
        ..sure = a.sure && b.sure
        ..role = _Role.count
        ..end = b.end;
      _drop(n + 1);
    }
  }

  /// "Das ke do", "3 for 10": what one of them costs. Said back before use, as
  /// "das ke do packet" can also be two of the ten rupee ones.
  void _several() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final (a, b) = (numbers[n], numbers[n + 1]);
      final gap = _after(n).toList();
      if (gap.length != 1 || a.named || b.named) continue;
      bool few(_Number x) =>
          !x.money &&
          !x.dozens &&
          x.isWhole &&
          x.value >= 2 &&
          x.value <= 12 &&
          (x.unit.isEmpty || _singles.contains(x.unit));
      if (gap.single == 'for' && few(a) && !b.isCount) {
        b
          ..value = b.value / a.value
          ..money = true
          ..sure = false;
        _drop(n);
      } else if (_for.contains(gap.single) && few(b) && !a.isCount) {
        a
          ..value = a.value / b.value
          ..money = true
          ..sure = false;
        _drop(n + 1);
      }
    }
  }

  /// "Das barah", "10 to 12": either of the two.
  void _ranges() {
    for (var n = numbers.length - 2; n >= 0; n--) {
      final (a, b) = (numbers[n], numbers[n + 1]);
      final gap = _after(n).toList();
      final offered = gap.length == 1 && _either.contains(gap.single);
      final close = b.value > a.value && b.value <= a.value * 1.6;
      if (!a.isLoose || a.dozens || !(offered || gap.isEmpty && close)) {
        continue;
      }
      b
        ..orElse = a.value
        ..sure = false;
      _drop(n);
    }
  }

  SpokenReply _answer() {
    double? price, cost, mrp;
    var priceSure = true, countSure = true;
    num? count;
    var prices = <double>[];
    var counts = <int>[];

    void takePrice(_Number n) {
      if (price != null || prices.isNotEmpty) return;
      if (n.orElse case final other?) {
        prices = [other, n.value];
      } else {
        price = _paiseOnly(n.value);
        priceSure = n.sure;
      }
    }

    void takeCount(_Number n) {
      if (count != null || counts.isNotEmpty) return;
      if (n.orElse case final other? when n.isWhole) {
        counts = [other.round(), n.value.round()];
      } else if (n.isWhole) {
        count = n.value;
        countSure = n.sure;
      } else if (n.value > 1) {
        // Stock is counted whole: "dhai kilo" is 2 or 3.
        counts = [n.value.floor(), n.value.ceil()];
      }
    }

    final loose = <_Number>[];
    for (final n in numbers) {
      switch (n.role) {
        case _Role.count:
          // While a price is asked for, "ek" is the one it is the price of.
          if (n.value != 1 || asking != SpokenField.price || n.named) {
            takeCount(n);
          }
        case _Role.cost:
          cost ??= _paiseOnly(n.value);
        case _Role.mrp:
          mrp ??= n.value;
        case _Role.price:
          takePrice(n);
        case null when n.money && asking == SpokenField.cost:
          cost ??= _paiseOnly(n.value);
        case null when n.money:
          takePrice(n);
        case null:
          loose.add(n);
      }
    }

    // Numbers nothing was said about: the question first, then the other one.
    for (final n in loose) {
      switch (asking) {
        case SpokenField.price when price == null && prices.isEmpty:
          takePrice(n);
        case SpokenField.price || SpokenField.count:
          takeCount(n);
        case SpokenField.cost when cost == null:
          cost = _paiseOnly(n.value);
        default:
          break;
      }
    }
    if (price == null && prices.isEmpty && mrp != null) price = mrp;

    final dontKnow = numbers.isEmpty && _notKnown.hasMatch(whole);
    if (count == null && counts.isEmpty && !dontKnow) {
      if (_noneLeft.hasMatch(whole) ||
          asking == SpokenField.count &&
              numbers.every((n) => n.money) &&
              _noneHere.hasMatch(whole)) {
        count = 0;
      }
    }

    bool usable(num? n) => n != null && n > 0 && n <= 1000000;
    final amount = count;
    return SpokenReply(
      price: usable(price) ? price : null,
      count: amount != null && amount >= 0 && amount <= 1000000
          ? amount.round()
          : null,
      cost: usable(cost) ? cost : null,
      priceSure: priceSure,
      countSure: countSure,
      prices: prices.every(usable) ? prices : const [],
      counts: counts.every(usable) ? counts : const [],
      dontKnow: dontKnow,
    );
  }

  static double _paiseOnly(double value) => (value * 100).round() / 100;
}
