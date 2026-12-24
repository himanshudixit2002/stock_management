import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// Rows on one panel, each built only when it comes into view.
///
/// It looks like a `GlassPanel` with a column of rows in it. That builds all of
/// them at once, and a hundred found products held up every letter typed.
class PanelSliver extends StatelessWidget {
  const PanelSliver({
    super.key,
    required this.count,
    required this.row,
    this.indent = 0,
  });

  final int count;
  final Widget Function(int index) row;

  /// Where the thin lines begin: past the pictures.
  final double indent;

  @override
  Widget build(BuildContext context) {
    const round = Radius.circular(AppTheme.radiusLG);
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: AppTheme.glassContent(context),
        borderRadius: const BorderRadius.all(round),
        border: Border.all(color: AppTheme.glassBorderCont(context)),
        boxShadow: AppTheme.shadowFor(context, level: 1),
      ),
      sliver: SliverPadding(
        // Inside the border.
        padding: const EdgeInsets.all(1),
        sliver: SliverList.separated(
          itemCount: count,
          separatorBuilder: (_, _) => Divider(height: 1, indent: indent),
          itemBuilder: (_, i) => ClipRRect(
            borderRadius: BorderRadius.vertical(
              top: i == 0 ? round : Radius.zero,
              bottom: i == count - 1 ? round : Radius.zero,
            ),
            // The ripple of a row is drawn on it.
            child: Material(type: MaterialType.transparency, child: row(i)),
          ),
        ),
      ),
    );
  }
}
