import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/customer_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/models/khata_model.dart';
import 'package:stock_management/models/vendor_model.dart';
import 'package:stock_management/services/lists/book_files.dart';
import 'package:stock_management/services/lists/list_files.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/people_plan.dart';
import 'package:stock_management/services/lists/sheet_file.dart';
import 'package:stock_management/utils/khata.dart';

final _day = DateTime(2026, 12, 10, 16, 30);

CustomerModel _customer(
  String id,
  String name, {
  String phone = '',
  String address = '',
  String note = '',
  bool hidden = false,
}) => CustomerModel(
  id: id,
  name: name,
  phone: phone,
  address: address,
  notes: note,
  isActive: !hidden,
  createdAt: _day,
  updatedAt: _day,
);

InvoiceModel _bill(
  String number, {
  InvoiceType type = InvoiceType.sales,
  InvoiceStatus status = InvoiceStatus.sent,
  DateTime? day,
  String customer = 'r',
  String name = 'Ramesh',
  List<(int, double, double)> lines = const [(2, 100, 18)],
  double off = 0,
  double paid = 0,
  bool inclusive = false,
  bool otherState = false,
}) {
  final items = [
    for (final (i, (pieces, price, rate)) in lines.indexed)
      InvoiceItem(
        productId: 'p$i',
        productName: 'Thing $i',
        quantity: pieces,
        unit: 'pcs',
        unitPrice: price,
        taxRate: rate,
        hsnCode: '3401',
      ),
  ];
  final subtotal = items.fold(0.0, (s, i) => s + i.lineSubtotal);
  final share = subtotal == 0 ? 1 : (subtotal - off) / subtotal;
  final tax = items.fold(0.0, (s, i) {
    final net = i.lineTaxable * share;
    return s +
        (inclusive ? net - net / (1 + i.taxRate / 100) : net * i.taxRate / 100);
  });
  final bare = subtotal - off + (inclusive ? 0 : tax);
  final total = bare.roundToDouble();
  final supplier =
      type == InvoiceType.purchase || type == InvoiceType.debitNote;
  return InvoiceModel(
    id: number,
    invoiceNumber: number,
    invoiceType: type,
    customerId: supplier ? '' : customer,
    customerName: supplier ? '' : name,
    vendorId: supplier ? 'm' : '',
    vendorName: supplier ? 'Metro' : '',
    status: status,
    items: items,
    subtotal: subtotal,
    totalDiscount: off,
    invoiceDiscount: off,
    totalTax: tax,
    cgstTotal: otherState ? 0 : tax / 2,
    sgstTotal: otherState ? 0 : tax / 2,
    igstTotal: otherState ? tax : 0,
    isInterState: otherState,
    taxInclusive: inclusive,
    roundOff: total - bare,
    grandTotal: total,
    amountPaid: paid,
    amountDue: total - paid,
    payments: [
      if (paid > 0)
        PaymentRecord(id: '1', amount: paid, date: _day, method: 'upi'),
    ],
    invoiceDate: day ?? _day,
    dueDate: day ?? _day,
    createdAt: _day,
    updatedAt: _day,
  );
}

void main() {
  /// The rows of a sheet by heading.
  List<Map<String, Object?>> rowsOf(OutSheet sheet) => [
    for (final row in sheet.rows) Map.fromIterables(sheet.headings, row),
  ];

  group('the bills of a month', () {
    final from = DateTime(2026, 12);
    final until = DateTime(2027);
    List<OutSheet> file(
      List<InvoiceModel> bills, {
      bool withSuppliers = true,
    }) => billsFile(
      bills,
      from: from,
      until: until,
      withSuppliers: withSuppliers,
    );

    test('only this month, finished, in order', () {
      final sheets = file([
        _bill('INV-3', day: DateTime(2026, 12, 31, 23, 59)),
        _bill('INV-1', day: DateTime(2026, 12)),
        _bill('INV-0', day: DateTime(2026, 11, 30, 23, 59)),
        _bill('INV-4', day: DateTime(2027)),
        _bill('INV-2', status: InvoiceStatus.draft),
        _bill('CH-1', type: InvoiceType.deliveryChallan),
      ]);
      expect([for (final s in sheets) s.name], ['Bills', 'Goods on bills']);
      expect(
        [for (final r in rowsOf(sheets.first)) r['Bill number']],
        ['INV-1', 'INV-3'],
      );
    });

    test('every row adds up, and the goods come to the bill', () {
      for (final bill in [
        _bill('1'),
        _bill('2', lines: [(3, 33.33, 5), (1, 99.99, 18), (7, 12, 0)]),
        _bill('3', lines: [(3, 33.33, 5), (1, 99.99, 18)], off: 20),
        _bill('4', lines: [(3, 105, 5), (1, 118, 18)], inclusive: true),
        _bill(
          '5',
          lines: [(3, 105, 5), (1, 118, 18)],
          inclusive: true,
          off: 13.5,
        ),
        _bill('6', otherState: true),
      ]) {
        final sheets = file([bill]);
        final row = rowsOf(sheets.first).single;
        double sum(Iterable<Object?> all) =>
            all.fold(0, (a, b) => a + (b as num));
        expect(
          sum([
            for (final h in [
              'Before tax',
              'CGST',
              'SGST',
              'IGST',
              'Rounded by',
            ])
              row[h],
          ]),
          closeTo(row['Total']! as num, 0.021),
          reason: bill.id,
        );
        expect(row['Total'], bill.grandTotal);
        final lines = rowsOf(sheets[1]);
        expect(
          sum(lines.map((r) => r['Before tax'])),
          closeTo(row['Before tax']! as num, 0.021),
          reason: bill.id,
        );
        expect(
          sum(lines.map((r) => r['GST'])),
          closeTo(sum([row['CGST'], row['SGST'], row['IGST']]), 0.021),
          reason: bill.id,
        );
      }
    });

    test('goods that came back go off, a cancelled bill has no money', () {
      final sheets = file([
        _bill('INV-1', paid: 100),
        _bill('INV-2', status: InvoiceStatus.cancelled),
        _bill('CN-1', type: InvoiceType.creditNote, lines: [(1, 100, 18)]),
      ]);
      final rows = {for (final r in rowsOf(sheets.first)) r['Bill number']: r};
      expect(rows['INV-1']!['Total'], 236);
      expect(rows['INV-1']!['Paid'], 100);
      expect(rows['INV-1']!['Left to pay'], 136);
      expect(rows['INV-1']!['Paid with'], 'UPI');
      expect(rows['INV-2']!['Total'], isNull);
      expect(rows['INV-2']!['How it stands'], 'Cancelled');
      expect(rows['CN-1']!['Total'], -118);
      expect(rows['CN-1']!['What'], isNot('Bill'));
      // A note is nothing somebody has to pay.
      expect(rows['CN-1']!['Left to pay'], 0);
      expect(
        [for (final r in rowsOf(sheets[1])) (r['Bill number'], r['How many'])],
        [('CN-1', -1), ('INV-1', 2)],
      );
    });

    test('what was bought is only for who sees buying prices', () {
      final bills = [_bill('INV-1'), _bill('PB-1', type: InvoiceType.purchase)];
      expect(
        [for (final s in file(bills)) s.name],
        [
          'Bills',
          'Goods on bills',
          'Supplier bills',
          'Goods on supplier bills',
        ],
      );
      expect(
        [for (final s in file(bills, withSuppliers: false)) s.name],
        ['Bills', 'Goods on bills'],
      );
      expect(rowsOf(file(bills)[2]).single['Supplier'], 'Metro');
      for (final (costs, count) in [(true, 2), (false, 1)]) {
        expect(
          billsIn(bills, from: from, until: until, withSuppliers: costs),
          count,
        );
      }
    });
  });

  test('bills and stock changes are for reading, and it is said', () {
    final bills = billsFile(
      [_bill('INV-1')],
      from: DateTime(2026, 12),
      until: DateTime(2027),
      withSuppliers: true,
    );
    final changes = stockChangesSheet(const []);
    for (final (bytes, words) in [
      (writeXlsx(bills), 'bills'),
      (writeCsv(bills.first), 'bills'),
      (writeXlsx([changes]), 'stock changes'),
    ]) {
      expect(
        onlyForReading(openSheets(Uint8List.fromList(bytes))),
        contains(words),
      );
    }
    for (final sheets in [
      peopleFile(const [], suppliers: false, withOpen: true),
      productsFile(const [], withCosts: true),
    ]) {
      expect(onlyForReading(openSheets(writeXlsx(sheets))), isNull);
    }
  });

  group('customers and suppliers', () {
    KhataModel khata(String id, double old, {KhataSide? side}) => KhataModel(
      partyId: id,
      side: side ?? KhataSide.customer,
      partyName: id,
      old: old,
      oldLeft: old > 0 ? old : 0,
      kept: old < 0 ? -old : 0,
    );
    final customers = [
      _customer('r', 'Ramesh', phone: '9876543210', note: 'pays late'),
      _customer('m', 'Meena'),
      _customer('l', 'Laxmi', hidden: true),
      _customer('g', 'Gone', hidden: true),
    ];
    final book = OweBook.of(
      bills: [
        _bill('INV-1'),
        _bill('INV-9', customer: 'l', name: 'Laxmi', lines: [(1, 100, 0)]),
        // Somebody whose name was only typed on a bill.
        _bill('INV-5', customer: '', name: 'Walk-in', lines: [(1, 50, 0)]),
      ],
      khatas: [khata('r', 450), khata('m', -80)],
    );
    final people = peopleToTake(
      suppliers: false,
      customers: customers,
      book: book,
    );
    List<OutSheet> file({bool withOpen = true}) =>
        peopleFile(people, suppliers: false, withOpen: withOpen);

    test('what they owe is the sum of the page', () {
      final rows = rowsOf(file().first);
      expect(
        [
          for (final r in rows)
            (r['Name'], r[theyOweHeading], r[youOweHeading]),
        ],
        [
          ('Laxmi', 100, null),
          ('Meena', null, 80),
          ('Ramesh', 686, null),
          ('Walk-in', 50, null),
        ],
      );
      expect(
        rows.fold<num>(0, (a, r) => a + (r[theyOweHeading] as num? ?? 0)),
        book.total,
      );
    });

    test('a helper without the khata gets names and phones', () {
      final sheet = file(withOpen: false).first;
      expect(sheet.headings, isNot(contains(theyOweHeading)));
      expect(sheet.headings, isNot(contains('Open since')));
    });

    test('suppliers: the other way round', () {
      final owed = OweBook.of(
        bills: [_bill('PB-1', type: InvoiceType.purchase)],
        side: KhataSide.supplier,
      );
      final sheet = peopleFile(
        peopleToTake(
          suppliers: true,
          vendors: [
            VendorModel(
              id: 'm',
              name: 'Metro',
              createdAt: _day,
              updatedAt: _day,
            ),
          ],
          book: owed,
        ),
        suppliers: true,
        withOpen: true,
      ).first;
      final row = rowsOf(sheet).single;
      expect(row[youOweHeading], 236);
      expect(row[theyOweHeading], isNull);
    });

    final known = [
      for (final c in customers)
        KnownPerson.customer(
          c,
          open: book.of(c.id),
          old: c.id == 'r'
              ? 450
              : c.id == 'm'
              ? -80
              : 0,
        ),
    ];

    for (final csv in [false, true]) {
      PeoplePlan back(
        void Function(List<List<Object?>> rows, List<String> headings) edit, {
        List<KnownPerson>? now,
      }) {
        final sheets = file();
        edit(sheets.first.rows, sheets.first.headings);
        final list = readSheets(
          openSheets(
            Uint8List.fromList(
              csv ? writeCsv(sheets.first) : writeXlsx(sheets),
            ),
          ),
        );
        expect((list.kind, list.ours), (ListKind.people, true));
        return PeoplePlan(list.people, now ?? known, ours: list.ours);
      }

      group(csv ? 'back as CSV' : 'back as Excel', () {
        test('unchanged changes nothing, and no money comes on top', () {
          final plan = back((_, _) {});
          expect(
            [for (final l in plan.lines) l.known?.name],
            ['Laxmi', 'Meena', 'Ramesh', null],
          );
          expect([for (final l in plan.lines) l.old].take(3), [0, 0, 0]);
          // The name that was only typed on a bill is nobody of the shop yet.
          expect([for (final w in plan.writes()) w.name], ['Walk-in']);
        });

        test('a phone, a name, and an amount that was typed over', () {
          final plan = back((rows, headings) {
            void write(String who, String heading, Object? value) =>
                rows.firstWhere(
                  (r) => r.last == who,
                )[headings.indexOf(heading)] = value;
            write('m', 'Phone', '98111 22233');
            write('r', 'Name', 'Ramesh Patil');
            write('r', theyOweHeading, 300);
            rows.removeWhere((r) => r.first == 'Walk-in');
          });
          final writes = {for (final w in plan.writes()) w.id: w};
          expect(writes.keys, ['m', 'r']);
          expect(writes['m']!.set, {'phone': '9811122233'});
          expect(writes['r']!.set, {'name': 'Ramesh Patil'});
          expect([for (final w in writes.values) w.old], [null, null]);
          expect([
            for (final l in plan.lines)
              if (l.sumTyped) l.name,
          ], csv ? isEmpty : ['Ramesh Patil']);
        });

        test('somebody new, written into the file', () {
          final plan = back((rows, headings) {
            rows.removeWhere((r) => r.first == 'Walk-in');
            final row = List<Object?>.filled(headings.length, null);
            row[headings.indexOf('Name')] = 'Tara';
            row[headings.indexOf(theyOweHeading)] = 120;
            rows.add(row);
          });
          if (csv) plan.suppliers = false;
          final write = plan.writes().single;
          expect((write.name, write.isNew, write.old), ('Tara', true, 120));
        });
      });
    }

    test('what a colleague changed since stays', () {
      final sheets = file();
      final list = readSheets(openSheets(writeXlsx(sheets)));
      final plan = PeoplePlan(list.people, [
        for (final k in known)
          KnownPerson(
            id: k.id,
            name: '${k.name} Ji',
            phone: '9000000000',
            supplier: false,
          ),
      ], ours: true);
      expect([for (final w in plan.writes()) w.name], ['Walk-in']);
    });

    test('into another shop: with what they owe', () {
      final list = readSheets(openSheets(writeXlsx(file())));
      final plan = PeoplePlan(list.people, const [], ours: true);
      expect(
        [for (final w in plan.writes()) (w.name, w.old)],
        [('Laxmi', 100), ('Meena', -80), ('Ramesh', 686), ('Walk-in', 50)],
      );
    });
  });
}
