import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/goods_count.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/product_visuals.dart';
import 'dashboard_panel.dart';

/// One name of a [RankedPanel].
class RankedRow {
  const RankedRow({
    required this.name,
    required this.count,
    this.words,
    this.look,
    this.onTap,
  });

  final String name;

  /// How long the bar is.
  final double count;

  /// How much it is, when that is no plain number: `12.5 kg`.
  final String? words;

  /// Its picture, when it is a product.
  final ProductLook? look;
  final VoidCallback? onTap;
}

/// Names with a bar under each, as long as its count. The first is the longest.
class RankedPanel extends StatefulWidget {
  const RankedPanel({
    super.key,
    required this.title,
    required this.hint,
    required this.rows,
    this.color,
    this.few,
    this.nothing = '',
    this.loading = false,
  });

  final String title;
  final String hint;
  final List<RankedRow> rows;

  /// Of the bars.
  final Color? color;

  /// How many to show until the others are asked for. Null shows all.
  final int? few;

  /// Said when there are no [rows].
  final String nothing;
  final bool loading;

  @override
  State<RankedPanel> createState() => _RankedPanelState();
}

class _RankedPanelState extends State<RankedPanel> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final few = widget.few;
    // A button that brings one more row takes as much room as the row.
    final cut = few != null && !_all && rows.length > few + 1;
    return DashboardPanel(
      title: widget.title,
      hint: Text(widget.hint, style: DashboardPanel.quiet(context)),
      child: rows.isEmpty
          ? DashboardPanel.nothing(
              context,
              widget.nothing,
              loading: widget.loading,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 4),
                for (final row in cut ? rows.take(few) : rows)
                  _Row(
                    row,
                    share: row.count / rows.first.count,
                    color: widget.color ?? AppTheme.primary(context),
                  ),
                if (cut)
                  Center(
                    child: TextButton(
                      onPressed: () => setState(() => _all = true),
                      child: Text('Show all ${rows.length}'),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.row, {required this.share, required this.color});

  final RankedRow row;

  /// Of the longest bar.
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: row.onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (row.look case final look?) ...[
            ProductAvatar(look: look, size: 40),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        row.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 110),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          row.words ??
                              countFormat(context)(roundCount(row.count)),
                          style: AppTheme.display(
                            15.5,
                            weight: FontWeight.w700,
                            height: 1.2,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: ColoredBox(
                    color: AppTheme.well(context),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: share.clamp(.015, 1),
                      child: Container(
                        height: 6,
                        decoration: BoxDecoration(
                          color: color,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
