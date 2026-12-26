/// How well something with a name answers what somebody typed.
///
/// Whole words count more than parts of words. Letters were looked for anywhere,
/// and "khata" brought up "To buy" first, because it is in "khatam".
library;

final _between = RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true);

/// Small letters, single spaces, and one of each thing: "customers" is what
/// somebody means who types "customer".
String plainWords(String text) => text
    .toLowerCase()
    .replaceAll(_between, ' ')
    .trim()
    .split(' ')
    .map(
      (w) => w.length > 3 && w.endsWith('s') ? w.substring(0, w.length - 1) : w,
    )
    .join(' ');

/// 0 when it does not, 100 when it is the very name.
///
/// [alsoCalled] are other names, and [about] is the line under the name.
int wordScore(
  String typed, {
  required String name,
  Iterable<String> alsoCalled = const [],
  String about = '',
}) {
  final q = plainWords(typed);
  if (q.isEmpty) return 0;
  final asked = q.split(' ');
  final called = plainWords(name);

  bool beginEach(String text) {
    final words = text.split(' ');
    return asked.every((a) => words.any((w) => w.startsWith(a)));
  }

  bool whole(String text) => ' $text '.contains(' $q ');

  if (called == q) return 100;
  if (called.startsWith(q)) return 90;
  if (beginEach(called)) return 80;

  final others = [
    for (final other in alsoCalled)
      if (plainWords(other) case final words when words.isNotEmpty) words,
  ];
  if (others.contains(q)) return 76;
  if (others.any(whole)) return 74;
  final line = plainWords(about);
  if (others.any((o) => asked.every(o.split(' ').contains))) return 70;
  if (others.any(beginEach)) return 60;
  if (whole(line)) return 50;
  if (beginEach(line)) return 40;
  final all = [called, ...others, line].join(' ');
  if (asked.length > 1 && beginEach(all)) return 36;
  if (q.length >= 3 && called.contains(q)) return 30;
  if (q.length >= 4 && all.contains(q)) return 10;
  return 0;
}
