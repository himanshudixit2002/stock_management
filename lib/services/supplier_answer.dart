/// What a supplier wrote back to a list: "3 nahi, 5 ka rate 110, 2 sirf 4 box".
///
/// Read with rules on the phone, so it costs nothing and needs no internet. The
/// lines of a list have numbers, and that is what people answer with. A name works
/// too, in English, Hinglish or Hindi. What is not clear is said to be not clear: a
/// wrong guess here is a van without sugar.
library;

import 'dart:math' as math;

import '../models/goods_draft.dart' show packWords;
import '../models/product_model.dart';
import '../utils/product_search.dart' show searchProductsRanked;
import '../utils/supplier_message.dart' show isOurOwnLine;
import '../utils/unit_conversion.dart';
import 'lists/list_cells.dart' show countUnitOf;
import 'shop_scan/spoken_value.dart' show latinDigits;
import 'supplier_answer_words.dart';

/// One thing on a list that was sent, with the number it had there.
class AskedThing {
  const AskedThing({
    required this.number,
    required this.product,
    required this.asked,
    this.lastPrice,
  });

  final int number;
  final ProductModel product;

  /// In the smallest unit.
  final int asked;

  /// What one piece cost last time, as far as anybody knows.
  final double? lastPrice;

  int get each => product.packUnit.trim().isEmpty
      ? 1
      : normalizeUnitsPerPack(product.unitsPerPack);

  /// How many boxes the list asked for, or 0 where it counted pieces.
  double get boxes => each > 1 && asked >= each ? asked / each : 0;
}

/// What they say about one thing.
enum TheySay {
  /// Not a word.
  nothing,

  /// They have it, all that was asked for.
  yes,

  /// Another number of it, see [AnswerLine.quantity].
  another,

  /// They do not have it.
  no,

  /// It comes on another day than the rest.
  later,

  /// Something that a person has to read.
  unclear,
}

/// What the answer says about one thing of the list.
class AnswerLine {
  const AnswerLine({
    required this.thing,
    this.says = TheySay.nothing,
    int? quantity,
    this.price,
    this.namesPrice = false,
    this.words = '',
    this.isSure = true,
  }) : _quantity = quantity;

  final AskedThing thing;
  final TheySay says;
  final int? _quantity;

  /// How many will come, in the smallest unit.
  int get quantity => switch (says) {
    TheySay.no => 0,
    TheySay.another => _quantity ?? thing.asked,
    _ => thing.asked,
  };

  /// What one piece costs now, where they wrote it.
  final double? price;

  /// They wrote a price. Also when [price] is not told to who may not see it.
  final bool namesPrice;

  /// How they wrote it.
  final String words;

  /// False when somebody has to look at it before it counts.
  final bool isSure;
}

/// Everything a supplier wrote back.
class SupplierAnswer {
  const SupplierAnswer({
    required this.lines,
    this.yesToRest = false,
    this.comesOn,
    this.rest = const [],
  });

  /// One for each thing of the list, in its order.
  final List<AnswerLine> lines;

  /// "Baki sab hai": they have everything they did not name.
  final bool yesToRest;

  /// The day they will come, if they wrote one.
  final DateTime? comesOn;

  /// What stands in it and could not be understood, as they wrote it.
  final List<String> rest;

  Iterable<AnswerLine> get said =>
      lines.where((line) => line.says != TheySay.nothing);

  /// Reads [text] as the answer to the [things] that were asked for. Without
  /// [seesPrices] a price is not told, only that there is one.
  factory SupplierAnswer.read(
    String text,
    List<AskedThing> things, {
    DateTime? now,
    bool seesPrices = true,
  }) => _Reader(text, things, now ?? DateTime.now(), seesPrices).read();
}

// --- Reading it --------------------------------------------------------------

/// One thing that is being said, and what it is about.
class _Saying {
  final things = <AskedThing>[];

  /// How many of [things] stood before the last comma.
  int beforeComma = 0;
  bool isByNumber = false;

  /// What is said stands in front: "no sugar, tea".
  bool isBefore = false;

  /// The words could mean more than one thing.
  bool isOneOfThem = false;

  bool no = false;
  bool yes = false;
  bool hai = false;
  bool only = false;
  bool later = false;
  bool isOpen = false;
  double? count;
  String unit = '';
  double? more;
  String moreUnit = '';
  bool isCountAfterNo = false;
  double? price;
  String per = '';
  bool isDearer = false;

  /// It has words that nobody here knows.
  bool hasOther = false;

  /// "Uski jagah Fortune": names behind it are what they have instead.
  bool isInstead = false;
  int at = -1;
  int end = -1;

  bool get says =>
      no ||
      yes ||
      hai ||
      later ||
      isDearer ||
      isOpen ||
      count != null ||
      price != null;

  void take(AnswerToken token) {
    if (at < 0) at = token.at;
    end = math.max(end, token.end);
  }
}

class _Reader {
  _Reader(String text, this.things, this.now, this.seesPrices)
    : text = _withoutOurs(text) {
    // Of the same length, so that a place in one is a place in the other.
    tokens = takeApart(
      latinDigits(
        this.text,
      ).replaceAllMapped(chatHead, (m) => ' ' * (m.end - m.start)),
    );
    goods = [for (final thing in things) NamedGoods(thing)];
    most = things.fold(0, (most, thing) => math.max(most, thing.number));
    byNumber = {for (final thing in things) thing.number: thing};
  }

  /// The greeting and the last line of our own message, when all of it was copied.
  static String _withoutOurs(String text) => text
      .split(RegExp(r'\r?\n'))
      .map((line) => isOurOwnLine(line) ? '' : line)
      .join('\n');

  final String text;
  final List<AskedThing> things;
  final DateTime now;
  final bool seesPrices;
  late final List<AnswerToken> tokens;
  late final List<NamedGoods> goods;
  late final Map<int, AskedThing> byNumber;
  late final int most;

  final _found = <AskedThing, AnswerLine>{};
  final _bare = <_Saying>[];
  final _rest = <String>[];
  bool _yesToRest = false;
  bool _named = false;
  DateTime? _comesOn;
  var _now = _Saying();

  /// "Sab", "baki": what comes now is about all the others.
  bool _aboutRest = false;

  /// Words of this part that nothing was made of.
  int _lostAt = -1;
  int _lostEnd = -1;

  AnswerToken? _at(int i) => i >= 0 && i < tokens.length ? tokens[i] : null;

  /// The next token that is no small word, and whether something ended before it.
  AnswerToken? _after(int i, {bool overCommas = false}) {
    for (var j = i + 1; j < tokens.length; j++) {
      final token = tokens[j];
      if (token.isEnd || (token.kind == TokenKind.comma && !overCommas))
        return null;
      if (token.kind == TokenKind.comma) continue;
      if (token.kind == TokenKind.sign &&
          token.plain != '₹' &&
          token.plain != '@') {
        continue;
      }
      if (token.isWord && _isSmall(token)) continue;
      return token;
    }
    return null;
  }

  static bool _isSmall(AnswerToken token) =>
      token.means.isNotEmpty &&
      token.means.every((m) => m == Means.little || m == Means.polite);

  SupplierAnswer read() {
    if (things.isEmpty) return const SupplierAnswer(lines: []);
    final pairs = _pairs();
    var i = 0;
    while (i < tokens.length) {
      i = _step(i, pairs);
    }
    _flush();
    _lose();

    // "3, 7, 9" and nothing else: the list asks for the numbers of what is not
    // there.
    for (final saying in _bare) {
      // "3 10" may be ten of the third.
      final isPair =
          saying.things.length == 2 &&
          _bare.length == 1 &&
          !tokens.any((t) => !t.isNumber);
      _write(
        saying,
        TheySay.no,
        isSure: saying.isByNumber && !_named && !isPair,
      );
    }
    // "3 nahi, baki".
    if (_aboutRest && _found.isNotEmpty) _yesToRest = true;
    return SupplierAnswer(
      lines: [
        for (final thing in things) _found[thing] ?? AnswerLine(thing: thing),
      ],
      yesToRest: _yesToRest,
      comesOn: _comesOn,
      rest: _rest,
    );
  }

  /// The lines that are two bare numbers, "3 10", where several are: a number of
  /// the list, and how many.
  Set<int> _pairs() {
    final starts = <int>{};
    var from = 0;
    for (var i = 0; i <= tokens.length; i++) {
      if (i < tokens.length && !tokens[i].isEnd) continue;
      final part = [
        for (final token in tokens.sublist(from, i))
          if (token.kind != TokenKind.sign) token,
      ];
      if (part.length == 2 && part.every((t) => t.isNumber)) starts.add(from);
      from = i + 1;
    }
    return starts.length > 1 ? starts : const {};
  }

  int _step(int i, Set<int> pairs) {
    final token = tokens[i];
    if (token.isEnd) {
      _endOfPart();
      return i + 1;
    }
    if (token.kind == TokenKind.comma) {
      // "Nahi hai, sugar ok": it says nothing about the sugar.
      if (_now.things.isEmpty && _now.no) {
        if (_lostAt < 0) _lostAt = _now.at;
        _lostEnd = math.max(_lostEnd, _now.end);
        _now = _Saying();
      }
      _now
        ..beforeComma = _now.things.length
        ..isInstead = false;
      _lose();
      return i + 1;
    }
    if (!_now.isInstead) {
      if (_nameAt(i) case (final named, final next)?) {
        return _name(named, i, next);
      }
    }
    if (token.isNumber) return _number(i, pairs);
    if (token.kind == TokenKind.sign) return _sign(i);
    return _word(i);
  }

  // --- Which thing -------------------------------------------------------------

  /// The things that the words from [i] on can mean, and where their name ends.
  (List<NamedGoods>, int)? _nameAt(int i) {
    final first = tokens[i];
    if (first.kind == TokenKind.sign) return null;
    // As it stands on the list, with its size.
    (List<NamedGoods>, int)? whole;
    for (final one in goods) {
      final end = _wholeName(one, i);
      if (end == null || end <= (whole?.$2 ?? i)) continue;
      whole = ([one], end);
    }
    if (whole != null &&
        (whole.$2 - i > 1 || first.isWord && first.means.isEmpty)) {
      return whole;
    }
    if (!first.isWord) {
      // "7up", "3 roses".
      final next = _at(i + 1);
      if (next == null || !next.isWord || !next.isGlued) return null;
      if (countUnitOf(next.plain) != null || next.means.isNotEmpty) return null;
      final these = [
        for (final one in goods)
          if (one.whole.contains(first.plain) && one.isCalled(next.plain)) one,
      ];
      return these.isEmpty ? null : (these, i + 2);
    }

    var these = _called(first, _at(i + 1));
    if (these.isEmpty) return null;
    final said = {first.plain};
    var end = i + 1;
    while (end < tokens.length) {
      final token = tokens[end];
      if (token.kind == TokenKind.sign && token.plain == '-' && token.isGlued) {
        // "Parle-G"
        if (_at(end + 1)?.isGlued ?? false) {
          end++;
          continue;
        }
        break;
      }
      if (token.isNumber) {
        final size = NamedGoods.sizeIn(token, _at(end + 1));
        final fits = size == null
            ? _isInName(end, these)
                  ? [
                      for (final one in these)
                        if (one.figures.contains(token.value)) one,
                    ]
                  : const <NamedGoods>[]
            : [
                for (final one in these)
                  if (one.sizes.contains(size)) one,
              ];
        if (fits.isEmpty) break;
        these = fits;
        end += size == null ? 1 : 2;
        continue;
      }
      if (!token.isWord) break;
      final narrower = [
        for (final one in these)
          if (token.means.isEmpty && countUnitOf(token.plain) == null
              ? one.isCalled(token.plain) || one.whole.contains(token.plain)
              : one.words.contains(token.plain))
            one,
      ];
      if (narrower.isEmpty) break;
      these = narrower;
      said.add(token.plain);
      end++;
    }
    if (these.length > 1) {
      // "Sugar" is the sugar and not the "Sugar Free".
      final exact = [
        for (final one in these)
          if (one.isAllIn(said)) one,
      ];
      if (exact.isNotEmpty) these = exact;
    }
    return (these, end);
  }

  int? _wholeName(NamedGoods one, int i) {
    if (one.whole.isEmpty) return null;
    var at = i;
    for (final word in one.whole) {
      while (at < tokens.length &&
          tokens[at].kind == TokenKind.sign &&
          at > i) {
        at++;
      }
      if (at >= tokens.length || tokens[at].plain != word) return null;
      at++;
    }
    return at;
  }

  /// A number right behind a name that is part of it: "atta 25", "kurkure 10
  /// wala".
  bool _isInName(int i, List<NamedGoods> these) {
    if (_unitAt(i + 1) != null) return false;
    final value = tokens[i].value;
    final fits = these.where((one) => one.figures.contains(value));
    if (fits.isEmpty) return false;
    if (these.length > fits.length) return true;
    final next = _at(i + 1);
    if (next != null && next.isWord && next.plain.startsWith('val'))
      return true;
    return fits.every(
      (one) => one.thing.asked != value && one.thing.boxes != value,
    );
  }

  final _calledSoFar = <String, List<NamedGoods>>{};

  List<NamedGoods> _called(AnswerToken token, AnswerToken? next) {
    // "Box file", "Band aid": a word that says something here, and is a name with
    // the word behind it.
    if (token.means.isNotEmpty ||
        countUnitOf(token.plain) != null ||
        dayWords.containsKey(token.plain)) {
      return [
        for (final one in goods)
          if (next != null && next.isWord && one.has(token.plain, next.plain))
            one,
      ];
    }
    if (numberWords.containsKey(token.plain) || token.plain.length < 2) {
      return const [];
    }
    return _calledSoFar[token.plain] ??= () {
      // Written like it before what only sounds like it: "aata" is not "Tata".
      final same = [
        for (final one in goods)
          if (one.words.contains(token.plain) ||
              one.others.contains(token.plain) ||
              (otherNames[token.plain]?.any(one.words.contains) ?? false))
            one,
      ];
      if (same.isNotEmpty) return same;
      // "Aate ka rate": as it is said in front of a small word.
      if (token.plain.endsWith('e') &&
          next != null &&
          const {'ka', 'ki', 'ke', 'ko', 'me', 'mein'}.contains(next.plain)) {
        final stem = token.plain.substring(0, token.plain.length - 1);
        final these = [
          for (final one in goods)
            if (one.words.contains('${stem}a') ||
                (otherNames['${stem}a']?.any(one.words.contains) ?? false))
              one,
        ];
        if (these.isNotEmpty) return these;
      }
      final like = [
        for (final one in goods)
          if (one.isCalled(token.plain)) one,
      ];
      if (like.isNotEmpty || token.plain.length < 4) return like;
      final found = {
        for (final hit in searchProductsRanked([
          for (final thing in things) thing.product,
        ], token.plain))
          hit.product.id,
      };
      return [
        for (final one in goods)
          if (found.contains(one.thing.product.id)) one,
      ];
    }();
  }

  int _name(List<NamedGoods> named, int i, int next) {
    // "3. sugar": the number in front is that of the list, or only a bullet.
    final before = _now;
    if (before.isByNumber &&
        !before.says &&
        before.things.length == 1 &&
        before.end <= tokens[i].at &&
        !tokens
            .sublist(0, i)
            .reversed
            .takeWhile((t) => t.at >= before.end)
            .any((t) => t.isEnd || t.kind == TokenKind.comma)) {
      final number = before.things.single;
      final own = named.where((one) => one.thing == number).firstOrNull;
      before.things.clear();
      _about(
        own != null ? [own.thing] : [for (final one in named) one.thing],
        i,
      );
      if (own == null) {
        _now.isOneOfThem = named.length > 1;
        // "10 oil ok": how many, in front of it.
        final sign = _at(_indexOf(before.at) + 1);
        final isBullet = sign != null && sign.kind == TokenKind.sign;
        if (!isBullet && _now.count == null) {
          _now.count = number.number.toDouble();
        }
      }
      _now.take(tokens[next - 1]);
      _named = true;
      return next;
    }
    _about([for (final one in named) one.thing], i);
    _now
      ..isOneOfThem = named.length > 1
      ..take(tokens[next - 1]);
    _named = true;
    return next;
  }

  int _indexOf(int at) => tokens.indexWhere((t) => t.at == at);

  /// What follows is about [these].
  void _about(List<AskedThing> these, int i, {bool byNumber = false}) {
    if (_now.things.isNotEmpty && _now.says && !_now.isBefore) _flush();
    if (_now.things.isEmpty && _now.says) _now.isBefore = true;
    _aboutRest = false;
    _now
      ..isByNumber = _now.things.isEmpty
          ? byNumber
          : _now.isByNumber && byNumber
      ..take(tokens[i]);
    for (final thing in these) {
      if (_now.things.contains(thing)) continue;
      _now.things.add(thing);
      _places[thing] = tokens[i].at;
    }
  }

  // --- Numbers -----------------------------------------------------------------

  int _number(int i, Set<int> pairs) {
    final token = tokens[i];
    final next = _at(i + 1);
    final n = token.value;
    // A phone number, or the number of a bill.
    if (token.plain.length > 6) return _loseTo(i, i + 1);
    if (next != null && next.isWord) {
      // "10 + 1 free"
      final what = _unitAt(i + 1) == null ? next : _at(i + 2);
      if (what != null && freeWords.contains(what.plain)) {
        if (_now.things.isEmpty) return _loseTo(i, i + 1);
        _now.take(what);
        return _indexOf(what.at) + 1;
      }
      if (next.isA(Means.unitOfTime)) return i + 2;
      if (next.isA(Means.days) && n < 60) {
        return _day(i, i + 2, now.add(Duration(days: n.round())));
      }
      if (next.isA(Means.date) && n <= 31) {
        return _day(i, i + 2, _dateOf(n.round()));
      }
      if (monthWords[next.plain] case final month?
          when n <= 31 && countUnitOf(next.plain) == null && !next.isGlued) {
        return _day(i, i + 2, _dateOf(n.round(), month));
      }
      if (next.isA(Means.rupees)) return _price(i, i + 2);
      if (next.isA(Means.willCost)) return _price(i, i + 1);
      // "3 number nahi hai", "3 no. nahi hai".
      final after = next.plain == 'no' && !next.isGlued ? _after(i + 1) : null;
      if (next.isA(Means.number) ||
          after != null &&
              !(after.isNumber && byNumber.containsKey(after.value))) {
        if (byNumber[n] case final thing?) {
          _about([thing], i, byNumber: true);
          return i + 2;
        }
      }
    }
    if (next != null && next.kind == TokenKind.sign) {
      // "110/-", "110/pc", "1320/box"
      if (next.plain == '/' && (next.isGlued || _now.things.isNotEmpty)) {
        final what = _at(i + 2);
        if (what == null || !what.isNumber) return _price(i, i + 1);
      }
      if (next.plain == '₹') return _price(i, i + 2);
      if (next.plain == '%') return _loseTo(i, i + 2);
    }
    if (_unitAt(i + 1) case final unit?) return _count(n, unit, i, i + 2);
    // "2 hi box hai"
    if (next?.plain == 'hi') {
      if (_unitAt(i + 2) case final unit?) return _count(n, unit, i, i + 3);
    }
    return _bareNumber(i, pairs);
  }

  /// The word behind a number that says what is counted.
  String? _unitAt(int i) {
    final word = _at(i);
    if (word == null || !word.isWord || word.isA(Means.no)) return null;
    if (countUnitOf(word.plain) != null || packWords.contains(word.plain)) {
      return word.plain;
    }
    final written = text.substring(word.at, word.end).toLowerCase();
    if (countUnitOf(written) != null) return written;
    // The shop's own word, "patti".
    return things.any(
          (t) =>
              plainWord(t.product.packUnit) == word.plain ||
              plainWord(t.product.baseUnit) == word.plain,
        )
        ? word.plain
        : null;
  }

  int _bareNumber(int i, Set<int> pairs) {
    final token = tokens[i];
    final thing = token.value == token.value.roundToDouble()
        ? byNumber[token.value.round()]
        : null;
    final before = _at(i - 1);
    final isLinked = before != null && !before.isEnd;

    // "3 se 6 nahi": all of them.
    if (thing != null && (_now.things.isEmpty || _now.says)) {
      final to = _at(i + 1), last = _at(i + 2);
      if (to != null &&
          last != null &&
          last.isNumber &&
          (to.plain == 'se' || to.plain == 'to' || to.plain == '-') &&
          last.value > token.value &&
          last.value <= most &&
          _unitAt(i + 3) == null) {
        final after = _after(i + 2);
        if (after != null &&
            (after.isA(Means.no) ||
                after.isA(Means.yes) ||
                after.isA(Means.hai))) {
          _about(
            [
              for (var n = token.value.round(); n <= last.value; n++)
                ?byNumber[n],
            ],
            i,
            byNumber: true,
          );
          _now.take(last);
          return i + 3;
        }
      }
    }

    if (_now.things.isNotEmpty && isLinked) {
      final last = _now.things.last;
      final isNext = !_now.says || _now.only;
      if (_now.says && !_now.only && thing != null && !_wantsNumber(i)) {
        // "1 ok 2 ok".
        _about([thing], i, byNumber: true);
        return i + 1;
      }
      if (isNext && !_now.only && _now.isByNumber && thing != null) {
        final comma = before.kind == TokenKind.comma;
        final joined =
            comma ||
            before.plain == 'aur' ||
            before.plain == 'and' ||
            before.plain == '&' ||
            before.plain == '+' ||
            before.plain == 'n';
        final after = _at(i + 1);
        final alone =
            before.isNumber &&
            !pairs.contains(_startOf(i)) &&
            (after == null ||
                after.isEnd ||
                after.kind == TokenKind.comma ||
                after.isNumber ||
                after.isA(Means.no) ||
                after.isA(Means.yes) ||
                after.isA(Means.hai) ||
                after.isA(Means.all) ||
                after.isA(Means.rest) ||
                after.isA(Means.except) ||
                after.plain == 'aur' ||
                after.plain == 'and' ||
                after.plain == '&');
        if (joined || alone) {
          _about([thing], i, byNumber: true);
          return i + 1;
        }
      }
      return _value(i, last);
    }
    if (thing != null) {
      if (_now.things.isEmpty && _now.no && !_now.isBefore && isLinked) {
        // "no 3": nobody can say whether that is number 3, or not 3.
        final no = _now;
        if (before.plain == 'no' || before.plain == '.') {
          no.no = false;
        }
      }
      _about([thing], i, byNumber: true);
      // "3.", "3)", "3 -".
      final sign = _at(i + 1);
      return sign != null &&
              sign.kind == TokenKind.sign &&
              const {'.', ')', ':', '-', '–', '—', '='}.contains(sign.plain)
          ? i + 2
          : i + 1;
    }
    return _loseTo(i, i + 1);
  }

  int _startOf(int i) {
    var at = i;
    while (at > 0 && !tokens[at - 1].isEnd) {
      at--;
    }
    return at;
  }

  /// Something before it says that a number has to come: "10 nahi 5".
  bool _wantsNumber(int i) {
    final before = _at(i - 1);
    if (before == null || before.kind == TokenKind.comma) return false;
    if (_now.price != null && before.plain == 'se') return true;
    return _now.no && _now.count != null && !_now.isCountAfterNo;
  }

  /// A number that nothing explains, about [thing]: how many, or what it costs.
  int _value(int i, AskedThing thing) {
    final n = tokens[i].value;
    if (_now.price != null && _at(i - 1)?.plain == 'se') {
      // "110 se 115"
      return _price(i, i + 1);
    }
    if (_now.count != null && !_now.no && _at(i - 1)?.plain != 'se') {
      // "oil 10 149": both of them.
      return _price(i, i + 1);
    }
    final last = seesPrices ? thing.lastPrice : null;
    final isAll = n == thing.asked || n == thing.boxes;
    final canCount = isAll || n < thing.asked && n == n.roundToDouble();
    final isPrice =
        last != null &&
        last > 0 &&
        [n, n / thing.each].any((p) => (math.log(p / last)).abs() < .3);
    if (_now.only || isAll || canCount && !isPrice) {
      return _count(n, '', i, i + 1);
    }
    if (isPrice && canCount) _now.isOpen = true;
    if (isPrice || n > thing.asked && n > thing.boxes) {
      final sure = isPrice;
      final to = _price(i, i + 1);
      if (!sure) _now.isOpen = true;
      return to;
    }
    return _count(n, '', i, i + 1);
  }

  int _count(double n, String unit, int from, int to) {
    // "5 kg wala hai": another pack, and not how many.
    if (_now.things.isNotEmpty && (_at(to)?.plain.startsWith('val') ?? false)) {
      return _say(from, (now) => now.isOpen = true, to: to + 1);
    }
    if (_now.things.isNotEmpty &&
        _now.count != null &&
        !_now.no &&
        _at(from - 1)?.plain != 'se') {
      final isTogether =
          unit.isNotEmpty && _now.unit.isNotEmpty && unit != _now.unit;
      final before = _at(from - 1);
      if (isTogether && before != null && before.kind != TokenKind.comma) {
        // "2 box 6 pcs", and "2 box (24 pcs)", which is the same twice.
        _now
          ..more = n
          ..moreUnit = unit
          ..take(tokens[to - 1]);
        return to;
      }
      if (_now.isBefore || before?.kind == TokenKind.comma) _flush();
    }
    if (_now.things.isEmpty && _now.count != null) _flush();
    _splitAtComma();
    if (unit.isNotEmpty && _isPriceOf(n, unit)) {
      _now
        ..price = n
        ..per = unit
        ..take(tokens[from])
        ..take(tokens[to - 1]);
      return to;
    }
    _now
      ..isCountAfterNo = _now.no
      ..only = false
      ..count = n
      ..unit = unit
      ..more = null
      ..take(tokens[from])
      ..take(tokens[to - 1]);
    return to;
  }

  /// "576 box" for something of which four boxes were asked for.
  bool _isPriceOf(double n, String unit) {
    final thing = _now.things.singleOrNull;
    final last = seesPrices ? thing?.lastPrice ?? 0 : 0;
    if (thing == null || last <= 0) return false;
    final (pieces, _) = _pieces(n, unit, thing);
    final (one, _) = _pieces(1, unit, thing);
    return pieces > thing.asked * 2 &&
        (math.log(n / math.max(1, one) / last)).abs() < .3;
  }

  int _price(int from, int to) {
    var end = to;
    // "110 per box", "110/pc", "110 ka box"
    var per = '';
    for (var j = end; j < tokens.length && j < end + 3; j++) {
      final token = tokens[j];
      if (token.isEnd || token.isNumber || token.kind == TokenKind.comma) break;
      if (_unitAt(j) case final unit?) {
        per = unit;
        end = j + 1;
        break;
      }
      final leads =
          token.plain == '/' ||
          token.plain == '-' ||
          token.plain == 'per' ||
          token.plain == 'ka' ||
          token.plain == 'ek' ||
          token.plain == '=';
      if (!leads) break;
    }
    if (end == to && _at(to)?.plain == '/') end = to + 1;
    if (end == to + 1 && _at(end)?.plain == '-') end++;
    _splitAtComma();
    _now
      ..price = tokens[from].value
      ..per = per
      ..take(tokens[from])
      ..take(tokens[end - 1]);
    return end;
  }

  /// "3, 5 ka rate 110": the rate is that of 5. What a number says is about one
  /// thing, where a comma stands between them.
  void _splitAtComma() {
    final before = _now.beforeComma;
    if (_now.says && !_now.only ||
        before == 0 ||
        before >= _now.things.length) {
      return;
    }
    final place = _places[_now.things[before]] ?? _now.end;
    final first = _Saying()
      ..things.addAll(_now.things.take(before))
      ..isByNumber = _now.isByNumber
      ..at = _now.at
      ..end = math.min(_now.end, place);
    _bare.add(first);
    _named = true;
    final later = _now.things.skip(before).toList();
    _now.things
      ..clear()
      ..addAll(later);
    _now
      ..beforeComma = 0
      ..at = place;
  }

  // --- Signs and words ---------------------------------------------------------

  int _sign(int i) {
    final sign = tokens[i].plain;
    final next = _at(i + 1);
    if ((sign == '₹' || sign == '@') && next != null && next.isNumber) {
      return _price(i + 1, i + 2);
    }
    if (sign == '#' && next != null && byNumber[next.value] != null) {
      _about([byNumber[next.value]!], i, byNumber: true);
      _now.take(next);
      return i + 2;
    }
    if (sign == '×' && (next == null || !next.isNumber)) {
      _say(i, (now) => now.no = true);
    }
    if (sign == '?') {
      // They ask something back.
      _now.isOpen = _now.isOpen || _now.things.isNotEmpty;
      if (_now.things.isEmpty) _loseTo(i, i + 1);
      if (_now.things.isNotEmpty) _now.take(tokens[i]);
    }
    return i + 1;
  }

  int _word(int i) {
    final token = tokens[i];
    final next = _at(i + 1);
    final word = token.plain;

    // "out of stock", "stock out", "N/A".
    if (word == 'out') {
      final of = _at(i + 1)?.plain == 'of';
      return _say(i, (now) => now.no = true, to: of ? i + 3 : i + 1);
    }
    if (word == 'n' && next?.plain == '/' && _at(i + 2)?.plain == 'a') {
      return _say(i, (now) => now.no = true, to: i + 3);
    }
    if (word == 'x' && (next == null || !next.isNumber)) {
      return _say(i, (now) => now.no = true);
    }
    // "no 3", "number 3 nahi hai".
    final isWaiting = _now.things.isNotEmpty && !_now.says;
    if ((token.isA(Means.number) || word == 'no' && !isWaiting) &&
        next != null) {
      final at = next.isNumber
          ? i + 1
          : next.kind == TokenKind.sign && (_at(i + 2)?.isNumber ?? false)
          ? i + 2
          : -1;
      if (at > 0 &&
          byNumber[tokens[at].value] != null &&
          _unitAt(at + 1) == null) {
        _about([byNumber[tokens[at].value]!], i, byNumber: true);
        _now.take(tokens[at]);
        return at + 1;
      }
    }
    if (token.isA(Means.mrp)) {
      // The price on the pack is not what the shop pays.
      return next != null && next.isNumber ? i + 2 : i + 1;
    }
    if (token.isA(Means.rate)) return _rate(i);
    if (dayWords[word] case final days?) {
      return _day(i, i + 1, now.add(Duration(days: days)), isToday: days == 0);
    }
    if (weekDays[word] case final day?) {
      final ahead = (day - now.weekday + 7) % 7;
      return _day(i, i + 1, now.add(Duration(days: ahead == 0 ? 7 : ahead)));
    }
    if (token.isA(Means.all) || token.isA(Means.rest)) {
      final isMoney = next != null && next.isNumber && next.value > most;
      if (isMoney) return _loseTo(i, i + 2);
      // "3 sab nahi": then it is about 3.
      _flush();
      _aboutRest = true;
      return i + 1;
    }
    if (token.isA(Means.except)) {
      if (_now.things.isNotEmpty && !_now.says) {
        _now
          ..no = true
          ..take(token);
        _flush();
      } else {
        if (_now.things.isNotEmpty) _flush();
        _now
          ..no = true
          ..isBefore = true
          ..take(token);
        _aboutRest = false;
      }
      return i + 1;
    }
    if (token.isA(Means.no)) {
      // "nai rate" is the new one.
      if (word == 'nai' && next != null && next.isA(Means.rate)) return i + 1;
      if (_aboutRest && _now.things.isEmpty) return _loseTo(i, i + 1);
      return _say(i, (now) => now.no = true);
    }
    if (token.isA(Means.only)) {
      if (_now.things.isNotEmpty) _now.take(token);
      _now.only = _now.things.isNotEmpty;
      return i + 1;
    }
    // "Teen number nahi hai".
    if (numberWords[word] case final n?
        when next != null && next.isA(Means.number) && byNumber[n] != null) {
      _about([byNumber[n]!], i, byNumber: true);
      return i + 2;
    }
    if (numberWords[word] case final n?
        when _unitAt(i + 1) != null ||
            _now.only ||
            (next?.isA(Means.rupees) ?? false)) {
      return (next?.isA(Means.rupees) ?? false)
          ? i + 1
          : _count(
              n.toDouble(),
              _unitAt(i + 1) ?? '',
              i,
              _unitAt(i + 1) == null ? i + 1 : i + 2,
            );
    }
    if (token.isA(Means.sum)) {
      return _loseTo(i, next != null && next.isNumber ? i + 2 : i + 1);
    }
    if (token.isA(Means.yes) || token.isA(Means.hai)) {
      final isWeak = !token.isA(Means.yes);
      if (_now.things.isEmpty && !_now.no) {
        if (_aboutRest) {
          _yesToRest = true;
          _aboutRest = false;
        } else if (!isWeak && _isGeneral(i)) {
          _yesToRest = true;
        } else if (!isWeak && _after(i, overCommas: true) != null) {
          // "available: 3, 5".
          return _say(i, (now) => now.yes = true);
        }
        return i + 1;
      }
      return _say(i, (now) => isWeak ? now.hai = true : now.yes = true);
    }
    if (_now.things.isNotEmpty) {
      if (token.isA(Means.dearer)) {
        return _say(i, (now) => now.isDearer = true);
      }
      if (token.isA(Means.instead) || token.isA(Means.notAll)) {
        return _say(
          i,
          (now) => now
            ..isOpen = true
            ..isInstead = now.isInstead || insteadWords.contains(word),
        );
      }
      if (token.isA(Means.soon) && word != 'abhi') {
        return _say(i, (now) => now.later = true);
      }
    }
    if (_aboutRest && _now.things.isEmpty && sentWords.contains(word)) {
      _yesToRest = true;
      _aboutRest = false;
      return i + 1;
    }
    if (_isSmall(token)) {
      if (_now.things.isNotEmpty && token.isA(Means.little)) _now.take(token);
      return i + 1;
    }
    return _loseTo(i, i + 1);
  }

  /// "rate 110", "rate ab 110 hai", "rate 110 se 115".
  int _rate(int i) {
    for (var j = i + 1; j < tokens.length && j < i + 5; j++) {
      final token = tokens[j];
      if (token.isEnd || token.kind == TokenKind.comma) break;
      if (token.isNumber) {
        var at = j;
        final to = _at(j + 1)?.plain;
        if ((to == 'se' || to == 'to' || to == '-' || to == '→' || to == '>') &&
            (_at(j + 2)?.isNumber ?? false)) {
          at = j + 2;
        }
        final end = _at(at + 1)?.isA(Means.rupees) ?? false ? at + 2 : at + 1;
        _now.take(tokens[i]);
        return _price(at, end);
      }
      final passes =
          token.kind == TokenKind.sign ||
          _isSmall(token) ||
          token.isA(Means.dearer) ||
          token.isA(Means.rate);
      if (!passes) break;
    }
    if (_now.things.isEmpty) return i + 1;
    // "5 ka rate badh gaya": how much, nobody knows.
    _now.take(tokens[i]);
    if (tokens[i].kind == TokenKind.word && !tokens[i].isA(Means.rupees)) {
      _now.isDearer = true;
    }
    return i + 1;
  }

  /// Whether this part of the message is only a yes: "ok ji", "ho jayega".
  bool _isGeneral(int i) {
    for (var j = _startOf(i); j < tokens.length && !tokens[j].isEnd; j++) {
      final token = tokens[j];
      if (token.kind == TokenKind.comma && j > i) break;
      if (token.isNumber) return false;
      if (!token.isWord) continue;
      if (token.isA(Means.yes) || token.isA(Means.hai) || _isSmall(token))
        continue;
      if (token.isA(Means.all) || token.isA(Means.rest)) continue;
      if (dayWords.containsKey(token.plain)) continue;
      return false;
    }
    return true;
  }

  int _say(int i, void Function(_Saying now) what, {int? to}) {
    final before = _now.beforeComma;
    if (_now.isBefore && before > 0 && before < _now.things.length) {
      // "no sugar, tea ok"
      final next = _Saying()
        ..things.addAll(_now.things.skip(before))
        ..isByNumber = _now.isByNumber
        ..at = _places[_now.things[before]] ?? _now.at;
      _now.things.removeRange(before, _now.things.length);
      _now.end = math.min(_now.end, next.at);
      _flush();
      _now = next;
    }
    what(_now);
    final last = math.min((to ?? i + 1), tokens.length);
    _now
      ..take(tokens[i])
      ..take(tokens[last - 1]);
    _aboutRest = false;
    return last;
  }

  /// Where each thing was named last.
  final _places = <AskedThing, int>{};

  int _day(int from, int to, DateTime day, {bool isToday = false}) {
    final at = DateTime(day.year, day.month, day.day);
    final comma = _now.beforeComma == _now.things.length;
    if (_now.things.isNotEmpty && !(_now.says && comma)) {
      // "3 aaj nahi hai".
      if (isToday) return to;
      return _say(from, (now) => now.later = true, to: to);
    }
    // "Kal nahi aayega" says no day.
    final after = _after(to - 1);
    if (after != null && after.isA(Means.no)) return _loseTo(from, to);
    if (_now.things.isNotEmpty) _flush();
    _comesOn = at;
    return to;
  }

  DateTime _dateOf(int day, [int? month]) {
    final at = DateTime(now.year, month ?? now.month, day);
    final today = DateTime(now.year, now.month, now.day);
    if (!at.isBefore(today)) return at;
    return month == null
        ? DateTime(now.year, now.month + 1, day)
        : DateTime(now.year + 1, month, day);
  }

  // --- Writing it down -----------------------------------------------------------

  int _loseTo(int from, int to) {
    final end = math.min(to, tokens.length);
    if (_now.things.isNotEmpty) {
      _now
        ..hasOther = true
        ..take(tokens[end - 1]);
      return end;
    }
    if (_lostAt < 0) _lostAt = tokens[from].at;
    _lostEnd = tokens[end - 1].end;
    return end;
  }

  void _lose() {
    if (_lostAt >= 0) {
      final words = _clean(_lostAt, _lostEnd);
      // "aa" and "ja" say nothing that anybody has to read.
      if (RegExp(r'\d|[\p{L}\p{M}]{3}', unicode: true).hasMatch(words)) {
        _rest.add(words);
      }
    }
    _lostAt = _lostEnd = -1;
  }

  String _clean(int from, int to) => from < 0 || to <= from
      ? ''
      : text
            .substring(from, to)
            .replaceAll(RegExp(r'\s+'), ' ')
            .replaceFirst(RegExp(r'[\s,;.\-]+$'), '')
            .trim();

  void _endOfPart() {
    _lose();
    // "Sugar" on one line and "nahi hai" on the next.
    if (_now.things.isNotEmpty && !_now.says) return;
    // "Nahi hai:" and then the names.
    if (_now.things.isEmpty && _now.no) return;
    if (_now.isBefore && _now.no) {
      _now.beforeComma = _now.things.length;
      return;
    }
    if (_now.things.isEmpty && !_now.says) return;
    _flush();
  }

  void _flush() {
    final said = _now;
    _now = _Saying();
    if (said.things.isEmpty) {
      // A number that is about nothing.
      if (said.count != null || said.price != null) {
        _rest.add(_clean(said.at, said.end));
      }
      return;
    }
    if (!said.says) {
      if (said.hasOther) {
        _named = true;
        return _write(said, TheySay.unclear, isSure: false);
      }
      _bare.add(said);
      return;
    }
    _named = true;
    if (said.later) return _write(said, TheySay.later);
    if (said.no && !(said.isCountAfterNo && said.count != null)) {
      // "20 packet nahi hai", with the 20 of the list.
      final isWhole =
          said.count == null ||
          said.things.every(
            (thing) => _pieces(said.count!, said.unit, thing).$1 == thing.asked,
          );
      return _write(said, TheySay.no, isSure: isWhole);
    }
    if (said.count != null) return _writeCount(said);
    if (said.isOpen || said.isDearer && said.price == null) {
      return _write(said, TheySay.unclear, isSure: false);
    }
    _write(said, TheySay.yes);
  }

  void _writeCount(_Saying said) {
    for (final thing in said.things) {
      var (pieces, sure) = _pieces(said.count!, said.unit, thing);
      if (said.more case final more?) {
        final (also, alsoSure) = _pieces(more, said.moreUnit, thing);
        // "2 box (24 pcs)" says it twice.
        if (also != pieces) pieces += also;
        sure = sure && alsoSure;
      }
      _put(
        thing,
        said,
        pieces == thing.asked
            ? TheySay.yes
            : pieces <= 0
            ? TheySay.no
            : TheySay.another,
        quantity: pieces,
        isSure: sure && pieces <= thing.asked && !said.isOpen,
      );
    }
  }

  /// [n] of [unit] in the smallest unit of [thing], and whether that is certain.
  (int, bool) _pieces(double n, String unit, AskedThing thing) {
    final product = thing.product;
    if (unit.isNotEmpty) {
      final known = countUnitOf(unit);
      bool same(String own) =>
          own.trim().isNotEmpty &&
          (plainWord(own) == plainWord(unit) ||
              known != null && countUnitOf(own)?.name == known.name);
      final isBox =
          !same(product.baseUnit) &&
          thing.each > 1 &&
          (same(product.packUnit) ||
              (known?.holds ?? false) ||
              packWords.contains(unit));
      final pieces = n * (isBox ? thing.each : known?.times ?? 1);
      final isKnown =
          isBox ||
          same(product.baseUnit) ||
          !(known?.holds ?? true) &&
              !(countUnitOf(product.baseUnit)?.holds ?? false);
      return (pieces.round(), isKnown && pieces == pieces.roundToDouble());
    }
    if (n == thing.asked) return (thing.asked, true);
    if (thing.boxes > 0) {
      // They read "2 box (24 pcs)" and write one number.
      return n <= thing.boxes
          ? ((n * thing.each).round(), true)
          : (n.round(), false);
    }
    return (n.round(), n == n.roundToDouble());
  }

  void _write(_Saying said, TheySay says, {bool isSure = true}) {
    for (final thing in said.things) {
      _put(thing, said, says, isSure: isSure && !said.isOpen);
    }
  }

  void _put(
    AskedThing thing,
    _Saying said,
    TheySay says, {
    int? quantity,
    bool isSure = true,
  }) {
    final (each, priceSure) = said.price == null
        ? (null, true)
        : _each(said.price!, said.per, thing);
    final before = _found[thing];
    final words = _clean(said.at, said.end);
    // "5 ok" and further down "5 ka rate 110": both of it.
    final keeps =
        before != null &&
        says == TheySay.yes &&
        said.price != null &&
        before.says != TheySay.no;
    _found[thing] = AnswerLine(
      thing: thing,
      says: keeps ? before.says : says,
      quantity: keeps ? before.quantity : quantity,
      price: seesPrices ? each ?? before?.price : null,
      namesPrice: said.price != null || (before?.namesPrice ?? false),
      words: before == null ? words : '${before.words} ... $words',
      isSure:
          isSure &&
          !said.isOneOfThem &&
          (priceSure || !seesPrices) &&
          (before == null || keeps || before.says == says),
    );
  }

  /// What one piece costs when they write [price], and whether that is certain.
  (double, bool) _each(double price, String per, AskedThing thing) {
    final each = thing.each;
    final last = thing.lastPrice ?? 0;
    double off(double p) => last <= 0 ? 0 : (math.log(p / last)).abs();
    double paise(double p) => (p * 100).roundToDouble() / 100;
    if (per.isNotEmpty) {
      final (pieces, sure) = _pieces(1, per, thing);
      final one = price / math.max(1, pieces);
      return (paise(one), sure && off(one) < .7);
    }
    if (each == 1) return (price, off(price) < .7);
    if (last <= 0) return (price, thing.boxes == 0);
    final box = price / each;
    return off(box) < off(price)
        ? (paise(box), off(box) < .4)
        : (price, off(price) < .4);
  }
}
