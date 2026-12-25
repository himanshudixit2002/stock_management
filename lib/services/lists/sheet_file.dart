/// Opens the file a shop brings and gives back its cells.
///
/// An Excel file, a CSV, a list saved as text, and the web pages some billing
/// programs save under the name .xls. What the cells mean is not decided here,
/// see `list_reader.dart`.
///
/// Our own files are written with package `excel`, but others are not read with
/// it: it refuses files last saved by WPS or with a money format, it keeps the
/// text of a formula and drops what it comes to ("C2*1.2" became the price
/// 21.2), and it builds the whole table again for every row.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:csv/csv.dart';

import '../../utils/error_helpers.dart' show UserFacingException;

/// A file that cannot be used, in words for the person who chose it.
class ListFileException implements UserFacingException {
  const ListFileException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// One cell that has something in it.
class SheetCell {
  const SheetCell(
    this.text, {
    this.number,
    this.percent = false,
    this.day,
    this.shared = false,
  });

  /// What a person reads in it. A whole number has no point, so a barcode is a
  /// barcode: Google Sheets writes 8901491101837 as 8.901491101837E12.
  final String text;

  /// Set when the cell holds a number and not a text that looks like one.
  final double? number;

  /// Shown with a % sign. Excel then keeps 18% as 0.18.
  final bool percent;

  /// Set when the number is shown as a date. Excel makes one out of a size like
  /// 1/2 without being asked.
  final DateTime? day;

  /// Copied from the first of several cells that are joined into one.
  final bool shared;

  @override
  String toString() => text;
}

class SheetRow {
  const SheetRow(this.number, this.cells);

  /// Its place in the file, counted from 1 as Excel does.
  final int number;
  final List<SheetCell?> cells;

  SheetCell? operator [](int column) =>
      column >= 0 && column < cells.length ? cells[column] : null;

  Iterable<SheetCell> get filled => cells.nonNulls;
}

/// One sheet. Rows with nothing in them are left out.
class SheetTable {
  const SheetTable(this.name, this.rows);

  final String name;
  final List<SheetRow> rows;
}

const int maxListBytes = 10 * 1024 * 1024;
const int maxListRows = 20000;

/// More columns than any list has. A stray cell far to the right would make
/// every row that long.
const int _maxColumns = 120;

/// The sheets of a file, in their order. Never empty: a file with nothing in it
/// is a [ListFileException].
List<SheetTable> openSheets(Uint8List bytes) {
  if (bytes.length > maxListBytes) {
    throw const ListFileException(
      'This file is too big. The most is 10 MB. Make two files of it and '
      'bring them one after the other.',
    );
  }
  final sheets = [
    for (final sheet in _open(bytes))
      if (sheet.rows.isNotEmpty) sheet,
  ];
  if (sheets.isEmpty) {
    throw const ListFileException('There is nothing in this file.');
  }
  return sheets;
}

/// The table in a text: cells copied out of a sheet, or a CSV.
SheetTable openText(String text, {String name = ''}) =>
    SheetTable(name, _textRows(text));

bool _starts(Uint8List bytes, List<int> with_) =>
    bytes.length >= with_.length &&
    with_.indexed.every((e) => bytes[e.$1] == e.$2);

List<SheetTable> _open(Uint8List bytes) {
  if (_starts(bytes, const [0x50, 0x4B])) return _Workbook(bytes).read();
  if (_starts(bytes, const [0xD0, 0xCF, 0x11, 0xE0])) {
    throw ListFileException(
      _hasWide(bytes, 'EncryptedPackage')
          ? 'This file has a password. Save it without one and choose it again.'
          : 'This is an old kind of Excel file. Open it, save it as .xlsx and '
                'choose it again.',
    );
  }
  if (_starts(bytes, const [0x25, 0x50, 0x44, 0x46])) {
    throw const ListFileException(
      'This is a PDF. Choose an Excel or CSV file.',
    );
  }
  if (_starts(bytes, const [0xFF, 0xD8]) ||
      _starts(bytes, const [0x89, 0x50, 0x4E, 0x47])) {
    throw const ListFileException(
      'This is a photo. Choose an Excel or CSV file.',
    );
  }
  final text = decodeListText(bytes);
  final head = text.trimLeft().toLowerCase();
  if (head.startsWith('<')) {
    final sheets = head.contains('<workbook') || head.contains(':workbook')
        ? _oldXml(text)
        : _webPage(text);
    if (sheets.any((s) => s.rows.isNotEmpty)) return sheets;
  }
  return [SheetTable('', _textRows(text))];
}

bool _hasWide(Uint8List bytes, String word) {
  final wide = [
    for (final unit in word.codeUnits) ...[unit, 0],
  ];
  outer:
  for (var i = 0; i + wide.length <= bytes.length; i++) {
    for (var j = 0; j < wide.length; j++) {
      if (bytes[i + j] != wide[j]) continue outer;
    }
    return true;
  }
  return false;
}

// ---------------------------------------------------------------------- text

/// What Windows-1252 has where Unicode has control signs.
const _windows =
    '\u20ac\ufffd\u201a\u0192\u201e\u2026\u2020\u2021\u02c6\u2030\u0160\u2039'
    '\u0152\ufffd\u017d\ufffd\ufffd\u2018\u2019\u201c\u201d\u2022\u2013\u2014'
    '\u02dc\u2122\u0161\u203a\u0153\ufffd\u017e\u0178';

/// The letters of a text file. Excel on Windows saves "CSV" in the old letters
/// of Windows and "Unicode text" in two bytes a letter; one half inch in a list
/// was enough for "It may be damaged".
String decodeListText(Uint8List bytes) {
  String wide({required bool little, required int from}) =>
      String.fromCharCodes([
        for (var i = from; i + 1 < bytes.length; i += 2)
          little ? bytes[i] | bytes[i + 1] << 8 : bytes[i] << 8 | bytes[i + 1],
      ]);
  if (_starts(bytes, const [0xFF, 0xFE])) return wide(little: true, from: 2);
  if (_starts(bytes, const [0xFE, 0xFF])) return wide(little: false, from: 2);
  final look = math.min(bytes.length, 200);
  var gaps = 0;
  for (var i = 1; i < look; i += 2) {
    if (bytes[i] == 0) gaps++;
  }
  if (look > 3 && gaps > look ~/ 4) return wide(little: true, from: 0);
  try {
    // Drops the mark at the start by itself.
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes([
      for (final b in bytes)
        b >= 0x80 && b < 0xA0 ? _windows.codeUnitAt(b - 0x80) : b,
    ]);
  }
}

List<SheetRow> _textRows(String text) {
  var lines = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  String? between;
  // Excel's own hint, the first line of some files: "sep=;"
  final hint = RegExp(r'^sep=(.)\n', caseSensitive: false).firstMatch(lines);
  if (hint != null) {
    between = hint[1];
    lines = lines.substring(hint.end);
  }
  between ??= _between(lines);
  final table = const CsvToListConverter(
    eol: '\n',
    // All of it as text. As numbers, 0902 became 902 and a barcode lost the
    // zeros in front.
    shouldParseNumbers: false,
  ).convert<dynamic>(lines, fieldDelimiter: between);
  return _collect([
    for (final (i, row) in table.indexed)
      SheetRow(i + (hint == null ? 1 : 2), [
        for (final cell in row.take(_maxColumns))
          _word(between == ';' ? _pointed('$cell') : '$cell'),
      ]),
  ]);
}

/// Where a semicolon parts the cells, the comma is the decimal point: "1.050,50".
String _pointed(String cell) =>
    RegExp(r'^\s*-?\d+(?:\.\d{3})*,\d{1,2}\s*$').hasMatch(cell)
    ? cell.replaceAll('.', '').replaceFirst(',', '.')
    : cell;

/// What stands between the cells: the sign that is there equally often in most
/// lines.
String _between(String text) {
  final lines = text
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(30)
      .map((l) => l.replaceAll(RegExp('"[^"]*"'), ''))
      .toList();
  var best = ',';
  var most = 0;
  for (final sign in const ['\t', ';', '|', ',']) {
    final counts = <int, int>{};
    for (final line in lines) {
      final n = sign.allMatches(line).length;
      if (n > 0) counts[n] = (counts[n] ?? 0) + 1;
    }
    final same = counts.values.fold(0, math.max);
    if (same > most) {
      most = same;
      best = sign;
    }
  }
  return best;
}

List<SheetRow> _collect(Iterable<SheetRow> rows) {
  final kept = [
    for (final row in rows)
      if (row.filled.isNotEmpty) row,
  ];
  if (kept.length > maxListRows) {
    throw const ListFileException(
      'This list has more than 20,000 rows. Make two files of it and bring '
      'them one after the other.',
    );
  }
  return kept;
}

/// Spaces that cannot be seen, and marks that turn the direction of writing.
/// The joiners of Hindi stay, and so do the lines of a note.
final RegExp _spaces = RegExp(
  '[ \\t\\r\\f\u00a0\u2000-\u200b\u200e\u200f\u202a-\u202f\u3000\ufeff]+',
);
final RegExp _lines = RegExp(r' *\n[ \n]*');

/// The words of a cell, or null when there are none.
SheetCell? _word(String text, {bool shared = false}) {
  final plain = text.replaceAll(_spaces, ' ').replaceAll(_lines, '\n').trim();
  return plain.isEmpty ? null : SheetCell(plain, shared: shared);
}

/// A number as a person writes it. Excel keeps 33.2 as 33.200000000000003.
String plainFigure(double value) {
  if (value == value.roundToDouble() && value.abs() < 1e18) {
    return value.toStringAsFixed(0);
  }
  final text = value.toStringAsPrecision(15);
  if (text.contains('e') || !text.contains('.')) return text;
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

// ---------------------------------------------------------------------- .xlsx

/// The tags of an XML text, one after the other, with the text before each.
///
/// Office files are large and plain. A full XML reader takes many times as long
/// for them, and the page waits.
class _Tags {
  _Tags(this._all);

  final String _all;
  int _at = 0;
  int _from = 0;
  int _to = 0;

  /// Without what stands before a colon.
  String name = '';

  /// `<a>` opens, `</a>` closes, `<a/>` does both.
  bool opens = false;
  bool closes = false;

  /// What stood since the last tag.
  String text = '';

  bool next() {
    final before = StringBuffer();
    while (true) {
      final start = _all.indexOf('<', _at);
      if (start < 0) return false;
      if (start > _at) before.write(_letters(_all.substring(_at, start)));
      if (_all.startsWith('<![CDATA[', start)) {
        final end = _all.indexOf(']]>', start);
        if (end < 0) return false;
        before.write(_all.substring(start + 9, end));
        _at = end + 3;
        continue;
      }
      if (_all.startsWith('<!--', start)) {
        final end = _all.indexOf('-->', start);
        if (end < 0) return false;
        _at = end + 3;
        continue;
      }
      final end = _endOf(start);
      if (end < 0) return false;
      _at = end + 1;
      final second = _all.codeUnitAt(start + 1);
      if (second == 0x3F || second == 0x21) continue; // <?xml …?>, <!DOCTYPE …>
      closes = second == 0x2F;
      opens = !closes;
      var from = start + (closes ? 2 : 1);
      var to = end;
      if (opens && _all.codeUnitAt(end - 1) == 0x2F) {
        closes = true;
        to--;
      }
      final nameFrom = from;
      while (from < to && !_isSpace(_all.codeUnitAt(from))) {
        from++;
      }
      final whole = _all.substring(nameFrom, from);
      name = whole.substring(whole.indexOf(':') + 1);
      _from = from;
      _to = to;
      text = before.toString();
      return true;
    }
  }

  /// The > that ends the tag, not one inside a value.
  int _endOf(int start) {
    int? quote;
    for (var i = start + 1; i < _all.length; i++) {
      final c = _all.codeUnitAt(i);
      if (quote != null) {
        if (c == quote) quote = null;
      } else if (c == 0x22 || c == 0x27) {
        quote = c;
      } else if (c == 0x3E) {
        return i;
      }
    }
    return -1;
  }

  static bool _isSpace(int c) => c == 0x20 || c == 0x0A || c == 0x0D || c == 9;

  /// The value of [key] in this tag, whatever stands before its colon.
  String? operator [](String key) {
    var i = _from;
    while (i < _to) {
      while (i < _to && _isSpace(_all.codeUnitAt(i))) {
        i++;
      }
      final equals = _all.indexOf('=', i);
      if (equals < 0 || equals >= _to) return null;
      final name = _all.substring(i, equals).trim();
      var open = equals + 1;
      while (open < _to && _isSpace(_all.codeUnitAt(open))) {
        open++;
      }
      if (open >= _to) return null;
      final mark = _all.codeUnitAt(open);
      final bare = mark != 0x22 && mark != 0x27;
      var end = bare
          ? _all.indexOf(RegExp(r'[\s>]'), open)
          : _all.indexOf(String.fromCharCode(mark), open + 1);
      if (end < 0 || end > _to) end = _to;
      if (name.substring(name.indexOf(':') + 1) == key) {
        return _letters(_all.substring(bare ? open : open + 1, end));
      }
      i = end + 1;
    }
    return null;
  }
}

final RegExp _coded = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);');

String _letters(String text) => !text.contains('&')
    ? text
    : text.replaceAllMapped(_coded, (m) {
        final code = m[1]!;
        if (code.startsWith('#')) {
          final n = code.startsWith('#x')
              ? int.tryParse(code.substring(2), radix: 16)
              : int.tryParse(code.substring(1));
          return n == null || n > 0x10FFFF ? '' : String.fromCharCode(n);
        }
        return switch (code) {
          'amp' => '&',
          'lt' => '<',
          'gt' => '>',
          'quot' => '"',
          'apos' => "'",
          'nbsp' => ' ',
          _ => m[0]!,
        };
      });

/// How the cells of one style are shown.
typedef _Look = ({bool percent, bool date});

class _Workbook {
  _Workbook(Uint8List bytes) : _files = _unpack(bytes);

  final Archive _files;
  final List<String> _words = [];
  final List<_Look> _looks = [];
  bool _since1904 = false;

  static const _broken = ListFileException(
    'Could not open this file. Open it in Excel or Google Sheets, save it as '
    '.xlsx and choose it again.',
  );

  static Archive _unpack(Uint8List bytes) {
    try {
      return ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw _broken;
    }
  }

  String? _text(String path) {
    final file = _files.findFile(path);
    if (file == null) return null;
    // A small file can unpack to a size no phone can hold.
    if (file.size > 300 * 1024 * 1024) throw _broken;
    return utf8.decode(file.content as List<int>, allowMalformed: true);
  }

  static String _path(String folder, String target) {
    if (target.startsWith('/')) return target.substring(1);
    final parts = [...folder.split('/').where((p) => p.isNotEmpty)];
    for (final part in target.split('/')) {
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (part != '.') {
        parts.add(part);
      }
    }
    return parts.join('/');
  }

  /// Where [type] of a list of links leads, by its id.
  Map<String, ({String type, String path})> _links(String of, String folder) {
    final links = <String, ({String type, String path})>{};
    final tags = _Tags(_text(of) ?? '');
    while (tags.next()) {
      if (tags.name != 'Relationship' || !tags.opens) continue;
      links[tags['Id'] ?? ''] = (
        type: (tags['Type'] ?? '').split('/').last,
        path: _path(folder, tags['Target'] ?? ''),
      );
    }
    return links;
  }

  List<SheetTable> read() {
    final main =
        _links(
          '_rels/.rels',
          '',
        ).values.where((l) => l.type == 'officeDocument').firstOrNull?.path ??
        'xl/workbook.xml';
    final book = _text(main);
    if (book == null) throw _broken;
    final slash = main.lastIndexOf('/');
    final folder = slash < 0 ? '' : main.substring(0, slash);
    final links = _links(
      '$folder/_rels/${main.substring(slash + 1)}.rels',
      folder,
    );
    for (final link in links.values) {
      if (link.type == 'sharedStrings') _readWords(_text(link.path) ?? '');
      if (link.type == 'styles') _readLooks(_text(link.path) ?? '');
    }
    final sheets = <(String, String)>[];
    final tags = _Tags(book);
    while (tags.next()) {
      if (tags.name == 'workbookPr' && tags.opens) {
        _since1904 = const {'1', 'true'}.contains(tags['date1904']);
      }
      if (tags.name != 'sheet' || !tags.opens) continue;
      // Charts have a link too, but no cells.
      if (links[tags['id']] case (type: 'worksheet', :final path)) {
        sheets.add((tags['name'] ?? '', path));
      }
    }
    if (sheets.isEmpty) throw _broken;
    return [
      for (final (name, path) in sheets)
        if (_text(path) case final sheet?) SheetTable(name, _readSheet(sheet)),
    ];
  }

  void _readWords(String xml) {
    final tags = _Tags(xml);
    final word = StringBuffer();
    // Japanese files say how a word is spoken beside it.
    var spoken = false;
    while (tags.next()) {
      switch (tags.name) {
        case 't' when tags.closes && !tags.opens && !spoken:
          word.write(tags.text);
        case 'rPh':
          spoken = tags.opens && !tags.closes;
        case 'si' when tags.closes:
          _words.add(word.toString());
          word.clear();
      }
    }
  }

  void _readLooks(String xml) {
    final codes = <int, String>{};
    final tags = _Tags(xml);
    var inCells = false;
    while (tags.next()) {
      if (tags.name == 'numFmt' && tags.opens) {
        final id = int.tryParse(tags['numFmtId'] ?? '');
        if (id != null) codes[id] = tags['formatCode'] ?? '';
      } else if (tags.name == 'cellXfs') {
        inCells = tags.opens && !tags.closes;
      } else if (tags.name == 'xf' && tags.opens && inCells) {
        _looks.add(_lookOf(int.tryParse(tags['numFmtId'] ?? '') ?? 0, codes));
      }
    }
  }

  /// Words in quotes, colours, languages, and the signs that only make room.
  static final RegExp _notShown = RegExp(r'"[^"]*"|\\.|\[[^\]]*\]|_.|\*.');

  static _Look _lookOf(int id, Map<int, String> codes) {
    if (codes[id]?.replaceAll(_notShown, '') case final code?) {
      return (
        percent: code.contains('%'),
        date: RegExp('[ymdhs]', caseSensitive: false).hasMatch(code),
      );
    }
    return (
      percent: id == 9 || id == 10,
      date:
          id >= 14 && id <= 22 ||
          id >= 27 && id <= 36 ||
          id >= 45 && id <= 47 ||
          id >= 50 && id <= 58,
    );
  }

  SheetCell? _figure(String raw, int style) {
    final value = double.tryParse(raw.trim());
    if (value == null || !value.isFinite) return _word(raw);
    final look = style < _looks.length
        ? _looks[style]
        : (percent: false, date: false);
    if (look.date && value >= 1 && value < 2958466) {
      final first = _since1904
          ? DateTime.utc(1904)
          : DateTime.utc(1899, 12, 30);
      final day = first.add(Duration(days: value.floor()));
      return SheetCell('${day.day}/${day.month}/${day.year}', day: day);
    }
    return look.percent
        ? SheetCell(
            '${plainFigure(value * 100)}%',
            number: value,
            percent: true,
          )
        : SheetCell(plainFigure(value), number: value);
  }

  static int? _column(String place) {
    var column = 0;
    for (final c in place.codeUnits) {
      if (c < 0x41 || c > 0x5A) break;
      column = column * 26 + c - 0x40;
    }
    return column == 0 ? null : column - 1;
  }

  List<SheetRow> _readSheet(String xml) {
    final tags = _Tags(xml);
    final rows = <int, List<SheetCell?>>{};
    final joined = <String>[];
    var row = 0;
    var column = -1;
    var type = '';
    var style = 0;
    var value = '';
    final inline = StringBuffer();
    while (tags.next()) {
      switch (tags.name) {
        case 'row' when tags.opens:
          row = int.tryParse(tags['r'] ?? '') ?? row + 1;
          column = -1;
        case 'c':
          if (tags.opens) {
            column = _column(tags['r'] ?? '') ?? column + 1;
            type = tags['t'] ?? 'n';
            style = int.tryParse(tags['s'] ?? '') ?? 0;
            value = '';
            inline.clear();
          }
          if (!tags.closes || column >= _maxColumns) continue;
          final cell = switch (type) {
            's' => switch (int.tryParse(value)) {
              final at? when at >= 0 && at < _words.length => _word(_words[at]),
              _ => null,
            },
            'inlineStr' => _word(inline.toString()),
            'str' => _word(value),
            'b' =>
              value.isEmpty ? null : SheetCell(value == '1' ? 'Yes' : 'No'),
            // #N/A and #REF! say nothing.
            'e' => null,
            _ => value.isEmpty ? null : _figure(value, style),
          };
          if (cell == null) continue;
          final cells = rows[row] ??= [];
          while (cells.length <= column) {
            cells.add(null);
          }
          cells[column] = cell;
        // The formula (`f`) is passed over: the result stands beside it.
        case 'v' when tags.closes && !tags.opens:
          value = tags.text;
        case 't' when tags.closes && !tags.opens:
          inline.write(tags.text);
        case 'mergeCell' when tags.opens:
          joined.add(tags['ref'] ?? '');
      }
    }
    for (final range in joined) {
      _fillDown(rows, range);
    }
    final order = rows.keys.toList()..sort();
    return _collect([for (final n in order) SheetRow(n, rows[n]!)]);
  }

  /// "Soaps" written once beside ten joined rows is meant for all ten.
  static void _fillDown(Map<int, List<SheetCell?>> rows, String range) {
    final ends = range.split(':');
    if (ends.length != 2) return;
    int? line(String place) =>
        int.tryParse(place.replaceAll(RegExp('[^0-9]'), ''));
    final column = _column(ends[0]);
    final (top, bottom) = (line(ends[0]), line(ends[1]));
    if (column == null || top == null || bottom == null) return;
    if (column >= _maxColumns) return;
    final first = rows[top];
    final cell = first == null || column >= first.length ? null : first[column];
    if (cell == null) return;
    for (var n = top + 1; n <= math.min(bottom, top + maxListRows); n++) {
      final cells = rows[n];
      if (cells == null) continue;
      while (cells.length <= column) {
        cells.add(null);
      }
      cells[column] ??= SheetCell(
        cell.text,
        number: cell.number,
        percent: cell.percent,
        day: cell.day,
        shared: true,
      );
    }
  }
}

// ------------------------------------------- what calls itself .xls and is not

/// A web page with a table, saved as "Excel".
List<SheetTable> _webPage(String html) {
  final tags = _Tags(html);
  final rows = <SheetRow>[];
  List<SheetCell?>? cells;
  StringBuffer? cell;
  void endCell() {
    if (cell == null) return;
    cells?.add(_word(cell.toString()));
    cell = null;
  }

  void endRow() {
    endCell();
    if (cells case final done?) rows.add(SheetRow(rows.length + 1, done));
    cells = null;
  }

  while (tags.next()) {
    cell?.write(' ${tags.text}');
    switch (tags.name.toLowerCase()) {
      case 'tr':
        endRow();
        if (tags.opens) cells = [];
      case 'td' || 'th':
        endCell();
        if (tags.opens) cell = StringBuffer();
      case 'table' when tags.closes:
        endRow();
    }
  }
  endRow();
  return [SheetTable('', _collect(rows))];
}

/// The XML that Excel 2003 wrote, and some programs still do.
List<SheetTable> _oldXml(String xml) {
  final tags = _Tags(xml);
  final sheets = <SheetTable>[];
  var name = '';
  var rows = <SheetRow>[];
  var row = 0;
  var cells = <SheetCell?>[];
  var type = '';
  while (tags.next()) {
    switch (tags.name) {
      case 'Worksheet':
        if (tags.opens) {
          name = tags['Name'] ?? '';
          rows = [];
          row = 0;
        } else {
          sheets.add(SheetTable(name, _collect(rows)));
        }
      case 'Row':
        if (tags.opens) {
          row = int.tryParse(tags['Index'] ?? '') ?? row + 1;
          cells = [];
        }
        if (tags.closes) rows.add(SheetRow(row, cells));
      case 'Cell' when tags.opens:
        final at = int.tryParse(tags['Index'] ?? '') ?? cells.length + 1;
        while (cells.length < math.min(at, _maxColumns)) {
          cells.add(null);
        }
      case 'Data':
        if (tags.opens) type = tags['Type'] ?? '';
        if (tags.closes && !tags.opens && cells.isNotEmpty) {
          final value = double.tryParse(tags.text.trim());
          cells.last = type == 'Number' && value != null
              ? SheetCell(plainFigure(value), number: value)
              : type == 'Error'
              ? null
              : _word(tags.text);
        }
    }
  }
  return sheets;
}
