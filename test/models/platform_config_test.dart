import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/services/platform_log.dart';

/// Writes [after] over what is stored in [stored], as the console does it: only
/// what is another.
Map<String, dynamic> _saved(
  Map<String, dynamic> stored,
  PlatformConfig Function(PlatformConfig now) change,
) {
  final before = PlatformConfig.fromMap(stored);
  final signups = {...?stored['signups'] as Map<String, dynamic>?};
  final changes = changesBetween(before.toMap(), change(before).toMap());
  for (final MapEntry(:key, :value) in changes.entries) {
    if (key.startsWith('signups.')) signups[key.substring(8)] = value;
  }
  return {'signups': signups};
}

void main() {
  test('who can open a shop, whatever is stored', () {
    for (final (signups, who) in [
      // Nobody has said anything.
      (null, NewShops.byInvitation),
      (<String, Object?>{}, NewShops.byInvitation),
      ({'note': 'Hello'}, NewShops.byInvitation),
      ({'open': 'no', 'byInvitation': 7}, NewShops.byInvitation),
      // What the console of 1.0.48 wrote, which knew no invitations.
      ({'open': true}, NewShops.byInvitation),
      ({'open': false}, NewShops.nobody),
      // What it writes now.
      ({'open': false, 'byInvitation': true}, NewShops.byInvitation),
      ({'open': true, 'byInvitation': false}, NewShops.anybody),
      ({'open': false, 'byInvitation': false}, NewShops.nobody),
      ({'byInvitation': false}, NewShops.anybody),
    ]) {
      final config = PlatformConfig.fromMap({'signups': signups});
      expect(config.newShops, who, reason: '$signups');
      expect(config.signupsOpen, who != NewShops.nobody, reason: '$signups');
    }
    expect(const PlatformConfig().newShops, NewShops.byInvitation);
  });

  // Only what is another is written. With one half stored and the other left out,
  // what was chosen came back as something else.
  test('what is chosen is what is read again, from everywhere', () {
    for (final stored in [
      <String, dynamic>{},
      {
        'signups': <String, dynamic>{'open': true},
      },
      {
        'signups': <String, dynamic>{'open': false},
      },
      {
        'signups': <String, dynamic>{'byInvitation': false},
      },
    ]) {
      for (final first in NewShops.values) {
        final once = _saved(stored, (now) => now.copyWith(newShops: first));
        expect(PlatformConfig.fromMap(once).newShops, first, reason: '$stored');
        for (final then in NewShops.values) {
          final twice = _saved(once, (now) => now.copyWith(newShops: then));
          expect(
            PlatformConfig.fromMap(twice).newShops,
            then,
            reason: '$stored, $first, $then: $twice',
          );
        }
      }
    }
  });

  test('another change says nothing about who can come', () {
    final changes = changesBetween(
      const PlatformConfig().toMap(),
      const PlatformConfig().copyWith(supportPhone: '1800').toMap(),
    );
    expect(changes, {'support.phone': '1800'});
  });

  test('an older app reads that nobody can come while it is by invitation', () {
    final stored = const PlatformConfig()
        .copyWith(newShops: NewShops.byInvitation)
        .toMap();
    expect((stored['signups'] as Map)['open'], isFalse);
  });

  test('everything is free until somebody says otherwise', () {
    for (final (says, free) in [
      (null, true),
      (<String, Object?>{}, true),
      ({'freeForAll': null}, true),
      ({'freeForAll': true}, true),
      ({'freeForAll': false}, false),
    ]) {
      expect(PlatformConfig.fromMap(says).freeForAll, free, reason: '$says');
    }
  });
}
