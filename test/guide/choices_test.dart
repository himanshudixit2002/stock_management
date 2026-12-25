import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/guide/choices.dart';

void main() {
  List<String> said({
    bool empty = true,
    bool named = false,
    bool billed = false,
    bool old = false,
  }) => [
    for (final choice in Choices.now(
      FeatureVisibility(
        permissions: AppPermissions.allTrue(),
        gates: const FeatureGateState(billing: true),
      ),
      empty: empty,
      namedOnBills: named,
      hasBills: billed,
      knewOldNames: old,
    ))
      choice.say.en,
  ];

  test('the first day: what an empty shop needs', () {
    expect(said(), [
      'Add my products',
      'Fit the app to my shop',
      'Make my first bill',
      'My shop name on bills',
      'New goods came',
      'Add a helper',
    ]);
  });

  test('what is done is not offered again', () {
    final later = said(named: true, billed: true);
    expect(later, hasLength(6));
    expect(later, isNot(contains('Make my first bill')));
    expect(later, isNot(contains('My shop name on bills')));
    expect(later, contains('I want to make a bill'));
  });

  test('a shop at work: every day, and the name while it is missing', () {
    expect(
      said(empty: false, named: true, billed: true).first,
      'New goods came',
    );
    expect(said(empty: false).first, 'My shop name on bills');
    expect(said(empty: false, old: true).last, contains('Stock In'));
  });
}
