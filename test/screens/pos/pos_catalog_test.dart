import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/screens/pos/pos_catalog.dart';
import 'package:stock_management/screens/pos/widgets/camera_scan_sheet.dart';

import 'pos_test_app.dart';

void main() {
  final now = DateTime(2026, 12, 23);
  InvoiceModel bill(
    List<String> products, {
    int daysAgo = 1,
    InvoiceStatus status = InvoiceStatus.paid,
  }) => InvoiceModel(
    id: 'x',
    invoiceNumber: 'x',
    customerId: '',
    status: status,
    items: [for (final id in products) InvoiceItem(productId: id, quantity: 9)],
    invoiceDate: now.subtract(Duration(days: daysAgo)),
    dueDate: now,
    createdAt: now,
    updatedAt: now,
  );

  test('counts bills, not units, over the last month', () {
    final counts = PosCatalog.billsPerProduct([
      bill(['tea', 'tea', 'soap']),
      bill(['tea']),
      bill(['soap'], daysAgo: 45),
      bill(['oil'], status: InvoiceStatus.cancelled),
      bill(['']),
    ], now: now);
    expect(counts, {'tea': 2, 'soap': 1});
  });

  test('best sellers appear once there is a pattern', () {
    final products = [for (var i = 0; i < 8; i++) posProduct('p$i', 'P$i')];
    final few = PosCatalog(
      products: products,
      billsByProduct: const {'p1': 3, 'p2': 1},
    );
    expect(few.sections.map((s) => s.id), [PosSection.all]);
    expect(few.inSection(PosSection.best), hasLength(8));

    final many = PosCatalog(
      products: products,
      favourites: const {'p7'},
      billsByProduct: {for (var i = 0; i < 6; i++) 'p$i': i + 1},
    );
    expect(many.sections.map((s) => s.label), [
      'Best sellers',
      'Favourites',
      'All',
    ]);
    expect(many.inSection(PosSection.best).first.id, 'p5');
  });

  test('a number and a star in front is a quantity', () {
    expect(PosQuery.parse('3*milk').quantity, 3);
    expect(PosQuery.parse(' 12 * 8901000000011 ').text, '8901000000011');
    expect(PosQuery.parse('3 star nuts').quantity, 1);
    expect(PosQuery.parse('0*milk').quantity, 1);
    expect(const PosQuery('8901-0000').looksLikeCode, isTrue);
    expect(const PosQuery('7up').looksLikeCode, isFalse);
  });

  test('finds what was typed first, and forgives a slip', () {
    final catalog = PosCatalog(
      products: [
        posProduct('a', 'Green Tea 100g', barcode: '890-111'),
        posProduct('b', 'Tea Masala'),
        posProduct('c', 'Steak Sauce'),
        posProduct('d', 'Biscuits', category: 'Tea time'),
        posProduct('e', 'Mustard Oil'),
      ],
    );
    List<String> ids(String text) => [
      for (final p in catalog.search(text)) p.id,
    ];
    expect(ids('tea'), ['b', 'a', 'c', 'd']);
    expect(ids('tea gre'), ['a']);
    expect(ids('890111'), ['a']);
    expect(ids('mustrad'), ['e']);
    expect(ids('zzzzzz'), isEmpty);
  });

  test('a packet left in front of the camera is one item', () {
    final gate = PosScanGate();
    var now = DateTime(2026);
    bool see(String code, int laterMs) {
      now = now.add(Duration(milliseconds: laterMs));
      return gate.lets(code, now);
    }

    expect(see('111', 0), isTrue);
    for (var i = 0; i < 20; i++) {
      expect(see('111', 250), isFalse);
    }
    expect(see('222', 250), isTrue);
    expect(see('111', 250), isTrue);
    expect(see('111', 1600), isTrue);
  });

  test('stays quick with thousands of products', () {
    const words = ['Masala', 'Premium', 'Classic', 'Fresh', 'Herbal', 'Royal'];
    const kinds = ['Tea', 'Soap', 'Oil', 'Rice', 'Biscuit', 'Shampoo', 'Dal'];
    final products = <ProductModel>[
      for (var i = 0; i < 5000; i++)
        posProduct(
          'p$i',
          '${words[i % 6]} ${kinds[i % 7]} ${i % 40 * 25}g',
          barcode: '${8900000000000 + i}',
          category: kinds[i % 7],
        ),
    ];
    final build = Stopwatch()..start();
    final catalog = PosCatalog(products: products);
    build.stop();
    final search = Stopwatch()..start();
    for (final text in const ['m', 'mas', 'masala t', 'shampo', '89000000']) {
      catalog.search(text);
    }
    search.stop();
    final scan = Stopwatch()..start();
    expect(catalog.withCode('8900000004999').single.id, 'p4999');
    scan.stop();
    // ignore: avoid_print
    print(
      'build ${build.elapsedMilliseconds} ms, '
      'search ${search.elapsedMilliseconds ~/ 5} ms each, '
      'scan ${scan.elapsedMilliseconds} ms',
    );
    // Loose, so a busy build machine does not fail it. It is here to catch a
    // search that has become many times slower.
    expect(search.elapsedMilliseconds ~/ 5, lessThan(300));
  });
}
