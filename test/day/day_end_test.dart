import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/day_closing_model.dart';
import 'package:stock_management/models/invoice_model.dart';
import 'package:stock_management/services/day_end.dart';
import 'package:stock_management/services/shop_money.dart';

import 'day_test_app.dart';

DateTime _at(int hour, [int minute = 0, int daysAgo = 0]) =>
    DayShop.at(hour, minute, daysAgo);

void main() {
  test('until four in the morning it is still the evening before', () {
    expect(dayToClose(DateTime(2026, 12, 25, 21)), DateTime(2026, 12, 25));
    expect(dayToClose(DateTime(2026, 12, 26, 0, 30)), DateTime(2026, 12, 25));
    expect(dayToClose(DateTime(2026, 12, 26, 3, 59)), DateTime(2026, 12, 25));
    expect(dayToClose(DateTime(2026, 12, 26, 4)), DateTime(2026, 12, 26));
    expect(dayToClose(DateTime(2027, 1, 1, 1)), DateTime(2026, 12, 31));
  });

  group('when the shop thinks of closing', () {
    int from(List<InvoiceModel> bills) =>
        closingFrom(bills, now: DayShop.evening);

    test('is seven while there is little to learn from', () {
      expect(from(const []), 19 * 60);
      expect(from([DayShop.bill('1', 10, on: _at(22, 0, 1))]), 19 * 60);
    });

    test('is half an hour before the last bill of most evenings', () {
      final bills = [
        for (var ago = 1; ago <= 9; ago++) ...[
          DayShop.bill('m$ago', 10, on: _at(10, 0, ago)),
          DayShop.bill('e$ago', 10, on: _at(21, 40, ago)),
        ],
        // One evening ran late, and today does not count yet.
        DayShop.bill('late', 10, on: _at(23, 50, 3)),
        DayShop.bill('now', 10, on: _at(12)),
        // Typed in later, with a day and no hour.
        DayShop.bill('typed', 10, on: _at(0, 0, 2)),
      ];
      expect(from(bills), 21 * 60 + 10);
      expect(isEvening(DateTime(2026, 12, 25, 21, 5), from(bills)), isFalse);
      expect(isEvening(DateTime(2026, 12, 25, 21, 10), from(bills)), isTrue);
      expect(isEvening(DateTime(2026, 12, 26, 1), from(bills)), isTrue);
      expect(isEvening(DateTime(2026, 12, 26, 5), from(bills)), isFalse);
    });

    test(
      'knows a shop that sells past midnight, and one that shuts at two',
      () {
        final night = [
          for (var ago = 1; ago <= 5; ago++)
            DayShop.bill('$ago', 10, on: _at(1, 0, ago - 1)),
        ];
        expect(from(night), 23 * 60 + 30);
        final noon = [
          for (var ago = 1; ago <= 5; ago++)
            DayShop.bill('$ago', 10, on: _at(14, 0, ago)),
        ];
        expect(from(noon), 13 * 60 + 30);
      },
    );
  });

  group('small notes for tomorrow', () {
    DayClosing evening(Map<int, int> pad) =>
        DayClosing(day: DateTime(2026, 12, 20), counted: 1, pad: pad);

    test('nobody is told to bring notes that were not counted', () {
      expect(notesToBring(const {}), isEmpty);
    });

    test('at first, less than five is few', () {
      expect(notesToBring(const {500: 2, 10: 4, 20: 5}), [10, 50]);
    });

    test('later, less than half of the usual is few', () {
      final before = [
        for (var i = 0; i < 4; i++) evening(const {10: 40, 20: 6, 50: 10}),
      ];
      expect(notesToBring(const {10: 19, 20: 3, 50: 9}, before: before), [10]);
      expect(notesToBring(const {10: 20, 20: 2, 50: 4}, before: before), [
        20,
        50,
      ]);
    });
  });

  test('what could stay: as last time first, and only what is there', () {
    expect(staysToOffer(6340, last: 1500), [1500, 500, 1000, 2000]);
    expect(staysToOffer(6340, last: 2000), [2000, 500, 1000, 5000]);
    expect(staysToOffer(800, last: 2000), [500]);
    expect(staysToOffer(300), isEmpty);
  });

  final day = DateTime(2026, 12, 25);
  final bills = [
    DayShop.bill('1', 1000, on: _at(10), customer: 'a'),
    DayShop.bill('2', 450, on: _at(11), ways: const {}, customer: 'Ramesh'),
    DayShop.bill('3', 300, on: _at(12), ways: {'upi': 100}, customer: 'Ramesh'),
    DayShop.bill('4', 60, on: _at(13), type: InvoiceType.creditNote),
    DayShop.bill('5', 999, on: _at(13), type: InvoiceType.purchase),
    DayShop.bill('6', 700, on: _at(9, 0, 4), paidOn: _at(14)),
    DayShop.bill('7', 5000, on: _at(9, 0, 1)),
    DayShop.bill('8', 80, on: _at(15)).copyWith(status: InvoiceStatus.draft),
  ];

  test('the facts of a day', () {
    final facts = DayFacts.of(
      day,
      bills: bills,
      money: shopMoney(bills: bills),
    );
    expect((facts.sold, facts.bills), (1690, 3));
    expect(facts.onCredit, 650);
    // Two bills, one person.
    expect(facts.creditPeople, 1);
    expect(facts.credit.map((b) => b.id), ['2', '3']);
    expect(facts.ways, {'cash': 1640, 'upi': 100});
  });

  test('bills after closing are told, and nothing else', () {
    final closing = DayClosing(day: day, closedAt: _at(11, 30));
    expect(soldAfter(closing, bills), (1, 300));
    expect(soldAfter(DayClosing(day: day), bills), (0, 0));
    // Goods for 60 came back at 1, and a supplier's bill is none of this.
    expect(cameBackAfter(closing, bills), 60);
    expect(cameBackAfter(DayClosing(day: day, closedAt: _at(14)), bills), 0);
    expect(cameBackAfter(DayClosing(day: day), bills), 0);
  });

  group('the card', () {
    final closing = DayClosing(
      day: day,
      closedAt: _at(21, 40),
      sold: 18240.02,
      bills: 63,
      onCredit: 1250,
      creditPeople: 3,
      ways: const {'cash': 9310, 'upi': 7680, 'card': 0},
      counted: 6350,
      shouldBe: 6350,
      bring: const [10, 20],
    );

    test('is what the family reads', () {
      expect(
        dayMessage(closing, shop: 'Gupta Kirana', symbol: '₹'),
        '*Gupta Kirana*\n'
        'Fri, 25 Dec\n'
        '\n'
        'Sold ₹18,240 (63 bills)\n'
        'Received: Cash ₹9,310, UPI ₹7,680\n'
        'On credit: ₹1,250 (3 people)\n'
        'Cash counted: right\n'
        'Tomorrow: bring ₹10 and ₹20 notes',
      );
    });

    test('is written in Hindi for those who write in Hindi', () {
      expect(
        dayMessage(closing, shop: 'Gupta Kirana', symbol: '₹', hindi: true),
        '*Gupta Kirana*\n'
        'Fri, 25 Dec\n'
        '\n'
        'Bikri ₹18,240 (63 bill)\n'
        'Mila: Cash ₹9,310, UPI ₹7,680\n'
        'Udhaar: ₹1,250 (3 log)\n'
        'Cash gina: sahi\n'
        'Kal ₹10 aur ₹20 ke note lane hain',
      );
      expect(
        daySpoken(closing, shop: 'Gupta Kirana', hindi: true),
        'आज की बिक्री 18,240 रुपये, 63 बिल। 1,250 रुपये उधार। कैश सही है। '
        'कल 10 और 20 के नोट लाने हैं। शुभ रात्रि।',
      );
    });

    test('says what is, when the cash does not match', () {
      String cash({double? counted, double? shouldBe}) => dayCard(
        DayClosing(day: day, bills: 1, counted: counted, shouldBe: shouldBe),
        symbol: '₹',
      ).last;
      expect(cash(counted: 6340, shouldBe: 6350), 'Cash counted: ₹10 short');
      expect(cash(counted: 6400, shouldBe: 6350), 'Cash counted: ₹50 too much');
      expect(cash(counted: 6350, shouldBe: 6350.4), 'Cash counted: right');
      // The first count has nothing to be held against.
      expect(cash(counted: 6340), 'Cash counted: ₹6,340');
      expect(cash(), 'Sold ₹0 (1 bill)');
    });

    test('of a day without a sale', () {
      expect(dayCard(DayClosing(day: day), symbol: '₹'), ['No bills today']);
    });

    test('never says the profit', () {
      final text = dayMessage(closing, shop: 'x', symbol: '₹').toLowerCase();
      for (final word in ['profit', 'earned', 'kept']) {
        expect(text, isNot(contains(word)));
      }
    });

    test('can be heard', () {
      expect(
        daySpoken(closing, shop: 'Gupta Kirana'),
        'Gupta Kirana. Today you sold 18,240 rupees, in 63 bills. '
        '1,250 rupees were on credit. The cash is right. '
        'Tomorrow bring 10 and 20 rupee notes. Good night.',
      );
    });
  });
}
