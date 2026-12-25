import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/demand.dart';

/// The examples the server is held to as well (`rag_backend/demand.py`).
final Map<String, dynamic> _shared = jsonDecode(
  File('rag_backend/demand_cases.json').readAsStringSync(),
);

void main() {
  group('the same as on the server:', () {
    for (final one in (_shared['cases'] as List).cast<Map<String, dynamic>>()) {
      test(one['name'] as String, () {
        final days = Demand.daysOf(
          {
            for (final [ago, sold, change] in one['moves'] as List)
              ago as int: (sold as int, change as int),
          },
          onHand: one['on_hand'] as int,
          daysKnown: one['days_known'] as int,
        );
        final free = (one['on_hand'] as int) - (one['held'] as int);
        final got = Demand.judge(
          days.sold,
          days.hadStock,
          free < 0 ? 0 : free,
          leadDays: one['lead_days'] as int,
          limit: one['limit'] as int,
          usualLimit: one['usual_limit'] as int,
          onTheWay: one['on_the_way'] as int,
          pack: one['pack'] as int,
        );
        final want = one['want'] as Map<String, dynamic>;
        expect(got.perDay, closeTo(want['per_day'] as num, 1e-5));
        expect(got.daysLeft, want['days_left'], reason: 'days left');
        expect(got.buyAt, want['buy_at'], reason: 'buy at');
        expect(got.buyNow, want['buy_now'], reason: 'buy now');
        expect(got.quantity, want['quantity'], reason: 'quantity');
      });
    }

    test('how many are enough', () {
      final rows = _shared['enough_for'] as List;
      expect(rows, isNotEmpty);
      for (final [mean, variance, share, units] in rows) {
        expect(
          Demand.enoughFor(
            (mean as num).toDouble(),
            (variance as num).toDouble(),
            share as double,
          ),
          units,
          reason: '$mean, $variance, $share',
        );
      }
    });
  });

  test('a day with an empty shelf is not a day without buyers', () {
    // Four a day until it ran out five days ago.
    final days = Demand.daysOf(
      {for (var ago = 6; ago <= 15; ago++) ago: (4, -4)},
      onHand: 0,
      daysKnown: 15,
    );
    expect(days.sold.take(6), [0, 0, 0, 0, 0, 4]);
    expect(days.hadStock.take(6), [false, false, false, false, false, true]);
    expect(Demand.judge(days.sold, days.hadStock, 0).perDay, closeTo(4, 1e-9));
  });

  test('looks no further back than there is anything to see', () {
    expect(Demand.daysOf({}, onHand: 5, daysKnown: -3).sold, isEmpty);
    expect(Demand.daysOf({}, onHand: 5, daysKnown: 0).sold, isEmpty);
    expect(
      Demand.daysOf({}, onHand: 5, daysKnown: 5000).sold,
      hasLength(Demand.lookBackDays),
    );
  });
}
