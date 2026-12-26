import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/business_needs.dart';
import '../../config/desk_menu.dart';
import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../config/word_match.dart';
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
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/records.dart';
import '../settings/settings_page_shell.dart';
import '../settings/settings_search_field.dart';
import '../setup/widgets/need_preview_sheet.dart';
import '../setup/widgets/previews.dart';

/// Everything the app can do: what this workspace uses, ready to open, and
/// what it has put away, with a button to bring each one back.
///
/// Home shows only a few tools, so this is the promise that nothing is lost. The
/// groups are the ones of the menu of a computer, and a chip shows one of them: on
/// a phone the list is almost seven screens long.
class AllFeaturesScreen extends StatefulWidget {
  const AllFeaturesScreen({super.key});

  @override
  State<AllFeaturesScreen> createState() => _AllFeaturesScreenState();
}

class _AllFeaturesScreenState extends State<AllFeaturesScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  String _query = '';

  /// The one group that is shown, by its name. Null shows them all.
  String? _group;

  /// What is being switched on right now, so its button cannot be hit twice.
  String? _saving;

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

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

    final groups = <_Group>[
      for (final group in DeskMenu.groupsFor(vis))
        _Group(
          group.title,
          FeatureMap.categoryColor(
            FeatureCategory.values.byName(group.id),
            context,
          ),
          [for (final item in group.items) _Page.ofMenu(item)],
        ),
      _Group(
        FeatureMap.categoryMeta[FeatureCategory.more]!.title,
        FeatureMap.categoryColor(FeatureCategory.more, context),
        [
          for (final e in vis.entriesIn(FeatureCategory.more))
            // The assistant has a button of its own on Home, not a screen.
            if (e.id != 'aiAssistant') _Page.ofMenu(DeskMenuItem.of(e)),
        ],
      ),
    ].where((group) => group.pages.isNotEmpty).toList();
    final putAway = canManage
        ? _putAway(vis, WorkspaceNeeds(settings, billing))
        : const <_PutAway>[];
    // Whoever types gets one list, with what fits best on top.
    final found = <(int, Color, _Page)>[
      if (_query.isNotEmpty)
        for (final group in groups)
          for (final page in group.pages)
            if (page.score(_query) case final score when score > 0)
              (score, group.color, page),
    ]..sort((a, b) => b.$1 - a.$1);
    // Somebody who used it last week looks for it by its name. The list itself does not
    // show what nobody can have.
    final closed = [
      if (_query.isNotEmpty)
        if (vis.plan case final plan?)
          for (final e in FeatureMap.all)
            if (FeatureMap.isSwitchedOff(e.id, plan) &&
                _Page.ofMenu(DeskMenuItem.of(e)).isCalled(_query))
              e,
    ];
    final chosen = _query.isEmpty ? _group : null;

    final desk = Desk.of(context);
    final guides = [
      AppListRow(
        icon: Icons.slideshow_rounded,
        accent: AppTheme.primaryColor,
        title: 'See each one, with pictures',
        subtitle: 'What it is, how it works and where to find it',
        onTap: () => Navigator.pushNamed(context, AppRoutes.setupEverything),
      ),
      if (vis.allowsId('setupGuide'))
        AppListRow(
          icon: Icons.checklist_rounded,
          accent: AppTheme.accentColor,
          title: 'Set up with me',
          subtitle: 'One question at a time, stop any time',
          onTap: () => Navigator.pushNamed(context, AppRoutes.setupGuide),
        ),
    ];

    final showGuides = canManage && _query.isEmpty && chosen == null;
    void choose(String? group) {
      setState(() => _group = group);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }

    return AppScreenScaffold(
      icon: Icons.apps_rounded,
      title: 'All features',
      maxWidth: FormSides.widest,
      constrainWidth: !desk,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageWidth(
            width: FormSides.widest,
            child: ListTools(
              search: SettingsSearchField(
                controller: _search,
                hintText: 'What do you want to do?',
                onChanged: (v) => setState(() => _query = v.trim()),
              ),
              chips: [
                for (final name in [null, for (final g in groups) g.title])
                  ChoiceChip(
                    label: Text(name ?? 'All'),
                    selected: chosen == name && _query.isEmpty,
                    onSelected: (_) {
                      _search.clear();
                      _query = '';
                      choose(name);
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: SettingsPageBody(
              controller: _scroll,
              width: FormSides.widest,
              children: [
                if (showGuides)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
                    child: desk
                        // On the lines of the columns below.
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: 20,
                            children: [
                              for (final guide in guides)
                                Expanded(child: RowPanel(children: [guide])),
                            ],
                          )
                        : RowPanel(children: guides),
                  ),
                SettingsColumns(
                  children: [
                    if (found.isNotEmpty)
                      SettingsGroup(
                        title: 'Found',
                        children: [
                          for (final (_, color, page) in found)
                            _row(page, color),
                        ],
                      ),
                    if (_query.isEmpty)
                      for (final group in groups)
                        if (chosen == null || chosen == group.title)
                          SettingsGroup(
                            title: group.title,
                            children: [
                              for (final page in group.pages)
                                _row(page, group.color),
                            ],
                          ),
                    if (putAway.isNotEmpty && chosen == null)
                      SettingsGroup(
                        title: 'More you can switch on',
                        subtitle: 'Off for now, so they stay out of your way',
                        children: [
                          for (final item in putAway) _putAwayRow(item),
                        ],
                      ),
                    if (closed.isNotEmpty)
                      SettingsGroup(
                        title: 'Switched off for now',
                        subtitle: 'What you saved is safe',
                        children: [
                          for (final e in closed)
                            AppListRow(
                              key: ValueKey('closed-${e.id}'),
                              icon: e.icon,
                              accent: AppTheme.textTertiary,
                              title: e.label,
                              subtitle: 'It does not work at the moment',
                            ),
                        ],
                      ),
                  ],
                ),
                if (_query.isNotEmpty &&
                    found.isEmpty &&
                    putAway.isEmpty &&
                    closed.isEmpty)
                  EmptyStateWidget(
                    icon: Icons.search_off_rounded,
                    title: 'Nothing found',
                    subtitle: 'Nothing here is called "$_query".',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(_Page page, Color color) => AppListRow(
    icon: page.icon,
    accent: color,
    title: page.name,
    subtitle: page.about,
    onTap: () => Navigator.pushNamed(context, page.route),
  );

  /// Needs that are off, and single features hidden inside a need that is on.
  List<_PutAway> _putAway(FeatureVisibility vis, WorkspaceNeeds needs) {
    final active = needs.active;
    return [
      for (final need in BusinessNeeds.all)
        if (!active.contains(need.id) && need.isOpenIn(vis.plan))
          _PutAway(
            id: need.id,
            icon: need.icon,
            title: need.title,
            subtitle: [
              for (final id in need.opensIn(vis.plan))
                FeatureMap.getById(id)!.label,
            ].join(', '),
            pages: [
              for (final id in need.opensIn(vis.plan)) FeatureMap.getById(id)!,
            ],
            turnOn: () => UnsentChanges.instance.keep(needs.set(need.id, true)),
            look: need,
          ),
      for (final entry in FeatureMap.switchable)
        if (vis.gates.hiddenFeatures.contains(entry.id) &&
            vis.isOpen(entry.id) &&
            (BusinessNeeds.ofFeature(entry.id) == null ||
                active.contains(BusinessNeeds.ofFeature(entry.id)!.id)))
          _PutAway(
            id: entry.id,
            icon: entry.icon,
            title: entry.label,
            subtitle: entry.subtitle,
            pages: [entry],
            turnOn: () => needs.settings.setFeatureHidden(entry.id, false),
          ),
    ].where((item) => _query.isEmpty || item.fits(_query)).toList();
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
    required this.pages,
    required this.turnOn,
    this.look,
  });

  /// Shown with a picture when the row is tapped.
  final BusinessNeed? look;

  final String id;
  final IconData icon;
  final String title;
  final String subtitle;

  /// What it brings back. Each of them is found by its name and its other names.
  final List<FeatureEntry> pages;
  final Future<bool> Function() turnOn;

  bool fits(String typed) =>
      wordScore(typed, name: title) > 0 ||
      pages.any((e) => _Page.ofMenu(DeskMenuItem.of(e)).score(typed) > 0);
}

class _Group {
  const _Group(this.title, this.color, this.pages);

  final String title;
  final Color color;
  final List<_Page> pages;
}

class _Page {
  _Page.ofMenu(DeskMenuItem item)
    : id = item.id,
      name = item.label,
      about = item.about,
      icon = item.icon,
      route = item.route;

  final String id;
  final String name;
  final String about;
  final IconData icon;
  final String route;

  int score(String typed) => wordScore(
    typed,
    name: name,
    alsoCalled: [FeatureVisibility.otherNamesOf(id)],
    about: about,
  );

  /// Whether [typed] is its name, or one that people have for it.
  bool isCalled(String typed) =>
      wordScore(
        typed,
        name: name,
        alsoCalled: [FeatureVisibility.otherNamesOf(id)],
      ) >
      0;
}
