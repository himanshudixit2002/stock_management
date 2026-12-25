import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/lists/list_reader.dart';
import 'package:stock_management/services/lists/people_plan.dart';
import 'package:stock_management/services/lists/sheet_file.dart';

KnownPerson _has(
  String name, {
  String phone = '',
  bool supplier = false,
  bool hidden = false,
  double open = 0,
  double old = 0,
}) => KnownPerson(
  id: '${name.toLowerCase()}$phone',
  name: name,
  phone: phone,
  supplier: supplier,
  hidden: hidden,
  open: open,
  old: old,
);

PeoplePlan _plan(
  String csv, {
  List<KnownPerson> known = const [],
  bool? suppliers = false,
  bool? turned,
}) {
  final list = readSheets([openText(csv)]);
  expect(list.kind, ListKind.people, reason: csv);
  return PeoplePlan(
    list.people,
    known,
    isStillOpen: list.isStillOpen,
    suppliers: suppliers,
    turned: turned,
  );
}

void main() {
  group('who is one person', () {
    for (final (words, rows, names) in [
      (
        'the same phone, whatever they are called',
        'Ramesh,98765 43210,100\nRamesh Kumar,+91 9876543210,200\n',
        ['Ramesh Kumar'],
      ),
      (
        'two phones, two people',
        'Ramesh,9876543210,100\nRamesh,9811122233,200\n',
        ['Ramesh', 'Ramesh'],
      ),
      (
        'the name again without a phone is the same one',
        'Ramesh,9876543210,100\nMeena,,50\nramesh,,200\n',
        ['ramesh', 'Meena'],
      ),
      (
        'of two Rameshes nobody knows which one it is',
        'Ramesh,9876543210,100\nRamesh,9811122233,200\nRamesh,,50\n',
        ['Ramesh', 'Ramesh', 'Ramesh'],
      ),
      (
        'dots, capitals and spaces are no other name',
        'Gupta Ji,,100\nGUPTA-JI,,200\n',
        ['GUPTA-JI'],
      ),
      (
        'a number that is no phone joins nobody',
        'Ramesh,123,100\nMeena,123,200\n',
        ['Ramesh', 'Meena'],
      ),
    ]) {
      test(words, () {
        final plan = _plan('Name,Phone,Balance\n$rows');
        expect([for (final l in plan.lines) l.name], names);
      });
    }

    test('one with both sides is two people of the shop', () {
      final plan = _plan(
        'Party Name,Party Type,Phone,Balance\n'
        'Metro,Customer,9811122233,100\nMetro,Supplier,9811122233,300\n',
      );
      expect([for (final l in plan.lines) l.isSupplier], [false, true]);
    });
  });

  group('who is there already', () {
    final shop = [
      _has('Ramesh Kumar', phone: '+91 98765 43210'),
      _has('Meena General Stores'),
      _has('Anil', phone: '9811100001'),
      _has('Anil', phone: '9811100002'),
      _has('Sunil Gupta', phone: '9811100003', hidden: true),
      _has('Metro', supplier: true),
    ];
    for (final (words, row, known, maybe) in [
      ('by the phone', 'Ramu,9876543210', 'Ramesh Kumar', <String>[]),
      ('by the name', 'MEENA GENERAL STORES,', 'Meena General Stores', []),
      ('the same name and another phone', 'Ramesh Kumar,9000000001', null, []),
      (
        'a phone for one without',
        'Meena General Stores,9000000002',
        'Meena General Stores',
        [],
      ),
      ('a part of the name is asked', 'Ramesh,', null, ['Ramesh Kumar']),
      (
        'and the longer name too',
        'Meena General Stores Vashi,',
        null,
        ['Meena General Stores'],
      ),
      ('two with this name are asked', 'Anil,', null, ['Anil', 'Anil']),
      ('ji is nobody\'s name', 'Suresh ji,', null, []),
      ('a supplier is no customer', 'Metro,', null, []),
      ('also when they are hidden', 'Sunil Gupta,', 'Sunil Gupta', []),
    ]) {
      test(words, () {
        final line = _plan(
          'Name,Phone,Balance\n$row,450\n',
          known: shop,
        ).lines.single;
        expect(line.known?.name, known);
        expect([for (final k in line.maybe) k.name], maybe);
        expect(line.goesIn, maybe.isEmpty, reason: 'it waits for an answer');
      });
    }

    test('two rows that are the same one of the shop are one', () {
      final plan = _plan(
        'Name,Phone,Balance\nRamesh Kumar,,100\nRamu,9876543210,50\n',
        known: shop,
      );
      expect(plan.lines, hasLength(1));
      expect(plan.lines.single.together, 150);
      // Also when a person says so.
      final asked = _plan(
        'Name,Phone,Balance\nRamu,9876543210,50\nRamesh,,100\n',
        known: shop,
      );
      expect(asked.lines, hasLength(2));
      asked.lines[1].isSameAs(shop.first);
      expect(asked.lines, hasLength(1));
      expect(asked.lines.single.together, 150);
      expect(asked.writes().single.old, 150);
    });
  });

  test('brought again: whose balance it is was said the first time', () {
    PersonLine line(double old) => _plan(
      'Name,Phone,Balance\nNakoda,,300\n',
      known: [_has('Nakoda Stores', phone: '9811100007', old: old)],
      turned: false,
    ).lines.single;
    expect((line(300).waits, line(300).isThere), (false, true));
    expect(line(0).waits, isTrue);
    expect(line(299).waits, isTrue);
  });

  group('the wholesaler in a khata of customers', () {
    const csv = 'Name,Phone,Balance\nAsha Rao,,450 baki\nMetro,,3200 dena\n';

    test('is found among the suppliers', () {
      final plan = _plan(
        csv,
        known: [_has('Metro', supplier: true), _has('Asha Rao')],
        suppliers: false,
      );
      expect(
        [for (final l in plan.lines) (l.name, l.isSupplier, l.old)],
        [('Asha Rao', false, 450), ('Metro', true, 3200)],
      );
      expect(plan.isMixed, isTrue);
      expect(plan.lines.last.known, isNotNull);
      // With a customer of this name it is nobody else.
      final both = _plan(
        csv,
        known: [_has('Metro', supplier: true), _has('Metro')],
        suppliers: false,
      );
      expect(both.lines.last.isSupplier, isFalse);
      expect(both.lines.last.old, -3200);
      // Whoever has to pay the shop is a customer, whatever else they are.
      final owes = _plan(
        'Name,Phone,Balance\nMetro,,3200 lena\n',
        known: [_has('Metro', supplier: true)],
        suppliers: false,
      );
      expect(owes.lines.single.isSupplier, isFalse);
      expect(owes.lines.single.theyOwe, isTrue);
    });

    test('or it is said, and what is open stays as it was', () {
      final plan = _plan(csv, suppliers: false);
      final metro = plan.lines.last;
      expect((metro.old, metro.theyOwe), (-3200, false));
      metro.isSo(open: -3300);
      metro.isOnSide(supplier: true);
      expect((plan.lines.last.old, plan.lines.last.theyOwe), (3300, false));
      expect(plan.sums, (toGet: 450, toGive: 3300));
      final writes = plan.writes();
      expect(
        [for (final w in writes) (w.supplier, w.old)],
        [(false, 450), (true, 3300)],
      );
    });
  });

  group('who owes whom', () {
    for (final (words, csv, suppliers, turned, asks, old, theyOwe) in [
      (
        'a customer, plain',
        'Name,Balance\nAsha Rao,450\n',
        false,
        false,
        false,
        450.0,
        true,
      ),
      (
        'plain, and nobody has said',
        'Name,Balance\nAsha Rao,450\n',
        false,
        null,
        true,
        450.0,
        true,
      ),
      (
        'a customer, below nought',
        'Name,Balance\nAsha Rao,-450\n',
        false,
        false,
        false,
        -450.0,
        false,
      ),
      (
        'a customer, the other way round',
        'Name,Balance\nAsha Rao,450\n',
        false,
        true,
        false,
        -450.0,
        false,
      ),
      (
        'below nought and the other way round',
        'Name,Balance\nAsha Rao,-450\n',
        false,
        true,
        false,
        450.0,
        true,
      ),
      (
        'a supplier, plain: the shop owes them',
        'Name,Balance\nAsha Rao,450\n',
        true,
        false,
        false,
        450.0,
        false,
      ),
      (
        'a supplier, below nought: paid too much',
        'Name,Balance\nAsha Rao,-450\n',
        true,
        false,
        false,
        -450.0,
        true,
      ),
      (
        'a word wins: Dr',
        'Name,Balance\nAsha Rao,450 Dr\n',
        false,
        null,
        false,
        450.0,
        true,
      ),
      (
        'Cr of a customer is money of theirs',
        'Name,Balance\nAsha Rao,450 Cr\n',
        false,
        null,
        false,
        -450.0,
        false,
      ),
      (
        'Cr of a supplier is what the shop owes',
        'Name,Balance\nAsha Rao,450 Cr\n',
        true,
        null,
        false,
        450.0,
        false,
      ),
      (
        'the heading says it: udhar',
        'Name,Udhar\nAsha Rao,450\n',
        false,
        null,
        false,
        450.0,
        true,
      ),
      (
        'two columns',
        'Name,To Get,To Give\nAsha Rao,,80\n',
        false,
        null,
        false,
        -80.0,
        false,
      ),
    ]) {
      test(words, () {
        final plan = _plan(csv, suppliers: suppliers, turned: turned);
        expect(plan.asksSide, asks);
        final line = plan.lines.single;
        expect((line.old, line.theyOwe), (old, theyOwe));
      });
    }

    test('"450 baki" is open in the usual way, whoever it is', () {
      for (final (suppliers, theyOwe) in [(false, true), (true, false)]) {
        final plan = _plan(
          'Name,Balance\nAsha Rao,450 baki\nMona Das,20 udhaar\n',
          suppliers: suppliers,
        );
        expect(plan.asksSide, isFalse);
        expect([for (final l in plan.lines) l.old], [450, 20]);
        expect(plan.lines.first.theyOwe, theyOwe);
      }
    });

    test('it is asked once, and the answer holds for all', () {
      final plan = _plan(
        'Name,Balance\nAsha Rao,450\nMona Das,-20\nTara Sen,90 Cr\n',
      );
      expect((plan.asksWho, plan.asksSide), (false, true));
      plan.turned = true;
      expect(plan.asksSide, isFalse);
      // What has a word of its own keeps it.
      expect([for (final l in plan.lines) l.old], [-450, 20, -90]);
    });

    test('customers or suppliers, where nobody says it', () {
      final plan = _plan(
        'Name,Phone,Balance\nAsha Rao,,450 Cr\n',
        suppliers: null,
      );
      expect(plan.asksWho, isTrue);
      plan.suppliers = true;
      expect(plan.asksWho, isFalse);
      expect(plan.lines.single.isSupplier, isTrue);
      expect(plan.lines.single.old, 450);
    });
  });

  group('more than once in the list', () {
    PersonLine line(String amounts) => _plan(
      'Name,Phone,Balance\n${[for (final a in amounts.split(' ')) 'Asha Rao,9876543210,$a\n'].join()}',
      turned: false,
    ).lines.single;

    test('a line for each time somebody took goods is added up', () {
      final all = line('100 200 150.50');
      expect((all.old, all.isTwice), (450.5, true));
      all.takeLast();
      expect((all.old, all.isTwice), (150.5, false));
    });

    test('the very same one twice counts once, until somebody says no', () {
      final same = line('100 100');
      expect((same.old, same.isTwice), (100, true));
      same.takeTogether();
      expect((same.old, same.isTwice), (200, false));
    });

    test('money they gave comes off', () {
      expect(line('500 -200').old, 300);
      expect(line('200 -200').old, 0);
    });

    test('a row without an amount is no second one', () {
      expect(line('100 0').isTwice, isFalse);
    });
  });

  group('what is saved', () {
    test('a new one, with all that is known', () {
      final write = _plan(
        'Name,Phone,Email,GSTIN,Address,Balance\n'
        'Meena Stores,98111 22233,m@x.in,27AAPFU0939F1ZV,Vashi,450\n',
        turned: false,
      ).writes().single;
      expect(write.isNew, isTrue);
      expect(
        (
          write.make['name'],
          write.make['phone'],
          write.make['email'],
          write.make['gstin'],
          write.make['address'],
          write.make['state'],
          write.old,
        ),
        (
          'Meena Stores',
          '9811122233',
          'm@x.in',
          '27AAPFU0939F1ZV',
          'Vashi',
          'Maharashtra',
          450,
        ),
      );
      // JSON has no days, and who wrote it is known when it is written.
      expect(write.make.keys, isNot(contains('createdAt')));
    });

    test('what cannot be a phone or a GSTIN is kept as a note', () {
      final plan = _plan(
        'Name,Phone,GSTIN,Balance\nAsha Rao,12345,ABC,0\n'
        'Mona Das,9811122233,,0\n',
      );
      expect(plan.odd, hasLength(1));
      final make = plan.writes().first.make;
      expect(make['phone'], '');
      expect(make['notes'], 'Phone: 12345\nGSTIN: ABC');
    });

    test('a known one only gets what is missing', () {
      final write = _plan(
        'Name,Phone,Address,Balance\nRamesh,9876543210,Vashi,450\n',
        known: [
          const KnownPerson(
            id: 'r',
            name: 'Ramesh',
            address: 'Nerul',
            supplier: false,
            hidden: true,
          ),
        ],
        turned: false,
      ).writes().single;
      expect(write.isNew, isFalse);
      expect(write.fill, {'phone': '9876543210', 'isActive': true});
      expect(write.old, 450);
    });

    test('what is open in the end: the old book on top of the bills', () {
      PersonLine of(double open, double old, String says) => _plan(
        'Name,Balance\nRamesh,$says\n',
        known: [_has('Ramesh', open: open, old: old)],
        turned: false,
      ).lines.single;
      expect(of(200, 0, '450').openAfter, 650);
      // Set and never added to: 300 stood there from the last list.
      expect(of(500, 300, '450').openAfter, 650);
      final there = of(650, 450, '450');
      expect((there.isThere, there.changes), (true, false));
      expect(of(-50, 0, '450').openAfter, 400);
      expect(of(200, 0, '0').openAfter, 200);
      expect(of(200, 0, '0').changes, isFalse);
    });

    test('without the right to the khata the balance stays out', () {
      final plan = _plan(
        'Name,Balance\nRamesh,450\nMeena,90\n',
        known: [_has('Ramesh')],
        turned: false,
      );
      final writes = plan.writes(mayWriteOld: ({required supplier}) => false);
      expect([for (final w in writes) (w.name, w.old)], [('Meena', null)]);
    });

    test('put right by hand, and left out', () {
      final plan = _plan('Name,Balance\nRamesh,450\nMeena,90\n', turned: false);
      plan.lines[0].isSo(name: 'Ramesh Patil', phone: '9876543210', open: 540);
      plan.lines[1].leftOut = true;
      final write = plan.writes().single;
      expect(
        (write.name, write.phone, write.old),
        ('Ramesh Patil', '9876543210', 540),
      );
      expect(plan.sums, (toGet: 540, toGive: 0));
    });
  });

  test('a title without a heading in a file is nobody', () {
    final list = readSheets([
      openText(
        'Udhaar khata 25 Dec,\nRamesh Patil,450\nMeena Rao,300\n'
        'Sunil Das,90\nTotal,840\n',
      ),
    ], kind: ListKind.people);
    expect(
      [for (final p in list.people) (p.name, p.balance)],
      [('Ramesh Patil', 450), ('Meena Rao', 300), ('Sunil Das', 90)],
    );
    // And it says who owes whom.
    expect(list.isStillOpen, isTrue);
    final titled = readSheets([
      openText('Baki list 25 Dec,\nName,Amount\nRamesh Patil,450\n'),
    ], kind: ListKind.people);
    expect(titled.isStillOpen, isTrue);
    expect(titled.people, hasLength(1));
  });

  test('five thousand people against two thousand of the shop', () {
    final shop = [
      for (var i = 0; i < 2000; i++)
        _has('Customer $i Stores', phone: '98${'$i'.padLeft(8, '0')}'),
    ];
    final csv = StringBuffer('Name,Phone,Balance\n');
    for (var i = 0; i < 5000; i++) {
      csv.write('Customer $i Stores,98${'$i'.padLeft(8, '0')},${i + 1}\n');
    }
    final clock = Stopwatch()..start();
    final plan = _plan('$csv', known: shop, turned: false);
    expect(clock.elapsedMilliseconds, lessThan(4000));
    expect(plan.lines.where((l) => l.known != null), hasLength(2000));
    expect(plan.asking, isEmpty);
  });
}
