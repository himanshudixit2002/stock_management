import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../screens/ai/ask_ai_launcher.dart';
import '../../screens/ai/widgets/nova_orb.dart';
import '../../services/ai_agent_service.dart';
import '../../utils/product_look.dart';
import '../animations.dart';
import '../product_visuals.dart';
import '../record_card.dart';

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

/// What Nova noticed, on Home: a short list of things to look at, each with
/// its product and what to do about it.
///
/// It was four boxes with counts, four headings in four colours and a second
/// place to ask Nova. Nobody could say which of the nine "signals" came first.
/// Now it is one list in that order, and asking is what the elephant in the
/// bar below is for.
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
  bool _showsAll = false;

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
          _loadError = 'Could not load the tips.';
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
        _loadError = 'Could not load the tips.';
        _syncFailed = !syncOk;
        _isLoading = false;
      });
    }
  }

  void _askNova(String prompt) => openAskAi(context, initialPrompt: prompt);

  /// The worst of each kind first, then the second of each, and so on, so that
  /// the first few rows never hide a whole kind.
  List<_Tip> get _tips {
    final kinds = [
      [for (final a in _anomalies) _Tip.unusual(a)],
      [for (final r in _autopilotRecs) _Tip.buy(r)],
      [for (final t in _transfers) _Tip.move(t)],
      [for (final f in _forecasts) _Tip.runsOut(f)],
    ];
    final longest = kinds.fold(0, (n, kind) => math.max(n, kind.length));
    return [
      for (var i = 0; i < longest; i++)
        for (final kind in kinds)
          if (i < kind.length) kind[i],
    ];
  }

  (String, String) get _words {
    if (_isLoading) return ('Nova is looking at your stock…', '');
    if (_loadError != null) return ('Nova could not look just now', '');
    return switch (_totalCount) {
      0 when _syncFailed => ('Nova could not look at everything', ''),
      0 => ('All good', 'Nothing unusual, and nothing to buy now.'),
      1 => ('1 thing to look at', 'Tap it to talk it over with Nova.'),
      final n => ('$n things to look at', 'Tap one to talk it over with Nova.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (title, line) = _words;
    final tips = _isLoading ? const <_Tip>[] : _tips;
    final shown = _showsAll ? tips : tips.take(_short).toList();
    final allClear =
        !_isLoading && _loadError == null && !_syncFailed && tips.isEmpty;

    return FadeSlideIn(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        decoration: BoxDecoration(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
          boxShadow: AppTheme.shadowFor(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              key: allClear ? const ValueKey('all-clear') : null,
              children: [
                NovaOrb(size: 46, mood: _orbMood),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            title,
                            style: AppTheme.display(
                              18,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                        if (line.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              line,
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.35,
                                color: AppTheme.textSec(context),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Look again',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: _isLoading ? null : _loadAgentData,
                  icon: Icon(
                    Icons.refresh_rounded,
                    color: _isLoading
                        ? AppTheme.dividerStrongC(context)
                        : AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
            // A failure must never look like "all good".
            if (!_isLoading && _loadError != null)
              _Notice(
                icon: Icons.cloud_off_rounded,
                color: AppTheme.danger(context),
                message: '$_loadError This does not mean everything is fine.',
              )
            else if (!_isLoading && _syncFailed)
              _Notice(
                icon: Icons.sync_problem_rounded,
                color: AppTheme.warning(context),
                message:
                    'Your latest stock did not reach Nova, so this may use '
                    'old numbers.',
              ),
            if (shown.isNotEmpty) const SizedBox(height: 8),
            for (final (i, tip) in shown.indexed) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  indent: 56,
                  endIndent: 8,
                  color: AppTheme.dividerC(context),
                ),
              _TipRow(tip: tip, onTap: () => _askNova(tip.question)),
            ],
            if (tips.length > _short)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _showsAll = !_showsAll);
                  },
                  child: Text(
                    _showsAll ? 'Show less' : 'Show all ${tips.length}',
                  ),
                ),
              )
            else
              const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  static const int _short = 4;
}

String _safeLabel(Object? value, String fallback) {
  final s = value?.toString().trim() ?? '';
  return s.isEmpty || s == 'null' ? fallback : s;
}

int? _whole(Object? value) => value is num ? value.toInt() : null;

/// One thing Nova noticed, in words, whichever kind it is.
class _Tip {
  const _Tip({
    required this.name,
    required this.text,
    required this.question,
    this.badge,
    this.urgent = false,
  });

  factory _Tip.unusual(Map<String, dynamic> a) {
    final name = _safeLabel(a['product_name'], 'Unusual change');
    final critical = a['severity'] == 'CRITICAL';
    return _Tip(
      name: name,
      text: _safeLabel(a['description'], 'Check the stock changes.'),
      badge: critical ? 'Check now' : 'Check',
      urgent: critical,
      question: 'What is unusual about "$name", and what should I check?',
    );
  }

  factory _Tip.buy(Map<String, dynamic> r) {
    final name = _safeLabel(r['product_name'], 'Item');
    final amount = _whole(r['suggested_reorder_qty']);
    final stock = _safeLabel(r['current_stock'], '—');
    final sells = _safeLabel(r['weekly_sales_velocity'], '—');
    return _Tip(
      name: name,
      text: '$stock left. You sell $sells a week.',
      badge: amount == null ? null : 'Buy $amount',
      question: amount == null
          ? 'Review reorder plan for "$name"'
          : 'Review a purchase order for $amount units of "$name"',
    );
  }

  factory _Tip.move(Map<String, dynamic> t) {
    final name = _safeLabel(t['product_name'], 'Product');
    final amount = _whole(t['suggested_transfer_qty']) ?? 0;
    final from = _safeLabel(t['from_location'], 'Warehouse');
    final to = _safeLabel(t['to_location'], 'Store');
    return _Tip(
      name: name,
      text: 'From $from to $to',
      badge: 'Move $amount',
      question: 'Review transferring $amount units of "$name"',
    );
  }

  factory _Tip.runsOut(Map<String, dynamic> f) {
    final name = _safeLabel(f['product_name'], 'Item');
    final days = _whole(f['days_until_stockout']) ?? 999;
    final month = _safeLabel(f['projected_30d_demand'], '—');
    return _Tip(
      name: name,
      text: 'You may sell about $month in the next 30 days.',
      badge: switch (days) {
        >= 999 => null,
        <= 0 => 'Finished',
        1 => '1 day left',
        _ => '$days days left',
      },
      urgent: days <= 7,
      question: 'Show future sales and what to buy for "$name"',
    );
  }

  final String name;
  final String text;

  /// What to do, or how long there is.
  final String? badge;
  final bool urgent;

  /// What Nova is asked when the row is tapped.
  final String question;
}

class _TipRow extends StatelessWidget {
  const _TipRow({required this.tip, required this.onTap});

  final _Tip tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final badge = tip.badge;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 10, 8, 10),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              ProductAvatar(look: ProductLook.named(tip.name)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tip.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      tip.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .42),
                  child: StatusBadge(
                    badge,
                    color: tip.urgent
                        ? AppTheme.dangerColor
                        : AppTheme.primaryColor,
                  ),
                ),
              ],
            ],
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
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 46, child: Icon(icon, size: 20, color: color)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
