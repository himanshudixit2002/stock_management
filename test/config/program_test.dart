import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/invitation_model.dart';
import 'package:stock_management/models/platform_config_model.dart';
import 'package:stock_management/utils/person_key.dart';

// New shops come in by invitation and everything is free for everyone, until the
// platform says otherwise. The app, the rules of the database, the server and the
// website each read that for themselves, in four languages. If one of them took a
// missing word another way, a page would promise what the next one refuses.

void main() {
  String read(String path) => File(path).readAsStringSync();
  final rules = read('firestore.rules');

  test('before anybody has said anything, the app and the others agree', () {
    const config = PlatformConfig();
    expect(config.newShops, NewShops.byInvitation);
    expect(config.freeForAll, isTrue);
    // What the plans go by before the first answer is there.
    expect(PlanCatalog.freeForAll, isTrue);

    expect(rules, contains("platformSays().get('freeForAll', true) != false"));
    expect(
      rules,
      contains(
        "platformSays().get(['signups', 'byInvitation'], true) == false",
      ),
    );
    expect(
      read('rag_backend/plan_limits.py'),
      contains('said.get("freeForAll") is not False'),
    );

    final site = read('seo/plans.mjs');
    expect(site, contains('free: d?.freeForAll !== false'));
    expect(
      site,
      contains(
        'byInvitation: byInvitation === true || '
        '(byInvitation !== false && open !== false)',
      ),
    );
    expect(
      read('seo/site.mjs'),
      contains('export let program = { free: true, byInvitation: true };'),
    );
    final kept = jsonDecode(read('seo/assets/plans.json')) as Map;
    final program = kept['program'] as Map;
    expect((program['free'], program['byInvitation']), (true, true));
  });

  test('the rules know the codes the app makes, and how many may come', () {
    final sign = RegExp(
      RegExp(
        r"code\.matches\('(\^[^']+\$)'\)",
      ).firstMatch(rules.substring(rules.indexOf('function takesPlace')))![1]!,
    );
    for (var i = 0; i < 200; i++) {
      expect(sign.hasMatch(InvitationCode.random()), isTrue);
    }
    for (final odd in ['KX7M2QP', 'KX7M2QPO', 'kx7m2qpa', 'KX7M2QP1']) {
      expect(sign.hasMatch(odd), isFalse, reason: odd);
      if (odd != 'kx7m2qpa') expect(InvitationCode.read(odd), isNull);
    }
    expect(rules, contains('one.places <= ${Invitation.mostPlaces}'));
  });

  // The program of the first shops is over. Nobody should read of it again.
  test('no word of the founding members is left', () {
    final old = RegExp(
      'founding.member|publicConfig/promo',
      caseSensitive: false,
    );
    for (final place in ['lib', 'seo', 'rag_backend', 'firestore.rules']) {
      final files = FileSystemEntity.isDirectorySync(place)
          ? Directory(place).listSync(recursive: true).whereType<File>()
          : [File(place)];
      for (final file in files) {
        if (!RegExp(
          r'\.(dart|mjs|json|py|rules|md|css)$',
        ).hasMatch(file.path)) {
          continue;
        }
        expect(
          old.hasMatch(file.readAsStringSync()),
          isFalse,
          reason: file.path,
        );
      }
    }
  });
}
