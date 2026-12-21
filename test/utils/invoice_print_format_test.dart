import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/utils/invoice_print_format.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('invoice print defaults to A4 and Fast POS defaults to 80mm', () async {
    expect(await InvoicePrintPrefs.loadInvoiceFormat(), InvoicePrintFormat.a4);
    expect(
      await InvoicePrintPrefs.loadFastPosFormat(),
      InvoicePrintFormat.thermal80,
    );
  });

  test('remembered formats round-trip through SharedPreferences', () async {
    await InvoicePrintPrefs.saveInvoiceFormat(InvoicePrintFormat.thermal58);
    await InvoicePrintPrefs.saveFastPosFormat(InvoicePrintFormat.a4);
    expect(
      await InvoicePrintPrefs.loadInvoiceFormat(),
      InvoicePrintFormat.thermal58,
    );
    expect(await InvoicePrintPrefs.loadFastPosFormat(), InvoicePrintFormat.a4);
  });

  test('unknown stored values fall back without throwing', () {
    expect(
      InvoicePrintFormatX.parse('laser', fallback: InvoicePrintFormat.a4),
      InvoicePrintFormat.a4,
    );
    expect(InvoicePrintFormat.thermal58.widthMm, 58);
    expect(InvoicePrintFormat.thermal80.escPosColumns, 48);
    expect(InvoicePrintFormat.a4.isThermal, isFalse);
  });
}
