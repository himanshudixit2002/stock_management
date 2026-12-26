import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/services/last_opened.dart';

void main() {
  final last = LastOpened.instance;
  List<String> ids() => [for (final r in last.records) r.id];

  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => last.load(''));

  test('the newest first, each once, and twelve at most', () async {
    await last.load('a');
    for (final id in ['1', '2', '1']) {
      last.opened(AppRoutes.customerDetail, id);
    }
    expect(ids(), ['1', '2']);
    for (var i = 10; i < 40; i++) {
      last.opened(AppRoutes.invoiceDetail, '$i');
    }
    expect(ids(), hasLength(12));
    expect(ids().first, '39');
  });

  test('they are there again after a new start, for that shop only', () async {
    await last.load('a');
    last
      ..opened(AppRoutes.customerDetail, 'asha')
      ..opened(AppRoutes.invoiceDetail, 'b1');
    await Future<void>.delayed(Duration.zero);
    await last.load('b');
    expect(ids(), isEmpty);
    await last.load('a');
    expect(last.records, [
      (kind: OpenedKind.bill, id: 'b1'),
      (kind: OpenedKind.customer, id: 'asha'),
    ]);
  });

  test('a list, a new record or no shop is nothing to come back to', () async {
    last.opened(AppRoutes.customerDetail, 'asha');
    await last.load('a');
    last
      ..opened(AppRoutes.customers, null)
      ..opened(AppRoutes.customerDetail, null)
      ..opened(AppRoutes.addCustomer, 'asha');
    expect(ids(), isEmpty);
  });

  test('what it cannot read is left out', () async {
    SharedPreferences.setMockInitialValues({
      'lastOpened_v1_a': ['customer 1', 'planet 2', 'bill', 'bill '],
    });
    await last.load('a');
    expect(ids(), ['1']);
  });
}
