import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/feature_access.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/home_actions.dart';
import 'package:stock_management/config/shop_type_presets.dart';

FeatureGateState _gates(Set<String> needs, {bool? billing}) => FeatureGateState(
  billing: billing ?? needs.contains('billing'),
  barcode: needs.contains('barcode'),
  vendors: needs.contains('suppliers'),
  hiddenFeatures: BusinessNeeds.hiddenFeaturesFor(needs),
);

void main() {
  test('every switchable feature belongs to one need or to the basics', () {
    // A feature in neither has no switch in Settings and never comes back once
    // hidden; one in two needs would be hidden by either.
    for (final feature in FeatureMap.switchable) {
      final owners = [
        for (final need in BusinessNeeds.all)
          if (need.features.contains(feature.id)) need.id,
        if (BusinessNeeds.alwaysOn.contains(feature.id)) 'alwaysOn',
      ];
      expect(owners, hasLength(1), reason: '${feature.id}: $owners');
    }
  });

  test('needs name only real features, needs and gates', () {
    final switchable = {for (final e in FeatureMap.switchable) e.id};
    for (final need in BusinessNeeds.all) {
      expect(switchable, containsAll(need.features), reason: need.id);
      for (final id in need.requires) {
        expect(BusinessNeeds.byId(id), isNotNull, reason: need.id);
      }
      expect(need.question, endsWith('?'), reason: need.id);
      // Longer ones are cut off beside a switch on a 360 px phone.
      expect(need.title.length, lessThanOrEqualTo(24), reason: need.title);
    }
  });

  test('the assistant and the app share one vocabulary', () {
    final vocab =
        jsonDecode(File('rag_backend/setup_vocab.json').readAsStringSync())
            as Map<String, dynamic>;
    expect((vocab['needs'] as Map).keys.toSet(), {
      for (final need in BusinessNeeds.all) need.id,
    });
    expect((vocab['business_types'] as Map).keys.toSet(), {
      for (final preset in kShopTypePresets) preset.id,
    });
    expect(
      {
        for (final MapEntry(:key, :value) in (vocab['requires'] as Map).entries)
          key: (value as List).toSet(),
      },
      {
        for (final need in BusinessNeeds.all)
          if (need.requires.isNotEmpty) need.id: need.requires.toSet(),
      },
    );
  });

  test(
    'a need brings what it relies on, and takes along what relies on it',
    () {
      expect(BusinessNeeds.withRequirements(['till_shifts']), {
        'till_shifts',
        'counter',
        'billing',
      });
      expect(
        BusinessNeeds.without({
          'billing',
          'counter',
          'credit',
          'expiry',
        }, 'billing'),
        {'expiry'},
      );
      expect(BusinessNeeds.withRequirements(['not_yet_known']), isEmpty);
    },
  );

  test('what is saved for a set of needs reads back as the same set', () {
    for (final preset in kShopTypePresets) {
      final needs = BusinessNeeds.withRequirements(preset.needs);
      expect(BusinessNeeds.activeIn(_gates(needs)), needs, reason: preset.id);
    }
  });

  test('a need is off while its workspace switch is off', () {
    final active = BusinessNeeds.activeIn(
      _gates({'billing', 'counter', 'credit'}, billing: false),
    );
    expect(active, isNot(contains('billing')));
    // These cannot work without bills, whatever their own screens say.
    expect(active, isNot(contains('counter')));
    expect(active, isNot(contains('credit')));
  });

  group('changing one need', () {
    test('keeps a screen that was hidden by hand', () {
      final before = _gates({'billing', 'suppliers'});
      final current = FeatureGateState(
        billing: true,
        barcode: before.barcode,
        vendors: true,
        hiddenFeatures: {...before.hiddenFeatures, 'returns', 'dashboard'},
      );
      final hidden = BusinessNeeds.hiddenFeaturesFor({
        'billing',
        'suppliers',
        'repairs',
      }, current: current);
      expect(hidden, containsAll(['returns', 'dashboard']));
      expect(hidden, isNot(contains('serviceJobs')));
      expect(hidden, isNot(contains('invoices')));
    });

    test('shows every screen of a need that was off', () {
      final hidden = BusinessNeeds.hiddenFeaturesFor({
        'expenses',
      }, current: _gates({}));
      expect(hidden, isNot(contains('expenses')));
    });
  });

  test('whoever makes bills has a day book, and may still hide it', () {
    expect(
      _gates({'billing'}).hiddenFeatures,
      isNot(anyOf(contains('dayBook'), contains('closeDay'))),
    );
    // Hidden before there was a diary: it stays hidden, until somebody asks.
    final before = _gates({'billing'});
    final hidden = BusinessNeeds.hiddenFeaturesFor(
      {'billing', 'expenses'},
      current: FeatureGateState(
        billing: true,
        hiddenFeatures: {...before.hiddenFeatures, 'dayBook'},
      ),
    );
    expect(hidden, contains('dayBook'));
    expect(hidden, isNot(contains('expenses')));
  });

  test('home shortcuts are real and lead with selling', () {
    for (final preset in kShopTypePresets) {
      final ids = BusinessNeeds.homeActionsFor(
        BusinessNeeds.withRequirements(preset.needs),
      );
      expect(ids.toSet(), hasLength(ids.length), reason: preset.id);
      for (final id in ids) {
        expect(HomeActionsRegistry.getById(id), isNotNull, reason: id);
      }
    }
    expect(
      BusinessNeeds.homeActionsFor({'billing', 'counter'}).first,
      'fastPos',
    );
    expect(
      BusinessNeeds.homeActionsFor({'locations'}),
      isNot(contains('invoices')),
    );
  });
}
