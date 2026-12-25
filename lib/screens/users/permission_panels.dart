import 'package:flutter/material.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../utils/dialogs.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../settings/settings_page_shell.dart';

/// "Also on: Take goods out, See bills." when a switch took [others] along. Null
/// when it did not.
String? alsoSwitched(Map<String, bool> others) {
  final names = [
    for (final other in others.keys)
      if (!AppPermissions.asksNothing.contains(other))
        AppPermissions.labelFor(other),
  ];
  if (names.isEmpty) return null;
  final shown = names.take(4).join(', ');
  final more = names.length > 4 ? ' and ${names.length - 4} more' : '';
  return '${others.values.first ? 'Also on' : 'Also off'}: $shown$more.';
}

/// Says so, in place of what the last switch said.
void tellAlsoSwitched(BuildContext context, Map<String, bool> others) {
  final words = alsoSwitched(others);
  if (words == null) return;
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  showInfoSnackBar(context, words);
}

/// Switches that belong together, under the part of the app they are for.
typedef PermissionPart = (PermissionGroup, List<PermissionDef>);

/// The switches worth showing: for what this shop uses, and what is not only the
/// owner's. [had] is what was allowed when the page opened: a right somebody has
/// is always shown, so that it can be taken away.
List<PermissionPart> permissionParts(
  Map<String, bool> had, {
  required bool Function(String right) used,
}) {
  bool shown(PermissionDef perm) {
    final on = had[perm.key] ?? false;
    return AppPermissions.isOffered(perm.key, on: on) && (on || used(perm.key));
  }

  return [
    for (final group in AppPermissions.groups)
      if ([
            for (final perm in AppPermissions.byGroup(group.id))
              if (shown(perm)) perm,
          ]
          case final perms when perms.isNotEmpty)
        (group, perms),
  ];
}

/// "Nothing", "Everything" or "3 of 7".
String partWords(int allowed, int all) => allowed == 0
    ? 'Nothing'
    : allowed == all
    ? 'Everything'
    : '$allowed of $all';

/// All switches of a role or a person on a computer: a panel for each part of
/// the app, side by side and none of them folded.
class PermissionPanels extends StatelessWidget {
  const PermissionPanels({
    super.key,
    required this.parts,
    required this.allows,
    required this.onChanged,
    this.special,
  });

  final List<PermissionPart> parts;
  final bool Function(PermissionDef perm) allows;

  final void Function(PermissionDef perm, bool value) onChanged;

  /// What makes [allows] different from what one would expect, in a few words.
  final String? Function(PermissionDef perm)? special;

  @override
  Widget build(BuildContext context) {
    return SettingsColumns(
      weights: [for (final (_, perms) in parts) perms.length + 1],
      children: [
        for (final (group, perms) in parts)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _panel(context, group, perms),
          ),
      ],
    );
  }

  Widget _panel(
    BuildContext context,
    PermissionGroup group,
    List<PermissionDef> perms,
  ) {
    final allowed = perms.where(allows).length;
    return GlassPanel(
      useContentVariant: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 54),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                  child: Row(
                    children: [
                      ToyBlock(
                        icon: group.icon,
                        // Without paint while they can do nothing there.
                        color: allowed == 0
                            ? AppTheme.iconMute(context)
                            : LetterBlock.paintOf(group.label),
                        size: 32,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          group.label,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      Text(
                        partWords(allowed, perms.length),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontFeatures: AppTheme.tabular,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
              ),
              for (final perm in perms) ...[
                const Divider(height: 1),
                _line(context, perm),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, PermissionDef perm) {
    final note = special?.call(perm);
    final value = allows(perm);
    return MergeSemantics(
      child: InkWell(
        onTap: () => onChanged(perm, !value),
        hoverColor: AppTheme.hoverTint(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      perm.label,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    Text(
                      note ?? perm.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        fontWeight: note == null
                            ? FontWeight.w400
                            : FontWeight.w600,
                        color: note == null
                            ? AppTheme.textSec(context)
                            : AppTheme.warning(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // One of a hundred: smaller than a switch that stands alone.
              Transform.scale(
                scale: .8,
                child: Switch(
                  value: value,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (v) => onChanged(perm, v),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
