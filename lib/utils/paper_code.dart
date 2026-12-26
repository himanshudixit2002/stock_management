/// What an order or a return is called: `SO-0008`, `RET-0003`, `PO-0012`.
///
/// It was six letters of its address in the database, and nobody could say
/// "SO-8ZEIDP" on the phone. Bills always counted. Papers from before have no
/// [number] and keep their letters: customers have them on WhatsApp.
String paperCode(String kind, String id, [int? number]) {
  if ((number ?? 0) > 0) return '$kind-${'$number'.padLeft(4, '0')}';
  return '$kind-${(id.length < 6 ? id : id.substring(0, 6)).toUpperCase()}';
}

/// Whether [typed] means the paper called [code]: "8", "so 8" and "SO-0008" all
/// do, for `SO-0008`.
bool isPaperCode(String code, String typed) {
  String plain(String words) => words
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]'), '')
      .replaceFirstMapped(RegExp(r'^([a-z]*)0+(?=\d)'), (m) => m[1]!);
  final looked = plain(typed);
  return looked.isNotEmpty &&
      (plain(code).contains(looked) ||
          code.toLowerCase().contains(typed.trim().toLowerCase()));
}

/// The numbers of the papers this device has seen, by their id. A shipment or a
/// quotation knows only the id of its order, and a number never changes.
abstract final class PaperNumbers {
  static final Map<String, int> _known = {};

  /// Keeps the [number] of [id], and gives it back. 0 for a paper without one.
  static int see(String id, Object? number) {
    final value = number is num ? number.toInt() : 0;
    if (value > 0 && id.isNotEmpty) _known[id] = value;
    return value;
  }

  static int? of(String id) => _known[id];
}
