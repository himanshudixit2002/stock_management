import 'package:flutter/material.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../settings/settings_page_shell.dart';

/// The parts of the app somebody may be allowed to work in.
List<(PermissionGroup, List<PermissionDef>)> permissionParts() => [
  for (final group in AppPermissions.groups)
    if (AppPermissions.byGroup(group.id) case final perms when perms.isNotEmpty)
      (group, perms),
];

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
    required this.allows,
    required this.onChanged,
    required this.keyOf,
    this.onChangedAll,
    this.special,
  });

  final bool Function(PermissionDef perm) allows;

  /// Null while nothing here can be changed.
  final void Function(PermissionDef perm, bool value)? onChanged;

  /// For [PermissionIndex], to bring a part into view.
  final GlobalKey Function(PermissionGroup group) keyOf;

  /// Everything in one part at once.
  final void Function(List<PermissionDef> perms, bool value)? onChangedAll;

  /// What makes [allows] different from what one would expect, in a few words.
  final String? Function(PermissionDef perm)? special;

  @override
  Widget build(BuildContext context) {
    final parts = permissionParts();
    return SettingsColumns(
      weights: [for (final (_, perms) in parts) perms.length + 1],
      children: [
        for (final (group, perms) in parts)
          Padding(
            key: keyOf(group),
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
    final all = allowed == perms.length;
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
                      if (onChangedAll case final onChangedAll?)
                        TextButton(
                          onPressed: () => onChangedAll(perms, !all),
                          child: Text(all ? 'None' : 'All'),
                        )
                      else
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
    final onChanged = this.onChanged;
    return MergeSemantics(
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged(perm, !value),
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
                  onChanged: onChanged == null
                      ? null
                      : (v) => onChanged(perm, v),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The parts by name, beside the [PermissionPanels]: what can be done in each,
/// and a way to it. The switches together are three screens high.
class PermissionIndex extends StatelessWidget {
  const PermissionIndex({
    super.key,
    required this.allows,
    required this.keyOf,
    this.changed,
  });

  final bool Function(PermissionDef perm) allows;
  final GlobalKey Function(PermissionGroup group) keyOf;

  /// Whether something in this part is not as one would expect.
  final bool Function(List<PermissionDef> perms)? changed;

  static void _show(GlobalKey key) {
    final panel = key.currentContext;
    if (panel == null) return;
    Scrollable.ensureVisible(
      panel,
      duration: MediaQuery.disableAnimationsOf(panel)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (group, perms) in permissionParts())
          _line(context, group, perms),
      ],
    ),
  );

  Widget _line(
    BuildContext context,
    PermissionGroup group,
    List<PermissionDef> perms,
  ) {
    final special = changed?.call(perms) ?? false;
    return InkWell(
      onTap: () => _show(keyOf(group)),
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      hoverColor: AppTheme.hoverTint(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                group.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              partWords(perms.where(allows).length, perms.length),
              style: TextStyle(
                fontSize: 12.5,
                fontFeatures: AppTheme.tabular,
                fontWeight: special ? FontWeight.w700 : FontWeight.w400,
                color: special
                    ? AppTheme.warning(context)
                    : perms.any(allows)
                    ? AppTheme.textSec(context)
                    : AppTheme.textTer(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
