import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/audit_log_model.dart';
import 'package:stock_management/utils/audit_words.dart';

/// The owner read "Variance -20" and "Sales order id nDLvBBGBlY2mNzV4Utra" in
/// "Who did what". Each entry is a sentence now.
void main() {
  AuditLogModel entry(
    String action,
    Map<String, dynamic> changes, {
    String about = 'Product',
  }) => AuditLogModel(
    id: 'x',
    action: action,
    entityType: about,
    entityName: 'Something',
    changes: changes,
    timestamp: DateTime(2026, 12, 26),
  );
  String said(
    String action,
    Map<String, dynamic> changes, {
    String about = 'Product',
    bool costs = true,
  }) => auditWords(
    entry(action, changes, about: about),
    symbol: '₹',
    costs: costs,
  ).did;

  test('one sentence for what happened', () {
    for (final (action, changes, words)
        in <(String, Map<String, dynamic>, String)>[
          (
            'register_session_closed',
            {
              'expected': 5033,
              'counted': 5013,
              'variance': -20,
              'invoices': 12,
              'sales': 19776,
            },
            'Counted ₹20 less than there should be, after 12 bills of ₹19,776',
          ),
          (
            'register_session_closed',
            {
              'expected': 500,
              'counted': 500,
              'variance': 0,
              'invoices': 0,
              'sales': 0,
            },
            'Counted ₹500, exactly as it should be',
          ),
          (
            'shipment_dispatched',
            {
              'units': 54,
              'salesOrderId': 'nDLvBBGBlY2mNzV4Utra',
              'carrier': 'City Tempo Service',
            },
            'Sent 54 pcs with City Tempo Service',
          ),
          (
            'stock_in',
            {
              'quantityChange': 1240,
              'location': 'Main Store',
              'reason': '',
              'vendorName': 'Metro Supplies',
            },
            '1,240 pcs came in at Main Store, from Metro Supplies',
          ),
          (
            'stock_out',
            {
              'quantityChange': -3,
              'location': 'Godown',
              'reason': 'For the shop',
              'vendorName': '',
            },
            'Took 3 pcs out of Godown: For the shop',
          ),
          (
            'adjustment',
            {
              'adjustmentDelta': -2,
              'location': 'Main Store',
              'reason': 'Counted',
            },
            'Counted 2 pcs less at Main Store: Counted',
          ),
          (
            'counter_sale',
            {
              'number': 'INV-0017',
              'total': 708.5,
              'items': 1,
              'soldBy': 'Ravi',
            },
            'Sold 1 thing for ₹708.50',
          ),
          (
            'counter_refund',
            {
              'number': 'CN-1',
              'total': 200,
              'moneyBack': 200,
              'method': 'cash',
              'restocked': true,
              'reason': 'Too small',
            },
            'Goods came back, ₹200 given back in cash: Too small',
          ),
          (
            'payment_way_changed',
            {'amount': 500, 'before': 'cash', 'after': 'upi'},
            'Changed how ₹500 was paid: Cash → UPI',
          ),
          (
            'supplier_took_back',
            {
              'returnId': 'took_nDLvBBGBlY2mNzV4Utra',
              'pieces': 5,
              'gave': 'less',
              'amount': 240,
            },
            'Took 5 pcs back, they take ₹240 off what you owe',
          ),
          (
            'goods_came_in',
            {'things': 3, 'pieces': 60, 'broken': 2, 'total': 4200},
            '60 pcs of 3 things came in, 2 broken, bill of ₹4,200',
          ),
          (
            'close_place',
            {'to': 'Main Store'},
            'Closed. The goods went to Main Store',
          ),
          (
            'rights_updated',
            {'allowed': 'See reports', 'stopped': 'Delete bills'},
            'May now: See reports. May not any more: Delete bills',
          ),
          (
            'list_taken_back',
            {'out': 12, 'asBefore': 3},
            'Took this list back: 12 are gone, 3 are as before',
          ),
          (
            'service_job_awaitingParts',
            {'from': 'received', 'to': 'awaitingParts', 'billable': 0},
            'This job is now: Waiting for parts',
          ),
        ]) {
      expect(said(action, changes), words, reason: action);
    }
    expect(
      said('money_taken', {
        'receiptId': 'r1',
        'amount': 5033,
        'left': 0,
      }, about: 'Customer'),
      'Gave you ₹5,033, all paid now',
    );
    expect(
      said('money_taken', {
        'receiptId': 'r1',
        'amount': 500,
        'left': 1200,
        'letGo': 3,
      }, about: 'Vendor'),
      'Got ₹500, ₹3 was let go, ₹1,200 is left to pay',
    );
  });

  test('what the shop pays is not for everybody', () {
    for (final (action, changes) in <(String, Map<String, dynamic>)>[
      (
        'landed_cost_applied',
        {'charges': 1240, 'lines': 3, 'upliftPercent': 4.2},
      ),
      ('goods_came_in', {'things': 3, 'pieces': 60, 'total': 1240}),
      ('supplier_bill', {'party': 'Metro', 'total': 1240, 'products': 'Tea'}),
      (
        'requisition_approved',
        {'estimatedTotal': 1240, 'lines': 2, 'note': ''},
      ),
      (
        'requisition_converted',
        {'purchaseOrderId': 'x', 'lines': 2, 'totalAmount': 1240},
      ),
      (
        'supplier_gave',
        {'returnId': 'r', 'pieces': 5, 'gave': 'money', 'amount': 1240},
      ),
    ]) {
      expect(said(action, changes), contains('1,240'), reason: action);
      final hidden = auditWords(
        entry(action, changes),
        symbol: '₹',
        costs: false,
      );
      expect(
        '${hidden.did} ${hidden.more}',
        isNot(contains('240')),
        reason: action,
      );
    }
  });

  test('an entry nobody here knows still says what is in it', () {
    final words = auditWords(
      entry('something_new', {
        'howMany': 3,
        'salesOrderId': 'nDLvBBGBlY2mNzV4Utra',
        'isLoud': true,
        'empty': '',
      }),
      symbol: '₹',
      costs: true,
    );
    expect(words.did, 'Something new');
    // The address of a paper in the database says nothing to anybody.
    expect(words.more, [('How many', '3'), ('Is loud', 'Yes')]);
  });

  test('every action the app writes has its sentence', () {
    final written = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final code = file.readAsStringSync();
      if (!code.contains('auditLogs') && !code.contains('AuditLog')) continue;
      for (final m in RegExp(
        r"action: (?:[\w.() ]+ \? )?'([a-z_]+)'(?:\s*: '([a-z_]+)')?",
      ).allMatches(code)) {
        written.addAll([
          for (final i in [1, 2])
            if (m[i] != null) m[i]!,
        ]);
      }
      for (final m in RegExp(
        r"_log(?:In)?\(\s*(?:\w+,\s*)?(?:actor,\s*)?'([a-z_]+)'",
      ).allMatches(code)) {
        written.add(m[1]!);
      }
    }
    expect(
      written,
      containsAll(['stock_in', 'rename_place', 'money_taken', 'transfer']),
    );
    for (final action in written) {
      expect(
        said(action, const {}),
        isNot(plainWordsOf(action)),
        reason: 'give $action a sentence in audit_words.dart',
      );
    }
  });
}
