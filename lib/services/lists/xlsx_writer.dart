/// Writes an Excel file with some lists in it.
///
/// Only what a list needs: texts, numbers and days, headings that stay in sight
/// while one scrolls, cells in yellow to write in, and a sheet that is not shown.
/// The package the app reads older files with knows neither of the last three.
///
/// A text is a text here and is never run as a formula, so nothing is put before
/// "-1.25". It came back as "'-1.25" and stayed so.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// How the cells of a column look.
enum OutLook {
  plain,

  /// 1,234.50
  money,

  /// Empty and yellow: here a person writes.
  toFill,
}

/// A column of a list that goes out.
class OutColumn<T> {
  const OutColumn(
    this.heading,
    this.of, {
    this.width = 14,
    this.look = OutLook.plain,
  });

  final String heading;

  /// A text, a number, a day, or null for an empty cell.
  final Object? Function(T item) of;

  /// In letters.
  final double width;
  final OutLook look;
}

/// One list, ready to be written.
class OutSheet {
  OutSheet._(
    this.name,
    this.headings,
    this.widths,
    this.looks,
    this.rows,
    this.hidden,
  );

  static OutSheet of<T>(
    String name,
    List<OutColumn<T>> columns,
    Iterable<T> items, {
    bool hidden = false,
  }) => OutSheet._(
    name,
    [for (final c in columns) c.heading],
    [for (final c in columns) c.width],
    [for (final c in columns) c.look],
    [
      for (final item in items) [for (final c in columns) c.of(item)],
    ],
    hidden,
  );

  final String name;
  final List<String> headings;
  final List<double> widths;
  final List<OutLook> looks;
  final List<List<Object?>> rows;

  /// In the file, but not shown.
  final bool hidden;
}

// The looks of cells, by their place in `styles.xml` below.
const int _heading = 1;
const int _dayAndTime = 2;
const int _toFill = 3;
const int _headingToFill = 4;
const int _day = 5;
const int _money = 6;

/// An Excel file with [sheets].
Uint8List writeXlsx(List<OutSheet> sheets) {
  final words = <String, int>{};
  final files = Archive();
  void add(String path, String text) {
    final bytes = utf8.encode(text);
    files.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  final bodies = [for (final sheet in sheets) _sheet(sheet, words)];
  const head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const kind = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  add(
    '[Content_Types].xml',
    '$head<Types xmlns="http://schemas.openxmlformats.org/package/2006/'
        'content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-'
        'package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$kind.sheet.main+xml"/>'
        '${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="$kind.worksheet+xml"/>'].join()}'
        '<Override PartName="/xl/styles.xml" ContentType="$kind.styles+xml"/>'
        '<Override PartName="/xl/sharedStrings.xml" ContentType="$kind.sharedStrings+xml"/>'
        '</Types>',
  );
  add(
    '_rels/.rels',
    '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
        'relationships"><Relationship Id="rId1" Type="$rel/officeDocument" '
        'Target="xl/workbook.xml"/></Relationships>',
  );
  add(
    'xl/workbook.xml',
    '$head<workbook xmlns="$main" xmlns:r="$rel"><sheets>'
        '${[for (final (i, s) in sheets.indexed) '<sheet name="${_escape(_sheetName(s.name))}" sheetId="${i + 1}"${s.hidden ? ' state="hidden"' : ''} r:id="rId${i + 1}"/>'].join()}'
        '</sheets></workbook>',
  );
  final after = sheets.length;
  add(
    'xl/_rels/workbook.xml.rels',
    '$head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
        'relationships">'
        '${[for (var i = 1; i <= after; i++) '<Relationship Id="rId$i" Type="$rel/worksheet" Target="worksheets/sheet$i.xml"/>'].join()}'
        '<Relationship Id="rId${after + 1}" Type="$rel/styles" Target="styles.xml"/>'
        '<Relationship Id="rId${after + 2}" Type="$rel/sharedStrings" Target="sharedStrings.xml"/>'
        '</Relationships>',
  );
  add('xl/styles.xml', '$head${_styles(main)}');
  for (final (i, body) in bodies.indexed) {
    add('xl/worksheets/sheet${i + 1}.xml', '$head$body');
  }
  final said = StringBuffer(
    '$head<sst xmlns="$main" uniqueCount="${words.length}">',
  );
  for (final text in words.keys) {
    said
      ..write('<si><t xml:space="preserve">')
      ..write(_escape(text))
      ..write('</t></si>');
  }
  said.write('</sst>');
  add('xl/sharedStrings.xml', '$said');
  return Uint8List.fromList(ZipEncoder().encode(files)!);
}

String _sheet(OutSheet sheet, Map<String, int> words) {
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  final letters = [
    for (var i = 0; i < sheet.headings.length; i++) columnLetters(i),
  ];
  int word(String text) => words.putIfAbsent(text, () => words.length);
  final out = StringBuffer('<worksheet xmlns="$main"><sheetViews>')
    ..write('<sheetView workbookViewId="0">')
    ..write(
      // The names stay in sight where there is a lot beside them.
      sheet.headings.length > 8
          ? '<pane xSplit="1" ySplit="1" topLeftCell="B2" '
                'activePane="bottomRight" state="frozen"/>'
          : '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" '
                'state="frozen"/>',
    )
    ..write('</sheetView></sheetViews>');
  if (letters.isNotEmpty) {
    out.write('<cols>');
    for (final (c, width) in sheet.widths.indexed) {
      final look = sheet.looks[c] == OutLook.toFill ? ' style="$_toFill"' : '';
      out.write(
        '<col min="${c + 1}" max="${c + 1}" width="$width"$look '
        'customWidth="1"/>',
      );
    }
    out.write('</cols>');
  }
  out.write('<sheetData><row r="1">');
  for (final (c, text) in sheet.headings.indexed) {
    final look = sheet.looks[c] == OutLook.toFill ? _headingToFill : _heading;
    out.write('<c r="${letters[c]}1" s="$look" t="s"><v>${word(text)}</v></c>');
  }
  out.write('</row>');
  for (final (r, row) in sheet.rows.indexed) {
    final number = r + 2;
    out.write('<row r="$number">');
    for (final (c, value) in row.indexed) {
      final at = 'r="${letters[c]}$number"';
      switch (value) {
        case null || '':
          if (sheet.looks[c] == OutLook.toFill) {
            out.write('<c $at s="$_toFill"/>');
          }
        case final double n when !n.isFinite:
          break;
        case final num n:
          final look = sheet.looks[c] == OutLook.money ? ' s="$_money"' : '';
          out.write('<c $at$look><v>${_number(n)}</v></c>');
        case final DateTime day:
          final look = day.hour == 0 && day.minute == 0 ? _day : _dayAndTime;
          out.write('<c $at s="$look"><v>${_serial(day)}</v></c>');
        default:
          out.write('<c $at t="s"><v>${word('$value')}</v></c>');
      }
    }
    out.write('</row>');
  }
  out.write('</sheetData></worksheet>');
  return '$out';
}

/// 0 is A, 26 is AA.
String columnLetters(int column) {
  var letters = '';
  for (var n = column + 1; n > 0; n = (n - 1) ~/ 26) {
    letters = String.fromCharCode(0x41 + (n - 1) % 26) + letters;
  }
  return letters;
}

String _number(num n) => n is int || n == n.roundToDouble() && n.abs() < 1e15
    ? '${n.toInt()}'
    : '$n';

/// Excel counts days since the end of 1899, and has no time zones: the clock on
/// the wall is what stands in the cell.
String _serial(DateTime day) {
  final wall = DateTime.utc(
    day.year,
    day.month,
    day.day,
    day.hour,
    day.minute,
    day.second,
  );
  final seconds = wall.difference(DateTime.utc(1899, 12, 30)).inSeconds;
  return (seconds / 86400).toStringAsFixed(6);
}

/// Excel opens no file with a longer name of a sheet, or with these signs in it.
String _sheetName(String name) {
  final plain = name.replaceAll(RegExp(r'[\\/*?:\[\]]'), ' ').trim();
  return plain.length > 31 ? plain.substring(0, 31) : plain;
}

final RegExp _forbidden = RegExp(
  '[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\uFFFE\\uFFFF]',
);

String _escape(String text) => text
    .replaceAll(_forbidden, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _styles(String main) =>
    '<styleSheet xmlns="$main">'
    '<numFmts count="2">'
    '<numFmt numFmtId="164" formatCode="dd/mm/yyyy\\ hh:mm"/>'
    '<numFmt numFmtId="165" formatCode="dd/mm/yyyy"/></numFmts>'
    '<fonts count="2">'
    '<font><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
    '</fonts>'
    '<fills count="5">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FF0E5563"/>'
    '</patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFFFF4C7"/>'
    '</patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFB45309"/>'
    '</patternFill></fill>'
    '</fills>'
    '<borders count="2"><border/>'
    '<border><left style="thin"><color rgb="FFE5D48A"/></left>'
    '<right style="thin"><color rgb="FFE5D48A"/></right>'
    '<top style="thin"><color rgb="FFE5D48A"/></top>'
    '<bottom style="thin"><color rgb="FFE5D48A"/></bottom></border></borders>'
    '<cellStyleXfs count="1"><xf/></cellStyleXfs>'
    '<cellXfs count="7">'
    '<xf xfId="0"/>'
    '<xf xfId="0" fontId="1" fillId="2" applyFont="1" applyFill="1"/>'
    '<xf xfId="0" numFmtId="164" applyNumberFormat="1"/>'
    '<xf xfId="0" fillId="3" borderId="1" applyFill="1" applyBorder="1"/>'
    '<xf xfId="0" fontId="1" fillId="4" applyFont="1" applyFill="1"/>'
    '<xf xfId="0" numFmtId="165" applyNumberFormat="1"/>'
    '<xf xfId="0" numFmtId="4" applyNumberFormat="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/>'
    '</cellStyles>'
    '</styleSheet>';
