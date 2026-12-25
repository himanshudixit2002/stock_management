import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/feature_visibility.dart';
import 'package:stock_management/config/need_guides.dart';
import 'package:stock_management/config/settings_catalog.dart';
import 'package:stock_management/screens/ai/actions/nova_open.dart';

/// What Nova knows about the app itself: every page, what each part of it is for
/// and where every setting is. She answers "how do I add my staff?" from this and
/// from nothing else, so it is written from the app and never by hand.
///
/// After a change to a page, a guide or a setting:
///
///     UPDATE_HANDBOOK=1 flutter test test/nova_handbook_test.dart
void main() {
  Map<String, Object> handbook() => {
    'pages': [
      for (final screen in NovaOpen.screens)
        {
          'id': screen.id,
          'name': screen.label,
          if (screen.entry != null) ...{
            'what': screen.entry!.subtitle,
            'where': WhereItIs.of(screen.id).said,
          },
          // Old names and Hindi ones: somebody asks for "staff", the page is
          // called People.
          if (FeatureVisibility.otherNamesOf(screen.id) case final also
              when also.isNotEmpty)
            'also': also,
          // A button of an older answer still opens the page.
          if (FeatureMap.partsOf(screen.id).toList() case final ids
              when ids.length > 1)
            'was': ids.where((id) => id != screen.id).toList(),
        },
    ],
    'guides': [
      for (final need in BusinessNeeds.all)
        if (NeedGuide.all[need.id] case final guide?)
          {
            'about': need.title,
            'what': guide.what,
            'steps': guide.steps,
            'page': guide.opens,
          },
    ],
    'settings': [
      for (final leaf in SettingsCatalog.leaves)
        {
          'in': SettingsCatalog.categories
              .firstWhere((c) => c.id == leaf.category)
              .title,
          'name': leaf.title,
          'what': leaf.subtitle,
        },
    ],
  };

  test('the handbook Nova reads is the app as it is', () {
    final file = File('rag_backend/handbook.json');
    final now = '${const JsonEncoder.withIndent(' ').convert(handbook())}\n';
    if (Platform.environment['UPDATE_HANDBOOK'] == '1') {
      file.writeAsStringSync(now);
    }
    expect(
      file.readAsStringSync(),
      now,
      reason:
          'The app changed. Run: UPDATE_HANDBOOK=1 flutter test '
          'test/nova_handbook_test.dart',
    );
  });

  test('every page a guide opens is a page', () {
    for (final guide in NeedGuide.all.values) {
      expect(NovaOpen.byId(guide.opens), isNotNull, reason: guide.opens);
    }
  });
}
