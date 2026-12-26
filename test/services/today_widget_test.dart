import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/today_widget.dart';
import 'package:stock_management/utils/hidden_amounts.dart';

/// What stands on the home screen of the phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  final now = DateTime(2026, 12, 26, 16, 10);

  InvoiceModel bill(String id, double total, {DateTime? at, String by = 'o'}) =>
      InvoiceModel(
        id: id,
        invoiceNumber: id,
        customerId: '',
        items: const [],
        status: InvoiceStatus.paid,
        grandTotal: total,
        createdBy: by,
        invoiceDate: at ?? now,
        dueDate: now,
        createdAt: at ?? now,
        updatedAt: now,
      );
  final bills = [
    bill('a', 19000),
    bill('b', 775.6, by: 'ravi'),
    bill('old', 500, at: DateTime(2026, 12, 25)),
  ];
  Map<String, String> words({List<InvoiceModel>? of, String? by}) =>
      TodayWidget.wordsFor(
        TodayFacts(bills: of ?? bills, symbol: '₹', by: by),
        now: now,
      );

  test('the sale of today, and when that was', () {
    expect(words(), {
      'day': '2026-12-26',
      'title': 'Sold today',
      'amount': '₹19,776',
      'line': '2 bills, at 4:10 PM',
    });
    expect(words(of: [bills.last])['line'], 'No sale yet, at 4:10 PM');
  });

  test('a helper sees what they sold themselves', () {
    final own = words(by: 'ravi');
    expect(own['title'], 'You sold today');
    expect(own['amount'], '₹776');
    expect(own['line'], startsWith('1 bill'));
  });

  test('hidden in the app is hidden there too', () async {
    await HiddenAmounts.instance.toggle();
    expect(words()['amount'], isNot(contains('19')));
    await HiddenAmounts.instance.toggle();
    expect(words()['amount'], '₹19,776');
  });
}
