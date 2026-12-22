import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../utils/currency.dart';

/// Renders an intent-matched structured visualization attached by Nova.
///
/// Supported `visual['type']` values:
/// - `'bar_chart'` -> [ChatBarChartCard] (`fl_chart` on tablet/desktop, crisp
///   horizontal proportional bars on narrow mobile phones)
/// - `'metrics'` -> [ChatMetricsGridCard]
/// - `'product_card'` -> [ChatProductSpotlightCard]
class ChatVisualCard extends StatelessWidget {
  const ChatVisualCard({super.key, required this.visual});

  final Map<String, dynamic> visual;

  @override
  Widget build(BuildContext context) {
    final type = visual['type']?.toString();
    final child = switch (type) {
      'bar_chart' => ChatBarChartCard(visual: visual),
      'metrics' => ChatMetricsGridCard(visual: visual),
      'product_card' => ChatProductSpotlightCard(visual: visual),
      _ => const SizedBox.shrink(),
    };
    if (child is SizedBox) return child;
    return RepaintBoundary(child: child);
  }
}

String _currencySymbol(BuildContext context) {
  try {
    return Money.symbolOf(context);
  } catch (_) {
    return Money.fallbackSymbol;
  }
}

Color _toneColor(BuildContext context, String? tone) {
  return switch (tone) {
    'danger' => AppTheme.danger(context),
    'warning' => AppTheme.warning(context),
    'success' => AppTheme.success(context),
    'primary' => AppTheme.primary(context),
    'info' => AppTheme.info(context),
    _ => AppTheme.textSec(context),
  };
}

Color _toneInk(BuildContext context, String? tone) {
  final dark = AppTheme.isDark(context);
  return switch (tone) {
    'danger' => dark ? AppTheme.danger(context) : const Color(0xFF991B1B),
    'success' => dark ? AppTheme.success(context) : const Color(0xFF065F46),
    'warning' => AppTheme.warning(context),
    'primary' => AppTheme.primaryText(context),
    'info' => dark ? AppTheme.info(context) : const Color(0xFF0369A1),
    _ => AppTheme.textSec(context),
  };
}

String _formatValue(
  num value,
  String format,
  String unit,
  String sym, {
  bool compact = false,
}) {
  if (format == 'currency') {
    return compact
        ? Money.compactWithSymbol(sym, value)
        : Money.withSymbol(sym, value, decimals: value % 1 == 0 ? 0 : 2);
  }
  if (format == 'days') {
    final rounded = value % 1 == 0
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
    return '${rounded}d';
  }
  if (format == 'count') {
    return value.toInt().toString();
  }
  final numText = compact
      ? Money.compactNumber(value)
      : (value % 1 == 0
            ? Money.number(value, decimals: 0)
            : value.toStringAsFixed(1));
  if (unit == '%') return '$numText%';
  if (unit.isEmpty) return numText;
  return '$numText $unit';
}

double _niceInterval(double maxVal) {
  if (maxVal <= 0) return 1.0;
  final raw = maxVal / 4.0;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final norm = raw / mag;
  final nice = norm <= 1
      ? 1.0
      : (norm <= 2 ? 2.0 : (norm <= 5 ? 5.0 : 10.0));
  return nice * mag;
}

String _formatAxisTick(double val, String format, String unit, String sym) {
  if (format == 'currency') return Money.compactWithSymbol(sym, val);
  final suffix = unit == '%' ? '%' : '';
  if (val.abs() >= 1000) {
    final compact = Money.compactNumber(val).replaceAll('.0', '');
    return '$compact$suffix';
  }
  final text = (val - val.roundToDouble()).abs() < 0.001
      ? val.round().toString()
      : val.toStringAsFixed(1);
  return '$text$suffix';
}

String _shortLabel(String raw, int maxChars) {
  final trimmed = raw.trim();
  if (trimmed.length <= maxChars) return trimmed;
  return '${trimmed.substring(0, math.max(1, maxChars - 1)).trimRight()}…';
}

BoxDecoration _cardDecoration(BuildContext context) => BoxDecoration(
  color: AppTheme.surface(context),
  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
  border: Border.all(color: AppTheme.dividerC(context)),
);

class _VisualHeader extends StatelessWidget {
  const _VisualHeader({required this.title, this.subtitle, this.badge});

  final String title;
  final String? subtitle;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null && subtitle!.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (badge != null && badge!.trim().isNotEmpty) ...[
          const SizedBox(width: AppTheme.spacingSM),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.tint(context, AppTheme.primary(context)),
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            ),
            child: Text(
              badge!,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppTheme.primaryText(context),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Interactive bar chart visual.
///
/// Desktop & tablet widths render an interactive `fl_chart` [BarChart] with
/// tooltips; narrow mobile widths switch to crisp horizontal ranked bars so
/// product names and exact tabular numbers stay readable without hovering.
class ChatBarChartCard extends StatefulWidget {
  const ChatBarChartCard({super.key, required this.visual});

  final Map<String, dynamic> visual;

  @override
  State<ChatBarChartCard> createState() => _ChatBarChartCardState();
}

class _ChatBarChartCardState extends State<ChatBarChartCard> {
  int? _activeIndex;

  List<Map<String, dynamic>> get _items {
    final raw = widget.visual['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => e['label'] != null && e['value'] is num)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items.isEmpty) return const SizedBox.shrink();

    final title = widget.visual['title']?.toString() ?? 'Chart';
    final subtitle = widget.visual['subtitle']?.toString();
    final unit = widget.visual['unit']?.toString() ?? '';
    final format = widget.visual['format']?.toString() ?? 'number';
    final sym = _currencySymbol(context);
    final maxVal = items
        .map((e) => (e['value'] as num).toDouble().abs())
        .fold<double>(0, math.max);
    final interval = _niceInterval(maxVal <= 0 ? 4.0 : maxVal);
    final chartMax = interval * 4.0;
    final badge = unit.isNotEmpty
        ? unit
        : (format == 'currency' ? sym : null);

    final summaryText = items
        .take(5)
        .map(
          (e) =>
              '${e['label']}: ${_formatValue(e['value'] as num, format, unit, sym)}',
        )
        .join(', ');

    return Semantics(
      label: '$title. $summaryText',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppTheme.spacingLG),
        decoration: _cardDecoration(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _VisualHeader(title: title, subtitle: subtitle, badge: badge),
            const SizedBox(height: AppTheme.spacingMD),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth < 460) {
                  return _mobileBars(
                    context,
                    items: items,
                    maxVal: maxVal,
                    format: format,
                    unit: unit,
                    sym: sym,
                  );
                }
                return _desktopBarChart(
                  context,
                  items: items,
                  chartMax: chartMax,
                  interval: interval,
                  format: format,
                  unit: unit,
                  sym: sym,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileBars(
    BuildContext context, {
    required List<Map<String, dynamic>> items,
    required double maxVal,
    required String format,
    required String unit,
    required String sym,
  }) {
    final denom = maxVal <= 0 ? 1.0 : maxVal;
    final ramp = AppTheme.chartRamp(context);

    return ExcludeSemantics(
      child: Column(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final item = items[i];
                final label = item['label']?.toString() ?? '';
                final value = (item['value'] as num);
                final secondary = item['secondary']?.toString();
                final tone = item['tone']?.toString();
                final barColor = (tone != null && tone != 'primary')
                    ? _toneColor(context, tone)
                    : ramp[i % ramp.length];
                final ratio = (value.toDouble().abs() / denom).clamp(0.03, 1.0);
                final isActive = _activeIndex == i;

                return InkWell(
                  onTap: () =>
                      setState(() => _activeIndex = isActive ? null : i),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: AppTheme.textPri(context),
                                      fontWeight: isActive
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                              ),
                            ),
                            const SizedBox(width: AppTheme.spacingSM),
                            Text(
                              _formatValue(value, format, unit, sym),
                              style: Theme.of(context).textTheme.labelMedium
                                  ?.copyWith(
                                    color: AppTheme.textPri(context),
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: AppTheme.tabular,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                          child: Container(
                            height: isActive ? 10 : 8,
                            width: double.infinity,
                            color: AppTheme.dividerC(
                              context,
                            ).withValues(alpha: 0.45),
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: ratio,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: barColor,
                                  borderRadius: BorderRadius.circular(
                                    AppTheme.radiusPill,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (isActive &&
                            secondary != null &&
                            secondary.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              secondary,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: AppTheme.textTer(context)),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _desktopBarChart(
    BuildContext context, {
    required List<Map<String, dynamic>> items,
    required double chartMax,
    required double interval,
    required String format,
    required String unit,
    required String sym,
  }) {
    final ramp = AppTheme.chartRamp(context);
    final gridColor = AppTheme.dividerC(context).withValues(alpha: 0.65);
    final labelStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: AppTheme.textTer(context),
      fontFeatures: AppTheme.tabular,
    );
    final dark = AppTheme.isDark(context);

    return ExcludeSemantics(
      child: SizedBox(
        height: 210,
        child: BarChart(
          BarChartData(
            alignment: BarChartAlignment.spaceAround,
            maxY: chartMax,
            minY: 0,
            barTouchData: BarTouchData(
              enabled: true,
              touchCallback: (event, response) {
                final next = response?.spot?.touchedBarGroupIndex;
                if (next != _activeIndex && mounted) {
                  setState(() => _activeIndex = event.isInterestedForInteractions ? next : null);
                }
              },
              touchTooltipData: BarTouchTooltipData(
                getTooltipColor: (_) => dark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFF0F172A),
                tooltipPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                tooltipRoundedRadius: 8,
                getTooltipItem: (group, groupIndex, rod, rodIndex) {
                  final item = items[group.x];
                  final name = item['label']?.toString() ?? '';
                  final value = item['value'] as num;
                  final secondary = item['secondary']?.toString();
                  final formatted = _formatValue(value, format, unit, sym);
                  final sub = (secondary != null && secondary.trim().isNotEmpty)
                      ? '\n$secondary'
                      : '';
                  return BarTooltipItem(
                    '$name\n$formatted$sub',
                    const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  );
                },
              ),
            ),
            gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: interval,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: gridColor, strokeWidth: 1),
            ),
            borderData: FlBorderData(show: false),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              rightTitles: const AxisTitles(
                sideTitles: SideTitles(showTitles: false),
              ),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 48,
                  interval: interval,
                  getTitlesWidget: (val, meta) {
                    if (val < 0 || val > chartMax + 0.001) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        _formatAxisTick(val, format, unit, sym),
                        textAlign: TextAlign.right,
                        style: labelStyle,
                      ),
                    );
                  },
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 34,
                  getTitlesWidget: (val, meta) {
                    final idx = val.toInt();
                    if (idx < 0 || idx >= items.length) {
                      return const SizedBox.shrink();
                    }
                    final maxChars = items.length > 6 ? 9 : 13;
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        _shortLabel(items[idx]['label']?.toString() ?? '', maxChars),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: labelStyle?.copyWith(
                          color: _activeIndex == idx
                              ? AppTheme.textPri(context)
                              : AppTheme.textSec(context),
                          fontWeight: _activeIndex == idx
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            barGroups: [
              for (var i = 0; i < items.length; i++)
                BarChartGroupData(
                  x: i,
                  barRods: [
                    BarChartRodData(
                      toY: (items[i]['value'] as num).toDouble().abs(),
                      width: items.length > 6 ? 18 : 26,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(6),
                      ),
                      color: (() {
                        final tone = items[i]['tone']?.toString();
                        final base = (tone != null && tone != 'primary')
                            ? _toneColor(context, tone)
                            : ramp[i % ramp.length];
                        return _activeIndex == null || _activeIndex == i
                            ? base
                            : base.withValues(alpha: 0.45);
                      })(),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Responsive KPI grid for valuation, overview, and snapshot answers.
class ChatMetricsGridCard extends StatelessWidget {
  const ChatMetricsGridCard({super.key, required this.visual});

  final Map<String, dynamic> visual;

  @override
  Widget build(BuildContext context) {
    final raw = visual['metrics'];
    if (raw is! List) return const SizedBox.shrink();
    final metrics = raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => e['label'] != null && e['value'] != null)
        .toList();
    if (metrics.isEmpty) return const SizedBox.shrink();

    final title = visual['title']?.toString() ?? 'Key figures';
    final subtitle = visual['subtitle']?.toString();
    final sym = _currencySymbol(context);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _VisualHeader(title: title, subtitle: subtitle),
          const SizedBox(height: AppTheme.spacingMD),
          LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              final cols = w >= 660
                  ? math.min(4, metrics.length)
                  : (w >= 460 ? math.min(3, metrics.length) : 2);
              const gap = 10.0;
              final tileW = (w - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final m in metrics)
                    SizedBox(
                      width: tileW,
                      child: _MetricTile(metric: m, currencySymbol: sym),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric, required this.currencySymbol});

  final Map<String, dynamic> metric;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final label = metric['label']?.toString() ?? '';
    final rawVal = metric['value'];
    final format = metric['format']?.toString() ?? 'number';
    final tone = metric['tone']?.toString();
    final ink = _toneInk(context, tone);
    final dot = _toneColor(context, tone);
    final display = rawVal is num
        ? _formatValue(rawVal, format, '', currencySymbol)
        : rawVal.toString();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        border: Border.all(
          color: AppTheme.dividerC(context).withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppTheme.textTer(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            display,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: ink,
              fontWeight: FontWeight.w700,
              fontFeatures: AppTheme.tabular,
            ),
          ),
        ],
      ),
    );
  }
}

/// Spotlight card for single-product lookups, price, margin, and priority buy.
class ChatProductSpotlightCard extends StatelessWidget {
  const ChatProductSpotlightCard({super.key, required this.visual});

  final Map<String, dynamic> visual;

  num? _num(String key) {
    final v = visual[key];
    return v is num ? v : null;
  }

  @override
  Widget build(BuildContext context) {
    final name = visual['name']?.toString() ?? 'Product';
    final barcode = visual['barcode']?.toString() ?? '';
    final unit = visual['unit']?.toString() ?? 'units';
    final stock = _num('stock')?.toInt() ?? 0;
    final held = _num('held')?.toInt() ?? 0;
    final threshold = _num('threshold')?.toInt() ?? 0;
    final sellingPrice = _num('selling_price') ?? 0;
    final costPrice = _num('cost_price') ?? 0;
    final marginPct = _num('margin_pct');
    final daysOfCover = _num('days_of_cover');
    final reorderQty = _num('suggested_reorder_qty')?.toInt() ?? 0;
    final stockValue = _num('stock_value') ?? 0;
    final location = visual['location']?.toString() ?? '';
    final health = visual['health']?.toString() ?? '';
    final statusLabel = visual['status_label']?.toString() ?? 'In stock';
    final sym = _currencySymbol(context);

    final statusTone = switch (health) {
      'at_risk' => 'danger',
      'dead_stock' || 'overstocked' => 'warning',
      'optimal' => 'success',
      _ => stock <= 0
          ? 'danger'
          : (threshold > 0 && stock <= threshold ? 'warning' : 'info'),
    };
    final statusColor = _toneColor(context, statusTone);
    final statusInk = _toneInk(context, statusTone);

    final gaugeMax = math.max(1, math.max(stock, threshold * 2));
    final fillRatio = (stock / gaugeMax).clamp(0.0, 1.0);
    final gaugeColor = switch (health) {
      'at_risk' => AppTheme.danger(context),
      'overstocked' || 'dead_stock' => AppTheme.warning(context),
      _ => stock <= 0
          ? AppTheme.danger(context)
          : (threshold > 0 && stock <= threshold
                ? AppTheme.warning(context)
                : AppTheme.success(context)),
    };

    final stats = <(String, String)>[
      if (sellingPrice > 0)
        ('Price', Money.withSymbol(sym, sellingPrice, decimals: sellingPrice % 1 == 0 ? 0 : 2)),
      if (costPrice > 0)
        ('Cost', Money.withSymbol(sym, costPrice, decimals: costPrice % 1 == 0 ? 0 : 2)),
      if (marginPct != null) ('Margin', '${marginPct.toStringAsFixed(1)}%'),
      if (daysOfCover != null) ('Cover', '${daysOfCover.toStringAsFixed(0)}d'),
      if (stockValue > 0) ('Value', Money.compactWithSymbol(sym, stockValue)),
      if (location.trim().isNotEmpty) ('Shelf', location.trim()),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      decoration: _cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (barcode.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          barcode,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: AppTheme.textTer(context),
                                fontFeatures: AppTheme.tabular,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppTheme.spacingSM),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.tint(context, statusColor),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                ),
                child: Text(
                  statusLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: statusInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTheme.spacingMD),
          Wrap(
            spacing: AppTheme.spacingSM,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$stock $unit',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: AppTheme.tabular,
                ),
              ),
              if (threshold > 0 || held > 0)
                Text(
                  [
                    if (threshold > 0) 'min $threshold',
                    if (held > 0) '$held held',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppTheme.textTer(context),
                  ),
                ),
              if (reorderQty > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.tint(context, AppTheme.warning(context)),
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                  child: Text(
                    '+$reorderQty reorder',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: AppTheme.warning(context),
                      fontWeight: FontWeight.w700,
                      fontFeatures: AppTheme.tabular,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            label:
                '$name stock level: $stock $unit${threshold > 0 ? ', minimum threshold $threshold' : ''}',
            excludeSemantics: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppTheme.radiusPill),
              child: Container(
                height: 8,
                width: double.infinity,
                color: AppTheme.dividerC(context).withValues(alpha: 0.45),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: stock <= 0 ? 0.0 : math.max(0.03, fillRatio),
                  child: ColoredBox(
                    color: gaugeColor,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: AppTheme.spacingMD),
            Wrap(
              spacing: AppTheme.spacingLG,
              runSpacing: AppTheme.spacingSM,
              children: [
                for (final (label, value) in stats)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppTheme.textTer(context),
                        ),
                      ),
                      Text(
                        value,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: AppTheme.tabular,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
