import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/batch_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/stock_provider.dart';
import '../../screens/ai/ask_ai_launcher.dart';
import '../../screens/ai/widgets/nova_orb.dart';
import '../../services/shop_tips.dart';
import '../../utils/shop_plan.dart';
import '../animations.dart';
import '../product_visuals.dart';
import '../record_card.dart';

/// What Nova noticed, on Home: a short list of things to look at, each with
/// its product and what to do about it.
///
/// It was four boxes with counts, four headings in four colours and a second
/// place to ask Nova. Nobody could say which of the nine "signals" came first.
/// Now it is one list in that order, and asking is what the elephant in the
/// bar below is for.
///
/// The phone works it out from what it holds (see [shopTips]), so it is there
/// at once, also without internet, and changes with the stock.
class AutonomousDashboardWidget extends StatefulWidget {
  const AutonomousDashboardWidget({super.key});

  @override
  State<AutonomousDashboardWidget> createState() =>
      _AutonomousDashboardWidgetState();
}

class _AutonomousDashboardWidgetState extends State<AutonomousDashboardWidget> {
  static const int _short = 4;

  String _shop = '';
  List<ShopTip> _tips = const [];

  /// Whether [_tips] were made from the whole shop, not from its first part.
  bool _whole = false;

  /// Whether anything sells, so that there is something to go by.
  bool _sells = false;
  bool _showsAll = false;

  /// Brings [_tips] up to date. Returns whether something it goes by is still
  /// on its way.
  bool _look() {
    final products = context.watch<ProductProvider>();
    final stock = context.watch<StockProvider>();
    final loading =
        !products.isAnalyticsLoaded ||
        products.isLoadingAnalytics ||
        (stock.isLoading && stock.allTransactions.isEmpty);
    if (products.companyId != _shop) {
      _shop = products.companyId;
      _tips = const [];
      _whole = false;
    }
    // Under another page nobody reads it, and at the counter every sale would
    // work it all out again.
    if (!TickerMode.valuesOf(context).enabled) return loading;

    // After a change of stock some pages only drop the list of products
    // (`invalidateAnalytics`), for whoever needs it next to read it again.
    if (!products.isAnalyticsLoaded &&
        !products.isLoading &&
        !products.isLoadingAnalytics) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(products.loadAnalytics());
      });
    }
    // Until the list is read again its numbers are old, next to orders and
    // sales that are not: what just came in would be on the list to buy. So
    // what was said before stands.
    if (loading && _whole) return loading;

    final plan = shopPlan(context);
    _whole = !loading;
    _sells = plan.lines.any((line) => line.sells);
    _tips = shopTips(
      plan,
      transactions: stock.allTransactions,
      batches: context.watch<BatchProvider>().batches,
      seesCosts: context.select<AuthProvider, bool>(
        (auth) => auth.currentUser?.seesCosts ?? false,
      ),
    );
    return loading;
  }

  void _askNova(String prompt) => openAskAi(context, initialPrompt: prompt);

  @override
  Widget build(BuildContext context) {
    final loading = _look();
    final tips = _tips;
    final shown = _showsAll ? tips : tips.take(_short).toList();
    final looking = loading && !_whole && tips.isEmpty;
    final allClear = !looking && tips.isEmpty && _sells;
    final (title, line) = switch (tips.length) {
      0 when looking => ('Nova is looking at your stock…', ''),
      // Nothing was sold, or nobody wrote it down. That is not "all good".
      0 when !_sells => (
        'Nothing to look at yet',
        'Sell for a few days, and Nova will see what to buy.',
      ),
      0 => ('All good', 'Nothing unusual, and what you sell will last.'),
      1 => ('1 thing to look at', 'Tap it to talk it over with Nova.'),
      final n => ('$n things to look at', 'Tap one to talk it over with Nova.'),
    };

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
                NovaOrb(
                  size: 46,
                  mood: looking
                      ? NovaMood.thinking
                      : allClear
                      ? NovaMood.happy
                      : NovaMood.idle,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          container: true,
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
                  // Sales, orders and batches come by themselves. The list of
                  // products is only read when somebody asks for it.
                  onPressed: loading
                      ? null
                      : () => context.read<ProductProvider>().loadAnalytics(
                          force: true,
                        ),
                  icon: Icon(
                    Icons.refresh_rounded,
                    color: loading
                        ? AppTheme.dividerStrongC(context)
                        : AppTheme.textTer(context),
                  ),
                ),
              ],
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
}

class _TipRow extends StatelessWidget {
  const _TipRow({required this.tip, required this.onTap});

  final ShopTip tip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
              ProductAvatar.of(tip.product),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tip.product.name,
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
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .42),
                child: StatusBadge(
                  tip.badge,
                  color: tip.urgent
                      ? AppTheme.dangerColor
                      : AppTheme.primaryColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
