import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/recurring_invoice_model.dart';
import 'package:stock_management/providers/recurring_invoice_provider.dart';

import '../helpers/book_shop.dart';

final _day = DateTime(2026, 12, 1);

CustomerModel _customer({String gstin = '', String state = ''}) =>
    CustomerModel(
      id: 'hotel',
      name: 'Hotel Sai',
      phone: '9811100001',
      gstin: gstin,
      state: state,
      createdAt: _day,
      updatedAt: _day,
    );

ProductModel _product(String id, {double? rate}) => ProductModel(
  id: id,
  name: id,
  categoryId: 'c',
  quantity: 0,
  taxRate: rate,
  hsnCode: '2201',
  createdAt: _day,
  updatedAt: _day,
);

/// A schedule as the app wrote it: it never asked for a GST rate, so all goods
/// have the usual one.
RecurringInvoiceModel _schedule({
  double price = 118,
  int quantity = 1,
  InvoiceStatus made = InvoiceStatus.sent,
  int most = 0,
}) => RecurringInvoiceModel(
  id: 's1',
  title: 'Water every week',
  customerId: 'hotel',
  customerName: 'Hotel Sai, old name',
  items: [
    InvoiceItem(
      productId: 'can',
      productName: 'Water can',
      quantity: quantity,
      unitPrice: price,
      taxRate: 18,
    ),
  ],
  issueStatus: made,
  cadence: RecurrenceCadence.weekly,
  maxOccurrences: most,
  startDate: _day,
  nextRunAt: _day,
  createdAt: _day,
  updatedAt: _day,
);

void main() {
  InvoiceModel billOf(
    BillingSettings settings, {
    CustomerModel? customer,
    double? ownRate,
    double price = 118,
  }) => RecurringInvoiceProvider.buildInvoice(
    _schedule(price: price),
    _day,
    shop: ScheduleShop(
      settings: settings,
      customer: (_) => customer,
      product: (id) => _product(id, rate: ownRate),
    ),
  );

  const inside = BillingSettings(taxInclusive: true, defaultTaxRate: 18);

  group('a bill of a schedule adds up like any other', () {
    test('a price with GST in it stays that price', () {
      final bill = billOf(inside);
      expect(bill.grandTotal, 118);
      expect(bill.totalTax, 18);
      expect(bill.taxInclusive, isTrue);
      expect((bill.cgstTotal, bill.sgstTotal, bill.igstTotal), (9, 9, 0));
    });

    test('a price without it gets it on top', () {
      expect(
        billOf(const BillingSettings(defaultTaxRate: 18)).grandTotal,
        139.24,
      );
    });

    test('a customer in another state gets IGST, and a registered one is', () {
      final bill = billOf(
        inside.copyWith(businessState: '07'),
        customer: _customer(gstin: '06AAACB1234C1Z5'),
      );
      expect(bill.customerGstin, '06AAACB1234C1Z5');
      expect(bill.placeOfSupply, '06');
      expect((bill.cgstTotal, bill.igstTotal), (0, 18));
      // And the name they have now.
      expect(bill.customerName, 'Hotel Sai');
    });

    test('goods with a rate of their own keep it', () {
      final bill = billOf(inside, ownRate: 5, price: 105);
      expect(bill.totalTax, 5);
      expect(bill.items.single.taxRate, 5);
      expect(bill.items.single.hsnCode, '2201');
    });

    test(
      'rounds when the shop rounds, and charges no GST when it has none',
      () {
        expect(
          billOf(inside.copyWith(enableRoundOff: true), price: 99.6).grandTotal,
          100,
        );
        final none = billOf(
          const BillingSettings(enableTax: false, defaultTaxRate: 18),
        );
        expect((none.grandTotal, none.totalTax), (118, 0));
      },
    );
  });

  group('making it', () {
    late BookShop shop;
    setUp(() async {
      shop = BookShop();
      await shop.product('can', name: 'Water can', at: {'Shop': 30}, cost: 40);
    });

    Future<RecurringInvoiceModel> saved() async =>
        RecurringInvoiceModel.fromMap(
          await shop.one('recurringInvoices', 's1'),
          's1',
        );

    /// Presses "Make" with the schedule as this phone knows it.
    Future<RecurringRunResult> make(RecurringInvoiceModel known) async {
      final phone = _Phone(shop, [known]);
      return phone.generateAllDue(
        shop: const ScheduleShop(settings: inside, place: 'Shop'),
        userId: 'u1',
        userName: 'Ravi',
      );
    }

    Future<RecurringInvoiceModel> start(RecurringInvoiceModel schedule) async {
      await shop.col('recurringInvoices').doc('s1').set(schedule.toMap());
      return saved();
    }

    test('takes the goods out, and moves the schedule on', () async {
      final made = await make(await start(_schedule(quantity: 20)));
      expect(made.generated, hasLength(1));
      expect(made.short, isEmpty);
      final bill = await shop.bill(made.generated.single);
      expect(bill.invoiceNumber, 'INV-0001');
      expect(bill.stockDeducted, isTrue);
      expect(await shop.shelf('can'), {'Shop': 10});
      final next = await saved();
      expect(next.nextRunAt, _day.add(const Duration(days: 7)));
      expect(next.generatedInvoiceIds, [bill.id]);
    });

    test(
      'says what the shop had too few of, and bills it all the same',
      () async {
        final made = await make(await start(_schedule(quantity: 45)));
        expect(made.short, {'Water can'});
        expect(await shop.shelf('can'), isEmpty);
        expect((await shop.bill(made.generated.single)).grandTotal, 45 * 118);
      },
    );

    test(
      'one that is looked over first moves nothing and has no number',
      () async {
        final made = await make(
          await start(_schedule(made: InvoiceStatus.draft, quantity: 5)),
        );
        final bill = await shop.bill(made.generated.single);
        expect(bill.isDraft, isTrue);
        expect(bill.invoiceNumber, '');
        expect(await shop.shelf('can'), {'Shop': 30});
        expect(await shop.all('billingSequences'), isEmpty);
        expect((await saved()).generatedCount, 1);

        // Finished, it gets both.
        expect(
          await shop.save(
            bill.copyWith(status: InvoiceStatus.sent),
            isNew: false,
          ),
          bill.id,
        );
        expect((await shop.bill(bill.id)).invoiceNumber, 'INV-0001');
        expect(await shop.shelf('can'), {'Shop': 25});
        expect((await shop.company.get()).data()!['counts'], {'invoices': 1});
      },
    );

    test('two phones make one bill and use one number', () async {
      final known = await start(_schedule(quantity: 5));
      expect((await make(known)).count, 1);
      final late = await make(known);
      expect((late.count, late.skipped), (0, 1));
      expect(await shop.shelf('can'), {'Shop': 25});
      final numbers = (await shop.all('billingSequences')).single;
      expect(numbers['nextInvoiceNumber'], 2);
    });

    test('ends after its last one', () async {
      await make(await start(_schedule(most: 1)));
      expect((await saved()).status, RecurringInvoiceStatus.ended);
    });
  });
}

/// A phone that knows [due] schedules.
class _Phone extends RecurringInvoiceProvider {
  _Phone(BookShop shop, this._due) : super(databaseService: shop.data);
  final List<RecurringInvoiceModel> _due;
  @override
  List<RecurringInvoiceModel> get due => _due;
}
