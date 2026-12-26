import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/screens/super_admin/health_words.dart';
import 'package:stock_management/screens/super_admin/platform_log_words.dart';

// The log is written in three places and the faults are named in a fourth. These
// tests read that code, so a new one cannot come without words.

void main() {
  final source = RegExp('[A-Za-z]').hasMatch(Directory.current.path)
      ? Directory.current.path
      : '.';

  String read(String path) => File('$source/$path').readAsStringSync();

  test('every line the log can have has words', () {
    final written = <String>{};
    for (final path in [
      'lib/services/super_admin_service.dart',
      'lib/services/plan_catalog_service.dart',
    ]) {
      written.addAll(
        RegExp(
          r"'((?:company|person|plan|catalog|invitation|inspect|work|feedback|announce|platform|status)\.[a-z]+)'",
        ).allMatches(read(path)).map((m) => m[1]!),
      );
    }
    for (final path in [
      'rag_backend/platform_admin.py',
      'rag_backend/platform_people.py',
      'rag_backend/platform_companies.py',
    ]) {
      written.addAll(
        RegExp(
          r'"((?:company|person|admin)\.[a-z]+)"',
        ).allMatches(read(path)).map((m) => m[1]!),
      );
    }
    // Made from the state of a company, and from the name of a note.
    written.addAll([
      'status.active',
      'status.suspended',
      'status.deleted',
      'company.note',
      'person.note',
    ]);
    expect(written.length, greaterThan(35), reason: 'The search found little.');
    expect(
      written.where((action) => !PlatformLogLine.knows(action)),
      isEmpty,
      reason: 'Give them words in platform_log_words.dart.',
    );
  });

  test('every fault and every repair of the server has words', () {
    final checks = read('rag_backend/platform_checks.py');
    final looks = checks.substring(
      checks.indexOf('    found = {'),
      checks.indexOf('\n    return {\n        "checked"'),
    );
    final found = RegExp(
      r'^        "([a-z_]+)": \[',
      multiLine: true,
    ).allMatches(looks).map((m) => m[1]!).toSet();
    expect(found, HealthWords.all.keys.toSet());

    final repairs = RegExp(
      r'^    "([a-z_.]+)": (?:_|lambda)',
      multiLine: true,
    ).allMatches(checks).map((m) => m[1]!).toSet();
    expect({
      for (final words in HealthWords.all.values)
        for (final repair in words.repairs) repair.what,
    }, repairs);
    expect(
      repairs.where((what) => !PlatformLogLine.knows('fix.$what')),
      isEmpty,
    );
  });

  PlatformLogLine line(Map<String, dynamic> data) => PlatformLogLine(data);

  test('a line says who it was about, and what changed', () {
    final said = line({
      'action': 'plan.set',
      'targetName': 'Asha Stores',
      'before': {
        'plan': {
          'planId': 'max',
          'status': 'active',
          'note': '',
          'limitOverrides': {'products': 10},
        },
      },
      'after': {
        'plan': {
          'planId': 'starter',
          'status': 'pastDue',
          'note': 'Call them',
          'limitOverrides': {'products': -1},
          'featureOverrides': {'aiAssistant': false},
        },
      },
    });
    expect(said.words, 'Changed the plan of Asha Stores');
    expect(
      [for (final c in said.changes) '${c.name}: ${c.was} -> ${c.now}'],
      [
        'Plan: MAX plan -> Starter',
        'State: active -> past due',
        'Note: null -> Call them',
        'Limit: Products: 10 -> no limit',
        'Nova, the assistant: null -> locked',
      ],
    );
  });

  test('what was taken away is said, and not as if it was still there', () {
    // As a change is written: by its path, and nothing where there is none.
    final said = line({
      'action': 'plan.set',
      'targetName': 'Asha Stores',
      'before': {
        'plan.note': 'Old friend',
        'plan.limitOverrides.users': 3,
        'plan.trialEndsAt': null,
      },
      'after': {
        'plan.note': '',
        'plan.limitOverrides.users': null,
        'plan.trialEndsAt': Timestamp.fromDate(DateTime(2027, 1, 5)),
      },
    });
    expect(
      [for (final c in said.changes) '${c.name}: ${c.was} -> ${c.now}'],
      [
        'Note: Old friend -> none',
        'Limit: People: 3 -> none',
        'Trial until: null -> 5 Jan 2027',
      ],
    );
    // A line with only one side is about what is there.
    final one = line({
      'action': 'person.block',
      'after': {
        'note': '',
        'names': ['Asha', 'Ravi'],
      },
    });
    expect(
      [for (final c in one.changes) '${c.name}: ${c.now}'],
      ['Who: Asha, Ravi'],
    );
  });

  test('what stayed the same is no news', () {
    final said = line({
      'action': 'catalog.save',
      'targetName': 'Starter',
      'before': {'label': 'Starter', 'nominalPrice': 999, 'archived': false},
      'after': {'label': 'Starter', 'nominalPrice': 799, 'archived': false},
    });
    expect(
      [for (final c in said.changes) '${c.name}: ${c.was} -> ${c.now}'],
      ['Price a month: 999 -> 799'],
    );
  });

  test('a change of the settings says what it was about', () {
    String said(Map<String, Object?> after) =>
        line({'action': 'platform.settings', 'after': after}).words;
    expect(said({'freeForAll': false}), 'Let the plans count');
    expect(said({'freeForAll': true}), 'Made everything free for everyone');
    expect(
      said({'signups.open': false, 'signups.byInvitation': true}),
      'Changed who can open a shop',
    );
    expect(
      said({'pause.on': true, 'pause.note': 'Back at 6'}),
      'Closed the app for everybody',
    );
    expect(said({'pause.on': false}), 'Opened the app again');
    expect(said({'support.phone': '1'}), 'Changed how shops reach you');
    // Two things at once, or one a newer console knows.
    for (final after in [
      {'pause.on': false, 'support.phone': '1'},
      {'moon.on': true},
      <String, Object?>{},
    ]) {
      expect(said(after), 'Changed the settings of the platform');
    }
  });

  test('a line without a name, and one from a newer console', () {
    expect(line({'action': 'person.block'}).words, 'Blocked somebody');
    expect(line({'action': 'status.active'}).words, 'Started a company again');
    expect(line({'action': 'moon.landing'}).words, 'moon.landing');
  });

  test('what broke off is told apart from what worked', () {
    expect(line({'state': 'failed'}).trouble, 'Did not work');
    expect(line({'state': 'begun'}).trouble, 'Not finished');
    expect(line({'state': 'done'}).trouble, isNull);
    expect(line({}).trouble, isNull);
  });
}
