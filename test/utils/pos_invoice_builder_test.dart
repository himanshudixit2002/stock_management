import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/pos_cart.dart';
import 'package:stock_management/utils/pos_invoice_builder.dart';

void main() {
  const settings = BillingSettings(
    defaultTaxRate: 18,
    defaultPaymentTermDays: 15,
  );
  final now = DateTime(2026, 6, 1, 12);

  PosLine line({
    String id = 'l1',
    String productId = 'p1',
    int quantity = 1,
    double price = 100,
    double? taxRate,
    PosDiscount discount = PosDiscount.none,
    String location = 'Main',
  }) => PosLine(
    id: id,
    productId: productId,
    name: 'Tea',
    quantity: quantity,
    unitPrice: price,
    listPrice: price,
    taxRate: taxRate,
    discount: discount,
    location: location,
    costPrice: 60,
  );

  PosCart cart(
    List<PosLine> lines, {
    PosDiscount discount = PosDiscount.none,
  }) => PosCart(id: 'b1', createdAt: now, lines: lines, discount: discount);

  InvoiceModel build(
    PosCart cart, {
    BillingSettings bs = settings,
    List<PosTender> tenders = const [],
    CustomerModel? customer,
  }) => buildCounterInvoice(
    cart: cart,
    settings: bs,
    now: now,
    userId: 'u1',
    userName: 'Cashier',
    tenders: tenders,
    customer: customer,
  );

  CustomerModel customer({int terms = 0}) => CustomerModel(
    id: 'c1',
    name: 'Rahul Stores',
    phone: '9999999999',
    paymentTermDays: terms,
    createdAt: now,
    updatedAt: now,
  );

  test('a fully paid bill is paid, by the method used', () {
    final invoice = build(
      cart([line(quantity: 2, price: 50)]),
      tenders: const [PosTender(method: 'upi', amount: 118, reference: 'T1')],
    );
    expect(invoice.id, 'b1');
    expect(invoice.invoiceNumber, isEmpty);
    expect(invoice.status, InvoiceStatus.paid);
    expect(invoice.grandTotal, 118);
    expect(invoice.amountDue, 0);
    expect(invoice.payments.single.method, 'upi');
    expect(invoice.payments.single.referenceNumber, 'T1');
    expect(invoice.items.single.location, 'Main');
    expect(invoice.items.single.unitCostAtSale, 60);
  });

  test('a split payment keeps each part, and only the bill counts', () {
    final invoice = build(
      cart([line()]),
      tenders: const [
        PosTender(method: 'upi', amount: 50),
        PosTender(method: 'cash', amount: 68, received: 100),
      ],
    );
    expect(invoice.status, InvoiceStatus.paid);
    expect(invoice.amountPaid, 118);
    final cash = invoice.payments.last;
    expect(cash.amount, 68);
    expect(cash.tendered, 100);
    expect(cash.change, 32);
    final stored = PaymentRecord.fromMap(cash.toMap());
    expect(stored.change, 32);
  });

  test('part paid leaves the rest due on the customer\'s own terms', () {
    final invoice = build(
      cart([line()]).withCustomer(customer(terms: 7)),
      customer: customer(terms: 7),
      tenders: const [PosTender(method: 'cash', amount: 18)],
    );
    expect(invoice.status, InvoiceStatus.partiallyPaid);
    expect(invoice.amountDue, 100);
    expect(invoice.outstanding, 100);
    expect(invoice.customerId, 'c1');
    expect(invoice.dueDate, now.add(const Duration(days: 7)));
  });

  test('nothing paid is a credit sale on the workspace terms', () {
    final invoice = build(
      cart([line()]).withCustomer(customer()),
      customer: customer(),
    );
    expect(invoice.status, InvoiceStatus.sent);
    expect(invoice.payments, isEmpty);
    expect(invoice.dueDate, now.add(const Duration(days: 15)));
  });

  test('each product is taxed at its own rate, others at the default', () {
    final invoice = build(
      cart([
        line(id: 'a', taxRate: 5),
        line(id: 'b', taxRate: 0),
        line(id: 'c'),
      ]),
    );
    expect(invoice.items.map((i) => i.taxRate), [5, 0, 18]);
    expect(invoice.totalTax, 23);
    expect(invoice.grandTotal, 323);
    expect(invoice.cgstTotal + invoice.sgstTotal, 23);
  });

  test('item and bill discounts, mixed rates and rounding still agree', () {
    final invoice = build(
      cart([
        line(
          id: 'a',
          quantity: 3,
          price: 33.33,
          taxRate: 5,
          discount: const PosDiscount.amount(10),
        ),
        line(id: 'b', price: 199, discount: const PosDiscount.percent(10)),
      ], discount: const PosDiscount.amount(25)),
      bs: settings.copyWith(enableRoundOff: true),
    );
    // 99.99 - 10 = 89.99, 199 - 19.9 = 179.1, less 25 off the bill.
    expect(invoice.invoiceDiscount, 25);
    expect(invoice.totalDiscount, closeTo(54.9, 0.011));
    final scale = (269.09 - 25) / 269.09;
    expect(
      invoice.totalTax,
      closeTo((89.99 * 0.05 + 179.1 * 0.18) * scale, 0.011),
    );
    expect(invoice.grandTotal, invoice.grandTotal.roundToDouble());
    expect(
      invoice.subtotal -
          invoice.totalDiscount +
          invoice.totalTax +
          invoice.roundOff,
      closeTo(invoice.grandTotal, 0.011),
    );
  });

  test('prices that include tax are not taxed again', () {
    final invoice = build(
      cart([line(price: 118)]),
      bs: settings.copyWith(taxInclusive: true),
    );
    expect(invoice.grandTotal, 118);
    expect(invoice.totalTax, 18);
    expect(InvoiceModel.fromMap(invoice.toMap(), 'x').taxInclusive, isTrue);
  });

  test('switching tax or discounts off removes them from the bill', () {
    final invoice = build(
      cart([
        line(discount: const PosDiscount.percent(10)),
      ], discount: const PosDiscount.amount(5)),
      bs: settings.copyWith(enableTax: false, enableDiscounts: false),
    );
    expect(invoice.grandTotal, 100);
    expect(invoice.items.single.discountPercent, 0);
    expect(invoice.items.single.taxRate, 0);
    expect(invoice.discountAmount, 0);
  });

  test('an item outside the product list has no known cost', () {
    final invoice = build(cart([line(productId: '')]));
    expect(invoice.items.single.unitCostAtSale, isNull);
  });

  test('a discount never takes a line below nothing', () {
    final invoice = build(
      cart([line(discount: const PosDiscount.amount(500))]),
    );
    expect(invoice.grandTotal, 0);
  });

  test('quick cash offers the notes a customer would hand over', () {
    expect(quickCashAmounts(398.67), [400, 500, 1000, 2000]);
    expect(quickCashAmounts(500), [600, 1000, 2000]);
    expect(quickCashAmounts(1230), [1250, 1300, 1400, 1500]);
    expect(quickCashAmounts(0), isEmpty);
  });
}
