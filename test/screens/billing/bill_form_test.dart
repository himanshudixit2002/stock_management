import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/pos_cart.dart' show PosDiscount;
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/quotation_model.dart';
import 'package:stock_management/models/sales_order_model.dart';
import 'package:stock_management/screens/billing/bill_form.dart';
import 'package:stock_management/services/credit_control_service.dart';
import 'package:stock_management/utils/buyer_habits.dart';

/// All that can be done to a bill before it is saved, without a screen.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final day = DateTime(2026, 12, 25, 11);
  final goods = <String, ProductModel>{};
  final bills = <InvoiceModel>[];
  final asked = <(String, double)>[];
  late BillingSettings shop;
  CreditExposure? stands;

  ProductModel product(
    String id,
    double price, {
    Map<String, int> at = const {'Shop': 100},
    Map<String, int> kept = const {},
    int box = 1,
    String unit = 'pcs',
    double? gst,
  }) => goods[id] = ProductModel(
    id: id,
    name: id,
    categoryId: '',
    sellingPrice: price,
    costPrice: price / 2,
    quantity: at.values.fold(0, (a, b) => a + b),
    locationQuantities: at,
    heldLocationQuantities: kept,
    heldQuantity: kept.values.fold(0, (a, b) => a + b),
    unit: unit,
    baseUnit: unit,
    packUnit: 'box',
    unitsPerPack: box,
    taxRate: gst,
    createdAt: day,
    updatedAt: day,
  );

  CustomerModel customer(
    String id, {
    String gstin = '',
    String state = '',
    String address = '',
    int payDay = 0,
    int days = 0,
  }) => CustomerModel(
    id: id,
    name: id,
    phone: '98110 00001',
    gstin: gstin,
    state: state,
    address: address,
    payDay: payDay,
    paymentTermDays: days,
    createdAt: day,
    updatedAt: day,
  );

  InvoiceModel sold(
    String who,
    List<InvoiceItem> lines, {
    int ago = 3,
    double paid = 0,
    String way = 'cash',
  }) {
    final on = day.subtract(Duration(days: ago));
    final total = lines.fold(0.0, (sum, l) => sum + l.lineTotal);
    final bill = InvoiceModel(
      id: '$who-$ago',
      invoiceNumber: 'INV-$ago',
      customerId: who,
      customerName: who,
      status: InvoiceStatus.sent,
      items: lines,
      grandTotal: total,
      amountPaid: paid,
      payments: [
        if (paid > 0)
          PaymentRecord(id: 'p', amount: paid, date: on, method: way),
      ],
      invoiceDate: on,
      dueDate: on,
      createdAt: on,
      updatedAt: on,
    );
    bills.add(bill);
    return bill;
  }

  BillForm form({bool owner = true, InvoiceType kind = InvoiceType.sales}) {
    final form = BillForm(
      id: 'new',
      shop: () => shop,
      productById: (id) => goods[id],
      priceFor: (product, who, pieces) => who == 'trade'
          ? product.sellingPrice * (pieces >= 10 ? .8 : .9)
          : product.sellingPrice,
      startPlace: () => 'Shop',
      habitsOf: (id) => BuyerHabits.of(bills, id),
      creditFor: (customer, more) {
        asked.add((customer.id, more));
        return stands;
      },
      isAdmin: owner,
      askOwner: () => 'Ask Ramesh',
      kind: kind,
      today: day,
    );
    addTearDown(form.dispose);
    return form;
  }

  String money(double v) =>
      '₹${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';

  setUp(() {
    goods.clear();
    bills.clear();
    asked.clear();
    stands = null;
    shop = const BillingSettings(
      enableTax: false,
      businessState: '27',
      enableRoundOff: false,
    );
    product('tea', 100);
    product('oil', 150);
  });

  group('the price', () {
    test('is what it costs everybody, and theirs once they are known', () {
      final bill = form();
      final (line, grew) = bill.add(goods['tea']!, pieces: 4);
      expect((grew, line.unitPrice, bill.total), (false, 100, 400));
      bill.setCustomer(customer('trade'));
      expect(line.unitPrice, 90);
      line.pieces = 10;
      bill.manyChanged(line);
      expect((line.unitPrice, bill.total), (80, 800));
    });

    test('that was typed stays, whoever buys', () {
      final bill = form();
      final (line, _) = bill.add(goods['tea']!);
      line.price.text = '95';
      bill.changed();
      bill.setCustomer(customer('trade'));
      line.pieces = 10;
      bill.manyChanged(line);
      expect(line.unitPrice, 95);
      expect(line.offered, 80);
    });

    test('of the last time stands until the thing costs something else', () {
      sold('asha', [
        InvoiceItem(
          productId: 'tea',
          quantity: 5,
          unitPrice: 92,
          listPrice: 100,
        ),
        InvoiceItem(
          productId: 'oil',
          quantity: 1,
          unitPrice: 150,
          discountPercent: 10,
          listPrice: 150,
        ),
      ]);
      var bill = form()..setCustomer(customer('asha'));
      final (tea, _) = bill.add(goods['tea']!);
      final (oil, _) = bill.add(goods['oil']!);
      expect(tea.unitPrice, 92);
      expect((oil.unitPrice, oil.discount.text, oil.net), (150, '10', 135));
      // It says so on the new bill as well, for the time after this.
      expect(bill.written().items.first.listPrice, 100);

      product('tea', 110);
      bill = form()..setCustomer(customer('asha'));
      final (now, _) = bill.add(goods['tea']!);
      expect(now.unitPrice, 110);
      expect(now.last!.net, 92);
    });

    test('of the last time says nothing in another unit, or with GST counted '
        'the other way', () {
      sold('asha', [
        InvoiceItem(
          productId: 'tea',
          quantity: 5,
          unit: 'box',
          unitPrice: 92,
          listPrice: 100,
        ),
      ]);
      var bill = form()..setCustomer(customer('asha'));
      expect(bill.add(goods['tea']!).$1.last, isNull);
      bills.clear();
      sold('asha', [
        InvoiceItem(
          productId: 'tea',
          quantity: 5,
          unitPrice: 92,
          listPrice: 100,
        ),
      ]);
      shop = const BillingSettings(taxInclusive: true);
      bill = form()..setCustomer(customer('asha'));
      final (line, _) = bill.add(goods['tea']!);
      expect((line.last, line.unitPrice), (null, 100));
    });

    test('of a box is that of a box to the paisa', () {
      product('soap', 8, box: 12);
      final bill = form();
      final (line, _) = bill.add(goods['soap']!);
      expect((line.pieces, line.perBox, bill.total), (12, false, 96));
      line.pricePer(box: true);
      expect((line.price.text, bill.total), ('96', 96));
      line.price.text = '100';
      line.pieces = 24;
      bill.manyChanged(line);
      expect(bill.total, 200);
      line.pricePer(box: false);
      expect((line.price.text, bill.total), ('8.33', 200));
      line.price.text = '8.5';
      bill.changed();
      expect(bill.total, 204);
    });

    test('of what is weighed is asked for the kilo', () {
      product('dal', .12, box: 1000, unit: 'g');
      final bill = form();
      final (line, _) = bill.add(goods['dal']!, pieces: 2500);
      expect((line.packs.text, line.loose.text), ('2', '500'));
      expect((line.priceWords, line.price.text), ('a box', '120'));
      expect(bill.total, 300);
    });
  });

  group('putting goods on', () {
    test('a tap is a box, a scan is a piece, a second one is one more', () {
      product('soap', 8, box: 12);
      final bill = form();
      final (line, _) = bill.add(goods['soap']!);
      expect(line.pieces, 12);
      bill.add(goods['soap']!);
      expect(line.pieces, 24);
      bill.add(goods['soap']!, scanned: true);
      expect((line.pieces, line.packs.text, line.loose.text), (25, '2', '1'));
      expect(bill.lines, hasLength(1));
      final (tea, _) = bill.add(goods['tea']!, scanned: true);
      expect(tea.pieces, 1);
    });

    test('taken off, it can come back where it was', () {
      final bill = form();
      final (tea, _) = bill.add(goods['tea']!);
      bill.add(goods['oil']!);
      final undo = bill.remove(tea);
      expect(bill.lines, hasLength(1));
      undo();
      undo();
      expect(bill.lines.first, same(tea));
      expect(bill.lines, hasLength(2));
    });

    test('something that is in no list has its name and price', () {
      final bill = form()..addOther(name: ' Gift paper ', price: 15);
      final item = bill.written().items.single;
      expect(
        (item.productName, item.productId, item.location),
        ('Gift paper', '', ''),
      );
      expect(bill.goodsProblem, isNull);
    });

    test('says what is missing', () {
      final bill = form();
      expect(bill.goodsProblem, 'Put something on the bill first.');
      final (line, _) = bill.add(goods['tea']!);
      line.packs.text = '0';
      expect(bill.goodsProblem, startsWith('How many tea?'));
      line.packs.text = '1';
      line.price.text = '';
      expect(bill.goodsProblem, contains('comes to nothing'));
    });
  });

  group('too few', () {
    test('here, but enough at another place', () {
      product('tea', 100, at: {'Shop': 2, 'Godown': 40}, kept: {'Shop': 1});
      final bill = form();
      final (line, _) = bill.add(goods['tea']!, pieces: 5);
      final short = bill.shorts[line]!;
      expect(
        short.words((n) => '$n', severalPlaces: true),
        'Only 1 in Shop. 40 in Godown.',
      );
      expect(short.fixes, [ShortFix.otherPlace]);
      expect(
        short.button(ShortFix.otherPlace, (n) => '$n'),
        'Take from Godown',
      );
      bill.mend(line, short, ShortFix.otherPlace);
      expect(bill.shorts, isEmpty);
      expect(bill.written().items.single.location, 'Godown');
    });

    test('at each place, but enough at both', () {
      product('tea', 100, at: {'Shop': 3, 'Godown': 4});
      final bill = form()..setCustomer(customer('asha'));
      final (line, _) = bill.add(goods['tea']!, pieces: 5);
      line.price.text = '90';
      bill.changed();
      bill.mend(line, bill.shorts[line]!, ShortFix.allPlaces);
      final items = bill.written().items;
      expect(
        [for (final i in items) (i.quantity, i.location, i.unitPrice)],
        [(3, 'Shop', 90), (2, 'Godown', 90)],
      );
      expect(bill.shorts, isEmpty);
      expect(bill.total, 450);
    });

    test('anywhere: it can be made what is there', () {
      product('tea', 100, at: {'Shop': 3, 'Godown': 1});
      final bill = form();
      final (line, _) = bill.add(goods['tea']!, pieces: 9);
      final short = bill.shorts[line]!;
      expect(short.fixes, [ShortFix.whatIsThere]);
      bill.mend(line, short, ShortFix.whatIsThere);
      expect(bill.written().items.fold(0, (n, i) => n + i.quantity), 4);
      expect(bill.shorts, isEmpty);
    });

    test('two lines of one thing share what is there', () {
      product('tea', 100, at: {'Shop': 5});
      final bill = form();
      bill.add(goods['tea']!, pieces: 3);
      final more = BillLine.of(goods['tea']!)..pieces = 3;
      bill.lines.add(more);
      expect(bill.shorts.keys, [more]);
      expect(bill.shorts[more]!.here, 2);
    });

    test('a paper that moves nothing lacks nothing', () {
      final bill = form(kind: InvoiceType.deliveryChallan)
        ..add(goods['tea']!, pieces: 500);
      expect(bill.shorts, isEmpty);
      expect(bill.written().items.single.location, '');
    });
  });

  group('the most a helper may take off', () {
    setUp(
      () => shop = const BillingSettings(
        enableTax: false,
        posMaxDiscountPercent: 5,
      ),
    );

    test('holds for a lower price and for a discount', () {
      final bill = form(owner: false);
      final (line, _) = bill.add(goods['tea']!);
      line.price.text = '95';
      expect(bill.discountProblem, isNull);
      bill.setDiscount(const PosDiscount.percent(1));
      expect(
        bill.discountProblem,
        'You can give up to 5% off. Ask Ramesh for more.',
      );
      expect(bill.problem(money), bill.discountProblem);
      expect(form()..add(goods['tea']!), isNotNull);
    });

    test('counts from the price this customer always has', () {
      sold('asha', [
        InvoiceItem(
          productId: 'tea',
          quantity: 5,
          unitPrice: 80,
          listPrice: 100,
        ),
      ]);
      final bill = form(owner: false)..setCustomer(customer('asha'));
      final (line, _) = bill.add(goods['tea']!);
      expect((line.unitPrice, bill.discountProblem), (80, null));
      line.price.text = '70';
      expect(bill.discountProblem, isNotNull);
    });

    test('and never asks the owner', () {
      final bill = form();
      final (line, _) = bill.add(goods['tea']!);
      line.price.text = '10';
      expect(bill.discountProblem, isNull);
    });
  });

  group('is it paid?', () {
    test('somebody who came in pays now', () {
      final bill = form()..add(goods['tea']!);
      expect(
        (bill.paid, bill.way, bill.taken),
        (BillPaid.full, BillWay.cash, 100),
      );
      expect(bill.problem(money), isNull);
      expect(bill.saveWords(money), 'Save, ₹100 in cash');
      final done = bill.finished(userId: 'u', userName: 'U', at: day);
      expect(
        (done.status, done.amountPaid, done.amountDue),
        (InvoiceStatus.paid, 100, 0),
      );
      expect(done.payments.single.id, 'pay-new-0');
    });

    test('a customer pays as the last time, and a new one is asked', () {
      final bill = form()
        ..add(goods['tea']!)
        ..setCustomer(customer('asha'));
      expect(bill.paid, isNull);
      expect(bill.problem(money), 'Is it paid? Choose one.');

      sold(
        'asha',
        [InvoiceItem(productId: 'tea', quantity: 1, unitPrice: 100)],
        paid: 100,
        way: 'upi',
      );
      bill
        ..setCustomer(null)
        ..setCustomer(customer('asha'));
      expect((bill.paid, bill.way), (BillPaid.full, BillWay.upi));
      expect(bill.saveWords(money), 'Save, ₹100 by UPI');

      sold('mehta', [
        InvoiceItem(productId: 'tea', quantity: 1, unitPrice: 100),
      ]);
      bill.setCustomer(customer('mehta'));
      expect(bill.paid, BillPaid.later);
      expect(bill.saveWords(money), 'Save, mehta owes ₹100');
      final done = bill.finished(userId: 'u', userName: 'U', at: day);
      expect((done.status, done.amountDue), (InvoiceStatus.sent, 100));
    });

    test('a part, in cash and UPI', () {
      final bill = form()
        ..add(goods['tea']!, pieces: 5)
        ..setCustomer(customer('asha'))
        ..setPaid(BillPaid.part);
      expect(bill.problem(money), startsWith('How much did they pay?'));
      bill.partAmount.text = '600';
      expect(bill.problem(money), contains('more than the bill. Write ₹500'));
      bill.partAmount.text = '300';
      expect(bill.saveWords(money), 'Save, ₹300 paid, ₹200 left');
      bill.setWay(BillWay.both);
      expect(bill.problem(money), contains('How much of it was cash?'));
      bill.cashPart.text = '300';
      expect(bill.problem(money), contains('How much of it was cash?'));
      bill.cashPart.text = '100.50';
      expect(bill.problem(money), isNull);
      bill
        ..reference.text = '4471'
        ..setCollectedBy(' Ramu ');
      final done = bill.finished(userId: 'u', userName: 'U', at: day);
      expect(
        [
          for (final p in done.payments)
            (p.method, p.amount, p.referenceNumber),
        ],
        [('cash', 100.5, ''), ('upi', 199.5, '4471')],
      );
      expect(
        (done.amountPaid, done.amountDue, done.status),
        (300, 200, InvoiceStatus.partiallyPaid),
      );
      expect(done.collectedBy, 'Ramu');
    });

    test('nobody can owe without a name', () {
      final bill = form()
        ..add(goods['tea']!)
        ..setPaid(BillPaid.later);
      expect(bill.problem(money), '₹100 is still to pay. Choose who owes it.');
    });

    test('money the shop holds for them goes first', () {
      stands = null;
      final bill = form()
        ..add(goods['tea']!, pieces: 5)
        ..setCustomer(customer('asha'))
        ..held = 200
        ..setPaid(BillPaid.full);
      expect((bill.usedHeld, bill.toPay, bill.taken), (200, 300, 300));
      final done = bill.finished(userId: 'u', userName: 'U', at: day);
      expect((done.amountPaid, done.outstanding), (300, 200));

      bill.setPaid(BillPaid.later);
      expect(bill.credit, isNull);
      // 200 of it was theirs, and was taken off what they owed.
      expect(asked.last, ('asha', 500));

      bill
        ..held = 800
        ..changed();
      expect((bill.usedHeld, bill.toPay, bill.due), (500, 0, 0));
      expect(bill.problem(money), isNull);
      expect(bill.saveWords(money), 'Save, paid with their money');
      bill.setUsesHeld(false);
      expect(bill.toPay, 500);
    });

    test('over the limit it says so before it is saved', () {
      stands = const CreditExposure(
        customerId: 'asha',
        customerName: 'Asha',
        creditLimit: 500,
        outstanding: 700,
        overdueAmount: 0,
        oldestOverdueDays: 0,
        openInvoices: 1,
        onHold: false,
        verdict: CreditVerdict.blocked,
        reason: 'This is ₹200 over the limit.',
      );
      final bill = form()
        ..add(goods['tea']!)
        ..setCustomer(customer('asha'))
        ..setPaid(BillPaid.later);
      expect(bill.problem(money), startsWith('Asha: This is ₹200 over'));
      bill.setPaid(BillPaid.full);
      expect(bill.problem(money), isNull);
    });
  });

  group('a bill of 50,000 or more', () {
    BillForm big() => form()..add(goods['tea']!, pieces: 500);

    test('has to say who buys, in a shop with GST', () {
      expect(big().asksBuyer, isFalse);
      shop = const BillingSettings(businessState: '27');
      final bill = big();
      expect((bill.asksBuyer, bill.lacksBuyer), (true, true));
      expect(bill.problem(money), contains('₹50000 or more needs their name'));
      bill
        ..buyerName.text = 'Mohan Lal'
        ..buyerAddress.text = '4 Station Road, Nashik'
        ..buyerState = '29'
        ..changed();
      expect(bill.lacksBuyer, isFalse);
      final paper = bill.written();
      expect(
        (paper.customerName, paper.customerAddress, paper.placeOfSupply),
        ('Mohan Lal', '4 Station Road, Nashik', '29'),
      );
      expect(paper.isInterState, isTrue);
    });

    test('asks only for what the customer has not told yet', () {
      shop = const BillingSettings(businessState: '27');
      final bill = big()
        ..setCustomer(customer('asha', state: '27', address: 'Main Road'))
        ..setPaid(BillPaid.full);
      expect((bill.asksBuyer, bill.lacksBuyer), (true, false));
      bill.setCustomer(customer('mehta', gstin: '27AAPFU0939F1ZV'));
      expect(bill.asksBuyer, isFalse);
    });
  });

  group('the day to pay', () {
    test('is theirs, or the one of the shop, or the one somebody chose', () {
      shop = const BillingSettings(defaultPaymentTermDays: 7);
      final bill = form();
      expect(bill.dueDay.day, 1);
      bill.setCustomer(customer('asha', payDay: 5));
      expect((bill.dueDay.month, bill.dueDay.day), (1, 5));
      bill.setCustomer(customer('mehta', days: 15));
      expect((bill.dueDay.month, bill.dueDay.day), (1, 9));
      bill.setDate(DateTime(2026, 12, 20));
      expect((bill.dueDay.month, bill.dueDay.day), (1, 4));
      bill.setDueDay(DateTime(2026, 12, 23));
      expect(bill.hasDueDay, isTrue);
      bill.setDate(DateTime(2026, 12, 21));
      expect(bill.dueDay.day, 24);
    });

    test('without any none is agreed', () {
      shop = const BillingSettings();
      final bill = form();
      expect(bill.hasDueDay, isFalse);
      expect(bill.written().dueDate, bill.written().invoiceDate);
    });
  });

  group('filled in from what is there', () {
    test('put down and taken up again it is the same bill', () {
      shop = const BillingSettings(businessState: '27', enableRoundOff: true);
      product('soap', 8, box: 12, gst: 18, at: {'Shop': 50, 'Godown': 50});
      final asha = customer('asha', payDay: 5);
      final bill = form()..setCustomer(asha);
      final (soap, _) = bill.add(goods['soap']!, pieces: 26);
      soap.price.text = '7.75';
      soap.discount.text = '2.5';
      bill
        ..setLinePlace(soap, 'Godown')
        ..add(goods['tea']!)
        ..setDiscount(const PosDiscount.amount(10))
        ..notes.text = 'Ring twice'
        ..vehicle.text = 'mh 12 ab 1234'
        ..setDueDay(DateTime(2027, 1, 20));
      final before = bill.written(at: day);
      final down = bill.unfinished(userId: 'u1', userName: 'Ravi', at: day);
      expect((down.isDraft, down.outstanding, down.amountDue), (true, 0, 0));

      final stored = InvoiceModel.fromMap(down.toMap(), 'new');
      final again = form(owner: false)..fillDraft(stored, customer: asha);
      expect(again.id, 'new');
      final after = again.written(at: day);
      expect(after.grandTotal, before.grandTotal);
      expect(after.toMap(), before.toMap());
      expect(again.lines.first.place, 'Godown');
      final twice = again.unfinished(userId: 'u2', userName: 'Asha');
      expect((twice.createdBy, twice.createdAt), ('u1', day));
    });

    test('an order: only what is on no bill, at its price', () {
      final order = SalesOrderModel(
        id: 'o1',
        customerId: 'asha',
        customerName: 'Asha',
        status: SOStatus.confirmed,
        items: [
          SOItem(
            productId: 'tea',
            productName: 'tea',
            quantity: 10,
            dispatchedQuantity: 4,
            billedQuantity: 1,
            unitPrice: 88,
          ),
        ],
        createdAt: day,
        updatedAt: day,
      );
      product('tea', 100, at: {'Shop': 2});
      final bill = form(owner: false)..fillOrder(order);
      expect(bill.lines.single.pieces, 9);
      expect((bill.total, bill.paid), (792, BillPaid.later));
      expect(bill.partyName, 'Asha');
      // 3 left with it, the rest is kept for it somewhere: the database knows.
      expect(bill.shorts, isEmpty);
      expect(bill.written().linkedSalesOrderId, 'o1');
      bill.setCustomer(customer('trade'));
      expect(bill.lines.single.unitPrice, 88);
    });

    test('a quotation: what was promised, whoever stands here', () {
      shop = const BillingSettings(
        enableTax: false,
        posMaxDiscountPercent: 5,
        taxInclusive: true,
      );
      final bill = form(owner: false)
        ..fillQuotation(
          QuotationModel(
            id: 'q1',
            customerId: 'asha',
            customerName: 'Asha',
            lines: const [
              QuotationLine(
                productId: 'tea',
                productName: 'tea',
                quantity: 2,
                unitPrice: 90,
                discountPercent: 10,
              ),
            ],
            createdAt: day,
            updatedAt: day,
          ),
        );
      expect((bill.total, bill.discountProblem), (162, null));
      expect(bill.written().quotationId, 'q1');
      bill.lines.single.price.text = '60';
      expect(bill.discountProblem, isNotNull);
    });

    test('the same again: as many, at the price of today', () {
      final old = sold('asha', [
        InvoiceItem(productId: 'tea', quantity: 6, unitPrice: 70),
        InvoiceItem(productId: 'gone', quantity: 1, unitPrice: 5),
        InvoiceItem(
          productId: '',
          productName: 'Bag',
          quantity: 2,
          unitPrice: 5,
        ),
      ]);
      final bill = form()..setCustomer(customer('asha'));
      expect(bill.hasAllOf(old), isFalse);
      bill
        ..add(goods['oil']!)
        ..addAllOf(old);
      List<Object> now() => [
        for (final l in bill.lines) (l.name, l.pieces, l.unitPrice),
      ];
      expect(now(), [('oil', 1, 150), ('Bag', 2, 5), ('tea', 6, 100)]);
      expect(bill.hasAllOf(old), isTrue);
      bill.addAllOf(old);
      expect(now(), hasLength(3), reason: 'pressed twice');
    });

    test('a delivery slip keeps its prices and names itself', () {
      final paper = sold('asha', [
        InvoiceItem(productId: 'tea', quantity: 6, unitPrice: 70),
      ]).copyWith(id: 'dc1', invoiceType: InvoiceType.deliveryChallan);
      final bill = form(owner: false)
        ..fillFromPaper(paper, customer: customer('asha'));
      expect((bill.kind, bill.total), (InvoiceType.sales, 420));
      expect(bill.written().fromPaperId, 'dc1');
    });
  });
}
