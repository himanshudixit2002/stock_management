import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/delivery.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/supplier_goods.dart';

/// What the page of a supplier knows about prices, and about what came before.
void main() {
  final now = DateTime(2026, 12, 25, 18);
  DateTime ago(int days) => DateTime(2026, 12, 25 - days, 11);

  VendorModel supplier(String id, {bool active = true}) => VendorModel(
    id: id,
    name: '$id ji',
    isActive: active,
    createdAt: ago(300),
    updatedAt: ago(300),
  );
  final suppliers = {
    for (final one in [
      supplier('gupta'),
      supplier('verma'),
      supplier('sharma'),
      supplier('gone', active: false),
    ])
      one.id: one,
  };

  ProductModel product(
    String id, {
    String from = '',
    Map<String, double> prices = const {},
    Map<String, int> days = const {},
  }) => ProductModel(
    id: id,
    name: id,
    categoryId: '',
    quantity: 5,
    preferredVendorId: from,
    vendorPrices: prices,
    vendorPriceDays: {
      for (final MapEntry(:key, :value) in days.entries) key: ago(value),
    },
    createdAt: ago(300),
    updatedAt: now,
  );

  InvoiceModel bill(
    int daysAgo,
    Map<String, double> goods, {
    String from = 'gupta',
    InvoiceStatus status = InvoiceStatus.sent,
    double gst = 0,
  }) => InvoiceModel(
    id: '$from$daysAgo',
    invoiceType: InvoiceType.purchase,
    invoiceNumber: 'P$daysAgo',
    customerId: '',
    vendorId: from,
    status: status,
    items: [
      for (final MapEntry(:key, :value) in goods.entries)
        InvoiceItem(
          productId: key,
          productName: key,
          quantity: 10,
          unitPrice: value,
          taxRate: gst,
        ),
    ],
    taxEnabled: gst > 0,
    totalTax: gst > 0 ? 1 : 0,
    invoiceDate: ago(daysAgo),
    dueDate: ago(daysAgo),
    createdAt: ago(daysAgo),
    updatedAt: ago(daysAgo),
  );

  PurchaseOrderModel list(
    String id, {
    POStatus status = POStatus.received,
    int daysAgo = 3,
    required List<POItem> items,
    String from = 'gupta',
  }) => PurchaseOrderModel(
    id: id,
    vendorId: from,
    status: status,
    items: items,
    expectedDate: ago(daysAgo),
    receivedDate: status == POStatus.received ? ago(daysAgo) : null,
    createdAt: ago(daysAgo + 2),
    updatedAt: ago(daysAgo),
  );

  List<BoughtHere> bought(
    List<ProductModel> products, {
    List<InvoiceModel> bills = const [],
    List<PurchaseOrderModel> orders = const [],
    bool gst = false,
  }) => boughtFrom(
    'gupta',
    products: products,
    paid: pricesPaid('gupta', bills: bills, orders: orders, costsHaveGst: gst),
    suppliers: suppliers,
    now: now,
  );

  group('what is bought here', () {
    test('is what they brought, or are chosen for, and nothing else', () {
      final goods = bought(
        [
          product('oil', prices: {'gupta': 149}, days: {'gupta': 3}),
          product('salt', from: 'gupta'),
          product('tea', from: 'verma'),
          product('soap'),
        ],
        orders: [
          list(
            'a',
            daysAgo: 9,
            items: [
              POItem(
                productId: 'soap',
                quantity: 5,
                receivedQuantity: 5,
                unitPrice: 30,
              ),
            ],
          ),
        ],
      );
      // The last one that came is in front.
      expect(
        [for (final one in goods) one.product.id],
        ['oil', 'soap', 'salt'],
      );
      expect(goods[1].price, 30);
      expect(goods[1].day, ago(9));
      expect(goods[2].price, isNull);
    });

    test('has the price before, and passes by the same one twice', () {
      final [oil] = bought(
        [
          product('oil', prices: {'gupta': 149}, days: {'gupta': 3}),
        ],
        bills: [
          bill(3, {'oil': 149}),
          bill(10, {'oil': 149}),
          bill(20, {'oil': 142}),
          bill(30, {'oil': 138}),
          bill(5, {'oil': 100}, from: 'verma'),
          bill(6, {'oil': 90}, status: InvoiceStatus.cancelled),
        ],
      );
      expect((oil.price, oil.before), (149, 142));
      expect(oil.day, ago(3));
      expect(oil.moved, 7);
    });

    test('has the price before also without any bill', () {
      BoughtHere oil(double before) => bought([
        product(
          'oil',
          prices: {'gupta': 149},
          days: {'gupta': 3},
        ).copyWith(vendorPricesBefore: {'gupta': before, 'verma': 150}),
      ]).single;
      expect(oil(142).before, 142);
      // The goods were taken back since, and it costs what it did before.
      expect(oil(149).before, isNull);
    });

    test('has no price before when there was only one', () {
      final [oil] = bought(
        [
          product('oil', prices: {'gupta': 149}, days: {'gupta': 3}),
        ],
        bills: [
          bill(3, {'oil': 149}),
        ],
      );
      expect(oil.before, isNull);
      expect(oil.moved, 0);
    });

    test('compares prices the way this shop writes them, with GST or not', () {
      List<BoughtHere> goods({required bool gst, required double price}) =>
          bought(
            [
              product('oil', prices: {'gupta': price}, days: {'gupta': 3}),
            ],
            bills: [
              bill(20, {'oil': 100}, gst: 18),
            ],
            gst: gst,
          );
      expect(goods(gst: false, price: 100).single.before, isNull);
      expect(goods(gst: true, price: 118).single.before, isNull);
      expect(goods(gst: true, price: 120).single.before, 118);
    });

    test('says who gave it for less, if that was not long ago', () {
      BoughtHere oil(Map<String, double> prices, Map<String, int> days) =>
          bought([product('oil', prices: prices, days: days)]).single;
      final cheap = oil(
        {'gupta': 149, 'verma': 145, 'sharma': 144, 'gone': 120},
        {'gupta': 3, 'verma': 20, 'sharma': 40, 'gone': 2},
      ).cheaper!;
      expect((cheap.supplier.id, cheap.price), ('sharma', 144));
      expect(
        oil({'gupta': 149, 'verma': 145}, {'gupta': 3, 'verma': 61}).cheaper,
        isNull,
      );
      // Without a day nobody knows how old it is.
      expect(oil({'gupta': 149, 'verma': 145}, {'gupta': 3}).cheaper, isNull);
      expect(
        oil({'gupta': 149, 'verma': 149}, {'gupta': 3, 'verma': 1}).cheaper,
        isNull,
      );
    });
  });

  test('a van that belongs to a list stands there once', () {
    Delivery van(
      String id,
      int daysAgo, {
      String order = '',
      bool back = false,
    }) => Delivery(
      id: id,
      at: ago(daysAgo),
      savedAt: ago(daysAgo),
      orderId: order,
      takenBack: back,
    );
    final all = earlierVans(
      [
        list('a', daysAgo: 3, items: const []),
        list('b', status: POStatus.cancelled, daysAgo: 8, items: const []),
      ],
      [
        van('g1', 3, order: 'a'),
        van('g2', 5),
        van('g3', 1, back: true),
        // Its list was sent by an app from before, or is still open.
        van('g4', 12, order: 'open'),
      ],
    );
    expect(
      [for (final one in all) one.order?.id ?? one.delivery!.id],
      ['a', 'g2', 'b', 'g4'],
    );
  });

  test('what came on a list is worth what their bill says', () {
    expect(
      worthOf(
        list(
          'a',
          items: [
            POItem(
              productId: 'oil',
              quantity: 12,
              receivedQuantity: 12,
              unitPrice: 149,
            ),
            POItem(
              productId: 'biscuit',
              quantity: 11,
              receivedQuantity: 11,
              askedQuantity: 10,
              freeQuantity: 1,
              unitPrice: 45,
            ),
            POItem(
              productId: 'soap',
              quantity: 23,
              receivedQuantity: 23,
              askedQuantity: 24,
              brokenQuantity: 1,
              unitPrice: 30,
            ),
            POItem(
              productId: 'salt',
              quantity: 18,
              receivedQuantity: 18,
              askedQuantity: 20,
              unitPrice: 22,
            ),
            POItem(
              productId: 'tea',
              quantity: 0,
              askedQuantity: 6,
              unitPrice: 118,
            ),
          ],
        ),
      ),
      3354,
    );
  });

  test('how much of what was asked for came', () {
    expect(
      piecesOn([
        list(
          'a',
          items: [
            POItem(
              productId: 'oil',
              quantity: 12,
              receivedQuantity: 12,
              askedQuantity: 12,
            ),
            POItem(
              productId: 'salt',
              quantity: 18,
              receivedQuantity: 18,
              askedQuantity: 20,
            ),
            POItem(productId: 'tea', quantity: 0, askedQuantity: 6),
          ],
        ),
        list(
          'b',
          status: POStatus.cancelled,
          items: [POItem(productId: 'oil', quantity: 50)],
        ),
      ]),
      (asked: 38, came: 30),
    );
  });
}
