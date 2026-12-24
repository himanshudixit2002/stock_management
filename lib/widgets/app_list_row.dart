import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../config/motion.dart';
import '../config/theme.dart';
import '../utils/dialogs.dart';
import '../utils/responsive.dart';
import 'animations.dart';
import 'brand/toy_block.dart';
import 'glass_panel.dart';

/// Minimum row height, comfortable and compact.
///
/// Both clear `Responsive.minTouchTargetSize` (44). The settings rows this
/// replaces were `ListTile`s with `dense: true`, `VisualDensity(vertical: -1)`
/// and one logical pixel of vertical padding, so their height depended on
/// whether a subtitle happened to be present and the shortest of them fell
/// under the touch target the rest of the app holds itself to.
const double kAppRowMinHeight = 56;
const double kAppRowMinHeightDense = 48;

/// Rows that belong together, on one panel with a thin line between them.
///
/// Each row used to be a card of its own. Nine cards in a column are nine things
/// to look at; one panel with nine lines is a list.
class RowPanel extends StatelessWidget {
  const RowPanel({super.key, required this.children});

  final List<Widget> children;

  static bool _around(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OnRowPanel>() != null;

  static bool _isRow(Widget child) => switch (child) {
    AppListRow() || AppSwitchRow() => true,
    // A row that search can scroll to.
    KeyedSubtree(:final child) => _isRow(child),
    _ => false,
  };

  /// Puts each run of rows among [children] on a panel, and leaves anything else
  /// (a note, a text field) where it stands.
  static List<Widget> group(List<Widget> children) {
    final out = <Widget>[];
    var run = <Widget>[];
    void close() {
      if (run.isEmpty) return;
      out.add(
        Padding(
          padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
          child: RowPanel(children: run),
        ),
      );
      run = [];
    }

    for (final child in children) {
      if (_isRow(child)) {
        run.add(child);
      } else {
        close();
        out.add(child);
      }
    }
    close();
    return out;
  }

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      child: _OnRowPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0)
                // From where the words begin, past the block.
                Divider(
                  height: 1,
                  indent: AppTheme.spacingLG + 40 + AppTheme.spacingMD,
                  color: AppTheme.dividerC(context),
                ),
              child,
            ],
          ],
        ),
      ),
    ),
  );
}

class _OnRowPanel extends InheritedWidget {
  const _OnRowPanel({required super.child});

  @override
  bool updateShouldNotify(_OnRowPanel oldWidget) => false;
}

/// A tappable row inside a panel.
///
/// Replaces the raw `ListTile`s scattered through reports, settings and roles.
/// Two things it fixes over a bare tile:
///
/// * the ink splash lands *on* the panel. `GlassPanel` is an opaque container
///   with no `Material` of its own, so a tile inside one splashed behind it and
///   the row looked unresponsive;
/// * the leading icon gets a tinted chip, which is what gives a list of rows a
///   scannable left edge instead of a column of identical grey glyphs.
///
/// Type comes from the theme (`titleMedium` / `bodySmall`) and the chip fill
/// from [AppTheme.tint], so a row reads the same as every other list in the app
/// and its dark mode is not a hardcoded light-mode alpha.
class AppListRow extends StatefulWidget {
  const AppListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.leading,
    this.accent,
    this.trailing,
    this.onTap,
    this.index = 0,
    this.showChevron = true,
    this.dense = false,
    this.highlighted = false,
    this.enabled = true,
    this.semanticLabel,
    this.inPanel = false,
  });

  final String title;

  /// The second line. On a settings hub this is the row's live state — "Dark ·
  /// 6 quick actions" — which is what lets a category row answer a question
  /// without being opened.
  final String? subtitle;

  final IconData? icon;

  /// A picture instead of [icon]: the toy of a product, the letter of a person.
  final Widget? leading;
  final Color? accent;
  final Widget? trailing;
  final VoidCallback? onTap;
  final int index;
  final bool showChevron;
  final bool dense;

  /// Paints the accent tint and border, for a moment, so a row arrived at from
  /// search is visibly the one that was asked for.
  final bool highlighted;

  final bool enabled;
  final String? semanticLabel;

  /// The row already lies on a panel, so it does not bring one of its own.
  final bool inPanel;

  @override
  State<AppListRow> createState() => _AppListRowState();
}

class _AppListRowState extends State<AppListRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.accent == null
        ? AppTheme.primary(context)
        : AppTheme.adaptiveAccent(context, widget.accent!);
    final reduce = reduceMotion(context);
    final tappable = widget.enabled && widget.onTap != null;

    final allowHover = kIsWeb && !Responsive.isMobile(context);

    final shared = RowPanel._around(context);
    final inPanel = widget.inPanel || shared;
    final radius = BorderRadius.circular(
      shared
          ? 0
          : inPanel
          ? AppTheme.radiusMD
          : AppTheme.radiusLG,
    );

    Widget row = AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 100),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: widget.highlighted
            ? AppTheme.tint(context, color)
            : (allowHover && _hover
                  ? AppTheme.hoverTint(context)
                  : Colors.transparent),
        borderRadius: radius,
        border: Border.all(
          color: widget.highlighted
              ? color.withValues(alpha: 0.45)
              : Colors.transparent,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: tappable ? widget.onTap : null,
          borderRadius: radius,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: widget.dense
                  ? kAppRowMinHeightDense
                  : kAppRowMinHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spacingLG,
                vertical: AppTheme.spacingSM,
              ),
              child: Row(
                children: [
                  if (widget.leading ??
                          (widget.icon == null
                              ? null
                              : _RowChip(icon: widget.icon!, color: color))
                      case final picture?) ...[
                    picture,
                    const SizedBox(width: AppTheme.spacingMD),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppTheme.textSec(context)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.trailing != null) ...[
                    const SizedBox(width: AppTheme.spacingSM),
                    widget.trailing!,
                  ] else if (tappable && widget.showChevron)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppTheme.iconMute(context),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (allowHover && tappable) {
      row = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: row,
      );
    }

    return FadeSlideIn(
      // Capped: a hub of nine rows at the 55ms stagger interval would take
      // half a second to finish arriving.
      index: widget.index.clamp(0, 5),
      child: Padding(
        padding: EdgeInsets.only(bottom: inPanel ? 0 : AppTheme.spacingSM),
        child: Semantics(
          label: widget.semanticLabel,
          child: Opacity(
            opacity: widget.enabled ? 1 : 0.5,
            child: inPanel
                ? row
                : GlassPanel(
                    borderRadius: AppTheme.radiusLG,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                      child: row,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// A switch on the same geometry as [AppListRow], so a list mixing the two
/// keeps one rhythm.
///
/// [onChanged] returns whether the write succeeded. While it is in flight the
/// switch is replaced by a spinner and further taps are ignored — the toggles
/// this replaces were optimistic with a silent rollback, so a failed write
/// looked like a switch that flicked back on its own.
class AppSwitchRow extends StatefulWidget {
  const AppSwitchRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
    this.accent,
    this.index = 0,
    this.enabled = true,
    this.highlighted = false,
    this.errorText,
    this.disabledReason,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final Color? accent;
  final bool value;

  /// Returns true when the change stuck.
  final Future<bool> Function(bool) onChanged;

  final int index;
  final bool enabled;
  final bool highlighted;

  /// Message shown when [onChanged] reports failure.
  final String Function()? errorText;

  /// Why the row is not interactive, shown in place of the subtitle.
  final String? disabledReason;

  @override
  State<AppSwitchRow> createState() => _AppSwitchRowState();
}

class _AppSwitchRowState extends State<AppSwitchRow> {
  bool _pending = false;

  Future<void> _toggle(bool next) async {
    if (_pending || !widget.enabled) return;
    setState(() => _pending = true);
    final ok = await widget.onChanged(next);
    if (!mounted) return;
    setState(() => _pending = false);
    if (!ok) {
      showErrorSnackBar(
        context,
        widget.errorText?.call() ?? 'Could not save that. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.accent == null
        ? AppTheme.primary(context)
        : AppTheme.adaptiveAccent(context, widget.accent!);
    final interactive = widget.enabled && !_pending;
    final subtitle = widget.disabledReason ?? widget.subtitle;

    final row = AnimatedContainer(
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: widget.highlighted
            ? AppTheme.tint(context, color)
            : Colors.transparent,
        border: Border.all(
          color: widget.highlighted
              ? color.withValues(alpha: 0.45)
              : Colors.transparent,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: interactive ? () => _toggle(!widget.value) : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kAppRowMinHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.spacingLG,
                vertical: AppTheme.spacingSM,
              ),
              child: Row(
                children: [
                  if (widget.icon != null) ...[
                    _RowChip(
                      icon: widget.icon!,
                      color: color,
                      // The chip keeps its tint whether the switch is
                      // on or off. Fading it with the value read as a
                      // disabled row when the switch already says what
                      // the state is.
                      iconColor: widget.value
                          ? color
                          : AppTheme.iconMute(context),
                    ),
                    const SizedBox(width: AppTheme.spacingMD),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: AppTheme.textSec(context)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: AppTheme.spacingSM),
                  SizedBox(
                    width: 52,
                    height: 36,
                    child: Center(
                      child: _pending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Switch(
                              value: widget.value,
                              activeTrackColor: color,
                              onChanged: interactive ? _toggle : null,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return FadeSlideIn(
      index: widget.index.clamp(0, 5),
      child: RowPanel._around(context)
          ? row
          : Padding(
              padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
              child: GlassPanel(
                borderRadius: AppTheme.radiusLG,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppTheme.radiusLG),
                  child: row,
                ),
              ),
            ),
    );
  }
}

/// The painted block in front of a row, which gives a column of rows a left
/// edge the eye can run down.
class _RowChip extends StatelessWidget {
  const _RowChip({required this.icon, required this.color, this.iconColor});

  final IconData icon;
  final Color color;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) =>
      ToyBlock(icon: icon, color: iconColor ?? color, size: 40);
}
