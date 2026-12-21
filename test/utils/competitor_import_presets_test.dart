import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/utils/competitor_import_presets.dart';

void main() {
  group('normalizeImportHeader', () {
    test('is case-insensitive and trims whitespace', () {
      expect(normalizeImportHeader('  Item Name  '), 'item name');
      expect(normalizeImportHeader('SALE PRICE'), 'sale price');
    });

    test('strips required-field asterisks and punctuation', () {
      expect(normalizeImportHeader('Item Name*'), 'item name');
      expect(normalizeImportHeader('Party Name*'), 'party name');
      expect(normalizeImportHeader('GST Tax Rate(%)'), 'gst tax rate');
      expect(normalizeImportHeader('HSN/SAC'), 'hsn sac');
      expect(normalizeImportHeader('GSTIN/UIN'), 'gstin uin');
      expect(normalizeImportHeader('Phone No.'), 'phone no');
    });

    test('collapses repeated separators', () {
      expect(normalizeImportHeader('Opening   Stock_Qty'), 'opening stock qty');
    });
  });

  group('autoDetectCompetitorPreset', () {
    test('detects a Vyapar item list', () {
      final match = autoDetectCompetitorPreset(const [
        'Item Name',
        'Item Code',
        'HSN',
        'Sale Price',
        'Purchase Price',
        'Opening Stock Qty',
        'Min Stock Qty',
        'Tax Rate',
        'Unit',
      ]);
      expect(match.preset, CompetitorImportPreset.vyapar);
      expect(match.matchCount, greaterThanOrEqualTo(6));
      expect(match.confidence, greaterThan(0.5));
      expect(match.sheetKind, ImportSheetKind.products);
    });

    test('detects a Vyapar party list', () {
      final match = autoDetectCompetitorPreset(const [
        'Party Name',
        'Phone No.',
        'GSTIN',
        'Opening Balance',
      ]);
      expect(match.preset, CompetitorImportPreset.vyapar);
      expect(match.sheetKind, ImportSheetKind.parties);
      expect(match.matchCount, greaterThanOrEqualTo(3));
    });

    test('detects a myBillBook item list with required asterisks', () {
      final match = autoDetectCompetitorPreset(const [
        'Item Name*',
        'Item code',
        'Category',
        'HSN/SAC',
        'Sales Price',
        'Purchase Price',
        'Opening Stock',
        'GST Tax Rate(%)',
        'Measuring Unit',
      ]);
      expect(match.preset, CompetitorImportPreset.myBillBook);
      expect(match.sheetKind, ImportSheetKind.products);
      expect(match.matchCount, greaterThanOrEqualTo(6));
    });

    test('detects a myBillBook party list', () {
      final match = autoDetectCompetitorPreset(const [
        'Party Name*',
        'Mobile Number',
        'GSTIN',
        'Receivable Balance',
      ]);
      expect(match.preset, CompetitorImportPreset.myBillBook);
      expect(match.sheetKind, ImportSheetKind.parties);
    });

    test('detects a TallyPrime stock item export', () {
      final match = autoDetectCompetitorPreset(const [
        'Stock Item Name',
        'Part No',
        'Group',
        'Base Units',
        'Opening Qty',
        'Opening Rate',
        'HSN/SAC',
        'GST Rate',
      ]);
      expect(match.preset, CompetitorImportPreset.tallyPrime);
      expect(match.sheetKind, ImportSheetKind.products);
      expect(match.matchCount, greaterThanOrEqualTo(6));
    });

    test('detects a TallyPrime ledger export', () {
      final match = autoDetectCompetitorPreset(const [
        'Ledger Name',
        'GSTIN/UIN',
        'Mobile',
        'Closing Balance',
      ]);
      expect(match.preset, CompetitorImportPreset.tallyPrime);
      expect(match.sheetKind, ImportSheetKind.parties);
    });

    test('detects a Khatabook stock export', () {
      final match = autoDetectCompetitorPreset(const [
        'Product Name',
        'Selling Price',
        'Purchase Price',
        'Quantity',
        'Unit',
      ]);
      expect(match.preset, CompetitorImportPreset.khatabook);
      expect(match.sheetKind, ImportSheetKind.products);
      expect(match.matchCount, greaterThanOrEqualTo(4));
    });

    test('detects a Khatabook party export', () {
      final match = autoDetectCompetitorPreset(const [
        'Customer Name',
        'Phone',
        'Balance',
      ]);
      expect(match.preset, CompetitorImportPreset.khatabook);
      expect(match.sheetKind, ImportSheetKind.parties);
    });

    test('falls back to SmartShelfKart for the default template', () {
      final match = autoDetectCompetitorPreset(const [
        'Product Name',
        'Category',
        'Company',
        'Size',
        'Barcode',
        'Locations',
        'Quantity',
        'Unit',
        'Cost Price',
        'Selling Price',
        'Low Stock Threshold',
        'Description',
        'Preferred Vendor',
      ]);
      expect(match.preset, CompetitorImportPreset.smartShelfKart);
      expect(match.sheetKind, ImportSheetKind.products);
      expect(match.matchCount, greaterThanOrEqualTo(6));
    });

    test('falls back to SmartShelfKart for headerless or unknown sheets', () {
      final headerless = autoDetectCompetitorPreset(const [
        'Rice 25kg',
        'Grocery',
        '12',
      ]);
      expect(headerless.preset, CompetitorImportPreset.smartShelfKart);
      expect(headerless.confidence, 0);

      final unknown = autoDetectCompetitorPreset(const ['Foo', 'Bar', 'Baz']);
      expect(unknown.preset, CompetitorImportPreset.smartShelfKart);
    });

    test('treats mixed competitor headers as ambiguous', () {
      final match = autoDetectCompetitorPreset(const [
        'Item Name',
        'Sale Price',
        'Sales Price',
        'Opening Stock Qty',
        'GST Tax Rate(%)',
      ]);
      // Vyapar and myBillBook both match two distinctive columns, so the
      // importer stays on the SmartShelfKart default until the user picks.
      expect(match.preset, CompetitorImportPreset.smartShelfKart);
    });

    test('keeps SmartShelfKart when its distinctive columns dominate', () {
      final match = autoDetectCompetitorPreset(const [
        'Product Name',
        'Category',
        'Cost Price',
        'Selling Price',
        'Low Stock Threshold',
        'Purchase Price',
        'Quantity',
      ]);
      expect(match.preset, CompetitorImportPreset.smartShelfKart);
    });
  });

  group('row mapping', () {
    test('maps a Vyapar item row', () {
      const headers = [
        'Item Name',
        'Item Code',
        'HSN',
        'Sale Price',
        'Purchase Price',
        'Opening Stock Qty',
        'Min Stock Qty',
        'Tax Rate',
        'Unit',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.vyapar,
        headers: headers,
      );
      final row = mapProductRow([
        'Basmati Rice',
        'RICE-25',
        '1006',
        '85.5',
        '72',
        '40',
        '8',
        '5%',
        'kg',
      ], columnMap);
      expect(row['name'], 'Basmati Rice');
      expect(row['barcode'], 'RICE-25');
      expect(row['hsnCode'], '1006');
      expect(row['sellingPrice'], 85.5);
      expect(row['costPrice'], 72);
      expect(row['quantity'], 40);
      expect(row['lowStockThreshold'], 8);
      expect(row['taxRate'], 5);
      expect(row['unit'], 'kg');
    });

    test('maps a Vyapar party row', () {
      const headers = [
        'Party Name',
        'Phone No.',
        'GSTIN',
        'Opening Balance',
        'Party Type',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.vyapar,
        headers: headers,
        kind: ImportSheetKind.parties,
      );
      final row = mapPartyRow([
        'Sharma Traders',
        '+91 98765 43210',
        '27aapfu0939f1zv',
        '1,250.00',
        'Supplier',
      ], columnMap);
      expect(row['name'], 'Sharma Traders');
      expect(row['phone'], '9876543210');
      expect(row['gstin'], '27AAPFU0939F1ZV');
      expect(row['openingBalance'], 1250);
      expect(row['partyType'], 'supplier');
    });

    test('maps a myBillBook item row', () {
      const headers = [
        'Item Name*',
        'Item code',
        'Category',
        'HSN/SAC',
        'Sales Price',
        'Purchase Price',
        'Opening Stock',
        'GST Tax Rate(%)',
        'Measuring Unit',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.myBillBook,
        headers: headers,
      );
      final row = mapProductRow([
        'Sunflower Oil',
        'OIL-1',
        'Grocery',
        '1512',
        '160',
        '140',
        '18',
        '5',
        'ltr',
      ], columnMap);
      expect(row['name'], 'Sunflower Oil');
      expect(row['barcode'], 'OIL-1');
      expect(row['category'], 'Grocery');
      expect(row['hsnCode'], '1512');
      expect(row['sellingPrice'], 160);
      expect(row['costPrice'], 140);
      expect(row['quantity'], 18);
      expect(row['taxRate'], 5);
      expect(row['unit'], 'ltr');
    });

    test('maps a myBillBook party row', () {
      const headers = [
        'Party Name*',
        'Mobile Number',
        'GSTIN',
        'Receivable Balance',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.myBillBook,
        headers: headers,
        kind: ImportSheetKind.parties,
      );
      final row = mapPartyRow([
        'Anita Stores',
        '9988776655',
        '29BBBBB1111B1Z2',
        '800',
      ], columnMap);
      expect(row['name'], 'Anita Stores');
      expect(row['phone'], '9988776655');
      expect(row['gstin'], '29BBBBB1111B1Z2');
      expect(row['openingBalance'], 800);
      expect(row['partyType'], 'customer');
    });

    test('maps a TallyPrime stock item row', () {
      const headers = [
        'Stock Item Name',
        'Part No',
        'Group',
        'Base Units',
        'Opening Qty',
        'Opening Rate',
        'HSN/SAC',
        'GST Rate',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.tallyPrime,
        headers: headers,
      );
      final row = mapProductRow([
        'Copper Wire',
        'CW-2',
        'Electrical',
        'mtr',
        '120',
        '45.25',
        '8544',
        '18',
      ], columnMap);
      expect(row['name'], 'Copper Wire');
      expect(row['barcode'], 'CW-2');
      expect(row['category'], 'Electrical');
      expect(row['unit'], 'mtr');
      expect(row['quantity'], 120);
      expect(row['costPrice'], 45.25);
      expect(row['hsnCode'], '8544');
      expect(row['taxRate'], 18);
    });

    test('maps a TallyPrime ledger row and classifies creditors', () {
      const headers = [
        'Ledger Name',
        'GSTIN/UIN',
        'Mobile',
        'Closing Balance',
        'Group',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.tallyPrime,
        headers: headers,
        kind: ImportSheetKind.parties,
      );
      final row = mapPartyRow([
        'Metro Distributors',
        '27AAPFU0939F1ZV',
        '9123456780',
        '3200',
        'Sundry Creditors',
      ], columnMap);
      expect(row['name'], 'Metro Distributors');
      expect(row['gstin'], '27AAPFU0939F1ZV');
      expect(row['phone'], '9123456780');
      expect(row['openingBalance'], 3200);
      expect(row['partyType'], 'supplier');
    });

    test('maps a Khatabook stock row', () {
      const headers = [
        'Product Name',
        'Selling Price',
        'Purchase Price',
        'Quantity',
        'Unit',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.khatabook,
        headers: headers,
      );
      final row = mapProductRow([
        'Toor Dal',
        '140',
        '118',
        '25',
        'kg',
      ], columnMap);
      expect(row['name'], 'Toor Dal');
      expect(row['sellingPrice'], 140);
      expect(row['costPrice'], 118);
      expect(row['quantity'], 25);
      expect(row['unit'], 'kg');
    });

    test('maps a Khatabook party row', () {
      const headers = ['Customer Name', 'Phone', 'Balance'];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.khatabook,
        headers: headers,
        kind: ImportSheetKind.parties,
      );
      final row = mapPartyRow(['Ramesh', '9000011111', '450'], columnMap);
      expect(row['name'], 'Ramesh');
      expect(row['phone'], '9000011111');
      expect(row['openingBalance'], 450);
      expect(row['partyType'], 'customer');
    });

    test('maps a SmartShelfKart template row', () {
      const headers = [
        'Product Name',
        'Category',
        'Company',
        'Size',
        'Barcode',
        'Locations',
        'Quantity',
        'Unit',
        'Cost Price',
        'Selling Price',
        'Low Stock Threshold',
        'Description',
        'Preferred Vendor',
      ];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.smartShelfKart,
        headers: headers,
      );
      final row = mapProductRow([
        'Notebook',
        'Stationery',
        'Classmate',
        'A4',
        'NB-1',
        'Shop:12',
        '12',
        'pcs',
        '20',
        '35',
        '4',
        'Ruled',
        'Paper Mart',
      ], columnMap);
      expect(row['name'], 'Notebook');
      expect(row['category'], 'Stationery');
      expect(row['company'], 'Classmate');
      expect(row['size'], 'A4');
      expect(row['barcode'], 'NB-1');
      expect(row['locations'], 'Shop:12');
      expect(row['quantity'], 12);
      expect(row['costPrice'], 20);
      expect(row['sellingPrice'], 35);
      expect(row['lowStockThreshold'], 4);
      expect(row['preferredVendor'], 'Paper Mart');
    });

    test('lets a user override a mapped column', () {
      const headers = ['Item Name', 'Sale Price', 'MRP'];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.vyapar,
        headers: headers,
        overrides: {'sellingPrice': 2},
      );
      final row = mapProductRow(['Soap', '20', '25'], columnMap);
      expect(row['sellingPrice'], 25);
    });

    test('parses currency prefixes and Dr/Cr suffixes accurately', () {
      expect(parseImportDouble('Rs. 500'), 500);
      expect(parseImportDouble('Rs.500'), 500);
      expect(parseImportDouble('Rs. 1,250.00'), 1250);
      expect(parseImportDouble('1200.00 Cr.'), 1200);
      expect(parseImportDouble('1200.00 Dr.'), 1200);
      expect(parseImportInt('Rs. 1,250.00'), 1250);
    });

    test('does not map TallyPrime Opening Value to costPrice', () {
      const headers = ['Stock Item Name', 'Opening Qty', 'Opening Value'];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.tallyPrime,
        headers: headers,
      );
      expect(columnMap.containsKey('costPrice'), isFalse);
    });

    test('splits multi-number cells and preserves international numbers', () {
      const headers = ['Party Name', 'Phone'];
      final columnMap = columnMapForPreset(
        preset: CompetitorImportPreset.vyapar,
        headers: headers,
        kind: ImportSheetKind.parties,
      );
      final multi = mapPartyRow(['Asha', '9876543210 / 9123456789'], columnMap);
      expect(multi['phone'], '9876543210');

      final intl = mapPartyRow(['Global Co', '+1 415 555 2671'], columnMap);
      expect(intl['phone'], '+14155552671');
    });
  });
}
