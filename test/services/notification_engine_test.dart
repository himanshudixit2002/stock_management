import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/batch_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/purchase_order_model.dart';
import 'package:stock_management/services/notification_engine.dart';

final DateTime _now = DateTime(2026, 3, 15, 9);

ProductModel _product({
  required String id,
  int quantity = 100,
  int held = 0,
  int threshold = 10,
}) {
  return ProductModel(
    id: id,
    name: 'Product $id',
    categoryId: 'c1',
    quantity: quantity,
    heldQuantity: held,
    lowStockThreshold: threshold,
    createdAt: _now,
    updatedAt: _now,
  );
}

BatchModel _batch({
  required String id,
  required DateTime expiry,
  int quantity = 5,
  BatchStatus status = BatchStatus.active,
}) {
  return BatchModel(
    id: id,
    productId: 'p-$id',
    productName: 'Product $id',
    batchNumber: 'B$id',
    expiryDate: expiry,
    quantity: quantity,
    status: status,
    createdAt: _now,
    updatedAt: _now,
  );
}

InvoiceModel _invoice({
  required String id,
  required DateTime due,
  double amountDue = 500,
  InvoiceStatus status = InvoiceStatus.sent,
  InvoiceType type = InvoiceType.sales,
  int daysToPay = 30,
  String name = 'Acme',
}) {
  return InvoiceModel(
    id: id,
    invoiceType: type,
    invoiceNumber: 'INV-$id',
    customerId: 'cust',
    customerName: type == InvoiceType.purchase ? '' : name,
    vendorName: type == InvoiceType.purchase ? name : '',
    status: status,
    amountDue: amountDue,
    grandTotal: amountDue,
    invoiceDate: due.subtract(Duration(days: daysToPay)),
    dueDate: due,
    createdAt: _now,
    updatedAt: _now,
  );
}

PurchaseOrderModel _po({
  required String id,
  required DateTime expected,
  POStatus status = POStatus.sent,
  String vendor = 'Vendor One',
}) {
  return PurchaseOrderModel(
    id: id,
    vendorId: 'v1',
    vendorName: vendor,
    status: status,
    expectedDate: expected,
    createdAt: _now,
    updatedAt: _now,
  );
}

const _engine = NotificationEngine();

void main() {
  group('stock alerts', () {
    test('flags out-of-stock and low-stock separately, never both', () {
      final results = _engine.scan(
        now: _now,
        products: [
          _product(id: 'empty', quantity: 0),
          _product(id: 'low', quantity: 4, threshold: 10),
          _product(id: 'fine', quantity: 500, threshold: 10),
        ],
      );

      final byType = <String, List<NotificationCandidate>>{};
      for (final c in results) {
        byType.putIfAbsent(c.type, () => []).add(c);
      }

      expect(byType[AlertType.outOfStock], hasLength(1));
      expect(byType[AlertType.outOfStock]!.single.entityId, 'empty');
      expect(byType[AlertType.lowStock], hasLength(1));
      expect(byType[AlertType.lowStock]!.single.entityId, 'low');
      // 'fine' contributes nothing, and no product appears under two types.
      expect(results, hasLength(2));
    });

    test('held stock counts against availability', () {
      // 12 on hand but 10 held leaves 2 available, under the threshold of 5.
      final results = _engine.scan(
        now: _now,
        products: [_product(id: 'p', quantity: 12, held: 10, threshold: 5)],
      );

      expect(results.single.type, AlertType.lowStock);
      expect(results.single.message, contains('2'));
    });

    test('collapses to one summary row past the threshold', () {
      final many = List.generate(
        9,
        (i) => _product(id: 'low$i', quantity: 1, threshold: 10),
      );

      final results = _engine.scan(now: _now, products: many);
      final low = results.where((c) => c.type == AlertType.lowStock).toList();

      expect(low, hasLength(1));
      expect(low.single.title, '9 products are running low');
      // A summary points at the list screen, not a single product.
      expect(low.single.entityId, isEmpty);
      expect(low.single.entityType, 'low_stock_list');
    });

    test('emits individual rows at or below the threshold', () {
      final few = List.generate(
        5,
        (i) => _product(id: 'low$i', quantity: 1, threshold: 10),
      );

      final results = _engine.scan(now: _now, products: few);

      expect(results, hasLength(5));
      expect(results.every((c) => c.entityType == 'product'), isTrue);
    });
  });

  group('batch alerts', () {
    test('separates expired from expiring and ignores empty or recalled', () {
      final results = _engine.scan(
        now: _now,
        batches: [
          _batch(id: 'gone', expiry: _now.subtract(const Duration(days: 2))),
          _batch(id: 'soon', expiry: _now.add(const Duration(days: 10))),
          _batch(id: 'far', expiry: _now.add(const Duration(days: 300))),
          // Zero units left is not worth waking anyone for.
          _batch(
            id: 'drained',
            expiry: _now.subtract(const Duration(days: 5)),
            quantity: 0,
          ),
          // A recalled batch is already being dealt with.
          _batch(
            id: 'recalled',
            expiry: _now.subtract(const Duration(days: 5)),
            status: BatchStatus.recalled,
          ),
        ],
      );

      expect(
        results
            .where((c) => c.type == AlertType.batchExpired)
            .map((c) => c.entityId),
        ['gone'],
      );
      expect(
        results
            .where((c) => c.type == AlertType.batchExpiring)
            .map((c) => c.entityId),
        ['soon'],
      );
    });

    test('honours a narrower expiry window', () {
      final batches = [
        _batch(id: 'b', expiry: _now.add(const Duration(days: 20))),
      ];

      final wide = _engine.scan(now: _now, batches: batches);
      final narrow = _engine.scan(
        now: _now,
        batches: batches,
        config: const AlertScanConfig(expiryWarningDays: 7),
      );

      expect(wide.single.type, AlertType.batchExpiring);
      expect(narrow, isEmpty);
    });

    test('say how much is left, in the unit of the product', () {
      final results = _engine.scan(
        now: _now,
        products: [
          _product(id: 'p-rice').copyWith(unit: 'kg', baseUnit: 'kg'),
          _product(id: 'p-soap'),
        ],
        batches: [
          for (final (id, left) in [
            ('rice', 15),
            ('soap', 15),
            ('gone', 15),
            ('last', 1),
          ])
            _batch(id: id, expiry: DateTime(2026, 3, 13), quantity: left),
        ],
      );

      expect(
        {for (final c in results) c.entityId: c.message},
        {
          'rice': '15 kg are still on the shelf list.',
          'soap': '15 pcs are still on the shelf list.',
          // The products of these two are not in the list any more.
          'gone': '15 pieces are still on the shelf list.',
          'last': '1 piece is still on the shelf list.',
        },
      );
    });

    test('count the days as the calendar does, and name the date', () {
      List<String> at(DateTime now) => [
        for (final c in _engine.scan(
          now: now,
          batches: [
            _batch(id: 'a', expiry: DateTime(2026, 3, 16)),
            _batch(id: 'b', expiry: DateTime(2026, 3, 20)),
          ],
        ))
          c.message,
      ];

      // At ten in the evening the 16th is two hours away, and still tomorrow.
      for (final hour in [9, 22]) {
        expect(at(DateTime(2026, 3, 15, hour)), [
          'Expires tomorrow, on 16 Mar · 5 pieces',
          'Expires in 5 days, on 20 Mar · 5 pieces',
        ]);
      }
    });
  });

  test('the alert page can cut the name out of a title', () {
    // It shows a picture of what comes before these words. See `_verdict` in
    // notifications_screen.dart.
    final results = _engine.scan(
      now: _now,
      products: [
        _product(id: 'empty', quantity: 0),
        _product(id: 'low', quantity: 4),
      ],
      batches: [
        _batch(id: 'old', expiry: DateTime(2026, 3, 13)),
        _batch(id: 'soon', expiry: DateTime(2026, 3, 20)),
      ],
    );

    expect(results.map((c) => c.title), [
      'Product empty is out of stock',
      'Product low is running low',
      'Product old (Bold) has expired',
      'Product soon (Bsoon) expires soon',
    ]);
  });

  test('no alert uses the hard words any more', () {
    final many = [for (var i = 0; i < 9; i++) i];
    final past = DateTime(2026, 3, 1);
    for (final count in [1, 9]) {
      final few = many.take(count);
      final results = _engine.scan(
        now: _now,
        products: [
          for (final i in few) _product(id: 'empty$i', quantity: 0),
          for (final i in few) _product(id: 'low$i', quantity: 1),
        ],
        batches: [
          for (final i in few) _batch(id: 'old$i', expiry: past),
          for (final i in few)
            _batch(id: 'soon$i', expiry: DateTime(2026, 3, 25)),
        ],
        invoices: [for (final i in few) _invoice(id: '$i', due: past)],
        purchaseOrders: [for (final i in few) _po(id: '$i', expected: past)],
      );
      expect(results.map((c) => c.type).toSet(), AlertType.all.toSet());

      final said = [
        for (final c in results) '${c.title} ${c.message}',
        for (final t in AlertType.all)
          '${AlertType.label(t)} ${AlertType.description(t)}',
      ].join(' ').toLowerCase();
      for (final word in [
        'overdue', 'units', 'active', 'reorder', 'dispose', 'write them off', //
        'sell-through', 'to chase', 'from vendor is', 'nearing', 'expected',
      ]) {
        expect(said, isNot(contains(word)));
      }
    }
  });

  group('invoice alerts', () {
    test('only unpaid, issued invoices past their due date count', () {
      final past = _now.subtract(const Duration(days: 12));
      final results = _engine.scan(
        now: _now,
        invoices: [
          _invoice(id: 'overdue', due: past),
          _invoice(id: 'draft', due: past, status: InvoiceStatus.draft),
          _invoice(id: 'cancelled', due: past, status: InvoiceStatus.cancelled),
          _invoice(id: 'settled', due: past, status: InvoiceStatus.paid),
          // Status says sent, but nothing is actually owed.
          _invoice(id: 'zero', due: past, amountDue: 0),
          _invoice(id: 'future', due: _now.add(const Duration(days: 5))),
        ],
      );

      expect(results.map((c) => c.entityId), ['overdue']);
      expect(results.single.title, 'Acme has ₹500 left to pay');
      expect(results.single.message, '12 days late · INV-overdue');
    });

    test('nobody is late on the day itself', () {
      // A day picked in the calendar is its midnight, and that is over by 9.
      final results = _engine.scan(
        now: _now,
        invoices: [
          _invoice(id: 'today', due: DateTime(2026, 3, 15)),
          _invoice(id: 'yesterday', due: DateTime(2026, 3, 14)),
          _invoice(id: 'evening', due: DateTime(2026, 3, 13, 18)),
        ],
      );

      final said = {for (final c in results) c.entityId: (c.title, c.message)};
      expect(said['today'], (
        'Acme has ₹500 left to pay',
        'Today is the day · INV-today',
      ));
      expect(said['yesterday']!.$2, '1 day late · INV-yesterday');
      // 39 hours, and two days on the calendar.
      expect(said['evening']!.$2, '2 days late · INV-evening');
    });

    test('goods given on credit without a day to pay are not late', () {
      final results = _engine.scan(
        now: _now,
        invoices: [
          _invoice(id: 'a', due: DateTime(2026, 3, 1), daysToPay: 0),
          _invoice(id: 'b', due: DateTime(2026, 3, 15, 8), daysToPay: 0),
          _invoice(id: 'c', due: DateTime(2026, 3, 2), daysToPay: 1),
        ],
      );
      expect(results.map((c) => c.entityId), ['c']);
    });

    test('money to get and money to give are told apart', () {
      final results = _engine.scan(
        now: _now,
        invoices: [
          _invoice(id: 'get', due: DateTime(2026, 3, 12), name: 'Ramesh'),
          _invoice(
            id: 'give',
            due: DateTime(2026, 3, 12),
            type: InvoiceType.purchase,
            name: 'Gupta Traders',
          ),
          for (final type in [
            InvoiceType.creditNote,
            InvoiceType.proforma,
            InvoiceType.deliveryChallan,
            InvoiceType.debitNote,
          ])
            _invoice(id: type.name, due: DateTime(2026, 3, 12), type: type),
        ],
      );
      expect(
        {for (final c in results) c.entityId: c.title},
        {
          'get': 'Ramesh has ₹500 left to pay',
          'give': 'Pay Gupta Traders ₹500',
        },
      );
    });

    test('many of each kind become one line for each kind', () {
      final results = _engine.scan(
        now: _now,
        config: const AlertScanConfig(symbol: r'$'),
        invoices: [
          for (var i = 0; i < 7; i++)
            _invoice(id: 'get$i', due: DateTime(2026, 3, 12)),
          for (var i = 0; i < 6; i++)
            _invoice(
              id: 'give$i',
              due: DateTime(2026, 3, 12),
              type: InvoiceType.purchase,
            ),
        ],
      );
      expect(results.map((c) => c.title), [
        r'7 bills are late, $3,500 in all',
        r'Pay 6 supplier bills, $3,000 in all',
      ]);
      expect(results.map((c) => c.id).toSet(), hasLength(2));
    });
  });

  group('purchase order alerts', () {
    test('only sent or partial orders can be late', () {
      final past = _now.subtract(const Duration(days: 3));
      final results = _engine.scan(
        now: _now,
        purchaseOrders: [
          _po(id: 'sent', expected: past),
          _po(id: 'partial', expected: past, status: POStatus.partial),
          _po(id: 'draft', expected: past, status: POStatus.draft),
          _po(id: 'received', expected: past, status: POStatus.received),
          _po(id: 'cancelled', expected: past, status: POStatus.cancelled),
          _po(id: 'upcoming', expected: _now.add(const Duration(days: 4))),
        ],
      );

      expect(results.map((c) => c.entityId).toSet(), {'sent', 'partial'});
    });

    test('say from whom, and since when', () {
      final results = _engine.scan(
        now: _now,
        purchaseOrders: [
          _po(id: 'late', expected: DateTime(2026, 3, 12)),
          _po(id: 'yesterday', expected: DateTime(2026, 3, 14)),
          _po(id: 'today', expected: DateTime(2026, 3, 15)),
          _po(id: 'who', expected: DateTime(2026, 3, 12), vendor: ''),
        ],
      );

      final said = {for (final c in results) c.entityId: (c.title, c.message)};
      expect(said['late'], (
        'Order from Vendor One is late',
        'It should have come 3 days ago',
      ));
      expect(said['yesterday']!.$2, 'It should have come yesterday');
      expect(said['today'], ('Order from Vendor One should come today', ''));
      expect(said['who']!.$1, 'Order from a supplier is late');
    });
  });

  group('dedupe ids', () {
    test('same condition on the same day produces identical ids', () {
      final products = [_product(id: 'p', quantity: 0)];

      final morning = _engine.scan(
        now: DateTime(2026, 3, 15, 8),
        products: products,
      );
      final evening = _engine.scan(
        now: DateTime(2026, 3, 15, 22),
        products: products,
      );

      expect(morning.single.id, evening.single.id);
    });

    test('ids repeat within the cooldown window and change after it', () {
      final products = [_product(id: 'p', quantity: 0)];

      // Out-of-stock has a 3-day cooldown, so day 0 and day 1 land in the same
      // bucket while a fortnight later does not.
      final day0 = _engine.scan(now: DateTime(2026, 3, 15), products: products);
      final day1 = _engine.scan(now: DateTime(2026, 3, 16), products: products);
      final later = _engine.scan(
        now: DateTime(2026, 3, 29),
        products: products,
      );

      expect(day0.single.id, day1.single.id);
      expect(day0.single.id, isNot(later.single.id));
    });

    test('ids stay safe as Firestore document ids', () {
      final results = _engine.scan(
        now: _now,
        products: [_product(id: 'a/b/c .. weird#id', quantity: 0)],
      );

      final id = results.single.id;
      expect(id, isNot(contains('/')));
      expect(id, isNot('.'));
      expect(id, isNot('..'));
      expect(id, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    });
  });

  group('config', () {
    test('disabled types are skipped entirely', () {
      final results = _engine.scan(
        now: _now,
        products: [_product(id: 'p', quantity: 0)],
        batches: [
          _batch(id: 'b', expiry: _now.subtract(const Duration(days: 1))),
        ],
        config: const AlertScanConfig(enabledTypes: {AlertType.batchExpired}),
      );

      expect(results.map((c) => c.type), [AlertType.batchExpired]);
    });

    test('an empty enabled set produces nothing', () {
      final results = _engine.scan(
        now: _now,
        products: [_product(id: 'p', quantity: 0)],
        config: const AlertScanConfig(enabledTypes: {}),
      );

      expect(results, isEmpty);
    });

    test('every declared type has a label and description', () {
      for (final type in AlertType.all) {
        expect(AlertType.label(type), isNotEmpty);
        expect(AlertType.description(type), isNotEmpty);
      }
    });
  });
}
