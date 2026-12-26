import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/word_match.dart';
import 'package:stock_management/guide/find_page.dart';

FeatureVisibility _sees({
  bool Function(String key)? may,
  FeatureGateState gates = const FeatureGateState(billing: true),
}) => FeatureVisibility(
  permissions: {
    for (final p in AppPermissions.all) p.key: may?.call(p.key) ?? true,
  },
  gates: gates,
);

List<String> _names(
  String typed, {
  FeatureVisibility? vis,
  bool else_ = false,
}) => [
  for (final page in findPages(
    typed,
    vis: vis ?? _sees(),
    isWeb: true,
    elseFound: else_,
  ))
    page.name,
];

void main() {
  // What shop owners type. Ten of the first 36 found nothing at all, though the
  // app can do most of them.
  const first = {
    'salary': 'Expenses',
    'printer': 'Print labels',
    'language': 'Can you speak Hindi?',
    'hindi': 'Can you speak Hindi?',
    'dark': 'Theme',
    'logout': 'Log out',
    'log out': 'Log out',
    'credit note': 'Returns',
    'supplier payment': 'Pay a supplier',
    'opening stock': 'Goods came in',
    'barcode print': 'Print labels',
    'invoice': 'Billing',
    'khata': 'Who owes',
    'udhaar': 'Who owes',
    'password': 'Change password',
    'discount': 'Price lists',
    'upi': 'UPI ID',
    'expiry': 'Expiring soon',
    'return': 'Returns',
    'profit': 'Profit and loss',
    'staff': 'People',
    'low stock': 'Low stock',
    'order': 'To buy',
    'bill': 'Billing',
    'customer': 'Customers',
    'kharcha': 'Expenses',
    'maal aaya': 'Goods came in',
    'theme': 'Theme',
    'estimate': 'Quotations',
    'munafa': 'Profit and loss',
    'aaj ki bikri': 'Sales by item',
    'godown': 'Send to another place',
    'excel': 'Bring your list',
    'ginti': 'Count stock',
  };
  for (final MapEntry(key: typed, value: page) in first.entries) {
    test('"$typed" shows "$page" first', () {
      expect(_names(typed).firstOrNull, page, reason: '${_names(typed)}');
    });
  }

  // These may show others as well, but the right one is among them.
  const among = {
    'credit note': 'Billing',
    'printer': 'The printer does not print. What now?',
    'gst': 'Tax summary',
    'cheque': 'Payments',
    'challan': 'Pack and send',
    'purchase': 'To buy',
    'purchase entry': 'Goods came in',
    'phone number': 'Phone on the bill',
    'big letters': 'Size of the words',
    'backup': 'Take your list out',
    'mrp': 'Change prices',
    'electricity bill': 'Expenses',
    'repair': 'Repairs',
  };
  for (final MapEntry(key: typed, value: page) in among.entries) {
    test('"$typed" shows "$page"', () {
      expect(_names(typed), contains(page));
    });
  }

  test('a part of a word does not come before the word', () {
    // "khata" is in "khatam", which is "finished".
    final names = _names('khata');
    expect(names.first, 'Who owes');
    expect(
      wordScore('khata', name: 'x', alsoCalled: ['baaki khata']),
      greaterThan(wordScore('khata', name: 'x', alsoCalled: ['kab khatam'])),
    );
  });

  test('nothing is guessed when goods or people were found', () {
    final asked = findPages('chai', vis: _sees(), isWeb: true, elseFound: true);
    expect(asked.where((p) => p.guessed), isEmpty);
    expect(_names('gupta', else_: true), isEmpty);
  });

  test('nobody sees what they may not open', () {
    final helper = _sees(may: (key) => key == AppPermissions.viewProducts);
    expect(_names('profit', vis: helper), isNot(contains('Profit and loss')));
    expect(_names('salary', vis: helper), isNot(contains('Expenses')));
    expect(_names('log out', vis: helper), ['Log out']);
  });

  test('what the shop has switched off is not offered', () {
    final small = _sees(
      gates: const FeatureGateState(billing: false, vendors: false),
    );
    expect(_names('invoice', vis: small), isNot(contains('Billing')));
    expect(
      _names('supplier payment', vis: small),
      isNot(contains('Suppliers')),
    );
  });

  test('the beginning of a word is not the word', () {
    expect(_names('logo'), isNot(contains('Log out')));
    expect(_names('log'), contains('Log out'));
  });

  test('nothing for nothing, and for something strange', () {
    expect(_names(''), isEmpty);
    expect(_names('  ?? '), isEmpty);
    expect(_names('qzxv'), isEmpty);
  });
}
