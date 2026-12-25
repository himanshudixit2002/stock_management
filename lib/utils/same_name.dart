import 'dart:math' as math;

import '../services/shop_scan/spoken_name.dart' show inEnglishLetters;
import 'goods_words.dart';

/// Whether two names are written with the same letters: "tata " is "Tata".
bool sameLetters(String a, String b) => _oneSpaced(a) == _oneSpaced(b);

/// Whether two names of a shop most likely mean one thing: "Biscuit" and
/// "biscuits", "Brittania" and "Britannia", "बिस्कुट" and "Biskut".
///
/// Three helpers write one maker in three ways, and from then on it is three
/// makers in every list and report. This only finds such pairs. Whether they
/// are one, a person says.
///
/// With [goods], names of kinds of goods, "Chai" is "Tea" as well.
bool looksSame(String a, String b, {bool goods = false}) {
  final (x, xNumbers) = _fold(a);
  final (y, yNumbers) = _fold(b);
  if (x.isEmpty || y.isEmpty) return sameLetters(a, b);
  if (x == y) return true;
  if (goods && (_means(x, y) || _means(y, x))) return true;
  // "500 ml" is not "50 ml", and "Godown 1" not "Godown 2".
  if ((x.length - y.length).abs() > 2 || xNumbers != yNumbers) return false;
  final longer = math.max(x.length, y.length);
  final slips = longer >= 14
      ? 2
      : longer >= 7
      ? 1
      : 0;
  return slips > 0 && _slipped(x, y, slips);
}

/// The one of [names] that [said] is, or most likely means. Null when it is a
/// name of its own.
String? sameNameIn(Iterable<String> names, String said, {bool goods = false}) =>
    names.where((n) => sameLetters(n, said)).firstOrNull ??
    names.where((n) => looksSame(n, said, goods: goods)).firstOrNull;

/// The pairs of [names] that look the same.
List<(String, String)> lookalikes(List<String> names, {bool goods = false}) => [
  for (final (i, a) in names.indexed)
    for (final b in names.skip(i + 1))
      if (looksSame(a, b, goods: goods)) (a, b),
];

String _oneSpaced(String name) =>
    name.trim().toLowerCase().replaceAll(_spaces, ' ');

final _spaces = RegExp(r'\s+');
final _digits = RegExp(r'\d+(?:\.\d+)?');

bool _means(String hindi, String english) {
  final word = goodsWords[hindi]?.first;
  return word != null && _single(word) == english;
}

/// Every name is compared with every other, so each is folded once.
final Map<String, (String, String)> _folded = {};

/// [name] without what people write differently: capitals, spaces, signs,
/// accents, the last s, doubled letters. And the numbers in it.
(String, String) _fold(String name) {
  if (_folded[name] case final known?) return known;
  if (_folded.length > 5000) _folded.clear();
  var n = inEnglishLetters(name).toLowerCase();
  n = n
      .replaceAllMapped(_accents, (m) => _without[m[0]]!)
      .replaceAll('&', ' and ')
      .replaceAll(_signs, '');
  if (n.length >= 4 && !_digits.hasMatch(n)) n = _single(n);
  // Sizes stay as they are: XL is not XXL.
  if (n.length >= 5) n = n.replaceAllMapped(_doubled, (m) => m[1]!);
  final numbers = _digits.allMatches(name).map((m) => m[0]).join(' ');
  return _folded[name] = (n, numbers);
}

String _single(String word) => _plurals.hasMatch(word)
    ? word.substring(0, word.length - 2)
    : _plural.hasMatch(word)
    ? word.substring(0, word.length - 1)
    : word;

final _signs = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);
final _plurals = RegExp(r'(?:ch|sh|ss|x|z)es$');
final _plural = RegExp(r'[^s\W\d_]s$');
final _doubled = RegExp(r'([a-z])\1+');
final _accents = RegExp('[${_without.keys.join()}]');

const Map<String, String> _without = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'é': 'e', 'è': 'e', //
  'ê': 'e', 'ë': 'e', 'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ó': 'o',
  'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ú': 'u', 'ù': 'u', 'û': 'u',
  'ü': 'u', 'ñ': 'n', 'ç': 'c',
};

/// Whether [a] is [b] with at most [most] letters missed, added, changed or
/// swapped with a neighbour.
bool _slipped(String a, String b, int most) {
  if ((a.length - b.length).abs() > most) return false;
  var before = List<int>.filled(b.length + 1, 0);
  var row = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final next = [i, ...List<int>.filled(b.length, 0)];
    var least = i;
    for (var j = 1; j <= b.length; j++) {
      final same = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1);
      var d = math.min(
        math.min(row[j], next[j - 1]) + 1,
        row[j - 1] + (same ? 0 : 1),
      );
      if (i > 1 &&
          j > 1 &&
          a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
          a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
        d = math.min(d, before[j - 2] + 1);
      }
      next[j] = d;
      least = math.min(least, d);
    }
    if (least > most) return false;
    before = row;
    row = next;
  }
  return row[b.length] <= most;
}
