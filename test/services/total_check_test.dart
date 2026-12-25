import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/goods_in.dart';
import 'package:stock_management/services/goods_sums.dart';
import 'package:stock_management/services/total_check.dart';

import '../helpers/pretend_delivery.dart';

LineToCheck it(
  String name,
  int pieces, {
  double? each,
  double? last,
  int box = 1,
  bool inBoxes = false,
  PriceFor per = PriceFor.piece,
  double? rate,
  int? asked,
  int free = 0,
}) => LineToCheck(
  GoodsLine(
    productId: name,
    name: name,
    paid: pieces,
    free: free,
    amount: each == null ? null : GoodsSums.paise(each * pieces),
    taxRate: rate,
  ),
  inBox: box,
  countedInBoxes: inBoxes,
  pricedPer: per,
  lastPrice: last,
  asked: asked,
);

/// Sharma's paper: ₹4,200.
List<LineToCheck> paper() => [
  it('Parle-G', 48, each: 4, box: 24, inBoxes: true, last: 4),
  it('Oil', 12, each: 142, last: 142),
  it('Maggi', 24, each: 12, box: 48, last: 12),
  it('Lux', 72, each: 28, box: 72, inBoxes: true, last: 28),
];

String say(Hunch h, List<LineToCheck> lines) => switch (h) {
  WrongCount(:final index, :final paid, :final slip) =>
    '${lines[index].line.name}: $paid pieces (${slip.name})',
  WrongPrice(:final index, :final amount, :final slip) =>
    '${lines[index].line.name}: ₹${amount / lines[index].line.paid} '
        '(${slip.name})',
  TooMany(:final index, :final twice) =>
    '${lines[index].line.name} ${twice ? 'twice' : 'not on the paper'}',
  LeftOut(:final thing) => '${thing.name} left out',
  Discount(:final amount, :final percent) =>
    'discount $amount${percent == null ? '' : ', $percent%'}',
  OtherCharge(:final amount) => 'extra $amount',
  OtherGst(:final inside, :final rate) =>
    'gst ${inside ? 'inside' : 'at the foot'}${rate == null ? '' : ' $rate%'}',
};

List<String> hunches(
  double total,
  List<LineToCheck> lines, {
  GoodsTax tax = const GoodsTax(),
  List<UsualThing> usual = const [],
}) => [
  for (final h in checkTotal(total, lines, tax, usual: usual).hunches)
    say(h, lines),
];

void main() {
  group('it matches', () {
    for (final total in [4200.0, 4200.4, 4199.0, 4201.0]) {
      test('₹$total', () {
        final check = checkTotal(total, paper(), const GoodsTax());
        expect(check.state, TotalState.right);
        expect(check.hunches, isEmpty);
      });
    }

    test('but not when it is two rupees off', () {
      expect(checkTotal(4202, paper(), const GoodsTax()).state, TotalState.off);
    });

    test('with GST at the foot, each thing at its own rate', () {
      final lines = [
        it('Oil', 12, each: 142, rate: 5),
        it('Surf', 10, each: 60, rate: 18),
        it('Salt', 20, each: 22, rate: 0),
      ];
      const tax = GoodsTax(onBills: true);
      // 1704 + 85.20, 600 + 108, 440: rounded to the rupee.
      expect(checkTotal(2937, lines, tax).state, TotalState.right);
      expect(checkTotal(2937.2, lines, tax).gap, 0);
    });

    test('free and unpaid things cost nothing here', () {
      expect(
        checkTotal(450, [
          it('Biscuit', 10, each: 45, free: 1),
          it('Gift', 0, free: 5),
        ], const GoodsTax()).state,
        TotalState.right,
      );
    });
  });

  group('one line is wrong, and it says which', () {
    // What was typed for one line, and what the first hunch says.
    for (final (what, index, typed, said) in [
      (
        '2 boxes typed as 2 pieces',
        0,
        it('Parle-G', 2, each: 4, box: 24),
        'Parle-G: 48 pieces (boxes)',
      ),
      (
        '24 pieces typed as 24 boxes',
        2,
        it('Maggi', 24 * 48, each: 12, box: 48, inBoxes: true),
        'Maggi: 24 pieces (boxes)',
      ),
      (
        '24 typed as 42',
        2,
        it('Maggi', 42, each: 12, last: 12),
        'Maggi: 24 pieces (swapped)',
      ),
      (
        '12 typed as 120',
        1,
        it('Oil', 120, each: 142, last: 142),
        'Oil: 12 pieces (zero)',
      ),
      (
        '12 typed as 15',
        1,
        it('Oil', 15, each: 142, last: 142),
        'Oil: 12 pieces (digit)',
      ),
      (
        '₹142 typed as ₹124',
        1,
        it('Oil', 12, each: 124, last: 142),
        'Oil: ₹142.0 (lastTime)',
      ),
      (
        '₹12 typed as ₹1200',
        2,
        it('Maggi', 24, each: 1200, last: 12),
        'Maggi: ₹12.0 (point)',
      ),
      (
        'the price of a box typed for a piece',
        0,
        it('Parle-G', 48, each: 96, box: 24, inBoxes: true, last: 4),
        'Parle-G: ₹4.0 (boxes)',
      ),
      (
        'another price than the last time, typed by mistake',
        3,
        it('Lux', 72, each: 23, last: 28),
        'Lux: ₹28.0 (lastTime)',
      ),
      (
        '18 came and 20 are on the paper',
        1,
        it('Oil', 10, each: 142, asked: 12),
        'Oil: 12 pieces (asked)',
      ),
    ]) {
      test(what, () {
        final lines = paper()..[index] = typed;
        expect(hunches(4200, lines).first, said);
      });
    }

    test('a line stands there twice', () {
      final lines = [...paper(), paper()[2]];
      expect(hunches(4200, lines).first, 'Maggi twice');
      final check = checkTotal(4200, lines, const GoodsTax());
      expect((check.hunches.first as TooMany).index, 4);
    });

    test('a line that is not on the paper at all', () {
      final lines = [...paper(), it('Ghee', 3, each: 299.5)];
      expect(hunches(4200, lines), contains('Ghee not on the paper'));
    });

    test('something they always bring is missing on the list', () {
      final lines = paper()..removeAt(2);
      expect(
        hunches(
          4200,
          lines,
          usual: [
            (productId: 'Vim', name: 'Vim', pieces: 12, each: 9.25),
            (productId: 'Maggi', name: 'Maggi', pieces: 24, each: 12),
            (productId: 'Oil', name: 'Oil', pieces: 2, each: 144),
          ],
        ).first,
        'Maggi left out',
      );
    });
  });

  group('nobody typed a price', () {
    List<LineToCheck> counted() => [
      for (final l in paper())
        LineToCheck(
          l.line.copyWith(withoutAmount: true),
          inBox: l.inBox,
          countedInBoxes: l.countedInBoxes,
          lastPrice: l.lastPrice,
        ),
    ];

    test('the total is right: they all cost what they cost before', () {
      final check = checkTotal(4200, counted(), const GoodsTax());
      expect(check.state, TotalState.right);
      expect(check.assumed, {0: 192, 1: 1704, 2: 288, 3: 2016});
    });

    test('one is dearer now, and it says which and how much', () {
      // Oil 149: 84 more. It is seven Maggi too, but nobody miscounts by seven.
      expect(hunches(4284, counted()).first, 'Oil: ₹149.0 (changed)');
    });

    test('where it could be several, they are all named', () {
      // Twelve rupees more: Maggi at 12.50, Parle-G at 4.25, Oil at 143.
      final check = checkTotal(4212, counted(), const GoodsTax());
      expect(
        [for (final h in check.newPrices) say(h, counted())],
        containsAll([
          'Maggi: ₹12.5 (changed)',
          'Parle-G: ₹4.25 (changed)',
          'Oil: ₹143.0 (changed)',
        ]),
      );
      expect(check.newPrices.length, lessThanOrEqualTo(5));
      expect(check.hunches.every((h) => h is WrongPrice), isTrue);
    });

    test('where every price was typed, no new ones are looked for', () {
      expect(checkTotal(4212, paper(), const GoodsTax()).newPrices, isEmpty);
    });

    test('one thing was never bought before: its price is what is left', () {
      final lines = [...counted(), it('Ghee', 3)];
      final check = checkTotal(5094, lines, const GoodsTax());
      expect(check.state, TotalState.unknown);
      expect(check.onePrice, (index: 4, amount: 894));
      final gst = checkTotal(4200 + 894 * 1.05, [
        ...counted(),
        it('Ghee', 3, rate: 5),
      ], const GoodsTax(onBills: true));
      expect(gst.onePrice!.amount, 894);
    });

    test('two of them: nothing can be said, and nothing is', () {
      final check = checkTotal(6000, [
        ...counted(),
        it('Ghee', 3),
        it('Jam', 2),
      ], const GoodsTax());
      expect(check.state, TotalState.unknown);
      expect((check.onePrice, check.withoutPrice), (null, 2));
      expect(check.hunches, isEmpty);
    });

    test('less on the paper than all the others: no price is left', () {
      final check = checkTotal(4000, [
        ...counted(),
        it('Ghee', 3),
      ], const GoodsTax());
      expect(check.onePrice, isNull);
    });
  });

  group('the foot of the paper', () {
    test('GST was added there', () {
      expect(hunches(4410, paper()).first, 'gst at the foot 5.0%');
      expect(hunches(4956, paper()).first, 'gst at the foot 18.0%');
    });

    test('GST is inside of these prices already', () {
      final lines = [
        it('Oil', 12, each: 142, rate: 5),
        it('Surf', 10, each: 60, rate: 18),
      ];
      expect(
        hunches(2304, lines, tax: const GoodsTax(onBills: true)).first,
        'gst inside',
      );
      expect(
        hunches(
          2497,
          lines,
          tax: const GoodsTax(onBills: true, onPaper: true),
        ).first,
        'gst at the foot',
      );
    });

    test('they gave something off', () {
      expect(hunches(4116, paper()), contains('discount 84.0, 2.0%'));
      expect(hunches(4100, paper()), contains('discount 100.0'));
    });

    test('they took something for the van', () {
      final lines = [it('Oil', 12, each: 142), it('Ghee', 2, each: 298.5)];
      expect(hunches(2351, lines), contains('extra 50.0'));
    });
  });

  test('it never says more than two things, nor two about one line', () {
    // 12 of everything at 12: a gap of 24 fits every line in many ways.
    final lines = [
      for (var i = 0; i < 40; i++) it('p$i', 12, each: 12, last: 12, box: 6),
    ];
    final check = checkTotal(40 * 144 + 24, lines, const GoodsTax());
    expect(check.hunches, hasLength(2));
  });

  test('no paper and no list', () {
    expect(checkTotal(0, [], const GoodsTax()).state, TotalState.right);
    expect(checkTotal(500, [], const GoodsTax()).hunches, isEmpty);
    expect(
      checkTotal(0, paper(), const GoodsTax()).state,
      TotalState.off,
      reason: 'nobody typed it: the page does not ask then',
    );
  });

  // Real-looking papers with one slip in each. If somebody changes how hunches
  // are weighed, this says whether they got better or worse.
  group('how often it finds the line, in forty things', () {
    for (final mistake in Mistake.values) {
      test(mistake.name, () {
        final s = score(mistake, things: 40, prices: true, cases: 200);
        expect(s.cases, 200);
        if (mistake == Mistake.dearer) {
          // One new price fits many of forty things.
          expect(s.both, greaterThanOrEqualTo(70));
          expect(s.named, greaterThanOrEqualTo(95));
        } else {
          expect(s.both, greaterThanOrEqualTo(95));
        }
      });
    }
  });

  group('a guess nobody would make is not asked', () {
    test('peanuts at 29.50 do not become peanuts at 77', () {
      // 84 packets of tea were typed as 48.
      final check = checkTotal(2124 + 84 * 95 + 2520, [
        it('peanuts', 72, each: 29.5, last: 28),
        it('tea', 48, each: 95, last: 95),
        it('coffee', 12, each: 210, last: 210),
      ], const GoodsTax());
      expect(check.hunches.single, isA<WrongCount>());
      expect((check.hunches.single as WrongCount).paid, 84);
    });

    test('a figure was lost on the way: 295 became 25', () {
      final check = checkTotal(10 * 295 + 2000, [
        it('ghee', 10, each: 25, last: 290),
        it('salt', 100, each: 20, last: 20),
      ], const GoodsTax());
      final first = check.hunches.first as WrongPrice;
      expect((first.index, first.amount), (0, 2950.0));
    });
  });
}
