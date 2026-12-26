import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/settings_catalog.dart';
import '../../config/theme.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';

/// How wide a settings page is at most on a computer: two columns of rows.
const double settingsWidth = PageWidths.form;

/// Keeps what is on a page in its middle, at most [width] wide on a computer
/// and as wide as a form on a tablet.
class PageWidth extends StatelessWidget {
  const PageWidth({super.key, this.width = settingsWidth, required this.child});

  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: Desk.of(context) ? width : Responsive.formMaxWidth(context),
      ),
      child: child,
    ),
  );
}

/// The body of a settings sub-page.
///
/// Every sub-page is the same shape — a scrolling column of named groups, each
/// a header over a short run of rows — so the shape lives here rather than
/// being retyped six times. It also fixes the padding at one value, which is
/// what the old screen's per-tile `kIsWeb && isDesktop` forks kept getting
/// slightly differently.
///
/// On a computer the groups go into a [SettingsColumns].
class SettingsPageBody extends StatelessWidget {
  const SettingsPageBody({
    super.key,
    required this.children,
    this.width = settingsWidth,
    this.controller,
  });

  final List<Widget> children;
  final ScrollController? controller;

  /// At most, on a computer. Give the scaffold the same.
  final double width;

  @override
  Widget build(BuildContext context) {
    final horizontal = Responsive.horizontalPadding(context);
    return PageWidth(
      width: width,
      // Not a ListView: that builds only what is near the screen, so a
      // search hit further down the page had nothing to scroll to.
      child: SingleChildScrollView(
        controller: controller,
        padding: EdgeInsets.fromLTRB(
          horizontal,
          Desk.of(context) ? 4 : AppTheme.spacingMD,
          horizontal,
          40,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// Short groups that are read one by one: below each other on a phone, in two
/// or three columns on a computer. They go down the first column and then down
/// the next, so their order stays.
class SettingsColumns extends StatelessWidget {
  const SettingsColumns({super.key, required this.children, this.weights});

  final List<Widget> children;

  /// How high each of [children] is, in rows. Without it a group is as high as
  /// it has rows, and its title.
  final List<int>? weights;

  /// A row with a picture, two lines and a switch is cramped in less.
  static const double _column = 360;

  static int _weightOf(Widget child) => switch (child) {
    KeyedSubtree(:final child) => _weightOf(child),
    SettingsGroup(:final children) =>
      children.isEmpty ? 0 : children.length + 1,
    _ => 2,
  };

  /// Cuts them into [columns] at most, the longest as short as it can be.
  List<List<Widget>> _cut(int columns) {
    final high = weights ?? [for (final child in children) _weightOf(child)];
    for (var most = high.fold(1, math.max); ; most++) {
      final cut = [<Widget>[]];
      var filled = 0;
      for (final (i, child) in children.indexed) {
        if (filled > 0 && filled + high[i] > most) {
          cut.add([]);
          filled = 0;
        }
        cut.last.add(child);
        filled += high[i];
      }
      if (cut.length <= columns) return cut;
    }
  }

  static Widget _below(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );

  @override
  Widget build(BuildContext context) {
    if (!Desk.of(context)) return _below(children);
    final least = MediaQuery.textScalerOf(context).scale(_column);
    return LayoutBuilder(
      builder: (context, box) {
        final cut = _cut((box.maxWidth / least).floor().clamp(1, 3));
        if (cut.length == 1) return _below(children);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, column) in cut.indexed) ...[
              if (i > 0) const SizedBox(width: 20),
              Expanded(child: _below(column)),
            ],
          ],
        );
      },
    );
  }
}

/// A named run of rows on a settings page.
///
/// [anchor] is what a settings search hit scrolls to: the group, not the
/// individual field, which is why the breadcrumb on a search result names a
/// group too.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: title, subtitle: subtitle),
          const SizedBox(height: AppTheme.spacingSM),
          ...RowPanel.group(children),
        ],
      ),
    );
  }
}

/// A short explanatory note under a group — used where a switch has a
/// consequence worth stating before it is flipped.
class SettingsNote extends StatelessWidget {
  const SettingsNote({super.key, required this.text, this.icon, this.color});

  final String text;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color == null
        ? AppTheme.info(context)
        : AppTheme.adaptiveAccent(context, color!);
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
      child: Container(
        // Words are hard to read over the whole width of a computer.
        constraints: Desk.of(context)
            ? const BoxConstraints(maxWidth: 720)
            : null,
        padding: const EdgeInsets.all(AppTheme.spacingMD),
        decoration: BoxDecoration(
          color: AppTheme.noteFill(context, accent),
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon ?? Icons.info_outline_rounded, size: 18, color: accent),
            const SizedBox(width: AppTheme.spacingSM),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.textSec(context),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether [ctx] can see [id], for a sub-page deciding whether to draw a row.
///
/// Sub-pages ask the catalog rather than repeating a permission check, so a row
/// is visible on its page exactly when it is findable in search.
bool canSee(String id, SettingsVisibilityContext ctx) {
  final leaf = SettingsCatalog.leafById(id);
  return leaf != null && isSettingVisible(leaf, ctx);
}
