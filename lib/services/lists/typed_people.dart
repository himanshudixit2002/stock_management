/// People as somebody types them out of the khata: "ramesh 450", "gupta ji 1200
/// dena", "Meena 98111 22233 - 300 baki", under a line like "Udhaar khata 25 Dec".
library;

import '../shop_scan/spoken_value.dart' show latinDigits;
import 'list_cells.dart'
    show
        countUnitOf,
        dotsOrNot,
        isLooseUnit,
        isSizeWord,
        saysOpen,
        sideIn,
        withoutDots;
import 'list_reader.dart';
import 'list_words.dart' show gstWords;

/// Not inside a word: `\b` knows no Hindi letters.
const String _start = r'(?<![\p{L}\p{M}\p{N}])';
const String _end = r'(?![\p{L}\p{M}\p{N}])';

RegExp _words(String pattern) =>
    RegExp(dotsOrNot(pattern), caseSensitive: false, unicode: true);

Set<String> _set(String words) =>
    withoutDots(words).split(RegExp(r'\s+')).toSet();

final RegExp _phone = RegExp(
  r'(?<![\d.])(?:\+?91[\s-]?|0)?([6-9]\d{4}[\s-]?\d{5}|[6-9]\d{2}[\s-]?\d{3}[\s-]?\d{4})(?![\d.])',
);

const String _months =
    'jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|'
    'aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?|'
    'जनवरी|फरवरी|फ़रवरी|मार्च|अप्रैल|मई|जून|जुलाई|अगस्त|सितंबर|सितम्बर|'
    'अक्टूबर|अक्तूबर|नवंबर|नवम्बर|दिसंबर|दिसम्बर';
const String _dayOfMonth = '(?:0?[1-9]|[12]\\d|3[01])';

/// Days, times and years, which are no money: "25/12/2026", "25/12", "12 Nov",
/// "Dec 2026", "2025-26", "10:30 pm".
final RegExp _day = _words(
  '(?<![\\d.])\\d{1,2}[/.-]\\d{1,2}[/.-]\\d{2,4}(?!\\d)|'
  '(?<![\\d./])$_dayOfMonth/(?:0?[1-9]|1[0-2])(?![\\d/])|'
  '(?<!\\d)$_dayOfMonth(?:st|nd|rd|th)?\\s*(?:$_months)$_end'
  "(?:,?\\s*(?:20\\d\\d|'\\d\\d)(?!\\d))?|"
  "$_start(?:$_months)\\s*(?:20\\d\\d|'\\d\\d)(?!\\d)|"
  '(?<!\\d)20\\d\\d\\s*[-/]\\s*(?:20)?\\d\\d(?!\\d)|'
  '(?<!\\d)\\d{1,2}:\\d{2}(?::\\d{2})?(?!\\d)\\s*(?:[ap]\\.?m$_end\\.?)?',
);

const String _rupee =
    'rs|inr|rupees|rupee|rupay|rupaya|rupaye|rupiya|rupiye|rupya|rupye|'
    'rupaiya|rupaiye|rupe|रु|रू|रुपये|रुपए|रुपया|रुपै|रूपये|रूपए|रूपया';
const String _lakh = 'lakhs?|lacs?|लाख';
const String _thousand = 'hazaar|hazar|hajaar|hajar|thousand|हज़ार|हजार|हज़ार';
const String _hundred = 'sau|hundred|सौ';
const String _number = r'\d[\d,]*(?:\.\d+)?';

/// "5 hazar 600", "2.5k", "1 lakh 20 hazar".
final RegExp _spelled = _words(
  '(?<![\\d.,])(?:$_number(?:k|\\s*(?:$_lakh|$_thousand|$_hundred))$_end\\s*)+'
  '(?:\\d{1,3}(?![\\d.,/]))?',
);
final RegExp _spelledPart = _words(
  '($_number)\\s*(?:($_lakh)|($_thousand|k)|($_hundred))?',
);

/// "450 rupaye 50 paise"
final RegExp _paise = _words(
  '(\\d[\\d,]*)(?:\\s*(?:$_rupee)\\.?\\s*|\\s+)(\\d{1,2})\\s*'
  '(?:paise|paisa|पैसे|पैसा)$_end',
);

/// "450+200", "450 aur 200", "450 + 200 = 650"
final RegExp _added = _words(
  '(?<![\\d.])$_number(?:\\s*(?:\\+|${_start}aur$_end|${_start}and$_end|और)\\s*'
  '$_number)+(?:\\s*=\\s*($_number))?',
);

/// A sum, with what belongs to it: "Rs. 1,250/-", "- ₹450".
final RegExp _sum = _words(
  '(?:$_start(?:$_rupee)\\.?\\s*|₹\\s*)?(-?\\s*)($_number)\\s*'
  '(?:/-|/=|₹|(?:$_rupee)$_end\\.?)?',
);

final RegExp _chat = RegExp(
  r'^\s*\[?\d{1,2}[/.-]\d{1,2}(?:[/.-]\d{2,4})?,?\s+\d{1,2}:\d{2}(?::\d{2})?'
  r'\s*(?:[ap]\.?m\.?)?\]?\s*(?:-\s*)?[^:]{1,40}:\s*',
  caseSensitive: false,
);
final RegExp _place = RegExp(r'^\s*(?:\d{1,3}\s*[.)]\s*|[-•▪●*➡]+\s*)');
final RegExp _letters = RegExp(r'\p{L}', unicode: true);

/// Words about money and the khata, before or behind a name and no part of it.
final Set<String> _aboutMoney = {
  ..._rupee.split('|').map(withoutDots),
  ..._set(
    'dr cr debit credit get give receivable payable lena lene leni dena dene '
    'deni dega degi denge lega legi lenge baki baaki bakaya bakya udhar udhaar '
    'udhari udhaari udari due dues owe owes advance jama balance bal total '
    'kul jod amount amt pending khata khaata khate khatabook hisab '
    'hisaab diya diye paid mila mile liya liye paise paisa '
    'लेना लेने लेनी देना देने देनी देगा देगी देंगे लेगा लेगी लेंगे बाकी बाक़ी '
    'उधार उधारी बकाया जमा एडवांस कुल जोड़ जोड़ टोटल खाता खाते हिसाब दिया दिए '
    'मिला मिले लिया लिए पैसे पैसा',
  ),
};

/// Small words behind a name or behind the money: "ramesh ko", "dene hain".
final Set<String> _atEnd = _set(
  'hai hain he h hu hun hoon ho tha the thi thay ka ke ki ko se ne me mein par '
  'pe only abhi tak bhi hi sirf old purana purane purani pichla pichle pichli '
  'aur and '
  'है हैं हे हूं हूँ हो था थे थी का के की को से ने में मे पर सिर्फ केवल मात्र '
  'अभी तक भी ही पुराना पुराने पुरानी पिछला पिछले पिछली और',
);

/// And in front of a name: "mujhe ramesh se", "sirf ramesh".
final Set<String> _atStart = _set(
  'sirf aur and mujhe mujhko maine humko hamko hame hume to from '
  'सिर्फ केवल और मुझे मुझको मैंने हमको हमें',
);

/// Only before a word about money: "purana baki ramesh", "I owe gupta". The "Old
/// Delhi Store" and "I K Traders" keep their names.
final Set<String> _beforeMoney = _set(
  'old purana purane purani pichla pichle pichli last grand i we abhi '
  'पुराना पुराने पुरानी पिछला पिछले पिछली अभी',
);

/// What stands over a list, or beside its sum, and is nobody.
final Set<String> _overList = _set(
  'list lists customers clients grahak suppliers parties name names naam date '
  'tarikh tareekh details monday tuesday wednesday thursday friday saturday '
  'sunday somwar somvar mangalwar mangalvar budhwar budhvar guruwar guruvar '
  'shukrawar shukravar shaniwar shanivar raviwar ravivar itwar aaj today kal '
  'yesterday month mahina mahine '
  'लिस्ट सूची ग्राहक ग्राहकों नाम तारीख तारीख़ सोमवार मंगलवार बुधवार गुरुवार '
  'शुक्रवार शनिवार रविवार इतवार आज कल महीना महीने',
);

/// The same, where no money stands beside it. "Kirana party 450" is somebody.
final Set<String> _alone = _set(
  'customer client party supplier my our mera meri mere hamara hamari hamare '
  'dukan dukaan shop store kirana of for main '
  'पार्टी सप्लायर मेरा मेरी मेरे हमारा हमारी हमारे दुकान किराना',
);
final Set<String> _totals = _set('total kul jod कुल जोड़ टोटल');
final RegExp _month = _words('^(?:$_months)\$');

/// Where a part of the line ends: the phone, the money, a bracket, a dash.
const String _cut = '\u0001';
final RegExp _ends = RegExp(
  '[=:,;|()\\[\\]+₹$_cut]+|/-|(?:^|(?<=\\s))[-–—.]+(?=\\s|\$)',
);

/// One line, understood.
class _Line {
  const _Line({
    this.name = '',
    this.phone = '',
    this.amount = 0,
    this.side,
    this.open = false,
    this.minus = false,
    this.isTotal = false,
    this.supplier,
  });

  /// Empty when it is nobody: a heading, a total.
  final String name;
  final String phone;
  final double amount;

  /// Whether they owe the shop, as far as the words say it.
  final bool? side;

  /// "baki", "udhaar": open in the usual way, whoever they are.
  final bool open;
  final bool minus;
  final bool isTotal;

  /// "Customers", "Suppliers": who stands under it.
  final bool? supplier;

  bool get isHeading => name.isEmpty && phone.isEmpty && amount == 0;

  /// With the line below it. Copied out of a table each cell is a line of its own:
  /// "Ramesh", "98111 22233", "450". Null when [below] is not a part of it.
  _Line? withBelow(_Line below) {
    if (name.isEmpty || below.name.isNotEmpty || below.isTotal) return null;
    if (phone.isNotEmpty && below.phone.isNotEmpty) return null;
    if (amount > 0 && below.amount > 0 || below.isHeading) return null;
    final money = below.amount > 0 ? below : this;
    return _Line(
      name: name,
      phone: phone + below.phone,
      amount: money.amount,
      side: money.side,
      open: money.open,
      minus: money.minus,
      supplier: supplier,
    );
  }
}

String _bare(String word) =>
    withoutDots(word.toLowerCase()).replaceAll(RegExp(r'\.+$'), '');

_Line? _lineIn(String written, Iterable<String> shopNames) {
  var line = latinDigits(written)
      .replaceAll('\u00a0', ' ')
      .replaceFirst(_chat, '')
      .replaceAll(RegExp(r'[*_~`]+'), '')
      .replaceFirst(_place, '')
      .replaceAll(_day, _cut);
  if (!RegExp(r'[\p{L}\d]', unicode: true).hasMatch(line)) return null;
  final phone = _phone.firstMatch(line);
  if (phone != null) line = line.replaceRange(phone.start, phone.end, _cut);
  line = line
      .replaceAllMapped(_spelled, (m) => '${_inFigures(m[0]!)} ')
      .replaceAllMapped(_paise, (m) => '${m[1]}.${m[2]!.padLeft(2, '0')} ')
      .replaceAllMapped(_added, (m) => m[1] ?? _addedUp(m[0]!));
  final side = sideIn(line);
  final open = side == null && saysOpen(line);

  // What is open stands last: "Ramesh 2 no. gali 450".
  final sum = _sum.allMatches(line).lastOrNull;
  var amount = 0.0;
  var minus = false;
  if (sum != null) {
    amount = _of(sum[2]!);
    minus = side == null && sum[1]!.contains('-') && _isMinus(line, sum);
    line = line.replaceRange(sum.start, sum.end, _cut);
    // "Ramesh 450 diya 200 baki 250": with only words about money in between all
    // of them are sums.
    final first = RegExp(
      r'(?<![\p{L}\p{M}\d.])\d',
      unicode: true,
    ).firstMatch(line);
    if (first != null && first.start < sum.start) {
      final between = line.substring(first.start, sum.start);
      if (_letters.hasMatch(between) &&
          _nameIn(between.replaceAll(RegExp(r'[\d.,]+'), _cut)).isEmpty) {
        line = line.replaceRange(first.start, sum.start, _cut);
      }
    }
  }

  final words = [
    for (final part in line.split(_ends))
      for (final word in part.split(RegExp(r'\s+')))
        if (_letters.hasMatch(word)) _bare(word),
  ];
  final isTotal = words.any(_totals.contains);
  final isSomebody = phone != null || amount > 0;
  var name = _nameIn(line);
  if (phone == null &&
      name.isNotEmpty &&
      _isNobody(words, isSomebody, shopNames)) {
    name = '';
  }
  // Abhi is a name as well, and "abhi tak" is not.
  if (name.isEmpty &&
      isSomebody &&
      !isTotal &&
      words.contains('abhi') &&
      !words.contains('tak')) {
    name = 'Abhi';
  }
  // "Khata 2026"
  if (name.isEmpty &&
      words.isNotEmpty &&
      !isTotal &&
      amount >= 2015 &&
      amount < 2040 &&
      RegExp(r'^\s*\d+\s*$').hasMatch(sum![0]!)) {
    amount = 0;
  }
  bool says(Set<String> any) => words.any(any.contains);
  return _Line(
    name: name,
    phone: phone == null ? '' : phone[1]!.replaceAll(RegExp(r'[\s-]'), ''),
    amount: amount,
    side: side,
    open: open,
    minus: minus,
    isTotal: isTotal,
    supplier: says(const {'supplier', 'suppliers', 'सप्लायर'})
        ? true
        : says(const {'customer', 'customers', 'grahak', 'ग्राहक', 'ग्राहकों'})
        ? false
        : null,
  );
}

/// Whether nobody is called like this: "Udhaar khata", "Demo Traders khata",
/// "December total". [hasMoney]: a sum stands beside it.
bool _isNobody(List<String> words, bool hasMoney, Iterable<String> shopNames) {
  final about = [
    for (final word in words)
      if (!_aboutMoney.contains(word)) word,
  ];
  bool nobody(String word) =>
      _overList.contains(word) ||
      !hasMoney && _alone.contains(word) ||
      _atEnd.contains(word) ||
      _atStart.contains(word) ||
      _beforeMoney.contains(word) ||
      _month.hasMatch(word);
  if (about.every(nobody)) return true;
  if (hasMoney) return false;
  // The name of the shop stands over many a khata.
  for (final shop in shopNames) {
    final own = {
      for (final word in shop.split(RegExp(r'\s+')))
        if (_letters.hasMatch(word)) _bare(word),
    };
    final said = {
      for (final word in about)
        if (own.contains(word) || !nobody(word)) word,
    };
    final whole = said.containsAll(own);
    if (own.containsAll(said) && (whole || about.length < words.length)) {
      return true;
    }
  }
  return false;
}

double _of(String number) =>
    double.tryParse(number.replaceAll(RegExp(r'[,\s]'), '')) ?? 0;

String _figures(double n) =>
    n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(2);

/// "5 hazar 600" is 5600.
String _inFigures(String said) {
  var sum = 0.0;
  for (final m in _spelledPart.allMatches(said)) {
    final times = m[2] != null
        ? 100000
        : m[3] != null
        ? 1000
        : m[4] != null
        ? 100
        : 1;
    sum += _of(m[1]!) * times;
  }
  return _figures(sum);
}

String _addedUp(String said) => _figures(
  RegExp(_number).allMatches(said).fold(0, (sum, m) => sum + _of(m[0]!)),
);

/// The name in [line], without the words around it.
String _nameIn(String line) {
  final parts = <String>[];
  for (final part in line.split(_ends)) {
    final words = [
      for (final word in part.split(RegExp(r'\s+')))
        if (word.isNotEmpty) word,
    ];
    bool about(int i, Set<String> set) => set.contains(_bare(words[i]));
    while (words.isNotEmpty) {
      final last = words.length - 1;
      // "dena h", but Suresh H is called so.
      final isInitial =
          _bare(words[last]) == 'h' &&
          last > 0 &&
          !about(last - 1, _aboutMoney);
      if (about(last, _aboutMoney) || about(last, _atEnd) && !isInitial) {
        words.removeLast();
      } else if (about(0, _aboutMoney) ||
          about(0, _atStart) ||
          last > 0 && about(0, _beforeMoney) && about(1, _aboutMoney)) {
        words.removeAt(0);
      } else {
        break;
      }
    }
    final name = words
        .join(' ')
        .replaceAll(RegExp(r'^[\s\-–.]+|[\s\-–.]+$'), '');
    if (_letters.hasMatch(name)) parts.add(name);
  }
  final name = parts.join(' ');
  if (name != name.toLowerCase()) return name;
  return [
    for (final word in name.split(' '))
      if (word.isNotEmpty) '${word[0].toUpperCase()}${word.substring(1)}',
  ].join(' ');
}

/// "Ramesh - 450" has a dash between two things, "Ramesh -450" a minus.
bool _isMinus(String line, RegExpMatch sum) {
  final before = line.substring(0, sum.start);
  return sum[1] == '-' && (before.isEmpty || before.endsWith(' '));
}

/// The lines of [text] that say something, and what belongs to one person as one.
List<({int row, String text, _Line line})> _linesOf(
  String text,
  Iterable<String> shopNames,
) {
  final all = <({int row, String text, _Line line})>[];
  for (final (i, written) in text.split(RegExp(r'\r?\n')).indexed) {
    final line = _lineIn(written, shopNames);
    if (line == null) continue;
    final above = all.lastOrNull;
    if (above?.line.withBelow(line) case final whole?) {
      all.last = (row: above!.row, text: '${above.text} $written', line: whole);
    } else {
      all.add((row: i + 1, text: written, line: line));
    }
  }
  return all;
}

/// The people in [text], line by line.
///
/// A line that is nobody says who owes whom for those below it: "Lena hai",
/// "Udhaar khata", "Suppliers". [shopNames]: what the shop is called, because
/// that stands over many a khata.
ReadList typedPeople(String text, {Iterable<String> shopNames = const []}) {
  final people = <ListPerson>[];
  final left = <LeftRow>[];
  ({bool? side, bool open, bool? supplier}) over = (
    side: null,
    open: false,
    supplier: null,
  );
  var sum = 0.0;
  for (final (:row, text: written, :line) in _linesOf(text, shopNames)) {
    if (line.isHeading) {
      if (line.side != null || line.open || line.supplier != null) {
        over = (
          side: line.side,
          open: line.open,
          supplier: line.supplier ?? over.supplier,
        );
      }
      continue;
    }
    if (line.name.isEmpty) {
      final isSum = line.isTotal || line.phone.isEmpty && line.amount == sum;
      left.add((
        row: row,
        text: written.trim(),
        why: isSum ? LeftWhy.note : LeftWhy.noName,
      ));
      continue;
    }
    sum += line.amount;
    final says = line.side != null || line.open;
    final side = says ? line.side : over.side;
    people.add(
      ListPerson(
        row: row,
        name: line.name,
        phone: line.phone,
        balance: line.amount,
        theyOwe: line.amount == 0 || side == null ? null : side != line.minus,
        stillOpen: line.amount > 0 && (says ? line.open : over.open),
        minus: line.minus,
        supplier: over.supplier,
      ),
    );
  }
  return ReadList(
    kind: ListKind.people,
    kindSure: true,
    columns: const [],
    typed: true,
    people: people,
    left: left,
  );
}

/// Whether [text] stands over a khata and is nobody: "Udhaar khata 25 Dec", the
/// name of the shop.
bool isOverKhata(String text, {Iterable<String> shopNames = const []}) =>
    _lineIn(text, shopNames)?.isHeading ?? false;

/// What a text is most likely about: people when it has their phones or says who
/// owes whom, goods when it has sizes, units, prices or things the app knows.
/// Null when it could be either: "ramesh 450".
ListKind? typedKind(
  String text, {
  required bool Function(String name) isThing,
  required bool Function(String name) isPerson,
  Iterable<String> shopNames = const [],
}) {
  var (all, people, goods) = (0, 0, 0);
  // "Udhaar khata" stands over it.
  var isKhata = false;
  for (final (row: _, text: written, line: person) in _linesOf(
    text,
    shopNames,
  )) {
    final line = latinDigits(written).toLowerCase().replaceFirst(_chat, '');
    final says = person.side != null || person.open;
    if (person.isHeading) {
      isKhata =
          isKhata ||
          says ||
          person.supplier != null ||
          _words('$_start(?:khaa?ta|hisaa?b|खाता|हिसाब)$_end').hasMatch(line);
      continue;
    }
    if (person.name.isEmpty || !RegExp(r'\d').hasMatch(line)) continue;
    all++;
    if (person.phone.isNotEmpty || isPerson(person.name)) {
      people += 2;
    } else if (says && gstWords(line) == null) {
      people += 2;
    }
    final sized = line
        .split(RegExp(r'[^\p{L}\p{M}\p{N}%₹]+', unicode: true))
        .any(
          (w) =>
              w.contains('%') ||
              const {'mrp', 'gst', 'rate', 'qty'}.contains(w) ||
              _isUnit(w.replaceFirst(RegExp(r'^\d+(?:\.\d+)?'), '')),
        );
    if (sized || isThing(person.name)) goods += 2;
  }
  if (all == 0) return isKhata ? ListKind.people : ListKind.goods;
  if (isKhata && goods <= all) return ListKind.people;
  if (people > goods && people >= all * .6) return ListKind.people;
  if (goods >= people && goods >= all * .5) return ListKind.goods;
  return null;
}

/// "no" and "in" are words of their own, and no sign of goods.
bool _isUnit(String word) =>
    word.length > 1 &&
    !const {'no', 'in', 'ka', 'number'}.contains(word) &&
    (countUnitOf(word) != null || isLooseUnit(word) || isSizeWord(word));
