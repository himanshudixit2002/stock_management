import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/home_actions.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/screens/ai/actions/nova_open.dart';

/// Every name a feature had in the menu, or its page at the top, before the one
/// it has now. Whoever learned one of these still types it and says it.
const _oldNames = {
  'stockOut': ['Stock Out'],
  'categories': ['Categories', 'Companies', 'Locations'],
  'whereIsIt': ['Warehouse Zones'],
  'adjust': ['Adjust', 'Adjust Stock'],
  'hold': ['Hold Stock', 'Stock Hold', 'Keep stock aside'],
  'release': ['Release Hold', 'Release Held Stock', 'Free or send'],
  'stockHolds': ['Stock Holds', 'Hold Dashboard'],
  'purchaseOrders': [
    'Purchase Orders',
    'Buy again',
    'Reorder',
    'Reorder Suggestions',
  ],
  'stockForecast': ['Future sales', 'Stock Forecast'],
  'stockTake': ['Stock Take', 'Stock Takes', 'Stock counts'],
  'boms': ['Bills of Materials', 'Bill of materials', 'BOM'],
  'billingReports': ['Billing Reports'],
  'batchTracking': ['Batch Tracking'],
  'abcAnalysis': ['ABC Analysis'],
  'deadStock': ['Dead Stock'],
  'priceHistory': ['Price History', 'Price changes'],
  'dayBook': ['Day Book & Cash'],
  'transactionHistory': ['Full History'],
  'dashboard': ['Dashboard'],
  'goodsCame': ['Goods that came'],
  'valuationTrends': ['Inventory Valuation'],
  'stockLedger': ['Stock Ledger'],
  'aging': ['Ageing', 'Late payments', 'Credit Control'],
  'requisitions': ['Requisitions'],
  'vendorScorecard': ['Vendor Scorecard'],
  'variantGenerator': ['Product Variants'],
  'shopScan': ['List my shop'],
  'excelImport': ['Import from Excel', 'Update from Excel'],
  'userManagement': ['User Management', 'Special permissions'],
  'roles': ['Roles', 'Roles & permissions'],
};

/// Pages that are a part of another one now: their old name, their id, and the page
/// they went into.
const _joined = [
  ('Payments', 'paymentsLedger', 'dayBook'),
  ('Register Shifts', 'registerSessions', 'dayBook'),
  ('Activity Timeline', 'activityTimeline', 'transactionHistory'),
];

/// What a shopkeeper calls some of them.
const _shopWords = {
  'categories': ['brands', 'godown', 'dukaan sajao', 'जगह'],
  'whereIsIt': ['kahan hai', 'rack number', 'कहाँ है'],
  'adjust': ['stock theek karo', 'स्टॉक ठीक'],
  'transfer': ['maal bhejo', 'move stock', 'माल भेजो'],
  'transferOrders': ['in transit', 'raste mein'],
  'hold': ['alag rakho', 'booking', 'अलग रखो'],
  'release': ['chhod do', 'unhold'],
  'stockHolds': ['alag rakha maal', 'reserved stock'],
  'purchaseOrders': ['maal mangwana', 'buying list', 'माल मंगाओ'],
  'stockForecast': ['kitne din chalega', 'कितने दिन चलेगा'],
  'aging': ['udhaar', 'khata', 'baaki', 'उधार'],
  'stockTake': ['ginti', 'stock audit', 'गिनती'],
  'boms': ['formula', 'raw material', 'kaccha maal', 'कच्चा माल'],
  'excelImport': ['tally', 'vyapar', 'whatsapp', 'rate list', 'सूची लाओ'],
  'userManagement': ['staff', 'helper', 'password', 'चाबी'],
};

/// The page behind each renamed feature.
const _pages = {
  'stockOut': 'stock/stock_out_screen.dart',
  'categories': 'shelves/shelves_screen.dart',
  'whereIsIt': 'shelves/where_is_it_screen.dart',
  'adjust': 'stock/stock_adjustment_screen.dart',
  'hold': 'stock/tie_slip_screen.dart',
  'stockHolds': 'stock/kept_aside_screen.dart',
  'purchaseOrders': 'buying/to_buy_screen.dart',
  'boms': 'manufacturing/bom_list_screen.dart',
  'billingReports': 'billing/billing_reports_screen.dart',
  'stockTake': 'inventory/stock_take_list_screen.dart',
  'stockForecast': 'inventory/stock_forecast_screen.dart',
  'transactionHistory': 'stock/transaction_history_screen.dart',
  'lowStock': 'stock/low_stock_screen.dart',
  'transfer': 'transfers/send_parcel_screen.dart',
  'transferOrders': 'transfers/parcel_list_screen.dart',
  'damage': 'stock/damage_report_screen.dart',
  'userManagement': 'users/people_screen.dart',
  'roles': 'users/jobs_screen.dart',
  'batchTracking': 'batches/batch_list_screen.dart',
  'abcAnalysis': 'reports/abc_analysis_screen.dart',
  'deadStock': 'reports/dead_stock_screen.dart',
  'priceHistory': 'products/what_changed_screen.dart',
  'dayBook': 'reports/day_book_screen.dart',
  'closeDay': 'day/close_day_screen.dart',
  'goodsCame': 'goods_in/deliveries_screen.dart',
  'valuationTrends': 'reports/valuation_trends_screen.dart',
  'aging': 'credit/who_owes_screen.dart',
  'requisitions': 'requisitions/requisition_list_screen.dart',
  'vendorScorecard': 'reports/vendor_scorecard_screen.dart',
  'variantGenerator': 'products/variant_generator_screen.dart',
  'excelImport': 'excel/bring_list_screen.dart',
};

final _owner = FeatureVisibility(
  permissions: AppPermissions.allTrue(),
  gates: const FeatureGateState(billing: true),
);

String _name(String id) => FeatureMap.getById(id)!.label;

void main() {
  test('the menu says what the page says', () {
    for (final MapEntry(key: id, value: path) in _pages.entries) {
      final source = File('lib/screens/$path').readAsStringSync();
      expect(
        source,
        matches(
          RegExp("title: (?:const )?(?:Text\\()?'${RegExp.escape(_name(id))}'"),
        ),
        reason:
            '"${_name(id)}" opens $path, and that page calls itself something '
            'else',
      );
    }
  });

  test('a block on Home has the name of the menu', () {
    for (final action in HomeActionsRegistry.allActions) {
      final name = _name(action.featureId);
      if (action.id == 'shopScan') {
        // Too long for a block, so some of its words are left out.
        expect(name.split(' '), containsAll(['by', 'video']));
        expect(action.label, 'Add by video');
        continue;
      }
      if (action.id == 'transfer') {
        expect(name, 'Send to another place');
        expect(action.label, 'To another place');
        continue;
      }
      expect(action.label, name, reason: action.id);
    }
  });

  test('no two features share a name, or live on under an old one', () {
    final names = [for (final e in FeatureMap.all) e.label.toLowerCase()];
    expect(names.toSet(), hasLength(names.length));
    for (final old in _oldNames.values.expand((n) => n)) {
      expect(names, isNot(contains(old.toLowerCase())));
      expect([
        for (final p in AppPermissions.all) p.label.toLowerCase(),
      ], isNot(contains(old.toLowerCase())));
    }
  });

  test('search finds a page by every name it had', () {
    for (final MapEntry(key: id, value: names) in _oldNames.entries) {
      for (final name in names) {
        // Four is what the search page shows before one asks for more.
        final hits = _owner.searchFeatures(name, limit: 4);
        expect(hits.map((e) => e.id), contains(id), reason: name);
      }
    }
  });

  test('search knows what a shopkeeper calls them', () {
    for (final MapEntry(key: id, value: words) in _shopWords.entries) {
      for (final said in words) {
        final hits = _owner.searchFeatures(said, limit: 4);
        expect(hits.map((e) => e.id), contains(id), reason: said);
      }
    }
  });

  test('Nova opens a page by every name it had', () {
    for (final MapEntry(key: id, value: names) in _oldNames.entries) {
      for (final name in names) {
        // Exactly one: said aloud, Nova only opens what she is sure about.
        final found = NovaOpen.match('open ${name.toLowerCase()}');
        expect(found?.map((s) => s.id), [id], reason: name);
      }
    }
    for (final said in ['ginti kholo', 'stock ginti kholo']) {
      expect(NovaOpen.match(said)?.map((s) => s.id), ['stockTake']);
    }
  });

  test('Nova is not sure where she was not sure before', () {
    // A name for one page must not swallow what others are asked for by.
    expect(NovaOpen.match('open order')?.map((s) => s.id), [
      'purchaseOrders',
      'createPurchaseOrder',
      'createSalesOrder',
    ]);
    expect(NovaOpen.match('open reports'), isEmpty);
    expect(NovaOpen.match('open karo'), isEmpty);
    expect(NovaOpen.match('open stock')!.length, greaterThan(4));
  });

  test('other names belong to features that exist', () {
    for (final id in [..._oldNames.keys, ..._shopWords.keys]) {
      expect(FeatureVisibility.otherNamesOf(id), isNotEmpty, reason: id);
    }
    expect(FeatureVisibility.otherNamesOf('nothing'), isEmpty);
  });

  group('a page that has become a part of another one', () {
    FeatureVisibility only(Set<String> rights) => FeatureVisibility(
      permissions: {for (final key in rights) key: true},
      gates: const FeatureGateState(billing: true),
    );

    test('is found by its old name on the page it went into', () {
      for (final (name, id, page) in _joined) {
        final hits = _owner.searchFeatures(name).map((e) => e.id);
        expect(hits, contains(page), reason: name);
        expect(hits, isNot(contains(id)), reason: name);
      }
    });

    test('keeps its address, its switch and its right', () {
      for (final (name, id, page) in _joined) {
        final entry = FeatureMap.getById(id)!;
        expect(entry.partOf, page);
        expect(FeatureMap.getById(page), isNotNull);
        expect(_owner.allows(entry), isTrue, reason: name);
        expect(NovaOpen.match('open $name')?.single.route, entry.route);
        final hidden = FeatureVisibility(
          permissions: AppPermissions.allTrue(),
          gates: FeatureGateState(billing: true, hiddenFeatures: {id}),
        );
        expect(hidden.allowsId(id), isFalse, reason: name);
      }
    });

    test('has a line of its own only where the other page is closed', () {
      final payments = FeatureMap.getById('paymentsLedger')!;
      expect(_owner.lists(payments), isFalse);
      final helper = only({AppPermissions.viewInvoices});
      expect(helper.lists(payments), isTrue);
      expect(
        helper.searchFeatures('payments').map((e) => e.id),
        contains('paymentsLedger'),
      );
      expect(only(const {}).lists(payments), isFalse);
    });
  });
}
