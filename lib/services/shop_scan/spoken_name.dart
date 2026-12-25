/// A product's name, from what the owner said it is called.
///
/// A Hindi recogniser writes "Maggi" as "मैगी", and people answer in
/// sentences: "iska naam Maggi hai, das rupaye". A shop's list is searched and
/// billed in English letters, so the name is written that way: known brands in
/// their own spelling, the rest as it sounds.
library;

import 'dart:math' as math;

import 'spoken_value.dart';

/// Brands and kinds of goods an Indian shop sells, as they are spelled.
///
/// Only for writing down what was said. A word that sounds like none of these
/// is kept as it was heard.
const String _known =
    'Parle Parle-G Monaco KrackJack Hide Seek Britannia Marie Good Day Bourbon '
    'Tiger Milk Bikis Nutri Choice Oreo Unibic Sunfeast Farmlite Dark Fantasy '
    'Maggi Yippee Top Ramen Knorr Chings Nestle Nescafe Bru Tata Tea Gold '
    'Taj Mahal Red Label Wagh Bakri Society Lipton Brooke Bond Taaza Horlicks '
    'Boost Bournvita Complan Cadbury Dairy Silk Perk Gems Kitkat Munch '
    'Milkybar Eclairs Center Fresh Fruit Pulse Mentos Alpenliebe Melody '
    'Kurkure Lays Bingo Uncle Chips Haldiram Bikaji Balaji Lehar Doritos '
    'Bhujia Namkeen Sev Mixture Papad Lijjat Amul Mother Butter Cheese Paneer '
    'Ghee Curd Lassi Nandini Aavin Saras Gowardhan Patanjali Dabur Honey '
    'Chyawanprash Hajmola Real Vatika Himalaya Baidyanath Zandu Balm Vicks '
    'Vaporub Moov Iodex Volini Crocin Dolo Paracetamol Disprin Eno Digene '
    'Dettol Savlon Lifebuoy Lux Dove Pears Santoor Cinthol Rexona Hamam '
    'Medimix Margo Godrej Liril Fiama Vivel Surf Excel Ariel Tide Rin Wheel '
    'Ghadi Nirma Fena Henko Vim Pril Exo Harpic Domex Lizol Colin Odonil '
    'Colgate Pepsodent Closeup Sensodyne Babool Meswak Oral-B Sunsilk Clinic '
    'Plus Pantene Head Shoulders Tresemme Loreal Garnier Ponds Nivea Vaseline '
    'Fair Lovely Glow Lakme Boroline Boroplus Navratna Parachute Coconut Hair '
    'Oil Bajaj Almond Gillette Guard Whisper Stayfree Sofy Pampers Huggies '
    'Mamypoko Johnson Baby Fortune Saffola Sundrop Dhara Gemini Freedom '
    'Mustard Sunflower Refined Aashirvaad Atta Pillsbury Annapurna Rajdhani '
    'India Gate Daawat Kohinoor Basmati Rice Salt Sampann Everest MDH Catch '
    'Masala Garam Chaat Haldi Turmeric Mirchi Chilli Dhaniya Coriander Jeera '
    'Kitchen King Kissan Jam Ketchup Sauce Maaza Frooti Slice Appy Fizz Coca '
    'Cola Coke Pepsi Thums Up Sprite Limca Fanta Mirinda Mountain Dew Sting '
    'Red Bull Bisleri Kinley Aquafina Paper Boat Rasna Tang Glucon-D Rooh '
    'Afza Goodknight Allout Mortein Hit Maxo Odomos Agarbatti Cycle Mangaldeep '
    'Dhoop Camphor Matchbox Ship Candle Fevicol Fevikwik Classmate Navneet '
    'Notebook Pen Pencil Eraser Sharpener Cello Reynolds Apsara Nataraj Duracell '
    'Eveready Battery Bulb Philips Havells Syska Soap Shampoo Biscuit Noodles '
    'Powder Bar Liquid Cream Paste Toothpaste Brush Toothbrush Sachet Packet '
    'Bottle Small Big Large Medium Family Pack Combo Sugar Cheeni Dal Toor '
    'Moong Chana Masoor Urad Rajma Besan Maida Sooji Poha Chawal Aata Doodh '
    'Bread Rusk Toast Cake Egg Gutkha Supari Beedi Cigarette Khaini';

/// Words that stand on packs in every shop, so spelt as they are there.
Iterable<String> get knownBrands => _known.split(' ').toSet();

final List<(String, String)> _bySound = [
  for (final word in knownBrands) (word, _sound(word)),
];

const Map<String, String> _consonants = {
  'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'n', 'च': 'ch', //
  'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'n', 'ट': 't', 'ठ': 'th', 'ड': 'd',
  'ढ': 'dh', 'ण': 'n', 'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
  'प': 'p', 'फ': 'f', 'ब': 'b', 'भ': 'bh', 'म': 'm', 'य': 'y', 'र': 'r',
  'ल': 'l', 'व': 'v', 'श': 'sh', 'ष': 'sh', 'स': 's', 'ह': 'h', 'ळ': 'l',
};
const Map<String, String> _vowels = {
  'अ': 'a', 'आ': 'a', 'इ': 'i', 'ई': 'i', 'उ': 'u', 'ऊ': 'u', 'ए': 'e', //
  'ऐ': 'ai', 'ओ': 'o', 'औ': 'au', 'ऑ': 'o', 'ऍ': 'e', 'ऋ': 'ri',
};
const Map<String, String> _signs = {
  'ा': 'a', 'ि': 'i', 'ी': 'i', 'ु': 'u', 'ू': 'u', 'े': 'e', 'ै': 'ai', //
  'ो': 'o', 'ौ': 'au', 'ॉ': 'o', 'ॅ': 'e', 'ृ': 'ri',
};
const String _joiner = '्';

final RegExp _hindi = RegExp('[\u0900-\u097F]+');

/// [text] with Hindi script in English letters: "कितना" is "kitna". The same
/// rules as `hearing.py` on the server.
String inEnglishLetters(String text) => text
    .replaceAll('\u093C', '')
    .replaceAllMapped(_hindi, (m) => _romanise(m[0]!));

String _romanise(String word) {
  // Letters, whether they are a vowel, and whether Hindi leaves it unwritten.
  final parts = <(String, bool, bool)>[];
  final chars = word.split('');
  for (var i = 0; i < chars.length; i++) {
    final after = i + 1 < chars.length ? chars[i + 1] : '';
    if (_consonants[chars[i]] case final plain?) {
      parts.add((plain, false, false));
      if (!_signs.containsKey(after) && after != _joiner) {
        parts.add(('a', true, true));
      }
    } else if (_signs[chars[i]] ?? _vowels[chars[i]] case final plain?) {
      parts.add((plain, true, false));
    } else if ('ंँ'.contains(chars[i])) {
      parts.add(('n', true, false));
    } else if (int.tryParse(latinDigits(chars[i])) != null) {
      parts.add((latinDigits(chars[i]), false, false));
    }
  }
  if (parts.isNotEmpty && parts.last.$3) parts.removeLast();
  final kept = StringBuffer();
  for (var i = 0; i < parts.length; i++) {
    // An unwritten vowel between two spoken syllables is silent.
    final silent =
        parts[i].$3 &&
        i >= 2 &&
        i + 2 < parts.length &&
        parts[i - 2].$2 &&
        !parts[i + 1].$2 &&
        parts[i + 2].$2;
    if (!silent) kept.write(parts[i].$1);
  }
  return kept.toString();
}

final List<(RegExp, String)> _folds = [
  for (final (pattern, plain) in const [
    ('[^a-z0-9]', ''), ('tch', 'ch'), ('ck', 'k'), ('ph', 'f'), //
    ('x', 'ks'), ('qu?', 'k'), ('w', 'v'), ('z', 'j'),
    ('c(?=[eiy])', 's'), ('c(?!h)', 'k'), ('chh', 'ch'),
    ('(?<=[bdgjkpt])h', ''), ('sh', 's'), ('(?<=[aeiou])h(?![aeiou])', ''),
    (r'(?:ee|ea|ie|ey|y$|y(?![aeiou]))', 'i'), ('(?:oo|ou|ue|ew)', 'u'),
    ('(?:ai|ay|ei)', 'e'), ('(?:au|aw|oa|ow)', 'o'), ('aa+', 'a'),
    (r'(?<=.[^aeiou])e$', ''),
  ])
    (RegExp(pattern), plain),
];

/// A word as it is heard, so spellings of one sound come out the same.
String _sound(String word) {
  var w = word.toLowerCase();
  for (final (pattern, plain) in _folds) {
    w = w.replaceAll(pattern, plain);
  }
  return w.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
}

String _bones(String heard) => heard.isEmpty
    ? ''
    : ('aeiou'.contains(heard[0]) ? 'a' : '') +
          heard.replaceAll(RegExp('[aeiou]+'), '');

/// English words Hindi letters do not lead back to: "अप", "शैंपू".
const Map<String, String> _english = {
  'ap': 'Up', 'shainpu': 'Shampoo', 'shaimpu': 'Shampoo', 'minat': 'Minute', //
  'forchyun': 'Fortune', 'forchun': 'Fortune', 'kapi': 'Copy', 'kopi': 'Copy',
  'chay': 'Chai', 'sop': 'Soap', 'jus': 'Juice', 'kold': 'Cold', 'aiyl': 'Oil',
  'aayl': 'Oil', 'oyl': 'Oil', 'pin': 'Pin', 'roj': 'Rose', 'roz': 'Rose',
  'nyu': 'New', 'fres': 'Fresh', 'natural': 'Natural', 'blu': 'Blue',
  'laifboy': 'Lifebuoy',
  'bhujiya': 'Bhujia',
  'gren': 'Green',
  'vait': 'White',
  'blaik': 'Black',
  'rail': 'Rail',
};

int _beats(String heard) => RegExp('[aeiou]+').allMatches(heard).length;

/// Shared letters in order, 0 to 1.
double _shared(String a, String b) {
  if (a.isEmpty || b.isEmpty) return 0;
  var row = List.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    final next = List.filled(b.length + 1, 0);
    for (var j = 1; j <= b.length; j++) {
      next[j] = a[i - 1] == b[j - 1]
          ? row[j - 1] + 1
          : math.max(row[j], next[j - 1]);
    }
    row = next;
  }
  return 2 * row.last / (a.length + b.length);
}

/// How alike two words sound, 0 to 1.
double soundsAlike(String a, String b) => _alike(_sound(a), _sound(b));

double _alike(String x, String y) {
  if (x == y) return x.isEmpty ? 0 : 1;
  final (p, q) = (_bones(x), _bones(y));
  var score = 0.5 * _shared(x, y) + 0.5 * _shared(p, q);
  if (p == q && p.length > 1) score = math.max(score, 0.86);
  // "Butter" is not "Battery": it is a syllable short.
  if (_beats(x) != _beats(y)) score -= 0.05;
  if (x.isEmpty || y.isEmpty || x[0] != y[0]) score -= 0.12;
  return math.max(0, score);
}

/// [word] as its maker spells it, if it sounds like something known.
String _spelled(String word, Iterable<(String, String)> known) {
  final heard = _sound(word);
  if (heard.length < 2) return _title(word);
  if (_english[word.toLowerCase()] case final spelled?) return spelled;
  var best = '';
  // Short words sound like too much else.
  final least = heard.length <= 3 ? 0.99 : 0.85;
  var nearest = 0.0;
  for (final (spelling, sound) in known) {
    final score = _alike(heard, sound);
    if (score < least) continue;
    // Several can sound the same: "Plus" and "Pulse". The letters decide.
    final close =
        score + 0.1 * _shared(word.toLowerCase(), spelling.toLowerCase());
    if (close > nearest) {
      best = spelling;
      nearest = close;
    }
  }
  return best.isEmpty ? _title(word) : best;
}

String _title(String word) => word.isEmpty || word.contains(RegExp('[A-Z]'))
    ? word
    : word[0].toUpperCase() + word.substring(1);

/// What is said around a name and is not part of it.
final RegExp _before = RegExp(
  r"^((to|toh|haan|han|ji|are|arre|hello|nahin|nahi|no|yes)\s+)*"
  r"((iska|isko|is ka|iski|inka|the|its|it's|it is|this is|that is|product|"
  r"ye|yeh|yah|vah|voh|vo|to|toh)\s+)*"
  r"((naam|nam|name|is|hai|kehte|bolte|called|to|toh)\s+)*",
  caseSensitive: false,
);
final RegExp _behind = RegExp(
  r'(\s+(hai|hain|he|ji|bhai|likho|likh|lo|do|dijiye|bolo|bolte|kehte|kahate|'
  r'isko|ise|naam|ka|ki|ke|please))+$',
  caseSensitive: false,
);

/// The name in [said], or empty when there is none.
///
/// [read] is what the photo showed, if anything: when the owner only says it
/// again, its spelling is the better one.
String nameFrom(String said, {String read = ''}) {
  var text = inEnglishLetters(nameWords(said))
      .replaceAll(RegExp(r'[,.;:!?"]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  text = text
      .replaceAll(
        RegExp(r'\bparle\s+(ji|jee|g)\b', caseSensitive: false),
        'Parle-G',
      )
      .replaceFirst(_before, '')
      .replaceFirst(_behind, '')
      .trim();
  if (text.isEmpty) return '';

  final readWords = read.split(' ').where((w) => w.isNotEmpty).toList();
  final words = <String>[];
  for (final word in text.split(' ')) {
    // "100 gram" stays as it was said.
    if (words.isNotEmpty && double.tryParse(words.last) != null) {
      words.add(word);
      continue;
    }
    words.add(
      _spelled(word, [for (final w in readWords) (w, _sound(w)), ..._bySound]),
    );
  }
  final name = words.join(' ');
  // Said again, in full or in part, about a name that was half read.
  final again =
      readWords.isNotEmpty &&
      words.length <= readWords.length &&
      words.every((w) => readWords.any((r) => soundsAlike(w, r) >= 0.9));
  return again ? read : name;
}
