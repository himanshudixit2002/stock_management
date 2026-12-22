import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../screens/ai/ask_ai_launcher.dart';
import '../../screens/ai/widgets/nova_orb.dart';
import '../../services/ai_agent_service.dart';
import '../animations.dart';

enum _InsightFilter { anomalies, reorders, transfers, forecasts }

/// Data bundle returned by the AI insights hub loader (injectable for tests).
class NovaInsightsData {
  const NovaInsightsData({
    this.anomalies = const [],
    this.reorders = const [],
    this.transfers = const [],
    this.forecasts = const [],
    this.loadError,
    this.syncFailed = false,
  });

  final List<Map<String, dynamic>> anomalies;
  final List<Map<String, dynamic>> reorders;
  final List<Map<String, dynamic>> transfers;
  final List<Map<String, dynamic>> forecasts;
  final String? loadError;
  final bool syncFailed;

  int get totalCount =>
      anomalies.length + reorders.length + transfers.length + forecasts.length;
}

/// Home's live Nova assistant hub: anomalies, auto-reorder drafts, transfers,
/// demand projections, and instant Ask / Voice launchers in one playful card.
class AutonomousDashboardWidget extends StatefulWidget {
  const AutonomousDashboardWidget({super.key, this.loader});

  /// Optional test hook so widget tests do not require Firebase providers.
  final Future<NovaInsightsData> Function()? loader;

  @override
  State<AutonomousDashboardWidget> createState() =>
      _AutonomousDashboardWidgetState();
}

class _AutonomousDashboardWidgetState extends State<AutonomousDashboardWidget> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _autopilotRecs = [];
  List<Map<String, dynamic>> _anomalies = [];
  List<Map<String, dynamic>> _forecasts = [];
  List<Map<String, dynamic>> _transfers = [];
  String? _loadError;
  bool _syncFailed = false;
  _InsightFilter? _activeFilter;

  int get _totalCount =>
      _anomalies.length +
      _autopilotRecs.length +
      _transfers.length +
      _forecasts.length;

  NovaMood get _orbMood {
    if (_isLoading) return NovaMood.thinking;
    if (_loadError != null || _syncFailed) return NovaMood.oops;
    if (_totalCount == 0) return NovaMood.happy;
    return NovaMood.idle;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadAgentData());
  }

  Future<void> _loadAgentData() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    final override = widget.loader;
    if (override != null) {
      try {
        final data = await override();
        if (!mounted) return;
        setState(() {
          _anomalies = data.anomalies;
          _autopilotRecs = data.reorders;
          _transfers = data.transfers;
          _forecasts = data.forecasts;
          _loadError = data.loadError;
          _syncFailed = data.syncFailed;
          _isLoading = false;
        });
      } catch (e) {
        debugPrint('Autonomous dashboard loader failed: $e');
        if (!mounted) return;
        setState(() {
          _loadError = 'Could not load assistant insights.';
          _isLoading = false;
        });
      }
      return;
    }

    var syncOk = true;
    try {
      final productProvider = Provider.of<ProductProvider>(
        context,
        listen: false,
      );
      if (!productProvider.isAnalyticsLoaded) {
        await productProvider.loadAnalytics();
      }
      if (!mounted) return;

      final stockProvider = Provider.of<StockProvider>(context, listen: false);
      final transactions = stockProvider.allTransactions;
      final now = DateTime.now();
      DateTime? firstAt;
      // Single O(n) pass to group outgoing sales velocity per product.
      final soldByProduct = <String, int>{};
      final cutoff = now.subtract(const Duration(days: 30));
      for (final t in transactions) {
        if (firstAt == null || t.date.isBefore(firstAt)) firstAt = t.date;
        if (t.type == TransactionType.stockOut && !t.date.isBefore(cutoff)) {
          soldByProduct[t.productId] =
              (soldByProduct[t.productId] ?? 0) + t.quantity;
        }
      }
      final spanDays = firstAt == null
          ? 30
          : (now.difference(firstAt).inDays).clamp(1, 30);

      final vendors = Provider.of<VendorProvider>(
        context,
        listen: false,
      ).vendors;
      final leadTimeByVendor = {
        for (final v in vendors)
          if (v.leadTimeDays > 0) v.id: v.leadTimeDays,
      };

      final realProducts = productProvider.analyticsProducts.map((p) {
        final realVelocity = (soldByProduct[p.id] ?? 0) / spanDays;
        return {
          'id': p.id,
          'barcode': p.barcode.isNotEmpty ? p.barcode : p.id,
          'name': p.name,
          'stock': p.quantity,
          'min_threshold': p.lowStockThreshold,
          'category': p.categoryName.isNotEmpty ? p.categoryName : 'General',
          'cost_price': p.costPrice,
          'selling_price': p.sellingPrice,
          'sales_velocity': double.parse(realVelocity.toStringAsFixed(2)),
          'lead_time_days': leadTimeByVendor[p.preferredVendorId] ?? 7,
          'location': p.locationQuantities.isNotEmpty
              ? p.locationQuantities.keys.first
              : 'Main Store',
        };
      }).toList();

      if (realProducts.isNotEmpty) {
        syncOk = await AiAgentService.syncUserInventory(realProducts);
      }
    } catch (e) {
      debugPrint('Autonomous dashboard inventory sync failed: $e');
      syncOk = false;
    }

    if (!mounted) return;

    try {
      final results = await Future.wait([
        AiAgentService.fetchAutopilotRecommendations(),
        AiAgentService.fetchAnomalies(),
        AiAgentService.fetchDemandForecasts(),
        AiAgentService.fetchLocationTransferSuggestions(),
      ]);

      if (!mounted) return;
      setState(() {
        _autopilotRecs = results[0].items;
        _anomalies = results[1].items;
        _forecasts = results[2].items;
        _transfers = results[3].items;
        _loadError = results
            .firstWhere(
              (r) => r.isError,
              orElse: () => const AgentResult.ok([]),
            )
            .error;
        _syncFailed = !syncOk;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Autonomous dashboard load error: $e');
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load assistant insights.';
        _syncFailed = !syncOk;
        _isLoading = false;
      });
    }
  }

  void _toggleFilter(_InsightFilter filter) {
    HapticFeedback.selectionClick();
    setState(() {
      _activeFilter = _activeFilter == filter ? null : filter;
    });
  }

  void _askNova([String? prompt]) {
    openAskAi(context, initialPrompt: prompt);
  }

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.isDark(context);
    final reduce = reduceMotion(context);
    final primary = AppTheme.primary(context);
    final primaryInk = AppTheme.primaryText(context);
    final violet = AppTheme.violet(context);
    final danger = AppTheme.danger(context);
    final dangerInk = dark ? danger : const Color(0xFF991B1B);
    final warning = AppTheme.warning(context);
    final transferInk = dark ? AppTheme.accent(context) : const Color(0xFF0369A1);
    final indigo = AppTheme.indigo(context);
    final success = AppTheme.success(context);
    final successInk = dark ? success : const Color(0xFF065F46);

    final (statusLabel, statusBgColor, statusTextColor) = _isLoading
        ? ('Scanning', primary, primaryInk)
        : _loadError != null
            ? ('Offline', danger, dangerInk)
            : _syncFailed
                ? ('Stale data', warning, warning)
                : _totalCount == 0
                    ? ('All clear', success, successInk)
                    : ('$_totalCount signals', violet, violet);

    return FadeSlideIn(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: dark
                ? [const Color(0xFF101C28), const Color(0xFF15192B)]
                : [const Color(0xFFF6FBFE), const Color(0xFFF2EFFB)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
          border: Border.all(
            color: violet.withValues(alpha: dark ? 0.30 : 0.20),
            width: 1.2,
          ),
          boxShadow: AppTheme.shadowFor(context, level: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: living Nova orb + wrapping title/badge + refresh
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                NovaOrb(size: 40, mood: _orbMood, showAura: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Semantics(
                            header: true,
                            child: Text(
                              'Nova AI',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.tint(context, statusBgColor),
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusPill,
                                ),
                              ),
                              child: Text(
                                statusLabel,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      color: statusTextColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'Anomalies, reorders & forecasts',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: _isLoading
                      ? (reduce
                            ? Icon(Icons.hourglass_top_rounded, color: primary)
                            : SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: primary,
                                ),
                              ))
                      : Icon(
                          Icons.refresh_rounded,
                          color: AppTheme.textSec(context),
                        ),
                  onPressed: _isLoading ? null : _loadAgentData,
                  tooltip: 'Refresh insights',
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Quick Ask + Voice bar directly inside the Home hub
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: AppTheme.card(context),
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      onTap: () => _askNova(),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(
                            AppTheme.radiusPill,
                          ),
                          border: Border.all(
                            color: primary.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.auto_awesome_rounded,
                              size: 16,
                              color: primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Ask Nova about your stock…',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: AppTheme.textSec(context),
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _QuickVoiceButton(
                  onTap: () => openNovaVoice(context, startListening: true),
                  onHold: (session) => openNovaVoice(
                    context,
                    startListening: true,
                    holdSession: session,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Strict honesty notices: never render a failure as all-clear.
            if (!_isLoading && _loadError != null) ...[
              _Notice(
                icon: Icons.cloud_off_rounded,
                color: danger,
                message:
                    '$_loadError These insights are unavailable — this is not '
                    'a clean bill of health.',
              ),
              const SizedBox(height: 10),
            ] else if (!_isLoading && _syncFailed) ...[
              _Notice(
                icon: Icons.sync_problem_rounded,
                color: warning,
                message:
                    'Current stock could not be sent to the assistant, so the '
                    'suggestions below may be based on older figures.',
              ),
              const SizedBox(height: 10),
            ],

            // Interactive summary filter pills (text-scale & width aware)
            if (!_isLoading) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 8.0;
                  final textScale = MediaQuery.textScalerOf(context).scale(1.0);
                  final cols = constraints.maxWidth >= 560 && textScale <= 1.25
                      ? 4
                      : (constraints.maxWidth >= 280 && textScale <= 1.4
                            ? 2
                            : 1);
                  final pillW = (constraints.maxWidth - gap * (cols - 1)) / cols;
                  final items = [
                    (
                      _InsightFilter.anomalies,
                      'Anomalies',
                      _anomalies.length,
                      Icons.warning_amber_rounded,
                      dangerInk,
                    ),
                    (
                      _InsightFilter.reorders,
                      'Reorders',
                      _autopilotRecs.length,
                      Icons.shopping_cart_checkout_rounded,
                      primaryInk,
                    ),
                    (
                      _InsightFilter.transfers,
                      'Transfers',
                      _transfers.length,
                      Icons.swap_horiz_rounded,
                      transferInk,
                    ),
                    (
                      _InsightFilter.forecasts,
                      'Forecasts',
                      _forecasts.length,
                      Icons.trending_up_rounded,
                      indigo,
                    ),
                  ];
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final (filter, label, count, icon, color) in items)
                        SizedBox(
                          width: pillW,
                          child: _SummaryPill(
                            label: label,
                            count: count,
                            icon: icon,
                            color: color,
                            selected: _activeFilter == filter,
                            onTap: () => _toggleFilter(filter),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
            ],

            AnimatedSwitcher(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              child: _isLoading
                  ? Padding(
                      key: const ValueKey('loading'),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: Text(
                          'Checking stock patterns and demand…',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: AppTheme.textSec(context)),
                        ),
                      ),
                    )
                  : _buildInsightBody(
                      context,
                      danger: dangerInk,
                      primary: primaryInk,
                      transferInk: transferInk,
                      indigo: indigo,
                      success: successInk,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInsightBody(
    BuildContext context, {
    required Color danger,
    required Color primary,
    required Color transferInk,
    required Color indigo,
    required Color success,
  }) {
    final filter = _activeFilter;

    if (filter == null &&
        _totalCount == 0 &&
        _loadError == null &&
        !_syncFailed) {
      return _AllClearBanner(
        color: success,
        onTap: () => _askNova('Give me a stock snapshot'),
      );
    }

    final sections = <Widget>[];
    final showAll = filter == null;

    if ((showAll && _anomalies.isNotEmpty) ||
        filter == _InsightFilter.anomalies) {
      sections.add(
        _InsightSection(
          title: 'Anomalies & shrinkage',
          icon: Icons.warning_amber_rounded,
          color: danger,
          emptyText: 'No anomalies or shrinkage spikes detected.',
          count: _anomalies.length,
          children: _anomalies
              .take(showAll ? 2 : 5)
              .map((a) => _AnomalyTile(anomaly: a, onTap: _askNova))
              .toList(),
        ),
      );
    }

    if ((showAll && _autopilotRecs.isNotEmpty) ||
        filter == _InsightFilter.reorders) {
      sections.add(
        _InsightSection(
          title: 'Auto-reorder drafts',
          icon: Icons.shopping_cart_checkout_rounded,
          color: primary,
          emptyText: 'All stock levels are optimal. No reorders needed.',
          count: _autopilotRecs.length,
          children: _autopilotRecs
              .take(showAll ? 2 : 5)
              .map((r) => _ReorderTile(rec: r, onTap: _askNova))
              .toList(),
        ),
      );
    }

    if ((showAll && _transfers.isNotEmpty) ||
        filter == _InsightFilter.transfers) {
      sections.add(
        _InsightSection(
          title: 'Cross-location balance',
          icon: Icons.swap_horiz_rounded,
          color: transferInk,
          emptyText: 'Warehouse & store front stock is balanced.',
          count: _transfers.length,
          children: _transfers
              .take(showAll ? 2 : 5)
              .map((t) => _TransferTile(transfer: t, onTap: _askNova))
              .toList(),
        ),
      );
    }

    if ((showAll && _forecasts.isNotEmpty) ||
        filter == _InsightFilter.forecasts) {
      sections.add(
        _InsightSection(
          title: '30-day demand projections',
          icon: Icons.trending_up_rounded,
          color: indigo,
          emptyText: 'No demand velocity data available.',
          count: _forecasts.length,
          children: _forecasts
              .take(showAll ? 2 : 5)
              .map((f) => _ForecastTile(forecast: f, onTap: _askNova))
              .toList(),
        ),
      );
    }

    if (sections.isEmpty) return const SizedBox.shrink(key: ValueKey('empty'));

    return Column(
      key: ValueKey(filter?.name ?? 'all'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          sections[i],
        ],
      ],
    );
  }
}

class _QuickVoiceButton extends StatefulWidget {
  const _QuickVoiceButton({required this.onTap, required this.onHold});

  final VoidCallback onTap;
  final void Function(NovaHoldSession session) onHold;

  @override
  State<_QuickVoiceButton> createState() => _QuickVoiceButtonState();
}

class _QuickVoiceButtonState extends State<_QuickVoiceButton> {
  NovaHoldSession? _session;
  bool _holding = false;

  @override
  void dispose() {
    // Detach without disposing: the open modal route owns disposal.
    _session = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final primary = AppTheme.primary(context);

    return Semantics(
      button: true,
      label: 'Talk to Nova. Tap or hold to speak.',
      excludeSemantics: true,
      child: Tooltip(
        message: 'Tap or hold to speak',
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: GestureDetector(
            onLongPressStart: (_) {
              HapticFeedback.mediumImpact();
              final session = NovaHoldSession();
              _session = session;
              setState(() => _holding = true);
              widget.onHold(session);
            },
            onLongPressMoveUpdate: (d) {
              _session?.setCancel(
                d.offsetFromOrigin.dx < -56 || d.offsetFromOrigin.dy < -56,
              );
            },
            onLongPressEnd: (_) {
              final session = _session;
              _session = null;
              if (_holding) setState(() => _holding = false);
              session?.release();
            },
            onLongPressCancel: () {
              final session = _session;
              _session = null;
              if (_holding) setState(() => _holding = false);
              session?.cancel();
            },
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onTap();
              },
              child: AnimatedScale(
                scale: _holding ? 1.1 : 1.0,
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: _holding
                        ? AppTheme.dangerGrad(context)
                        : AppTheme.primaryGrad(context),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.28),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.mic_rounded,
                    size: 21,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.label,
    required this.count,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected ? AppTheme.tint(context, color) : AppTheme.card(context);
    final border = selected
        ? color.withValues(alpha: 0.55)
        : AppTheme.dividerC(context);

    return Semantics(
      button: true,
      selected: selected,
      label: '$label, $count',
      excludeSemantics: true,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              border: Border.all(color: border, width: selected ? 1.3 : 1.0),
            ),
            child: Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$count',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: count > 0 ? color : AppTheme.textSec(context),
                          fontFeatures: AppTheme.tabular,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AllClearBanner extends StatelessWidget {
  const _AllClearBanner({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: const ValueKey('all-clear'),
      color: AppTheme.tint(context, color),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            border: Border.all(color: color.withValues(alpha: 0.28)),
          ),
          child: Row(
            children: [
              Icon(Icons.verified_rounded, color: color, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'All clear — no anomalies or urgent reorders right now.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppTheme.textPri(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, size: 13, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _InsightSection extends StatelessWidget {
  const _InsightSection({
    required this.title,
    required this.icon,
    required this.color,
    required this.emptyText,
    required this.count,
    required this.children,
  });

  final String title;
  final IconData icon;
  final Color color;
  final String emptyText;
  final int count;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Icon(icon, color: color, size: 17),
            Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (count > children.length)
              Text(
                '+${count - children.length} more',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: AppTheme.textTer(context),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (children.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.card(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              border: Border.all(color: AppTheme.dividerC(context)),
            ),
            child: Text(
              emptyText,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppTheme.textSec(context),
              ),
            ),
          )
        else
          ...children,
      ],
    );
  }
}

String _safeLabel(Object? value, String fallback) {
  final s = value?.toString().trim() ?? '';
  return s.isEmpty || s == 'null' ? fallback : s;
}

class _AnomalyTile extends StatelessWidget {
  const _AnomalyTile({required this.anomaly, required this.onTap});

  final Map<String, dynamic> anomaly;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final isCritical = anomaly['severity'] == 'CRITICAL';
    final color = isCritical
        ? AppTheme.danger(context)
        : AppTheme.warning(context);
    final name = _safeLabel(anomaly['product_name'], 'Product Anomaly');
    final severity = _safeLabel(anomaly['severity'], 'ALERT');

    return _InsightRowCard(
      icon: isCritical
          ? Icons.error_outline_rounded
          : Icons.warning_amber_rounded,
      color: color,
      tinted: true,
      title: name,
      subtitle: _safeLabel(anomaly['description'], 'Check stock movement.'),
      badgeLabel: severity,
      badgeSolid: true,
      onTap: () => onTap('Explain the anomaly for "$name" and what to check'),
    );
  }
}

class _ReorderTile extends StatelessWidget {
  const _ReorderTile({required this.rec, required this.onTap});

  final Map<String, dynamic> rec;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final primary = AppTheme.primary(context);
    final name = _safeLabel(rec['product_name'], 'Item');
    final qty = rec['suggested_reorder_qty'] is num
        ? (rec['suggested_reorder_qty'] as num).toInt()
        : null;
    final stock = _safeLabel(rec['current_stock'], '—');
    final velocity = _safeLabel(rec['weekly_sales_velocity'], '—');

    return _InsightRowCard(
      icon: Icons.add_shopping_cart_rounded,
      color: primary,
      title: name,
      subtitle: 'Stock: $stock · Velocity: $velocity units/wk',
      badgeLabel: qty != null ? '+$qty' : null,
      onTap: () => onTap(
        qty != null
            ? 'Review a purchase order for $qty units of "$name"'
            : 'Review reorder plan for "$name"',
      ),
    );
  }
}

class _TransferTile extends StatelessWidget {
  const _TransferTile({required this.transfer, required this.onTap});

  final Map<String, dynamic> transfer;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.isDark(context)
        ? AppTheme.accent(context)
        : const Color(0xFF0369A1);
    final name = _safeLabel(transfer['product_name'], 'Product');
    final qty = transfer['suggested_transfer_qty'] is num
        ? (transfer['suggested_transfer_qty'] as num).toInt()
        : 0;
    final from = _safeLabel(transfer['from_location'], 'Warehouse');
    final to = _safeLabel(transfer['to_location'], 'Store');

    return _InsightRowCard(
      icon: Icons.swap_horiz_rounded,
      color: accent,
      title: name,
      subtitle: 'Move $qty units: $from → $to',
      onTap: () => onTap('Review transferring $qty units of "$name"'),
    );
  }
}

class _ForecastTile extends StatelessWidget {
  const _ForecastTile({required this.forecast, required this.onTap});

  final Map<String, dynamic> forecast;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final days = forecast['days_until_stockout'] is num
        ? (forecast['days_until_stockout'] as num).toInt()
        : 999;
    final isUrgent = days <= 7;
    final color = isUrgent ? AppTheme.warning(context) : AppTheme.indigo(context);
    final name = _safeLabel(forecast['product_name'], 'Item');
    final demand = _safeLabel(forecast['projected_30d_demand'], '—');
    final rate = _safeLabel(forecast['daily_sales_rate'], '—');

    return _InsightRowCard(
      icon: Icons.access_time_filled_rounded,
      color: color,
      title: name,
      subtitle: '30D Demand: ~$demand units ($rate/day)',
      badgeLabel: days >= 999 ? 'Stable' : '$days d',
      onTap: () => onTap('Show demand forecast and reorder plan for "$name"'),
    );
  }
}

class _InsightRowCard extends StatelessWidget {
  const _InsightRowCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.badgeLabel,
    this.badgeSolid = false,
    this.tinted = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final String? badgeLabel;
  final bool badgeSolid;
  final bool tinted;

  @override
  Widget build(BuildContext context) {
    // High-contrast ink on lifted dark-mode pastel danger/warning fills (~7.3:1).
    final solidInk = AppTheme.isDark(context)
        ? const Color(0xFF0B0F14)
        : Colors.white;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: tinted ? AppTheme.tint(context, color) : AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              border: Border.all(color: color.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                Icon(icon, color: color, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (badgeLabel != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeSolid ? color : AppTheme.tint(context, color),
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                    ),
                    child: Text(
                      badgeLabel!,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: badgeSolid ? solidInk : color,
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, color),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
