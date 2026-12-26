import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../services/big_day.dart';
import '../../services/day_end.dart';
import '../../services/day_sales.dart';
import '../../services/first_day.dart';
import '../../services/shop_report.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/report_range.dart';
import '../../utils/shop_bills.dart';
import '../../utils/shop_clock.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../day/widgets/shop_front.dart';
import '../reports/report_data.dart';
import '../reports/widgets/report_kit.dart' show HideAmountsButton, reportMoney;
import '../reports/widgets/share_day_sheet.dart';
import 'first_product_card.dart';

/// Today's sale, on top of Home.
///
/// Home used to count products and alerts and never said how the day was going:
/// after a sale it looked exactly as before.
class TodayCard extends StatelessWidget {
  const TodayCard({super.key});

  /// Whether this person may see what was sold at all.
  static bool shownTo(FeatureVisibility vis) => vis.allowsId('invoices');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([HiddenAmounts.instance, ShopClock.instance]),
    builder: (context, _) => _card(context),
  );

  static ReportRange get _today =>
      ReportRange.of(ReportPreset.today, now: ShopClock.now());

  Widget _card(BuildContext context) {
    final vis = FeatureVisibility.watch(context);
    if (!context.watch<BillingProvider>().hasLoaded) return const _Loading();
    final seesReports = vis.has(AppPermissions.viewReports);
    // What the shop sells is for those who may see how it stands. A helper sees
    // what they sold themselves.
    final me = seesReports
        ? null
        : context.select<AuthProvider, String?>((a) => a.currentUser?.uid);
    final bills = watchShopBills(context);
    final day = DaySales.of(bills, now: ShopClock.now(), by: me);
    // The same sum as in the reports, so that no two pages say another profit.
    final report = vis.has(AppPermissions.viewCosts)
        ? watchReports(context, range: _today).report
        : null;
    // Without products there is nothing to make a bill of.
    final hasProducts = context.select<ProductProvider, bool>(
      (p) => p.totalProducts > 0,
    );
    final symbol = Money.symbolOf(context);
    final sell = vis.allowsId('fastPos')
        ? AppRoutes.fastPos
        : vis.has(AppPermissions.createInvoices) && vis.isOpen('invoices')
        ? AppRoutes.createInvoice
        : null;
    final words = _words(
      context,
      day,
      symbol,
      report,
      own: me != null,
      joy: me != null
          ? day.isBestOfWeek
                ? 'Best day of the week!'
                : null
          : joyOf(
              day,
              bills,
              now: ShopClock.now(),
              symbol: symbol,
              money: (amount) => reportMoney(symbol, amount),
            ),
    );
    final all = me == null ? day : DaySales.of(bills, now: ShopClock.now());
    // Seven empty days say nothing to a shop on its first one.
    final firstDay = me != null
        ? null
        : FirstDay.of(
            hasProducts: hasProducts,
            bills: bills,
            everClosed:
                context.watch<ShopDayProvider?>()?.closings.any(
                  (c) => c.isClosed,
                ) ??
                false,
            now: ShopClock.now(),
            closesDays: vis.isOpen('closeDay'),
          );
    final scene = _Street(
      // The shutter goes up with the first sale of the shop, whoever makes it.
      isMorning: all.bills == 0 && all.everSold,
      day: firstDay != null
          ? FirstDayScene(firstDay)
          : _DayScene(day: day, symbol: symbol),
    );
    final button = _button(context, day, sell, hasProducts, seesReports);
    return _Panel(
      onTap: () {
        HapticFeedback.selectionClick();
        seesReports && vis.isOpen('reports')
            ? openReportsFor(context, ReportPreset.today)
            : Navigator.pushNamed(context, AppRoutes.invoices);
      },
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  // The first line is as high as its eye must be for a finger.
                  padding: const EdgeInsets.symmetric(horizontal: 18),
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
          // As high as its words need. With one more line of them, or with big
          // letters, the button ran out of a card of 228.
          return Stack(
            children: [
              // The floor goes on under the words.
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _floorHeight,
                child: ColoredBox(color: AppTheme.sceneFloor),
              ),
              Positioned(
                top: 0,
                bottom: 0,
                right: 0,
                width: _sceneWidth,
                child: scene,
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 236),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    24,
                    4,
                    _sceneWidth + 12,
                    18,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      words,
                      if (button != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: SizedBox(width: 230, child: button),
                        ),
                    ],
                  ),
                ),
              ),
            ],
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
    bool seesReports,
  ) {
    if (day.bills == 0 &&
        sell != null &&
        hasProducts &&
        ShopClock.now().hour >= nightEnds) {
      return ShimmerButton(
        key: const Key('today-sell'),
        onPressed: () => Navigator.pushNamed(context, sell),
        icon: Icons.point_of_sale_rounded,
        label: day.everSold ? 'Make a bill' : 'Make your first bill',
      );
    }
    final now = ShopClock.now();
    if (!isEvening(now, closingFrom(readShopBills(context), now: now))) {
      return null;
    }
    Widget quiet(Key key, IconData icon, String label, VoidCallback onTap) =>
        FilledButton.icon(
          key: key,
          style: FilledButton.styleFrom(
            minimumSize: const Size(double.infinity, 50),
            backgroundColor: AppTheme.peacockDeep,
            foregroundColor: Colors.white,
          ),
          onPressed: onTap,
          icon: Icon(icon, size: 18),
          label: Text(label),
        );
    void close() => Navigator.pushNamed(context, AppRoutes.closeDay);
    if (FeatureVisibility.read(context).allowsId('closeDay')) {
      final evening = dayToClose(now);
      final closed =
          context.watch<ShopDayProvider?>()?.closingOf(evening)?.isClosed ??
          false;
      // After midnight there is a day to close only when something was sold on it.
      final wasOpen = evening == ShopClock.today
          ? day.bills > 0
          : day.yesterday > 0;
      if (closed) {
        return quiet(
          const Key('today-closed'),
          Icons.nights_stay_rounded,
          'The day is closed',
          close,
        );
      }
      return !wasOpen
          ? null
          : ShimmerButton(
              key: const Key('today-close'),
              onPressed: close,
              icon: Icons.nights_stay_rounded,
              label: 'Close the day',
            );
    }
    // The message many owners write by hand, for whoever may not count.
    return !seesReports || day.bills == 0
        ? null
        : quiet(
            const Key('today-share'),
            Icons.send_rounded,
            'Send today\'s total',
            () => showShareDay(context, range: _today),
          );
  }

  Widget _words(
    BuildContext context,
    DaySales day,
    String symbol,
    ShopReport? report, {
    required bool own,
    required String? joy,
  }) {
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
    final first = day.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Flexible(
              child: Text(
                own ? 'You sold today' : 'Sold today',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: quiet.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 2),
            SizedBox(
              height: 44,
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
        // The first sale of the day is said to bring its luck.
        if (first != null && day.bills == 1 && !own)
          Text(
            'Bohni at ${AppDates.time.format(first)}',
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              color: AppTheme.marigold,
            ),
          ),
        if (report != null && day.bills > 0)
          Text(
            // Too good to be true while buying prices are missing.
            '${report.profitIsRough ? 'You earned up to' : 'You earned'} '
            '${reportMoney(symbol, report.grossProfit)}',
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              color: report.grossProfit < 0
                  ? const Color(0xFFFFB3BC)
                  : const Color(0xFF9BE8C4),
            ),
          ),
        if (joy != null)
          Text(
            joy,
            style: quiet.copyWith(
              fontWeight: FontWeight.w600,
              // Marigold is a shade too dark for small words on teal.
              color: const Color(0xFFFFBE55),
            ),
          ),
      ],
    );
  }
}

const double _floorHeight = FirstDayScene.floor;

/// Beside the words on a wide card.
const double _sceneWidth = 380;

/// The shop before the first sale of the day, with its shutter half down, and the
/// week once there is one.
///
/// No button opens the shop. The first bill does: the shutter goes up in front of
/// whoever comes back from the counter.
class _Street extends StatefulWidget {
  const _Street({required this.isMorning, required this.day});

  final bool isMorning;
  final Widget day;

  @override
  State<_Street> createState() => _StreetState();
}

class _StreetState extends State<_Street> {
  late bool _shop = widget.isMorning;
  Timer? _opening;

  @override
  void didUpdateWidget(_Street old) {
    super.didUpdateWidget(old);
    if (widget.isMorning) {
      _opening?.cancel();
      _opening = null;
      _shop = true;
    }
  }

  @override
  void dispose() {
    _opening?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The bill is made on another page. The shutter waits until it is seen.
    if (_shop && !widget.isMorning && _opening == null) {
      if (reduceMotion(context)) {
        _shop = false;
      } else if (TickerMode.valuesOf(context).enabled) {
        _opening = Timer(const Duration(milliseconds: 1500), () {
          if (mounted) setState(() => _shop = false);
          _opening = null;
        });
      }
    }
    return AnimatedSwitcher(
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 350),
      child: _shop
          ? LayoutBuilder(
              key: const ValueKey('shop'),
              builder: (context, box) => ShopFront(
                name: context.select<BillingSettingsProvider, String>(
                  (b) => b.settings.businessName,
                ),
                isClosed: false,
                hangs: _opening == null ? .3 : 1,
                height: box.maxHeight,
              ),
            )
          : KeyedSubtree(key: const ValueKey('week'), child: widget.day),
    );
  }
}

/// The peacock ground the day stands on. The same by day and by night.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Material(
      color: AppTheme.peacock,
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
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
    final today = ShopClock.now();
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
                                  fontSize: 13,
                                  fontWeight: i == 6
                                      ? FontWeight.w600
                                      : FontWeight.w400,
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
                  borderRadius: BorderRadius.circular(AppTheme.radiusSM),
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
