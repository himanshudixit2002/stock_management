import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/utils/same_person.dart';

void main() {
  final day = DateTime(2026);
  CustomerModel person(String id, String name, String phone) => CustomerModel(
    id: id,
    name: name,
    phone: phone,
    createdAt: day,
    updatedAt: day,
  );

  test('one number, however it was written', () {
    for (final typed in [
      '9876543210',
      '98765 43210',
      '+91 98765-43210',
      '09876543210',
      '919876543210',
    ]) {
      expect(cleanPhone(typed), '9876543210', reason: typed);
      expect(lastTen(typed), '9876543210', reason: typed);
    }
    expect(cleanPhone('+971 50 123 4567'), '+971501234567');
    expect(cleanPhone('0265 2331234'), '2652331234');
    expect(lastTen('2331234'), '');
    expect(cleanPhone(' '), '');
  });

  test('who is here already', () {
    final all = [
      person('1', 'Sharma ji', '+91 98765 43210'),
      person('2', 'Asha', ''),
      person('3', 'Gopal', '9811100001'),
    ];
    String? found(String name, String phone, {String except = ''}) =>
        sameCustomer(all, name: name, phone: phone, exceptId: except)?.id;

    expect(found('Somebody', '09876543210'), '1');
    expect(found('sharma', ''), '1');
    expect(found('ASHA', '9800000000'), '2', reason: 'Asha had no number');
    // Another Gopal: his number says so.
    expect(found('Gopal', '9811100002'), isNull);
    expect(found('Gopal', '9811100001', except: '3'), isNull);
    expect(found('Go', ''), isNull);
    // While the number is still being typed the name decides.
    expect(found('Sharma ji', '98765'), '1');
  });
}
