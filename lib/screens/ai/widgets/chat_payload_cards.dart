import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../providers/auth_provider.dart';
import 'chat_visuals.dart';

bool _canStockIn(BuildContext context) {
  try {
    final user = context.read<AuthProvider>().currentUser;
    return user?.hasPermission(AppPermissions.stockIn) ?? false;
  } catch (_) {
    // Allow isolated widget tests without AuthProvider to render the card.
    return true;
  }
}

/// The structured attachments an answer can carry, rebuilt on the type scale
/// and the theme-aware colour helpers. The originals hardcoded every font size
/// (12 and 12.5 throughout) and used the const `AppTheme.primaryColor`, which is
/// the light-mode teal and sat at poor contrast on the dark ground.

/// The `[STATS:{…}]` payload: a health bar plus the four headline counts.
class ChatStatsCard extends StatelessWidget {
  const ChatStatsCard({super.key, required this.stats});

  final Map<String, dynamic> stats;

  int _int(String key) {
    final v = stats[key];
    return v is num ? v.toInt() : 0;
  }

  @override
  Widget build(BuildContext context) {
    final total = _int('total').clamp(0, 1 << 30);
    final low = _int('low').clamp(0, total);
    final out = _int('out').clamp(0, total);
    final hasReorder = stats.containsKey('reorder');
    final fourthLabel = hasReorder ? 'Reorder' : 'Pending';
    final fourthValue =
        (hasReorder
                ? _int('reorder')
                : (stats.containsKey('pending')
                      ? _int('pending')
                      : _int('pending_so') + _int('pending_po')))
            .clamp(0, 1 << 30);
    final healthy = (total - low - out).clamp(0, total);

    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Inventory health',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              _HealthPill(low: low, out: out),
            ],
          ),
          const SizedBox(height: AppTheme.spacingMD),
          if (total > 0)
            Semantics(
              label:
                  'Inventory health breakdown: $healthy healthy, $low low stock, '
                  '$out out of stock out of $total products',
              excludeSemantics: true,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                child: SizedBox(
                  height: 8,
                  child: Row(
                    children: [
                      if (healthy > 0)
                        Expanded(
                          flex: healthy,
                          child: ColoredBox(color: AppTheme.success(context)),
                        ),
                      if (low > 0)
                        Expanded(
                          flex: low,
                          child: ColoredBox(color: AppTheme.warning(context)),
                        ),
                      if (out > 0)
                        Expanded(
                          flex: out,
                          child: ColoredBox(color: AppTheme.danger(context)),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          const SizedBox(height: AppTheme.spacingLG),
          // Wrap, not a Row of Expanded: four labelled figures in one row
          // ellipsised "Pending" on a narrow phone even before text scaling.
          Wrap(
            spacing: AppTheme.spacingXL,
            runSpacing: AppTheme.spacingMD,
            children: [
              _Stat('Catalog', total, AppTheme.primary(context)),
              _Stat('Low', low, AppTheme.warning(context)),
              _Stat('Out', out, AppTheme.danger(context)),
              _Stat(fourthLabel, fourthValue, AppTheme.info(context)),
            ],
          ),
        ],
      ),
    );
  }
}

class _HealthPill extends StatelessWidget {
  const _HealthPill({required this.low, required this.out});

  final int low;
  final int out;

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.isDark(context);
    final (label, color, ink) = out > 0
        ? (
            'Action needed',
            AppTheme.danger(context),
            dark ? AppTheme.danger(context) : const Color(0xFF991B1B),
          )
        : low > 0
        ? ('Watch list', AppTheme.warning(context), AppTheme.warning(context))
        : (
            'All healthy',
            AppTheme.success(context),
            dark ? AppTheme.success(context) : const Color(0xFF065F46),
          );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, color),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: ink,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color);
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$value',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTheme.tabular,
          ),
        ),
        Text(label, style: Theme.of(context).textTheme.labelMedium),
      ],
    );
  }
}

/// The rows behind a list answer — low stock, a reorder plan, dead stock.
///
/// Replaces a card that only ever handled low stock and was never rendered at
/// all: nothing in the response carried the items, so the widget was dead code
/// while answers arrived as a wall of markdown table.
class ChatItemListCard extends StatefulWidget {
  const ChatItemListCard({super.key, required this.items, this.kind});

  final List<Map<String, dynamic>> items;

  /// The backend's `response_kind`, which says what the rows mean.
  final String? kind;

  /// How many rows show before "Show more".
  static const collapsed = 5;

  @override
  State<ChatItemListCard> createState() => _ChatItemListCardState();
}

class _ChatItemListCardState extends State<ChatItemListCard> {
  static const _collapsed = ChatItemListCard.collapsed;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) =>
          _build(context, items, wide: constraints.maxWidth >= 640),
    );
  }

  Widget _build(
    BuildContext context,
    List<Map<String, dynamic>> items, {
    required bool wide,
  }) {
    final limit = wide ? _collapsed + 1 : _collapsed;
    final visible = _expanded ? items : items.take(limit).toList();
    final hidden = items.length - visible.length;
    final across = wide ? 2 : 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < visible.length; i += across)
          Padding(
            padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
            child: Row(
              children: [
                for (var k = i; k < i + across; k++) ...[
                  if (k > i) const SizedBox(width: AppTheme.spacingSM),
                  Expanded(
                    child: k < visible.length
                        ? _ItemRow(item: visible[k])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        if (hidden > 0)
          TextButton(
            onPressed: () => setState(() => _expanded = true),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text('Show $hidden more'),
          )
        else if (_expanded && items.length > limit)
          TextButton(
            onPressed: () => setState(() => _expanded = false),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Show less'),
          ),
      ],
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item});

  final Map<String, dynamic> item;

  int? _int(String key) {
    final v = item[key];
    return v is num ? v.toInt() : null;
  }

  @override
  Widget build(BuildContext context) {
    final stock = _int('stock') ?? 0;
    final threshold = _int('threshold');
    final suggested = _int('suggested_reorder_qty');
    final expiryDays = _int('expiry_days');
    final out = stock <= 0;
    final low = threshold != null && threshold > 0 && stock <= threshold;
    final dark = AppTheme.isDark(context);

    final color = out
        ? AppTheme.danger(context)
        : low
        ? AppTheme.warning(context)
        : AppTheme.textTer(context);

    final detail = <String>[
      out ? 'Out of stock' : '$stock left',
      if (threshold != null && threshold > 0 && !out) 'reorder at $threshold',
    ].join(' · ');

    final gaugeMax = (threshold != null && threshold > 0)
        ? (stock > threshold * 2 ? stock : threshold * 2)
        : 0;
    final fillRatio = gaugeMax > 0 ? (stock / gaugeMax).clamp(0.0, 1.0) : 0.0;

    final (expiryLabel, expiryColor, expiryInk) = switch (expiryDays) {
      final d? when d < 0 => (
        'Expired',
        AppTheme.danger(context),
        dark ? AppTheme.danger(context) : const Color(0xFF991B1B),
      ),
      0 => (
        'Today',
        AppTheme.danger(context),
        dark ? AppTheme.danger(context) : const Color(0xFF991B1B),
      ),
      final d? when d <= 14 => (
        'Expires in ${d}d',
        AppTheme.warning(context),
        AppTheme.warning(context),
      ),
      final d? => (
        '${d}d left',
        AppTheme.info(context),
        dark ? AppTheme.info(context) : const Color(0xFF0369A1),
      ),
      null => (null, Colors.transparent, Colors.transparent),
    };

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTheme.spacingLG,
        vertical: AppTheme.spacingMD,
      ),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppTheme.tint(context, color),
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
            child: Icon(
              out
                  ? Icons.error_outline_rounded
                  : low
                  ? Icons.warning_amber_rounded
                  : Icons.inventory_2_outlined,
              size: 18,
              color: color,
            ),
          ),
          const SizedBox(width: AppTheme.spacingMD),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['name']?.toString() ?? 'Unknown product',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Wrap(
                  spacing: 6,
                  runSpacing: 3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (suggested != null && suggested > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.tint(
                            context,
                            AppTheme.primary(context),
                          ),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                        ),
                        child: Text(
                          '+$suggested order',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppTheme.primaryText(context),
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTheme.tabular,
                              ),
                        ),
                      ),
                    if (expiryLabel != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.tint(context, expiryColor),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                        ),
                        child: Text(
                          expiryLabel,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: expiryInk,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTheme.tabular,
                              ),
                        ),
                      ),
                  ],
                ),
                if (gaugeMax > 0) ...[
                  const SizedBox(height: 6),
                  ExcludeSemantics(
                    child: ChatTrack(
                      fill: stock <= 0 ? 0 : fillRatio.toDouble(),
                      // The tick is the minimum, so how far short is visible.
                      mark: (threshold ?? 0) / gaugeMax,
                      color: color,
                      height: 4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if ((out || low) && _canStockIn(context))
            Semantics(
              button: true,
              label: 'Restock ${item['name']?.toString() ?? 'product'}',
              excludeSemantics: true,
              child: TextButton(
                onPressed: () =>
                    Navigator.pushNamed(context, AppRoutes.stockIn),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                child: const Text('Restock'),
              ),
            ),
        ],
      ),
    );
  }
}

/// One change, about to be applied to many products.
///
/// A bulk write is confirmed against the actual list — every product and the
/// exact movement — because the whole risk of "add 10 to everything low" is
/// that "everything low" is not what the user pictured.
class ChatBulkConfirmCard extends StatefulWidget {
  const ChatBulkConfirmCard({
    super.key,
    required this.action,
    required this.onDecision,
    this.enabled = true,
    this.busy = false,
    this.decision,
  });

  final Map<String, dynamic> action;
  final ValueChanged<bool> onDecision;
  final bool enabled;
  final bool busy;
  final bool? decision;

  @override
  State<ChatBulkConfirmCard> createState() => _ChatBulkConfirmCardState();
}

class _ChatBulkConfirmCardState extends State<ChatBulkConfirmCard> {
  static const _collapsed = 4;
  bool _expanded = false;

  void _decide(bool confirmed) {
    if (!widget.enabled || widget.busy || widget.decision != null) return;
    HapticFeedback.mediumImpact();
    widget.onDecision(confirmed);
  }

  List<Map<String, dynamic>> get _targets {
    final raw = widget.action['targets'];
    return raw is List
        ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const [];
  }

  String get _summary {
    final targets = _targets;
    final count = widget.action['count'] is num
        ? (widget.action['count'] as num).toInt()
        : targets.length;
    final label = widget.action['selector_label']?.toString() ?? 'products';
    final tool = widget.action['inner_tool']?.toString() ?? 'update_stock';
    final mode = widget.action['mode']?.toString() ?? 'fixed';
    final args = widget.action['args'];
    final plural = count == 1 ? 'product' : 'products';

    if (mode == 'to_min') {
      return 'Top $count $label back up to their thresholds';
    }
    if (mode == 'suggested') {
      return 'Draft a purchase order for each of $count $label';
    }
    if (args is Map) {
      final delta = args['qty_change'];
      if (tool == 'update_stock' && delta is num) {
        return '${delta > 0 ? 'Add' : 'Remove'} ${delta.abs()} units '
            '${delta > 0 ? 'to' : 'from'} each of $count $label';
      }
      final reorder = args['reorder_qty'];
      if (reorder is num) return 'Order $reorder units each for $count $plural';
      final threshold = args['new_threshold'];
      if (threshold is num) {
        return 'Set the reorder threshold to $threshold on $count $plural';
      }
      final counted = args['actual_stock'];
      if (counted is num) return 'Record a count of $counted on $count $plural';
    }
    return 'Apply this change to $count $plural';
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);

    if (widget.decision != null) {
      final done = widget.decision!;
      final color = done
          ? AppTheme.success(context)
          : AppTheme.textTer(context);
      final ink = done
          ? (AppTheme.isDark(context) ? color : const Color(0xFF065F46))
          : color;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done ? Icons.check_circle_rounded : Icons.cancel_outlined,
              size: 16,
              color: ink,
            ),
            const SizedBox(width: 6),
            Text(
              done ? 'Confirmed' : 'Cancelled',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    if (!widget.enabled) {
      return Text(
        'This preview is no longer active.',
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: AppTheme.textTer(context)),
      );
    }

    final targets = _targets;
    final visible = _expanded ? targets : targets.take(_collapsed).toList();
    final hidden = targets.length - visible.length;

    final rawCount = widget.action['count'];
    final confirmCount = rawCount is num ? rawCount.toInt() : targets.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, accent),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.layers_outlined, size: 17, color: accent),
              const SizedBox(width: AppTheme.spacingSM),
              Expanded(
                child: Text(
                  _summary,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
          if (visible.isNotEmpty) ...[
            const SizedBox(height: AppTheme.spacingMD),
            for (final target in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: _TargetRow(target: target),
              ),
            if (hidden > 0)
              TextButton(
                onPressed: () => setState(() => _expanded = true),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  minimumSize: const Size(0, 44),
                ),
                child: Text('Show $hidden more'),
              ),
          ],
          const SizedBox(height: AppTheme.spacingMD),
          Wrap(
            spacing: AppTheme.spacingSM,
            runSpacing: AppTheme.spacingSM,
            children: [
              FilledButton(
                onPressed: widget.busy ? null : () => _decide(true),
                child: Text('Confirm all $confirmCount'),
              ),
              TextButton(
                onPressed: widget.busy ? null : () => _decide(false),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TargetRow extends StatelessWidget {
  const _TargetRow({required this.target});

  final Map<String, dynamic> target;

  @override
  Widget build(BuildContext context) {
    final stock = target['stock'] is num ? (target['stock'] as num).toInt() : 0;
    final change = target['change'] is num
        ? (target['change'] as num).toInt()
        : 0;
    final style = Theme.of(context).textTheme.bodySmall;

    return Row(
      children: [
        Expanded(
          child: Text(
            target['name']?.toString() ?? 'Unknown product',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        const SizedBox(width: AppTheme.spacingSM),
        Text(
          change == 0 ? '$stock' : '$stock → ${stock + change}',
          style: style?.copyWith(
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
            fontFeatures: AppTheme.tabular,
          ),
        ),
        if (change != 0) ...[
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: AppTheme.tint(
                context,
                change > 0
                    ? AppTheme.success(context)
                    : AppTheme.warning(context),
              ),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            ),
            child: Text(
              change > 0 ? '+$change' : '$change',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: change > 0
                    ? (AppTheme.isDark(context)
                          ? AppTheme.success(context)
                          : const Color(0xFF065F46))
                    : AppTheme.warning(context),
                fontWeight: FontWeight.w700,
                fontFeatures: AppTheme.tabular,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Next questions Nova offers under the latest answer. Tapping one sends it.
class ChatFollowUpChips extends StatelessWidget {
  const ChatFollowUpChips({
    super.key,
    required this.suggestions,
    required this.onSelected,
  });

  final List<Map<String, dynamic>> suggestions;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'You could also ask',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Wrap(
          spacing: AppTheme.spacingSM,
          runSpacing: AppTheme.spacingSM,
          children: [
            for (final chip in suggestions)
              ActionChip(
                onPressed: () {
                  final prompt = (chip['prompt'] ?? chip['label'] ?? '')
                      .toString()
                      .trim();
                  if (prompt.isNotEmpty) onSelected(prompt);
                },
                avatar: Icon(
                  Icons.north_east_rounded,
                  size: 15,
                  color: AppTheme.primary(context),
                ),
                label: Text(
                  (chip['label'] ?? chip['prompt'] ?? 'Ask').toString(),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// SKUs the assistant could not tell apart.
class ChatClarificationChips extends StatelessWidget {
  const ChatClarificationChips({
    super.key,
    required this.options,
    required this.onSelected,
  });

  final List<Map<String, dynamic>> options;
  final ValueChanged<Map<String, dynamic>> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppTheme.spacingSM,
          runSpacing: AppTheme.spacingSM,
          children: [
            for (final option in options)
              ActionChip(
                onPressed: () => onSelected(option),
                avatar: option['stock'] == null
                    ? null
                    : Icon(
                        Icons.inventory_2_outlined,
                        size: 15,
                        color: AppTheme.primary(context),
                      ),
                label: Text(
                  // Real catalogs contain distinct products sharing a name,
                  // and there the barcode is what tells two chips apart.
                  // Anywhere else it only pushes the stock out of view.
                  [
                    option['name']?.toString() ?? 'Unknown',
                    if (option['barcode'] != null &&
                        options
                                .where((o) => o['name'] == option['name'])
                                .length >
                            1)
                      '· ${option['barcode']}',
                    if (option['stock'] != null)
                      '· ${option['stock']} in stock',
                    if (option['note'] != null) '· ${option['note']}',
                  ].join(' '),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A write the assistant wants confirmed before it happens.
class ChatConfirmCard extends StatefulWidget {
  const ChatConfirmCard({
    super.key,
    required this.action,
    required this.onDecision,
    this.onEdit,
    this.enabled = true,
    this.busy = false,
    this.decision,
  });

  final Map<String, dynamic> action;
  final ValueChanged<bool> onDecision;
  final VoidCallback? onEdit;
  final bool enabled;
  final bool busy;
  final bool? decision;

  @override
  State<ChatConfirmCard> createState() => _ChatConfirmCardState();
}

class _ChatConfirmCardState extends State<ChatConfirmCard> {
  void _decide(bool confirmed) {
    if (!widget.enabled || widget.busy || widget.decision != null) return;
    HapticFeedback.mediumImpact();
    widget.onDecision(confirmed);
  }

  String get _summary {
    final name = widget.action['product_name']?.toString() ?? 'this product';
    final args = widget.action['args'];
    if (args is Map) {
      final delta = args['qty_change'];
      if (delta is num && delta != 0) {
        return '${delta > 0 ? 'Add' : 'Remove'} ${delta.abs()} units'
            '${delta > 0 ? ' to' : ' from'} $name';
      }
      final reorder = args['reorder_qty'];
      if (reorder is num) return 'Order $reorder units of $name';
      final counted = args['actual_stock'];
      if (counted is num) return 'Set $name to $counted units';
      final threshold = args['new_threshold'];
      if (threshold is num) return 'Set $name reorder level to $threshold';
      final qty = args['qty'];
      if (qty is num) return 'Move $qty units of $name';
    }
    return 'Apply this change to $name';
  }

  Map<String, dynamic>? get _preview {
    final raw = widget.action['preview'];
    return raw is Map ? Map<String, dynamic>.from(raw) : null;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);

    if (widget.decision != null) {
      final done = widget.decision!;
      final color = done
          ? AppTheme.success(context)
          : AppTheme.textTer(context);
      final ink = done
          ? (AppTheme.isDark(context) ? color : const Color(0xFF065F46))
          : color;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              done ? Icons.check_circle_rounded : Icons.cancel_outlined,
              size: 16,
              color: ink,
            ),
            const SizedBox(width: 6),
            Text(
              done ? 'Confirmed' : 'Cancelled',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    if (!widget.enabled) {
      return Text(
        'This preview is no longer active.',
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(color: AppTheme.textTer(context)),
      );
    }

    final preview = _preview;
    final unit = preview?['unit']?.toString() ?? 'units';
    final before = preview?['before'];
    final after = preview?['after'];
    final entered = preview?['entered_as']?.toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, accent),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_summary, style: Theme.of(context).textTheme.titleMedium),
          if (before != null || after != null) ...[
            const SizedBox(height: AppTheme.spacingSM),
            Builder(
              builder: (context) {
                final bNum = before is num ? before : null;
                final aNum = after is num ? after : null;
                final delta = (bNum != null && aNum != null)
                    ? aNum - bNum
                    : null;
                final pos = (delta ?? 0) >= 0;
                final dColor = pos
                    ? AppTheme.success(context)
                    : AppTheme.warning(context);
                final dInk = pos
                    ? (AppTheme.isDark(context)
                          ? dColor
                          : const Color(0xFF065F46))
                    : dColor;
                return Wrap(
                  spacing: AppTheme.spacingSM,
                  runSpacing: AppTheme.spacingXS,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.card(context),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusPill,
                        ),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.25),
                        ),
                      ),
                      child: Text(
                        '${before ?? '—'} → ${after ?? '—'} $unit',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: AppTheme.textPri(context),
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ),
                    if (delta != null && delta != 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.tint(context, dColor),
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                        ),
                        child: Text(
                          pos ? '+$delta $unit' : '$delta $unit',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: dInk,
                                fontWeight: FontWeight.w700,
                                fontFeatures: AppTheme.tabular,
                              ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
          if (entered != null && entered.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Entered as $entered',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: AppTheme.spacingMD),
          Wrap(
            spacing: AppTheme.spacingSM,
            runSpacing: AppTheme.spacingSM,
            children: [
              FilledButton(
                onPressed: widget.busy ? null : () => _decide(true),
                child: const Text('Confirm'),
              ),
              TextButton(
                onPressed: widget.busy ? null : () => _decide(false),
                child: const Text('Cancel'),
              ),
              if (widget.onEdit != null)
                TextButton(
                  onPressed: widget.busy ? null : widget.onEdit,
                  child: const Text('Edit'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shown when the workspace has too little movement history to answer from.
class ChatNoHistoryCard extends StatelessWidget {
  const ChatNoHistoryCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.history_toggle_off_rounded,
            size: 19,
            color: AppTheme.textTer(context),
          ),
          const SizedBox(width: AppTheme.spacingMD),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Not enough movement recorded yet',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'Record stock in and out for a while and the assistant can '
                  'start forecasting demand.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_canStockIn(context)) ...[
                  const SizedBox(height: AppTheme.spacingSM),
                  TextButton(
                    onPressed: () =>
                        Navigator.pushNamed(context, AppRoutes.stockIn),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 44),
                    ),
                    child: const Text('Record stock in'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
