import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/bill_goods_service.dart';
import 'package:stock_management/services/database_service.dart';

import '../helpers/exact_firestore.dart';

/// What is really written on a bill when somebody else has changed it a moment
/// ago.
void main() {
  late ExactFirestore store;
  late DatabaseService db;

  CollectionReference<Map<String, dynamic>> bills() =>
      store.collection('companies').doc('shop').collection('invoices');

  setUp(() {
    store = ExactFirestore();
    db = DatabaseService.on(store, companyId: 'shop');
  });

  final sold = DateTime.now().subtract(const Duration(days: 3));

  Future<InvoiceModel> save({
    double total = 1000,
    DateTime? due,
    InvoiceStatus status = InvoiceStatus.sent,
  }) async {
    final bill = InvoiceModel(
      id: 'b1',
      invoiceNumber: 'INV-1',
      customerId: 'asha',
      customerName: 'Asha',
      status: status,
      grandTotal: total,
      amountDue: total,
      vehicleNumber: 'DL1',
      invoiceDate: sold,
      dueDate: due ?? sold,
      createdAt: sold,
      updatedAt: sold,
    );
    await bills().doc('b1').set(bill.toMap());
    return bill;
  }

  Future<InvoiceModel> stored() async =>
      InvoiceModel.fromMap((await bills().doc('b1').get()).data()!, 'b1');

  /// Why it was not cancelled, or null.
  Future<String?> cancel(String id) async {
    try {
      await db.billGoods.cancel(
        id,
        userId: 'u1',
        userName: 'Ravi',
        startPlace: 'Shop',
      );
      return null;
    } on BillGoodsException catch (e) {
      return e.message;
    }
  }

  PaymentRecord cash(String id, double amount) =>
      PaymentRecord(id: id, amount: amount, date: DateTime.now());

  test('saving the GST details keeps a payment taken meanwhile', () async {
    // The owner opens the form on the computer ...
    final opened = await save();
    // ... a helper takes 500 on the phone ...
    await db.recordPaymentOnInvoice('b1', cash('p1', 500));
    // ... and the owner saves what the portal gave back.
    await db.updateInvoiceCompliance(
      opened.copyWith(irn: 'IRN9', eWayBillNumber: 'EWB7', vehicleNumber: ''),
    );
    final bill = await stored();
    expect(bill.amountPaid, 500);
    expect(bill.payments.single.id, 'p1');
    expect(bill.outstanding, 500);
    expect((bill.irn, bill.eWayBillNumber), ('IRN9', 'EWB7'));
    // A vehicle typed by mistake can be taken off again.
    expect(bill.vehicleNumber, '');
  });

  test('a bill somebody has just paid is not cancelled', () async {
    await save();
    await db.recordPaymentOnInvoice('b1', cash('p1', 1000));
    expect(await cancel('b1'), contains('There is money on this bill'));
    final bill = await stored();
    expect(bill.status, InvoiceStatus.paid);
    expect(bill.amountPaid, 1000);
  });

  test('cancelling writes the state and nothing else, once', () async {
    await save();
    expect(await cancel('b1'), isNull);
    expect((await stored()).isCancelled, isTrue);
    expect((await stored()).vehicleNumber, 'DL1');
    final day = (await stored()).updatedAt;
    expect(await cancel('b1'), isNull);
    expect((await stored()).updatedAt, day);
    expect(await cancel('gone'), contains('not here any more'));
  });

  test('pressed twice, a payment counts once', () async {
    await save();
    await db.recordPaymentOnInvoice('b1', cash('same', 300));
    await db.recordPaymentOnInvoice('b1', cash('same', 300));
    expect((await stored()).amountPaid, 300);
    await db.recordPaymentOnInvoice('b1', cash('another', 300));
    expect((await stored()).amountPaid, 600);
  });

  test('the answer got lost, and the second press finds the first', () async {
    await save();
    store.losesAnswer = true;
    await expectLater(
      db.recordPaymentOnInvoice('b1', cash('same', 300)),
      throwsA(isA<FirebaseException>()),
    );
    await db.recordPaymentOnInvoice('b1', cash('same', 300));
    expect((await stored()).amountPaid, 300);
  });

  test('a payment arrives while the bill is being cancelled', () async {
    await save();
    store.meanwhile = () => bills().doc('b1').update({'amountPaid': 200.0});
    expect(await cancel('b1'), contains('There is money on this bill'));
    expect((await stored()).isCancelled, isFalse);
  });

  test('a part payment does not make a bill late', () async {
    await save();
    await db.recordPaymentOnInvoice('b1', cash('p1', 300));
    expect((await stored()).status, InvoiceStatus.partiallyPaid);
  });

  test('a part payment leaves a late bill late', () async {
    await save(due: sold.add(const Duration(days: 1)));
    await db.recordPaymentOnInvoice('b1', cash('p1', 300));
    expect((await stored()).status, InvoiceStatus.overdue);
  });

  test('only a bill with an agreed day is marked late', () async {
    await save();
    await db.markInvoiceOverdue('b1');
    expect((await stored()).status, InvoiceStatus.sent);

    await save(due: sold.add(const Duration(days: 1)));
    await db.markInvoiceOverdue('b1');
    expect((await stored()).status, InvoiceStatus.overdue);

    // The day itself still counts as in time.
    await save(due: DateTime.now());
    await db.markInvoiceOverdue('b1');
    expect((await stored()).status, InvoiceStatus.sent);
  });
}
