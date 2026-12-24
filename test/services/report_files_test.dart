import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/report_files.dart';
import 'package:stock_management/services/shop_report.dart';
import 'package:stock_management/utils/report_range.dart';

import '../screens/reports/report_test_app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ShopReport report(ReportShop shop) => ShopReport.of(
    range: ReportRange.of(ReportPreset.last7, now: DateTime.now()),
    invoices: shop.bills,
    transactions: shop.stock,
    products: shop.products,
    expenses: shop.expenses,
    costsIncludeTax: true,
  );

  test('the Excel file says what the screen says', () {
    final r = report(ReportShop());
    final file = ReportFiles.excel(r, shop: 'Verma Kirana');
    expect(file.fileName, startsWith('Verma_Kirana_report_'));
    expect(file.fileName, endsWith('.xlsx'));
    final book = Excel.decodeBytes(file.bytes);
    expect(book.sheets.keys, [
      'Summary',
      'Items',
      'Categories',
      'Customers',
      'Helpers',
      'Bills',
      'Days',
    ]);
    double sum(String sheet, int column) => book[sheet].rows
        .skip(1)
        .map((row) => row[column]?.value)
        .fold(
          0,
          (a, v) =>
              a +
              switch (v) {
                DoubleCellValue(:final value) => value,
                IntCellValue(:final value) => value.toDouble(),
                _ => 0,
              },
        );
    expect(sum('Items', 2), closeTo(r.sold + r.withoutBill, 0.05));
    expect(sum('Items', 3), closeTo(r.grossProfit, 0.05));
    expect(sum('Bills', 2), closeTo(r.sold + r.returned, 0.05));
    expect(sum('Days', 1), r.bills);
  });

  test('the steps of the summary lead to what was kept', () {
    final r = report(ReportShop());
    final steps = ReportFiles.summary(r);
    var sum = 0.0;
    for (final (name, value, :strong) in steps) {
      if (strong) {
        expect(sum, closeTo(value, 0.01), reason: name);
      } else {
        sum += value;
      }
    }
    expect(steps.last.$2, closeTo(r.netProfit, 0.01));
  });

  test('the PDF is made, for a full shop and for an empty one', () async {
    for (final shop in [ReportShop(), ReportShop()..empty()]) {
      final file = await ReportFiles.pdf(
        report(shop),
        shop: 'Verma Kirana',
        symbol: '₹',
      );
      expect(String.fromCharCodes(file.bytes.take(4)), '%PDF');
      expect(file.bytes.length, greaterThan(2000));
      expect(file.fileName, endsWith('.pdf'));
    }
  });
}
