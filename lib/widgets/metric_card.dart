import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/theme.dart';
import 'animations.dart';
import 'glass_panel.dart';

/// A single headline number with a label.
///
/// There were two different private `_StatCard`s in the app — one on Home, a
/// second, unrelated one on the dashboard — plus several one-off stat rows.
/// This is the shared one.
class MetricCard extends StatelessWidget {
  const MetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color,
    this.caption,
    this.onTap,
    this.index = 0,
    this.dense = false,
    this.animateValue = true,
  });

  final String label;

  /// Pre-formatted, so callers keep control of currency and compaction.
  final String value;

  final IconData icon;
  final Color? color;

  /// Optional secondary line — a delta, a share, a timeframe.
  final String? caption;

  final VoidCallback? onTap;
  final int index;

  /// Lays the icon beside the number instead of above it, for 2-up grids.
  final bool dense;

  /// Counts the number up on first paint when it parses as a number.
  final bool animateValue;

  // Match standalone numbers/currency (compact suffixes like 12.5k / 1.2L OK);
  // skip codes (SKU-42), dates (2026-04-01), times (12:30), versions (1.2.3),
  // ratios (1/5), scientific notation (1e5), leading-zero IDs (0042), and
  // trailing commas (1,234,).
  static final RegExp _firstNumber = RegExp(
    r'(?<![A-Za-z0-9.,:/\-])(?:-?(?:0|[1-9][0-9]{0,2}(?:,[0-9]{2,3})*|[1-9][0-9]*)(?:\.[0-9]+)?)(?![0-9:,/\-]|(?:\.[0-9])|(?:[eE][+-]?[0-9]))',
  );
  static final RegExp _indianGrouping = RegExp(
    r'^-?\d{1,2}(?:,\d{2})*,\d{3}(?:\.\d+)?$',
  );

  @override
  Widget build(BuildContext context) {
    final accent = color == null
        ? AppTheme.primary(context)
        : AppTheme.adaptiveAccent(context, color!);
    final match = animateValue ? _firstNumber.firstMatch(value) : null;
    final token = match?.group(0);
    final numeric = token != null
        ? double.tryParse(token.replaceAll(',', ''))
        : null;
    final decimals =
        token != null && token.contains('.') ? token.split('.').last.length : 0;
    final hasCommas = token != null && token.contains(',');
    final suffix = decimals > 0 ? '.${'0' * decimals}' : '';
    final numberFmt = hasCommas
        ? NumberFormat(
            _indianGrouping.hasMatch(token) ? '#,##,##0$suffix' : '#,##0$suffix',
          )
        : null;
    final valueStyle = Theme.of(context).textTheme.headlineMedium?.copyWith(
      fontFeatures: AppTheme.tabular,
    );

    final valueText = match != null && numeric != null && numeric.abs() < 1e9
        ? CountUpText(
            numeric,
            // Preserves prefix/suffix, decimal precision, and comma grouping
            // so currency figures like "₹1,234.50" never lose paise or commas.
            formatter: (v) {
              final clean = decimals == 0 && v.round() == 0 ? 0 : v;
              final formatted = numberFmt != null
                  ? numberFmt.format(clean)
                  : clean.toStringAsFixed(decimals);
              return value.replaceRange(match.start, match.end, formatted);
            },
            style: valueStyle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: valueStyle,
          );

    final iconChip = Container(
      width: dense ? 36 : 42,
      height: dense ? 36 : 42,
      decoration: BoxDecoration(
        color: AppTheme.well(context),
        shape: BoxShape.circle,
        boxShadow: AppTheme.shadowFor(context, level: 0),
        border: Border.all(
          color: accent.withValues(alpha: AppTheme.isDark(context) ? 0.25 : 0.16),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(icon, size: dense ? 17 : 20, color: accent),
    );

    final labelText = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelMedium,
    );

    return FadeSlideIn(
      index: index,
      child: GlassCard(
        onTap: onTap,
        borderRadius: AppTheme.radiusLG,
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          child: dense
              ? Row(
                  children: [
                    iconChip,
                    const SizedBox(width: AppTheme.spacingMD),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [valueText, labelText],
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        iconChip,
                        const Spacer(),
                        if (onTap != null)
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: AppTheme.iconMute(context),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.spacingMD),
                    valueText,
                    labelText,
                    if (caption != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        caption!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: accent, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
