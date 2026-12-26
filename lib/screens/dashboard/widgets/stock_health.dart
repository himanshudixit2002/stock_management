import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/glass_panel.dart';
import 'dashboard_panel.dart' show countFormat;

/// How many products there is enough of, little of, and nothing of.
///
/// Three numbers do not say whether three is a lot. The bar over them does.
class StockHealth extends StatelessWidget {
  const StockHealth({
    super.key,
    required this.total,
    required this.low,
    required this.out,
    this.loading = false,
    this.onFine,
    this.onLow,
    this.onOut,
  });

  final int total;
  final int low;
  final int out;
  final bool loading;
  final VoidCallback? onFine;
  final VoidCallback? onLow;
  final VoidCallback? onOut;

  @override
  Widget build(BuildContext context) {
    final fine = math.max(0, total - low - out);
    final bar = _Bar(fine: fine, low: low, out: out);
    final counts = [
      _Count(
        count: loading ? null : fine,
        label: 'Fine',
        color: AppTheme.success(context),
        onTap: onFine,
      ),
      _Count(
        count: loading ? null : low,
        label: 'Running low',
        color: AppTheme.warning(context),
        onTap: onLow,
      ),
      _Count(
        count: loading ? null : out,
        label: 'Finished',
        color: AppTheme.danger(context),
        onTap: onOut,
      ),
    ];
    return GlassPanel(
      useContentVariant: true,
      child: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 620
            ? Padding(
                padding: const EdgeInsets.fromLTRB(10, 16, 10, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: bar,
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final count in counts) Expanded(child: count),
                      ],
                    ),
                  ],
                ),
              )
            : Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 10, 6),
                child: Row(
                  children: [
                    Expanded(child: bar),
                    const SizedBox(width: 20),
                    for (final count in counts)
                      SizedBox(width: 128, child: count),
                  ],
                ),
              ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fine, required this.low, required this.out});

  final int fine;
  final int low;
  final int out;

  @override
  Widget build(BuildContext context) {
    final total = fine + low + out;
    final radius = BorderRadius.circular(AppTheme.radiusXS);
    return ExcludeSemantics(
      child: SizedBox(
        height: 16,
        child: total == 0
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.well(context),
                  borderRadius: radius,
                ),
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 3,
                children: [
                  for (final (count, color) in [
                    (fine, AppTheme.leaf),
                    (low, AppTheme.marigoldDeep),
                    (out, AppTheme.rani),
                  ])
                    if (count > 0)
                      Expanded(
                        // One finished product among a thousand still shows.
                        flex: math.max(count, (total * .03).ceil()),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: radius,
                          ),
                        ),
                      ),
                ],
              ),
      ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count({
    required this.count,
    required this.label,
    required this.color,
    this.onTap,
  });

  /// Null while it is not known.
  final int? count;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final format = countFormat(context);
    return Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: count == null || onTap == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onTap!();
              },
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (count case final count?)
                CountUpText(
                  count,
                  formatter: (value) => format(value.round()),
                  style: AppTheme.display(
                    24,
                    height: 1.17,
                    color: count > 0 ? color : AppTheme.textTer(context),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              else
                Container(
                  width: 40,
                  height: 28,
                  decoration: BoxDecoration(
                    color: AppTheme.well(context),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                  ),
                ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
