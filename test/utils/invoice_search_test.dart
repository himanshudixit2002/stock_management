import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/utils/invoice_search.dart';

void main() {
  test('finds the bill number in the reason of a stock change', () {
    for (final (reason, number) in [
      ('INV #INV-0001', 'INV-0001'),
      ('Cancelled INV #INV-0001', 'INV-0001'),
      ('INV #INV-0001: kept-aside stock used', 'INV-0001'),
      ('Count corrected at sale, INV #SK/26-27/0042', 'SK/26-27/0042'),
      ('inv # 17.', '17'),
      // Letters with a space in them, which older settings allowed.
      ('INV #SK 26-0001', 'SK 26-0001'),
      ('Cancelled INV #MY SHOP 26-0001', 'MY SHOP 26-0001'),
      ('INV #SK 26-0001: kept-aside stock used', 'SK 26-0001'),
      ('INV #INV-0001 broken box', 'INV-0001'),
      ('Gift', null),
      ('', null),
    ]) {
      expect(invoiceNumberFromStockReason(reason), number, reason: reason);
    }
  });

  group('a bill is found', () {
    final day = DateTime(2026, 12, 25);
    InvoiceModel bill(
      String number,
      String name, {
      String phone = '',
      double total = 100,
      double paid = 0,
    }) => InvoiceModel(
      id: 'id-$number',
      invoiceNumber: number,
      customerId: 'c',
      customerName: name,
      customerPhone: phone,
      status: InvoiceStatus.sent,
      grandTotal: total,
      amountPaid: paid,
      invoiceDate: day,
      dueDate: day,
      createdAt: day,
      updatedAt: day,
    );
    final canteen = bill(
      'INV-0056',
      'Om Sai Canteen',
      phone: '+91 98111-00004',
      total: 7628,
      paid: 2000,
    );

    test('by any words of the name', () {
      for (final typed in [
        'om sai',
        'Om  Sai Canteen',
        'canteen om',
        'sai',
        'OM SAI CAN',
      ]) {
        expect(invoiceMatchesSearch(canteen, typed), isTrue, reason: typed);
      }
      final hindi = bill('INV-0057', 'मेहता और बेटे');
      expect(invoiceMatchesSearch(hindi, 'मेहता बेटे'), isTrue);
      expect(invoiceMatchesSearch(canteen, 'om patel'), isFalse);
    });

    test('by its number, however it is written', () {
      for (final typed in [
        'INV-0056',
        'inv 56',
        '#0056',
        '0056',
        '56',
        'inv56',
      ]) {
        expect(invoiceMatchesSearch(canteen, typed), isTrue, reason: typed);
      }
      expect(invoiceMatchesSearch(canteen, 'inv 5'), isFalse);
      expect(invoiceMatchesSearch(canteen, 'cn 56'), isFalse);
      expect(isJustThatInvoice(canteen, '56'), isTrue);
      expect(isJustThatInvoice(canteen, '6'), isFalse);
    });

    test('by the phone number', () {
      for (final typed in [
        '98111 00004',
        '9811100004',
        '+91 98111',
        '09811100004',
        '0004',
      ]) {
        expect(invoiceMatchesSearch(canteen, typed), isTrue, reason: typed);
      }
      expect(invoiceMatchesSearch(canteen, '9822200004'), isFalse);
    });

    test('by what it came to, what was paid and what is left', () {
      for (final typed in [
        '7628',
        '7,628',
        '₹7,628',
        'Rs 7628/-',
        '7628.00',
        '5628',
        '2000',
      ]) {
        expect(invoiceMatchesSearch(canteen, typed), isTrue, reason: typed);
        expect(isJustThatInvoice(canteen, typed), isTrue, reason: typed);
      }
      expect(invoiceMatchesSearch(canteen, '9999'), isFalse);
      // While it is typed.
      expect(invoiceMatchesSearch(canteen, '76'), isTrue);
      expect(isJustThatInvoice(canteen, '76'), isFalse);
    });

    test('and nothing typed finds nothing', () {
      expect(invoiceMatchesSearch(canteen, '  '), isFalse);
    });
  });
}
