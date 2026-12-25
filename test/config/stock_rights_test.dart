import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/utils/stock_rights.dart';

/// The app asks for a right before it saves, the database when it saves. If the
/// two lists differ, somebody types a whole bill and it is refused at the end, or
/// is told to ask the owner for what they may do.
void main() {
  final rules = File('firestore.rules').readAsStringSync();

  Set<String> firstMapAfter(String start) {
    final from = rules.indexOf(start);
    expect(from, greaterThan(0), reason: start);
    final open = rules.indexOf('hasAnyPermission(companyId, {', from);
    return {
      for (final match in RegExp(
        "'(can[A-Za-z]+)': true",
      ).allMatches(rules.substring(open, rules.indexOf('}', open))))
        match[1]!,
    };
  }

  test('who may write goods in and out is the same as in the rules', () {
    final inRules = firstMapAfter('match /transactions/{transactionId}');
    expect({...inRules, AppPermissions.processReturns}, stockRights.toSet());
    // For returns the rules have a line of their own.
    expect(
      rules,
      contains(
        "(lineTypeIn(['stock_in', 'stock_out', 'damage']) &&\n"
        "            hasPermission(companyId, 'canProcessReturns'))",
      ),
    );
  });

  test(
    'who may write on the pile for a supplier is the same as in the rules',
    () {
      expect(
        firstMapAfter('function movesGoods(companyId)'),
        pileRights.toSet(),
      );
      // Each of them may also move the goods themselves.
      expect(
        firstMapAfter('match /products/{productId}'),
        containsAll(pileRights),
      );
    },
  );

  test('whoever may do that may also say that a thing is finished', () {
    final products = firstMapAfter('match /products/{productId}');
    expect(products, containsAll(stockRights));
  });
}
