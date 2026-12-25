import 'package:flutter/material.dart';

import '../../config/settings_catalog.dart';
import '../../config/theme.dart';
import '../../utils/desk.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import 'settings_context.dart';
import 'settings_focus.dart';
import 'settings_page_shell.dart';
import 'settings_search_field.dart';

/// A named run of catalogued settings on a [SettingsLeafPage].
class SettingsLeafGroup {
  const SettingsLeafGroup({
    required this.title,
    required this.leafIds,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<String> leafIds;
}

/// A settings page that is nothing but navigation rows.
///
/// Team, Data and Help are all the same page with different contents: a few
/// named groups of catalogued destinations, each row shown exactly when the
/// catalog says the user may see it. Writing that once means those three pages
/// cannot drift apart, and — more to the point — cannot drift from what search
/// will find, since both ask the same question of the same catalog.
class SettingsLeafPage extends StatefulWidget {
  const SettingsLeafPage({
    super.key,
    required this.icon,
    required this.title,
    required this.accent,
    required this.groups,
    this.subtitle,
    this.focusId,
    this.emptyMessage = 'Nothing here is available to you.',
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color accent;
  final List<SettingsLeafGroup> groups;
  final String? focusId;
  final String emptyMessage;

  @override
  State<SettingsLeafPage> createState() => _SettingsLeafPageState();
}

class _SettingsLeafPageState extends State<SettingsLeafPage>
    with SettingsFocusMixin {
  bool _resolved = false;

  @override
  Widget build(BuildContext context) {
    if (!_resolved) {
      _resolved = true;
      focusAfterLayout(widget.focusId ?? settingsAnchorOf(context));
    }

    final ctx = settingsVisibilityContext(context);
    final sections = <Widget>[];
    var rowIndex = 0;

    for (final group in widget.groups) {
      final rows = <Widget>[];
      for (final id in group.leafIds) {
        final leaf = SettingsCatalog.leafById(id);
        if (leaf == null || !isSettingVisible(leaf, ctx)) continue;
        rows.add(
          KeyedSubtree(
            key: keyFor(leaf.id),
            child: AppListRow(
              index: rowIndex++,
              icon: leaf.icon,
              accent: leaf.accent,
              title: leaf.title,
              subtitle: leaf.subtitle,
              highlighted: isFlashing(leaf.id),
              onTap: () => openSetting(context, leaf),
            ),
          ),
        );
      }
      if (rows.isEmpty) continue;
      sections.add(
        SettingsGroup(
          title: group.title,
          subtitle: group.subtitle,
          children: rows,
        ),
      );
    }

    return AppScreenScaffold(
      icon: widget.icon,
      title: widget.title,
      subtitle: widget.subtitle,
      iconColor: widget.accent,
      maxWidth: settingsWidth,
      constrainWidth: !Desk.of(context),
      isEmpty: sections.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.lock_outline_rounded,
        title: 'Nothing to set up',
        subtitle: widget.emptyMessage,
      ),
      body: SettingsPageBody(children: [SettingsColumns(children: sections)]),
    );
  }
}

/// Customers and suppliers.
class SettingsTeamScreen extends StatelessWidget {
  const SettingsTeamScreen({super.key, this.focusId});

  final String? focusId;

  @override
  Widget build(BuildContext context) => SettingsLeafPage(
    focusId: focusId,
    icon: Icons.handshake_rounded,
    title: 'Customers and suppliers',
    subtitle: 'Who you trade with',
    accent: AppTheme.indigo(context),
    emptyMessage: 'Ask the owner if you need to see them.',
    groups: const [
      SettingsLeafGroup(
        title: 'Customers and suppliers',
        leafIds: ['team.vendors', 'team.customers'],
      ),
    ],
  );
}

/// Spreadsheets, maintenance and the bulk tools.
class SettingsDataScreen extends StatelessWidget {
  const SettingsDataScreen({super.key, this.focusId});

  final String? focusId;

  @override
  Widget build(BuildContext context) => SettingsLeafPage(
    focusId: focusId,
    icon: Icons.dataset_rounded,
    title: 'Lists and tools',
    subtitle: 'Bring a list, take one out, change many',
    accent: AppTheme.violet(context),
    emptyMessage: 'Ask the owner if you need these.',
    groups: const [
      SettingsLeafGroup(
        title: 'Your lists',
        leafIds: ['data.import', 'data.export'],
      ),
      SettingsLeafGroup(title: 'Check for mistakes', leafIds: ['data.health']),
      SettingsLeafGroup(
        title: 'Many products at once',
        leafIds: ['data.bulkStockIn', 'data.bulkEdit'],
      ),
      SettingsLeafGroup(
        title: 'More than one shop',
        leafIds: ['data.companySwitcher'],
      ),
    ],
  );
}

/// Help, the activity trail, and the legal pages.
class SettingsHelpScreen extends StatelessWidget {
  const SettingsHelpScreen({super.key, this.focusId});

  final String? focusId;

  @override
  Widget build(BuildContext context) => SettingsLeafPage(
    focusId: focusId,
    icon: Icons.help_outline_rounded,
    title: 'Help and about',
    subtitle: 'Ask Chiku, policies and app info',
    accent: AppTheme.adaptiveAccent(context, AppTheme.cyanColor),
    groups: const [
      SettingsLeafGroup(
        title: 'Help',
        leafIds: ['help.guides', 'help.activity'],
      ),
      SettingsLeafGroup(title: 'About', leafIds: ['help.about']),
      SettingsLeafGroup(
        title: 'Legal',
        leafIds: [
          'help.privacy',
          'help.terms',
          'help.support',
          'help.dataDeletion',
        ],
      ),
    ],
  );
}
