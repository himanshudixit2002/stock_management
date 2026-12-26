import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../config/feature_map.dart';
import '../config/feature_visibility.dart';
import '../config/settings_catalog.dart';
import '../config/theme.dart';
import '../config/word_match.dart';
import 'guide.dart' show GuideTongue;
import 'guide_book.dart';
import 'understanding.dart';

/// Something in the app that answers what was typed: a page, a job on it, a
/// setting, or a question Chiku answers.
class FoundPage {
  const FoundPage._({
    required this.id,
    required this.name,
    required this.about,
    required this.icon,
    this.color,
    this.feature,
    this.setting,
    this.topic,
    this.guessed = false,
  });

  FoundPage._feature(FeatureEntry entry)
    : this._(
        id: entry.id,
        name: entry.label,
        about: entry.subtitle,
        icon: entry.icon,
        feature: entry,
      );

  FoundPage._setting(SettingsLeaf leaf)
    : this._(
        id: leaf.id,
        name: leaf.title,
        about: 'Settings, ${SettingsCatalog.categoryTitle(leaf.category)}',
        icon: leaf.icon,
        color: leaf.accent,
        setting: leaf,
      );

  FoundPage._topic(Topic topic, {required bool guessed})
    : this._(
        id: topic.id,
        name: topic.name,
        about: !topic.isPage
            ? 'Chiku has the answer'
            : topic.on != null
            ? 'On the page "${topic.pageName}"'
            : topic.what.of(GuideTongue.english),
        icon:
            topic.feature?.icon ??
            topic.setting?.icon ??
            topic.on?.feature?.icon ??
            topic.on?.setting?.icon ??
            (topic.isPage
                ? Icons.arrow_forward_rounded
                : Icons.lightbulb_rounded),
        color: topic.setting?.accent ?? topic.on?.setting?.accent,
        feature: topic.feature,
        setting: topic.setting,
        topic: topic,
        guessed: guessed,
      );

  /// Not a page, but what people look for just like one.
  static const logOut = FoundPage._(
    id: 'logOut',
    name: 'Log out',
    about: 'It asks once more before it does',
    icon: Icons.logout_rounded,
    color: AppTheme.dangerColor,
  );

  final String id;
  final String name;
  final String about;
  final IconData icon;

  /// Null: the colour of [feature], or the one of the app.
  final Color? color;
  final FeatureEntry? feature;
  final SettingsLeaf? setting;
  final Topic? topic;

  /// None of its words was typed. Chiku thinks that it is meant.
  final bool guessed;

  Color colorIn(BuildContext context) => switch (feature) {
    _ when color != null => AppTheme.adaptiveAccent(context, color!),
    final feature? => FeatureMap.categoryColor(feature.category, context),
    null => AppTheme.primary(context),
  };
}

/// The pages, settings and answers for [typed] that this person may open, best
/// first.
///
/// Names and words first. When goods, people or bills have been found for it too,
/// [elseFound], nothing is guessed: "chai" is a product, and no question.
List<FoundPage> findPages(
  String typed, {
  required FeatureVisibility vis,
  bool isWeb = kIsWeb,
  bool elseFound = false,
  int limit = 6,
}) {
  if (plainWords(typed).isEmpty) return const [];
  final context = SettingsVisibilityContext(
    permissions: vis.permissions,
    gates: vis.gates,
    isWeb: isWeb,
    plan: vis.plan,
  );
  final found = <String, (int, FoundPage)>{};
  void add(int score, FoundPage page) {
    if (score <= 0) return;
    final was = found[page.id];
    if (was == null || was.$1 < score) found[page.id] = (score, page);
  }

  for (final entry in FeatureMap.all) {
    // Nova has no page of her own to open.
    if (entry.id == 'aiAssistant' || !vis.lists(entry)) continue;
    add(vis.scoreOf(entry, typed), FoundPage._feature(entry));
  }
  for (final leaf in SettingsCatalog.leaves) {
    // A row in Settings for a page that is a feature as well: once is enough.
    if (GuideBook.ofSetting(leaf.id)?.feature != null ||
        !isSettingVisible(leaf, context)) {
      continue;
    }
    final score = wordScore(
      typed,
      name: leaf.title,
      alsoCalled: leaf.keywords,
      about: leaf.subtitle ?? '',
    );
    // A page somebody works on comes before the setting that fits as well. Who
    // wants the setting has it right below.
    final less = switch (score) {
      100 => 0,
      >= 80 => 4,
      _ => 12,
    };
    add(score - less, FoundPage._setting(leaf));
  }
  for (final topic in GuideBook.jobs) {
    if (GuideBook.whyNot(topic, vis, isWeb: isWeb) != null) continue;
    add(
      wordScore(typed, name: topic.name),
      FoundPage._topic(topic, guessed: false),
    );
  }
  final leaves = wordScore(
    typed,
    name: FoundPage.logOut.name,
    alsoCalled: const ['logout', 'sign out', 'signout', 'log off', 'exit'],
  );
  // Whole words only: "logo" is the beginning of "logout".
  if (leaves >= 70) add(leaves, FoundPage.logOut);

  // With the very word in a name there is nothing to guess, but a question that
  // Chiku answers is still worth showing: "printer".
  final known = found.values.any((one) => one.$1 >= 60);
  final heard = Understanding.of(typed);
  if (heard.sure || !elseFound) {
    for (final (i, topic) in heard.topics.indexed) {
      if (GuideBook.whyNot(topic, vis, isWeb: isWeb) != null) continue;
      // He is sure of the first only: right behind those that are called so.
      final sure = heard.sure && i == 0;
      final page = topic.feature != null
          ? FoundPage._feature(topic.feature!)
          : topic.setting != null && topic.on == null
          ? FoundPage._setting(topic.setting!)
          : FoundPage._topic(topic, guessed: !sure);
      final was = found[page.id]?.$1 ?? 0;
      if (sure) {
        add(88, page);
      } else if (was == 0 && (!known || !topic.isPage)) {
        add(5 - i, FoundPage._topic(topic, guessed: true));
      }
    }
  }

  final order = found.values.toList();
  final place = {for (final (i, one) in order.indexed) one.$2.id: i};
  order.sort((a, b) {
    final byScore = b.$1.compareTo(a.$1);
    return byScore != 0 ? byScore : place[a.$2.id]!.compareTo(place[b.$2.id]!);
  });
  return [for (final (_, page) in order.take(limit)) page];
}
