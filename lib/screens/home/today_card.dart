import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../services/day_sales.dart';
import '../../utils/currency.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/report_range.dart';
import '../reports/widgets/report_kit.dart' show HideAmountsButton, reportMoney;
import '../reports/widgets/share_day_sheet.dart';

/// Today's sale, on top of Home.
///
/// Home used to count products and alerts and never said how the day was going:
/// after a sale it looked exactly as before.
class TodayCard extends StatelessWidget {
  const TodayCard({super.key});

  /// Whether this person may see what was sold at all.
  static bool shownTo(FeatureVisibility vis) => vis.allowsId('invoices');

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: HiddenAmounts.instance,
    builder: (context, _, _) => _card(context),
  );

  Widget _card(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    final billing = context.watch<BillingProvider>();
    if (!billing.hasLoaded) return const _Loading();
    final seesProfit = vis.has(AppPermissions.viewReports);
    final day = DaySales.of(
      billing.invoices,
      now: DateTime.now(),
      products: seesProfit
          ? {
              for (final p
                  in context.watch<ProductProvider>().analyticsProducts)
                p.id: p,
            }
          : const {},
    );
    // Nothing to sell yet: the first steps above already say what comes first.
    final hasProducts = context.select<ProductProvider, bool>(
      (p) => p.totalProducts > 0,
    );
    final symbol = Money.symbolOf(context);
    final sell = vis.allowsId('fastPos')
        ? AppRoutes.fastPos
        : vis.has(AppPermissions.createInvoices)
        ? AppRoutes.createInvoice
        : null;
    final words = _words(context, day, symbol, seesProfit);
    final scene = _DayScene(day: day, symbol: symbol);
    final button = _button(context, day, sell, hasProducts, seesProfit);
    return _Panel(
      onTap: () {
        HapticFeedback.selectionClick();
        Navigator.pushNamed(
          context,
          seesProfit ? AppRoutes.reports : AppRoutes.invoices,
        );
      },
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                  child: words,
                ),
                SizedBox(height: 124, child: scene),
                if (button != null)
                  ColoredBox(
                    color: AppTheme.sceneFloor,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      child: button,
                    ),
                  ),
              ],
            );
          }
          return SizedBox(
            height: 228,
            child: Stack(
              children: [
                // The floor goes on under the words.
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: _floorHeight,
                  child: ColoredBox(color: AppTheme.sceneFloor),
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(24, 16, 12, 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            words,
                            const Spacer(),
                            if (button != null)
                              SizedBox(width: 230, child: button),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(width: 380, child: scene),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget? _button(
    BuildContext context,
    DaySales day,
    String? sell,
    bool hasProducts,
    bool seesProfit,
  ) {
    if (day.bills == 0 && sell != null && hasProducts) {
      return ShimmerButton(
        key: const Key('today-sell'),
        height: 50,
        onPressed: () => Navigator.pushNamed(context, sell),
        icon: Icons.point_of_sale_rounded,
        label: day.everSold ? 'Make a bill' : 'Make your first bill',
      );
    }
    // At closing time, the message many owners write by hand.
    if (seesProfit && day.bills > 0 && DateTime.now().hour >= 18) {
      return FilledButton.icon(
        key: const Key('today-share'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(double.infinity, 46),
          backgroundColor: AppTheme.peacockDeep,
          foregroundColor: Colors.white,
        ),
        onPressed: () => showShareDay(
          context,
          range: ReportRange.of(ReportPreset.today, now: DateTime.now()),
        ),
        icon: const Icon(Icons.send_rounded, size: 18),
        label: const Text('Send today\'s total'),
      );
    }
    return null;
  }

  Widget _words(
    BuildContext context,
    DaySales day,
    String symbol,
    bool seesProfit,
  ) {
    const quiet = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.sceneQuiet,
    );
    final facts = [
      if (day.bills > 0) day.bills == 1 ? '1 bill' : '${day.bills} bills',
      if (day.onCredit > 0.5) '${reportMoney(symbol, day.onCredit)} on credit',
      if (day.bills == 0 && day.yesterday > 0)
        'Yesterday ${reportMoney(symbol, day.yesterday)}',
      if (day.bills == 0 && day.yesterday <= 0) 'No sale yet today',
    ];
    final earned = seesProfit && day.bills > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                'Sold today',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 2),
            SizedBox(
              height: 28,
              child: Theme(
                // The eye takes its colour from the page, and this one stands
                // on teal in both themes.
                data: AppTheme.darkTheme,
                child: const HideAmountsButton(size: 17),
              ),
            ),
          ],
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: day.sold),
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              reportMoney(symbol, value),
              style: AppTheme.display(44, color: Colors.white),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(facts.join(' · '), style: quiet),
        if (earned)
          Text(
            // Too good to be true while buying prices are missing.
            '${day.salesWithoutCost > 0.5 ? 'You earned up to' : 'You earned'} '
            '${reportMoney(symbol, day.profit)}',
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              color: day.profit < 0
                  ? const Color(0xFFFFB3BC)
                  : const Color(0xFF9BE8C4),
            ),
          ),
        if (day.isBestOfWeek)
          Text(
            'Best day of the week so far',
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              color: AppTheme.marigold,
            ),
          ),
      ],
    );
  }
}

const double _floorHeight = 34;

/// The peacock ground the day stands on. The same by day and by night.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Material(
      color: AppTheme.peacock,
      borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: child),
    ),
  );
}

/// The week as crates piled along the road, and the elephant standing at today.
///
/// Every bill of the day puts one more thing on its back. It is the count of
/// bills, no more and no less, but it is nicer to see a load grow than a digit.
class _DayScene extends StatelessWidget {
  const _DayScene({required this.day, required this.symbol});

  final DaySales day;
  final String symbol;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _load = ['chai', 'atta', 'soap', 'oil', 'biscuit', 'milk'];

  @override
  Widget build(BuildContext context) {
    final week = day.week;
    final top = week.fold(0.0, math.max);
    final today = DateTime.now();
    return Semantics(
      label:
          'Last seven days. Yesterday ${Money.short(symbol, week[5])}, '
          'today ${Money.short(symbol, week[6])}',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, box) {
          const floor = _floorHeight;
          final elephant = math.min(box.maxWidth * .4, 148.0);
          final room = box.maxHeight - floor - 12;
          return Stack(
            children: [
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: floor,
                child: ColoredBox(color: AppTheme.sceneFloor),
              ),
              Positioned(
                left: 18,
                right: elephant + 22,
                bottom: 0,
                top: 0,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, value) in week.indexed)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _Pile(
                            height: top <= 0 || value <= 0
                                ? 4
                                : 6 + (room - 6) * value / top,
                            today: i == 6,
                          ),
                          SizedBox(
                            height: floor,
                            child: Center(
                              child: Text(
                                _letters[(today.weekday - 1 - (6 - i) + 7) % 7],
                                textScaler: TextScaler.noScaling,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: i == 6
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: i == 6
                                      ? Colors.white
                                      : AppTheme.sceneQuiet,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              Positioned(
                right: 14,
                bottom: floor * .4,
                child: ToyElephant(
                  width: elephant,
                  load: ElephantLoad.crate,
                  goods: [
                    for (var i = 0; i < day.bills && i < 60; i++)
                      _load[i % _load.length],
                  ],
                  happy: day.isBestOfWeek,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One day's sale, as crates on top of each other.
class _Pile extends StatelessWidget {
  const _Pile({required this.height, required this.today});

  final double height;
  final bool today;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: height),
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 600),
    curve: Curves.easeOutCubic,
    builder: (context, height, _) => CustomPaint(
      size: Size(17, height),
      painter: _PilePainter(
        today ? AppTheme.marigold : AppTheme.peacockLit,
        today ? AppTheme.marigoldDeep : AppTheme.sceneBand,
      ),
    ),
  );
}

class _PilePainter extends CustomPainter {
  const _PilePainter(this.color, this.band);

  final Color color;
  final Color band;

  @override
  void paint(Canvas canvas, Size size) {
    const crate = 13.0;
    var bottom = size.height;
    while (bottom > .5) {
      final height = math.min(crate - 1.5, bottom);
      final box = Rect.fromLTWH(0, bottom - height, size.width, height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(2.5)),
        Paint()..color = color,
      );
      if (height > 8) {
        canvas.drawRect(
          Rect.fromLTWH(size.width / 2 - 2, box.top, 4, 4.5),
          Paint()..color = band,
        );
      }
      bottom -= crate;
    }
  }

  @override
  bool shouldRepaint(_PilePainter old) => old.color != color;
}

/// The same scene before the bills are here: the elephant is there already, the
/// crates and the amount follow. Its height is that of the finished card, so
/// nothing on Home jumps when they do.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Sold today, still loading',
    excludeSemantics: true,
    child: _Panel(
      child: SizedBox(
        height: 236,
        child: Stack(
          children: [
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: _floorHeight,
              child: ColoredBox(color: AppTheme.sceneFloor),
            ),
            const Positioned(
              left: 18,
              top: 18,
              child: Text(
                'Sold today',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.sceneQuiet,
                ),
              ),
            ),
            Positioned(
              left: 18,
              top: 50,
              child: Container(
                width: 150,
                height: 34,
                decoration: BoxDecoration(
                  color: AppTheme.sceneFloor,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const Positioned(
              right: 14,
              bottom: _floorHeight * .4,
              child: ToyElephant(width: 132, load: ElephantLoad.crate),
            ),
          ],
        ),
      ),
    ),
  );
}
