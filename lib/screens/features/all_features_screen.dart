import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/business_needs.dart';
import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/shop_settings.dart';
import '../../services/unsent_changes.dart';
import '../../services/workspace_needs.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../settings/settings_page_shell.dart';
import '../settings/settings_search_field.dart';
import '../setup/widgets/need_preview_sheet.dart';
import '../setup/widgets/previews.dart';

/// Everything the app can do: what this workspace uses, ready to open, and
/// what it has put away, with a button to bring each one back.
///
/// Home shows only a few tools, so this is the promise that nothing is lost.
class AllFeaturesScreen extends StatefulWidget {
  const AllFeaturesScreen({super.key});

  @override
  State<AllFeaturesScreen> createState() => _AllFeaturesScreenState();
}

class _AllFeaturesScreenState extends State<AllFeaturesScreen> {
  final _search = TextEditingController();
  String _query = '';

  /// What is being switched on right now, so its button cannot be hit twice.
  String? _saving;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(Iterable<String> texts) =>
      _query.isEmpty || texts.any((t) => t.toLowerCase().contains(_query));

  Future<void> _turnOn(
    String id,
    String title,
    Future<bool> Function() save,
  ) async {
    if (_saving != null) return;
    setState(() => _saving = id);
    final ok = await save();
    if (!mounted) return;
    setState(() => _saving = null);
    if (ok) {
      showSuccessSnackBar(context, 'Added: $title');
    } else {
      showErrorSnackBar(context, 'Could not switch that on. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final settings = context.watch<SettingsProvider>();
    final billing = context.watch<BillingSettingsProvider>();
    final canManage =
        vis.has(AppPermissions.manageCompanySettings) &&
        !context.watch<AuthProvider>().isOnlyLooking;

    final inUse = [
      for (final category in FeatureCategory.values)
        if (_openable(vis, category) case final entries when entries.isNotEmpty)
          (category, entries),
    ];
    final putAway = canManage
        ? _putAway(vis, WorkspaceNeeds(settings, billing))
        : const <_PutAway>[];

    final desk = Desk.of(context);
    final guides = [
      AppListRow(
        icon: Icons.slideshow_rounded,
        accent: AppTheme.primaryColor,
        title: 'See each one, with pictures',
        subtitle: 'What it is, how it works and where to find it',
        onTap: () => Navigator.pushNamed(context, AppRoutes.setupEverything),
      ),
      AppListRow(
        icon: Icons.checklist_rounded,
        accent: AppTheme.accentColor,
        title: 'Set up with me',
        subtitle: 'One question at a time, stop any time',
        onTap: () => Navigator.pushNamed(context, AppRoutes.setupGuide),
      ),
    ];

    final showGuides = canManage && _query.isEmpty;
    final search = SettingsSearchField(
      controller: _search,
      hintText: 'What do you want to do?',
      onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
    );

    return AppScreenScaffold(
      icon: Icons.apps_rounded,
      title: 'All features',
      maxWidth: FormSides.widest,
      constrainWidth: !desk,
      body: SettingsPageBody(
        width: FormSides.widest,
        children: [
          if (desk)
            // On the lines of the columns below.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 20,
              children: [
                Expanded(child: search),
                for (final guide in guides)
                  Expanded(child: showGuides ? guide : const SizedBox.shrink()),
              ],
            )
          else ...[
            search,
            if (showGuides)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
                child: RowPanel(children: guides),
              ),
          ],
          SettingsColumns(
            children: [
              for (final (category, entries) in inUse)
                SettingsGroup(
                  title: FeatureMap.categoryMeta[category]!.title,
                  children: [
                    for (final e in entries)
                      AppListRow(
                        icon: e.icon,
                        accent: FeatureMap.categoryColor(category, context),
                        title: e.label,
                        subtitle: e.subtitle,
                        onTap: () => Navigator.pushNamed(context, e.route),
                      ),
                  ],
                ),
              if (putAway.isNotEmpty)
                SettingsGroup(
                  title: 'More you can switch on',
                  subtitle: 'Off for now, so they stay out of your way',
                  children: [for (final item in putAway) _putAwayRow(item)],
                ),
            ],
          ),
          if (inUse.isEmpty && putAway.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 48),
              child: Text(
                'Nothing matches "${_search.text.trim()}".',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textSec(context)),
              ),
            ),
        ],
      ),
    );
  }

  List<FeatureEntry> _openable(
    FeatureVisibility vis,
    FeatureCategory category,
  ) => [
    for (final e in vis.entriesIn(category))
      // The assistant has a button of its own on Home, not a screen.
      if (e.id != 'aiAssistant' && _matches(_wordsOf(e))) e,
  ];

  /// A name, what it does, and every name it had or people have for it.
  static List<String> _wordsOf(FeatureEntry e) => [
    e.label,
    e.subtitle,
    FeatureVisibility.otherNamesOf(e.id),
  ];

  /// Needs that are off, and single features hidden inside a need that is on.
  List<_PutAway> _putAway(FeatureVisibility vis, WorkspaceNeeds needs) {
    final active = needs.active;
    bool inPlan(String id) => vis.plan?.allowsFeature(id) ?? true;
    return [
      for (final need in BusinessNeeds.all)
        if (!active.contains(need.id) && need.features.any(inPlan))
          _PutAway(
            id: need.id,
            icon: need.icon,
            title: need.title,
            subtitle: [
              for (final id in need.features)
                if (inPlan(id)) FeatureMap.getById(id)!.label,
            ].join(', '),
            words: [
              for (final id in need.features)
                if (inPlan(id)) ..._wordsOf(FeatureMap.getById(id)!),
            ],
            turnOn: () => UnsentChanges.instance.keep(needs.set(need.id, true)),
            look: need,
          ),
      for (final entry in FeatureMap.switchable)
        if (vis.gates.hiddenFeatures.contains(entry.id) &&
            inPlan(entry.id) &&
            (BusinessNeeds.ofFeature(entry.id) == null ||
                active.contains(BusinessNeeds.ofFeature(entry.id)!.id)))
          _PutAway(
            id: entry.id,
            icon: entry.icon,
            title: entry.label,
            subtitle: entry.subtitle,
            words: _wordsOf(entry),
            turnOn: () => needs.settings.setFeatureHidden(entry.id, false),
          ),
    ].where((item) => _matches([item.title, ...item.words])).toList();
  }

  void _look(_PutAway item) {
    final shop = ShopSettings.read(context);
    showNeedPreview(
      context,
      item.look!,
      on: false,
      shop: sceneShopOf(shop),
      needs: shop.needs.active,
      onChanged: (on) => UnsentChanges.instance.keep(
        ShopSettings.read(context).needs.set(item.id, on),
      ),
    );
  }

  Widget _putAwayRow(_PutAway item) => AppListRow(
    key: ValueKey('off-${item.id}'),
    icon: item.icon,
    accent: AppTheme.textTertiary,
    title: item.title,
    subtitle: item.subtitle,
    onTap: item.look == null ? null : () => _look(item),
    trailing: _saving == item.id
        ? const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          )
        : TextButton(
            onPressed: () => _turnOn(item.id, item.title, item.turnOn),
            child: const Text('Turn on'),
          ),
  );
}

class _PutAway {
  const _PutAway({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.words,
    required this.turnOn,
    this.look,
  });

  /// Shown with a picture when the row is tapped.
  final BusinessNeed? look;

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;

  /// What it is found by, besides its title.
  final List<String> words;
  final Future<bool> Function() turnOn;
}
