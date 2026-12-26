import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/dialogs.dart';
import '../../widgets/records.dart' show MenuChoice;
import '../../widgets/searchable_picker.dart';
import 'console_scope.dart';
import 'console_widgets.dart';

// Switching a feature on or off: for all shops, for one, or for a few of them.

/// How one shop has a feature: as all shops, or always one way.
enum OwnSetting {
  asAll('As for all shops', null),
  on('Always on', true),
  off('Always off', false);

  const OwnSetting(this.label, this.value);

  final String label;

  /// As it is stored for the shop. Null is nothing.
  final bool? value;

  static OwnSetting of(CompanyPlan plan, String featureId) =>
      values.firstWhere((s) => s.value == plan.featureOverrides[featureId]);

  /// What is said once it is done.
  String done(String feature, String shop) => switch (this) {
    asAll => '$shop has "$feature" as all shops do',
    on => '"$feature" is always on for $shop',
    off => '"$feature" is always off for $shop',
  };
}

/// Switches one feature for one shop.
Future<bool> setForShop(
  BuildContext context,
  CompanyModel company,
  FeatureEntry feature,
  OwnSetting to,
) => act(
  context,
  (admin) => admin.setFeatures(company, {feature.id: to.value}),
  done: to.done(feature.label, company.displayName),
);

/// Switches [features] for all shops. Off is asked about before.
Future<bool> setForAll(
  BuildContext context,
  List<FeatureEntry> features, {
  required bool on,

  /// What they are together, when it is more than one: "Billing".
  String? together,
}) async {
  final what = together ?? features.single.label;
  final name = together == null ? '"$what"' : 'all of "$what"';
  if (!on) {
    final keep = context
        .read<SuperAdminProvider>()
        .companies
        .where(
          (c) =>
              !c.isDeleted &&
              features.any((f) => c.plan.featureOverrides[f.id] ?? false),
        )
        .length;
    final sure = await showConfirmDialog(
      context,
      title: 'Switch off $name?',
      message: [
        'It is gone from every shop at once. Whoever is on such a page right '
            'now can finish.',
        if (together == null)
          if (goWith(features.single) case final others when others.isNotEmpty)
            'With it ${others.length == 1 ? 'goes' : 'go'} '
                '${[for (final f in others) '"${f.label}"'].join(' and ')}.',
        'What the shops have saved stays, and is there again when you switch '
            'it on.',
        if (keep > 0)
          '${companiesInWords(keep)} ${keep == 1 ? 'keeps' : 'keep'} it, '
              'because it is always on there.',
        'An Android app older than 1.0.50 goes on showing it.',
      ].join(' '),
      confirmLabel: 'Switch off',
      icon: Icons.toggle_off_rounded,
      iconColor: AppTheme.warningColor,
    );
    if (!sure || !context.mounted) return false;
  }
  return act(
    context,
    (admin) => admin.setFeaturesForAll({
      for (final f in features) f.id: on,
    }, name: together == null ? what : 'all of $what'),
    done:
        '${together == null ? name : 'All of "$what"'} is ${on ? 'on' : 'off'} '
        'for all shops',
  );
}

/// The shops that have [featureId] another way than all.
List<CompanyModel> differentShops(SuperAdminProvider admin, String featureId) =>
    [
      for (final company in admin.companies)
        if (!company.isDeleted &&
            company.plan.featureOverrides.containsKey(featureId))
          company,
    ];

/// "always on in 2 shops, always off in 1 shop"
String? differentInWords(List<CompanyModel> shops, String featureId) {
  final on = shops
      .where((c) => c.plan.featureOverrides[featureId] ?? false)
      .length;
  final off = shops.length - on;
  final words = [
    if (on > 0) 'always on in ${howMany(on, 'shop', 'shops')}',
    if (off > 0) 'always off in ${howMany(off, 'shop', 'shops')}',
  ].join(', ');
  return words.isEmpty
      ? null
      : '${words[0].toUpperCase()}${words.substring(1)}';
}

/// Those that cannot do without [feature].
List<FeatureEntry> goWith(FeatureEntry feature) => [
  for (final other in FeatureMap.lockable)
    if (FeatureMap.needs(other.id) == feature.id) other,
];

/// Why [feature] is off although nobody switched it off: another one is, and it cannot do
/// without that. Null when that is not so.
String? offWithAnother(FeatureEntry feature, CompanyPlan plan) {
  final base = FeatureMap.needs(feature.id);
  if (base == null || !FeatureMap.isSwitchedOff(base, plan)) return null;
  return 'Off, because "${FeatureMap.getById(base)!.label}" is off';
}

/// The picture of a feature in a list, as wide as a picture elsewhere, so that words and
/// lines begin together.
class FeaturePicture extends StatelessWidget {
  const FeaturePicture(this.feature, {super.key, required this.on});

  final FeatureEntry feature;
  final bool on;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 40,
    child: Icon(
      on ? feature.icon : Icons.toggle_off_rounded,
      size: 24,
      color: on ? AppTheme.primary(context) : AppTheme.iconMute(context),
    ),
  );
}

/// Which feature. Null when none was chosen.
Future<String?> chooseFeature(BuildContext context) => showSearchablePicker(
  context: context,
  title: 'Which feature',
  searchHint: 'Find a feature',
  items: [
    for (final feature in FeatureMap.lockable)
      PickerItem(
        value: feature.id,
        label: feature.label,
        subtitle: feature.subtitle,
      ),
  ],
);

/// How one shop has one feature, and a menu to change it.
class OwnSettingButton extends StatelessWidget {
  const OwnSettingButton({
    super.key,
    required this.company,
    required this.feature,
    required this.mayChange,
  });

  final CompanyModel company;
  final FeatureEntry feature;
  final bool mayChange;

  @override
  Widget build(BuildContext context) {
    final now = OwnSetting.of(company.plan, feature.id);
    // Along with all shops it is enough to say what comes of it.
    final label = now != OwnSetting.asAll
        ? now.label
        : FeatureMap.isInPlan(feature.id, company.plan)
        ? 'On'
        : 'Off';
    if (!mayChange) return Text(label, style: consoleQuiet(context));
    return PopupMenuButton<OwnSetting>(
      // With its name, for whoever only hears the button.
      tooltip: '${feature.label} in ${company.displayName}',
      onSelected: (to) => unawaited(setForShop(context, company, feature, to)),
      itemBuilder: (_) => [
        for (final one in OwnSetting.values)
          PopupMenuItem(
            value: one,
            enabled: one != now,
            child: Text(one.label),
          ),
      ],
      child: MenuChoice(label),
    );
  }
}
