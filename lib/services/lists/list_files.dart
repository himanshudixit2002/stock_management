/// The lists of the shop as files: an Excel file with a sheet for each, or one
/// list as CSV.
///
/// One description of the columns for every file. There were four, and each had
/// forgotten something else: the barcode was in one of them, HSN, GST and MRP
/// in none.
///
/// The names of the columns are not for a screen: older versions of the app read
/// their own files by them. New columns may join, none is renamed.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';

import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../utils/date_formats.dart';
import '../../utils/stock_places.dart';
import '../excel_service.dart' show ExcelService, ExportResult;
import 'list_words.dart' show asItWas;
import 'xlsx_writer.dart';

export 'xlsx_writer.dart';

/// What the products file says of the stock at the moment it is made. When it
/// comes back, only another number means that somebody typed one: a file from
/// the morning put back in the evening what had been sold since.
const String stockWhenMade = 'Stock when made';

/// What stands over the yellow column a new count is written in. With the name of
/// a place behind it where goods lie in more than one.
const String newStockHeading = 'New stock';

/// More columns than this for the places of a shop, and nobody finds anything.
const int _placesInColumns = 8;

/// Every product, with all that a list can bring back.
OutSheet productsSheet(
  Iterable<ProductModel> products, {
  required bool withCosts,
}) {
  final all = products.toList();
  final places = _shelvesOf(all);
  return _products(
    all,
    withCosts: withCosts,
    newStock: [
      if (places.length < 2 || places.length > _placesInColumns)
        newStockHeading
      else
        for (final place in places) '$newStockHeading, $place',
    ],
  );
}

/// The products file: what a person works in, and what it was.
List<OutSheet> productsFile(
  Iterable<ProductModel> products, {
  required bool withCosts,
}) => [
  productsSheet(products, withCosts: withCosts),
  _products(products, withCosts: withCosts, name: asItWas),
];

/// The places where goods lie, the fullest first.
List<String> _shelvesOf(Iterable<ProductModel> products) {
  final counts = <String, int>{};
  for (final p in products) {
    p.locationQuantities.forEach((place, n) {
      if (isShelf(place) && n > 0) counts[place] = (counts[place] ?? 0) + 1;
    });
  }
  return counts.keys.toList()..sort((a, b) {
    final by = counts[b]! - counts[a]!;
    return by != 0 ? by : a.compareTo(b);
  });
}

OutSheet _products(
  Iterable<ProductModel> products, {
  required bool withCosts,
  String name = 'Products',
  List<String> newStock = const [],
}) => OutSheet.of<ProductModel>(
  name,
  [
    OutColumn('Product name', (p) => p.name, width: 30),
    OutColumn('Size', (p) => p.size, width: 12),
    OutColumn('Category', (p) => p.categoryName, width: 18),
    OutColumn('Company', (p) => p.company, width: 18),
    OutColumn('MRP', (p) => p.mrp > 0 ? p.mrp : null, width: 10),
    OutColumn('Selling price', (p) => p.sellingPrice, width: 13),
    if (withCosts) OutColumn('Buying price', (p) => p.costPrice, width: 13),
    OutColumn('Stock now', _inShop, width: 10),
    for (final heading in newStock)
      OutColumn(
        heading,
        (_) => null,
        width: heading.length < 12 ? 12 : heading.length + 2,
        look: OutLook.toFill,
      ),
    OutColumn('Unit', (p) => p.baseUnit, width: 8),
    OutColumn('Places', _placesOf, width: 28),
    OutColumn('Low stock at', (p) => p.lowStockThreshold, width: 12),
    OutColumn('GST rate', (p) => p.taxRate, width: 10),
    OutColumn('HSN code', (p) => p.hsnCode, width: 12),
    OutColumn('Barcode', (p) => p.barcode, width: 18),
    if (withCosts)
      OutColumn('Supplier', (p) => p.preferredVendorName, width: 20),
    OutColumn('Pack unit', (p) => p.packUnit, width: 11),
    OutColumn('Units per pack', (p) => p.unitsPerPack, width: 14),
    OutColumn('Note', (p) => p.description, width: 30),
    OutColumn(stockWhenMade, _inShop, width: 16),
    OutColumn('ID', (p) => p.id, width: 24),
  ],
  products,
  hidden: name == asItWas,
);

/// Without what is on the way: that is no stock to count.
int _inShop(ProductModel p) =>
    p.locationQuantities.isEmpty ? p.quantity : onShelves(p.locationQuantities);

String _placesOf(ProductModel p) => [
  for (final MapEntry(:key, :value) in p.locationQuantities.entries)
    if (value > 0) '${placeWords(key)}:$value',
].join(', ');

/// What came in, went out and was damaged.
OutSheet stockChangesSheet(
  Iterable<StockTransactionModel> changes, {
  bool withSuppliers = true,
}) => OutSheet.of<StockTransactionModel>('Stock changes', [
  OutColumn('Date', (t) => t.date, width: 18),
  OutColumn('Product name', (t) => t.productName, width: 30),
  OutColumn('What', (t) => t.typeLabel, width: 13),
  OutColumn('Place', (t) => placeWords(t.location), width: 20),
  OutColumn('How many', (t) => t.quantity, width: 10),
  // A correction of 5 can be up or down.
  OutColumn('Stock went by', (t) => t.signedEffect, width: 14),
  OutColumn('By', (t) => t.userName, width: 18),
  if (withSuppliers) OutColumn('Supplier', (t) => t.vendorName, width: 20),
  OutColumn('Reason', (t) => t.reason, width: 28),
], changes);

/// How many things each category has.
OutSheet categoriesSheet({
  required Map<String, int> products,
  required Map<String, int> low,
  required Map<String, int> none,
}) => OutSheet.of<String>('Categories', [
  OutColumn('Category', (c) => c, width: 24),
  OutColumn('Products', (c) => products[c] ?? 0),
  OutColumn('Low stock', (c) => low[c] ?? 0),
  OutColumn('None left', (c) => none[c] ?? 0),
], products.keys);

/// "Sharma Kirana, products, 25 Dec 2025.xlsx"
String listFileName(String shop, String what, String ending, {DateTime? day}) {
  final name = shop
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return '${[if (name.isNotEmpty) name, what, AppDates.day.format(day ?? DateTime.now())].join(', ')}'
      '.$ending';
}

/// [sheet] as CSV.
///
/// With the mark at the start that tells Excel how the letters are written:
/// without it a Hindi name is a row of strange signs. Here a text that starts
/// like a formula gets an apostrophe, because Excel would run it.
Uint8List writeCsv(OutSheet sheet) {
  Object cell(Object? value) => switch (value) {
    null => '',
    final String text => ExcelService.neutralizeFormula(text),
    final double n when n == n.roundToDouble() => n.toInt(),
    final DateTime d => AppDates.of('dd/MM/yyyy HH:mm').format(d),
    _ => value,
  };
  final text = const ListToCsvConverter().convert([
    sheet.headings,
    for (final row in sheet.rows) [for (final value in row) cell(value)],
  ]);
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
}

/// [sheets] as one file. Only an Excel file can have more than one: as CSV it is
/// the first.
ExportResult listFile(
  String shop,
  String what,
  List<OutSheet> sheets, {
  bool csv = false,
}) => csv
    ? ExportResult(listFileName(shop, what, 'csv'), writeCsv(sheets.first))
    : ExportResult(listFileName(shop, what, 'xlsx'), writeXlsx(sheets));

/// An empty file with the headings and two things as an example. They are not
/// brought when somebody forgets to delete them.
ExportResult emptyListFile() {
  Object? Function(List<Object?>) at(int i) =>
      (row) => row[i];
  final sheet = OutSheet.of<List<Object?>>(
    'Products',
    [
      for (final (i, (heading, width)) in const [
        ('Product name', 30.0),
        ('Size', 12.0),
        ('Category', 18.0),
        ('Company', 18.0),
        ('MRP', 10.0),
        ('Selling price', 13.0),
        ('Buying price', 13.0),
        ('Stock', 10.0),
        ('Unit', 8.0),
        ('Barcode', 18.0),
      ].indexed)
        OutColumn(heading, at(i), width: width),
    ],
    [
      [
        exampleNames.first,
        '100 g',
        'Soap',
        'Lux',
        38,
        36,
        33.2,
        24,
        'pcs',
        null,
      ],
      [
        exampleNames.last,
        '1 kg',
        'Grocery',
        'Tata',
        28,
        28,
        25,
        12,
        'pcs',
        null,
      ],
    ],
  );
  return ExportResult('My products.xlsx', writeXlsx([sheet]));
}

/// The things in the empty file.
const Set<String> exampleNames = {'Example: Lux soap', 'Example: Tata salt'};
