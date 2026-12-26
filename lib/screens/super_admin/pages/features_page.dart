import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/records.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../feature_switches.dart';

enum _Which {
  all('All'),
  off('Switched off'),
  different('Own settings');

  const _Which(this.label);

  final String label;
}

/// Every feature of the app, with a switch for all shops.
class FeaturesPage extends StatefulWidget {
  const FeaturesPage({super.key});

  @override
  State<FeaturesPage> createState() => _FeaturesPageState();
}

class _FeaturesPageState extends State<FeaturesPage> {
  String _query = '';
  _Which _which = _Which.all;

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    final config = context.watch<PlatformNewsProvider>().config;
    bool isOn(FeatureEntry f) => !config.offFeatures.contains(f.id);

    final all = FeatureMap.lockable;
    final off = all.where((f) => !isOn(f)).length;
    final q = _query.toLowerCase();
    final shown = [
      for (final f in all)
        if ((q.isEmpty ||
                f.label.toLowerCase().contains(q) ||
                f.subtitle.toLowerCase().contains(q)) &&
            switch (_which) {
              _Which.all => true,
              _Which.off => !isOn(f),
              _Which.different => differentShops(admin, f.id).isNotEmpty,
            })
          f,
    ];
    // With only some of them on the page, "all" would mean more than one sees.
    final whole = q.isEmpty && _which == _Which.all;
    final groups = [
      for (final MapEntry(key: category, value: meta)
          in FeatureMap.categoryMeta.entries)
        if ([
              for (final f in shown)
                if (f.category == category) f,
            ]
            case final here when here.isNotEmpty)
          Column(
            key: ValueKey('features-${category.name}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConsoleSectionTitle(
                title: meta.title,
                trailing: whole && admin.mayChange
                    ? _All(name: meta.title, features: here, isOn: isOn)
                    : null,
              ),
              RowPanel(
                children: [
                  for (final f in here)
                    _Row(
                      f,
                      on: isOn(f),
                      aiOn: config.aiOn,
                      different: differentShops(admin, f.id),
                      mayChange: admin.mayChange,
                    ),
                ],
              ),
            ],
          ),
    ];

    return ConsoleFrame(
      title: 'Features',
      subtitle: off == 0
          ? 'All ${all.length} are on for all shops'
          : '$off of ${all.length} switched off for all shops',
      body: Column(
        children: [
          ListTools(
            search: AdminSearchBar<void, void>(
              hintText: 'Find a feature',
              onChanged: (words) => setState(() => _query = words),
            ),
            chips: [
              for (final which in _Which.values)
                ChoiceChip(
                  label: Text(which.label),
                  selected: which == _which,
                  onSelected: (_) => setState(() => _which = which),
                ),
            ],
          ),
          Expanded(
            child: ConsolePageList(
              children: [
                if (!config.aiOn)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: ConsoleNote(
                      'The AI is off, so nobody has Nova, her voice, products by '
                      'video or bills from photos, whatever stands here.',
                      icon: Icons.power_settings_new_rounded,
                      color: AppTheme.warningColor,
                      action: TextButton(
                        onPressed: () => context.consoleNav.go(ConsolePage.ai),
                        child: const Text('To the AI'),
                      ),
                    ),
                  ),
                if (groups.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ConsoleNote(
                      _query.isNotEmpty
                          ? 'No feature has these letters.'
                          : _which == _Which.off
                          ? 'Nothing is switched off. Every shop can use '
                                'everything.'
                          : 'Every shop has the features as they stand here.',
                      icon: Icons.check_circle_rounded,
                      color: AppTheme.infoColor,
                    ),
                  )
                else
                  ConsolePair(
                    first: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, group) in groups.indexed)
                          if (i.isEven) group,
                      ],
                    ),
                    second: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, group) in groups.indexed)
                          if (i.isOdd) group,
                      ],
                    ),
                  ),
                if (whole)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(
                      'Home, the products and the settings are always there: '
                      'they are the app. A whole shop stops on its own page, '
                      'and the app for everybody in the settings.',
                      style: consoleQuiet(context),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Switches a whole part of the app.
class _All extends StatelessWidget {
  const _All({required this.name, required this.features, required this.isOn});

  final String name;
  final List<FeatureEntry> features;
  final bool Function(FeatureEntry feature) isOn;

  @override
  Widget build(BuildContext context) {
    final on = features.where(isOn).toList();
    final off = [
      for (final f in features)
        if (!isOn(f)) f,
    ];
    return PopupMenuButton<bool>(
      tooltip: 'All of $name at once',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (to) =>
          unawaited(setForAll(context, to ? off : on, on: to, together: name)),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: true,
          enabled: off.isNotEmpty,
          child: const Text('Switch all of them on'),
        ),
        PopupMenuItem(
          value: false,
          enabled: on.isNotEmpty,
          child: const Text('Switch all of them off'),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(
    this.feature, {
    required this.on,
    required this.aiOn,
    required this.different,
    required this.mayChange,
  });

  final FeatureEntry feature;
  final bool on;
  final bool aiOn;
  final List<CompanyModel> different;
  final bool mayChange;

  @override
  Widget build(BuildContext context) {
    final noAi = !aiOn && PlanCatalog.needsAi.contains(feature.id);
    final without = noAi ? null : offWithAnother(feature, const CompanyPlan());
    return ConsoleRow(
      key: ValueKey('feature-${feature.id}'),
      leading: FeaturePicture(feature, on: on && !noAi && without == null),
      title: feature.label,
      detail: [
        feature.subtitle,
        if (noAi) 'The AI is off',
        if (on) ?without,
        ?differentInWords(different, feature.id),
      ].join('. '),
      trailing: Semantics(
        label: '${feature.label}, for all shops',
        child: Switch(
          value: on,
          onChanged: mayChange
              ? (to) => unawaited(setForAll(context, [feature], on: to))
              : null,
        ),
      ),
      onTap: () => context.consoleNav.openFeature(feature.id),
    );
  }
}

/// One feature: the switch for all shops, and the shops that have it another way.
class FeaturePage extends StatelessWidget {
  const FeaturePage({super.key, required this.featureId});

  final String featureId;

  Future<void> _addShop(
    BuildContext context,
    FeatureEntry feature,
    OwnSetting to,
    Set<String> without,
  ) async {
    final id = await chooseCompany(
      context,
      title: to == OwnSetting.on ? 'Always on in' : 'Always off in',
      without: without,
    );
    if (id == null || !context.mounted) return;
    final company = context.console.admin.companyById(id);
    if (company == null) return;
    await setForShop(context, company, feature, to);
  }

  @override
  Widget build(BuildContext context) {
    final admin = context.watch<SuperAdminProvider>();
    final config = context.watch<PlatformNewsProvider>().config;
    final feature = FeatureMap.getById(featureId)!;
    final on = !config.offFeatures.contains(feature.id);
    final different = differentShops(admin, feature.id);
    final hidden = admin.companies
        .where(
          (c) =>
              !c.isDeleted && FeatureMap.isHidden(feature.id, c.hiddenFeatures),
        )
        .length;
    final needsAi = PlanCatalog.needsAi.contains(feature.id);
    final right = AppPermissions.all
        .where((p) => p.key == feature.permissionKey)
        .firstOrNull;
    final taken = {for (final c in different) c.id};
    final without = !needsAi || config.aiOn
        ? offWithAnother(feature, const CompanyPlan())
        : null;
    final others = [for (final other in goWith(feature)) other.label];
    Widget add(OwnSetting to, String label, IconData icon) =>
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: () => unawaited(_addShop(context, feature, to, taken)),
          icon: Icon(icon, size: 20),
          label: Text(label),
        );

    return ConsoleFrame(
      title: feature.label,
      subtitle: FeatureMap.categoryMeta[feature.category]!.title,
      body: ConsolePageList(
        children: [
          ConsolePair(
            first: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                if (needsAi && !config.aiOn)
                  ConsoleNote(
                    'The AI is off, so nobody has it now.',
                    icon: Icons.power_settings_new_rounded,
                    color: AppTheme.warningColor,
                    action: TextButton(
                      onPressed: () => context.consoleNav.go(ConsolePage.ai),
                      child: const Text('To the AI'),
                    ),
                  ),
                if (on && without != null)
                  ConsoleNote(
                    '$without. It cannot do without that.',
                    icon: Icons.link_rounded,
                    color: AppTheme.warningColor,
                    action: TextButton(
                      onPressed: () => context.consoleNav.openFeature(
                        FeatureMap.needs(feature.id)!,
                      ),
                      child: const Text('Look at it'),
                    ),
                  ),
                ConsoleCard(
                  title: 'For all shops',
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: on,
                    onChanged: admin.mayChange
                        ? (to) =>
                              unawaited(setForAll(context, [feature], on: to))
                        : null,
                    title: Text(on ? 'On' : 'Off'),
                    subtitle: Text(
                      !on
                          ? 'No shop sees it. What they have saved is still '
                                'there. Switch it on, and it is back at once.'
                          : needsAi && !config.aiOn
                          ? 'It comes back with the AI.'
                          : without != null
                          ? 'It comes back with '
                                '"${FeatureMap.getById(FeatureMap.needs(feature.id)!)!.label}".'
                          : 'Every shop can use it. Switch it off, and it is '
                                'gone from all of them at once.',
                    ),
                  ),
                ),
                ConsoleCard(
                  title: 'About it',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ConsoleFact('What it does', feature.subtitle),
                      if (others.isNotEmpty)
                        ConsoleFact('Goes with it', others.join(', ')),
                      if (right != null)
                        ConsoleFact('Right in a shop', right.label),
                      if (FeatureMap.switchable.contains(feature))
                        ConsoleFact(
                          'Put away by the shop itself',
                          hidden == 0
                              ? 'Nowhere'
                              : 'In ${howMany(hidden, 'shop', 'shops')}',
                        ),
                    ],
                  ),
                ),
              ],
            ),
            second: ConsoleCard(
              title: 'Shops that have it another way',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    different.isNotEmpty
                        ? 'What stands here goes before the switch for all '
                              'shops.'
                        : admin.companiesKnown
                        ? 'None. Every shop has it as all shops do.'
                        : 'The shops are still on their way.',
                    style: consoleQuiet(context),
                  ),
                  if (different.isNotEmpty) const SizedBox(height: 6),
                  for (final company in different)
                    ConsoleRow(
                      key: ValueKey('own-${company.id}'),
                      side: 0,
                      leading: LetterBlock(company.displayName, size: 40),
                      title: company.displayName,
                      detail: company.isActive ? null : stateNameOf(company),
                      trailing: OwnSettingButton(
                        company: company,
                        feature: feature,
                        mayChange: admin.mayChange,
                      ),
                      onTap: () => context.consoleNav.openCompany(
                        company.id,
                        tab: CompanyTab.features,
                      ),
                    ),
                  if (admin.mayChange && admin.companies.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        add(
                          OwnSetting.on,
                          'Always on for a shop',
                          Icons.toggle_on_rounded,
                        ),
                        add(
                          OwnSetting.off,
                          'Always off for a shop',
                          Icons.toggle_off_rounded,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
