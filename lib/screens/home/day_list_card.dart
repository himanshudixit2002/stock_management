import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/stock_take_model.dart';
import '../../providers/batch_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/goods_in_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/pos_sync_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/return_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/stock_take_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../services/asked_for.dart';
import '../../services/buy_day.dart';
import '../../services/day_end.dart';
import '../../services/day_list.dart';
import '../../services/day_sales.dart';
import '../../services/goods_to_do.dart';
import '../../services/shop_tips.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/hidden_amounts.dart';
import '../../utils/khata.dart';
import '../../utils/old_packs.dart';
import '../../utils/parcel_words.dart';
import '../../utils/report_range.dart';
import '../../utils/shop_bills.dart';
import '../../utils/shop_bring.dart';
import '../../utils/shop_clock.dart';
import '../../utils/shop_plan.dart';
import '../../utils/slip_money.dart';
import '../../utils/slip_words.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../reports/report_data.dart';
import '../reports/widgets/report_kit.dart';
import '../stock/widgets/slips_here.dart';
import 'day_list_deeds.dart' deferred as deeds;

/// What waits today: at most five lines, each with one button and "Not today".
///
/// It is there from the morning until the shop thinks of closing. It never says
/// how much was left undone, and an empty list is a good morning.
class DayListCard extends StatefulWidget {
  const DayListCard({super.key, this.topGap = 0, this.bottomGap = 0});

  /// Space around the card, only when it shows.
  final double topGap;
  final double bottomGap;

  @override
  State<DayListCard> createState() => _DayListCardState();
}

class _DayListCardState extends State<DayListCard> {
  /// So many lines show at once. A phone has more to show than this list.
  static const int _few = 3;

  String _shop = '';

  /// Null until what was set aside has been read.
  SetAside? _aside;
  bool _all = false;

  List<ShopTip> _tips = const [];

  /// Suppliers whose day it is, and what the shelf and the app do not agree on.
  List<DayTask> _coming = const [], _toCount = const [], _packs = const [];
  List<DayTask> _notSettled = const [], _toBring = const [];
  Object? _goodsFrom;

  String get _key => 'day_list_$_shop';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shop = Provider.of<SettingsProvider>(context).companyId;
    if (shop == _shop && _aside != null) return;
    _shop = shop;
    _aside = null;
    unawaited(AskedFor.instance.load(shop));
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted || shop != _shop) return;
      setState(
        () => _aside = SetAside.fromTexts(prefs.getStringList(_key) ?? []),
      );
    });
  }

  Future<void> _keep(SetAside aside) async {
    setState(() => _aside = aside);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, aside.toTexts());
  }

  void _setAside(DayTask task, String words) {
    final before = _aside ?? const SetAside();
    unawaited(_keep(before.withOne(task.id, ShopClock.now())));
    showUndoSnackBar(context, words, () {
      if (mounted) unawaited(_keep(before));
    });
  }

  Future<void> _do(DayTask task) async {
    HapticFeedback.selectionClick();
    switch (task.deed) {
      case DayDeed.open:
        await Navigator.pushNamed(
          context,
          task.route,
          arguments: task.arguments,
        );
      case DayDeed.remind:
        await deeds.loadLibrary();
        if (mounted) await deeds.remindOf(context, task);
      case DayDeed.paid:
        await deeds.loadLibrary();
        if (mounted) await deeds.payBillOf(context, task);
      case DayDeed.done:
        _setAside(task, 'Done.');
    }
  }

  /// What there is to say about the goods. Worked out again only when something it
  /// goes by has changed, and not under another page: at the counter every sale
  /// would do it.
  void _lookAtGoods(BuildContext context) {
    final products = context.watch<ProductProvider>();
    final stock = context.watch<StockProvider>();
    final batches = context.watch<BatchProvider?>()?.batches ?? const [];
    final orders = context.watch<PurchaseOrderProvider>().orders;
    final returns = context.watch<ReturnProvider?>();
    final parcels = context.watch<TransferOrderProvider?>()?.orders;
    final settings = context.watch<SettingsProvider>();
    if (!products.isAnalyticsLoaded || !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final from = (
      identityHashCode(products.analyticsProducts),
      identityHashCode(stock.allTransactions),
      identityHashCode(batches),
      identityHashCode(orders),
      identityHashCode(returns?.returns),
      identityHashCode(parcels),
      settings.startPlace,
      settings.locations.join('|'),
      ShopClock.today,
    );
    if (from == _goodsFrom) return;
    _goodsFrom = from;
    final now = ShopClock.now();
    final all = products.analyticsProducts;
    final history = stock.allTransactions;
    _tips = shopTips(
      shopPlan(context),
      transactions: history,
      batches: batches,
      now: now,
    );
    _coming = suppliersWhoCome(
      shopBuyLists(context),
      visits: visitsBySupplier(history: history, orders: orders),
      now: now,
      piles: returns?.piles ?? const [],
    );
    _notSettled = goodsNotSettled(returns?.notSettled() ?? const [], now: now);
    _toBring = goodsToBring(shopBringLists(context));
    _toCount = finishedToCount(all, history);
    final packs = OldPacks.toAsk(all, history);
    _packs = fromPart('packs', [
      if (packs != null)
        (words: packs.words, route: AppRoutes.productTidy, arguments: null),
    ], button: 'Look');
  }

  /// One line here for each part of the shop that can have something waiting.
  List<DayTask> _tasks(BuildContext context, FeatureVisibility vis) {
    final now = ShopClock.now();
    final symbol = Money.symbolOf(context);
    // What people owe the shop, and the shop them, is for those who may see how
    // the shop stands.
    final money =
        vis.has(AppPermissions.viewInvoices) &&
        vis.has(AppPermissions.viewReports);
    final bills = context.watch<BillingProvider>().invoices;
    final days = context.watch<ShopDayProvider?>();
    final goodsIn = context.watch<GoodsInProvider?>();
    final counts = context.watch<StockTakeProvider?>()?.stockTakes;
    _lookAtGoods(context);
    return dayList(
      [
        // They made them, so they may look at them.
        if (vis.has(AppPermissions.createInvoices))
          billsNotTaken(context.watch<PosSyncProvider?>()?.attentionCount ?? 0),
        // Those that were begun, also while no new ones go in.
        if (goodsIn != null &&
            (vis.allowsId('stockIn') ||
                !vis.isOpen('stockIn') && vis.mayUse('stockIn')))
          deliveriesToDo(
            goodsToDo(
              waiting: [
                for (final one in goodsIn.waiting)
                  (goods: one.goods, error: one.error),
              ],
              drafts: goodsIn.drafts,
              toFinish: goodsIn.toFinish,
            ),
          ),
        if (money)
          whoPaysToday(
            context.watch<KhataProvider?>()?.book(watchShopBills(context)) ??
                OweBook.of(bills: bills),
            now: now,
            symbol: symbol,
          ),
        if (vis.allowsId('purchaseOrders')) ...[
          goodsToCome(context.watch<PurchaseOrderProvider>().orders, now: now),
          _coming,
        ],
        if (vis.allowsId('returns') && money) _notSettled,
        if (vis.allowsId('stockHolds'))
          fromPart(
            'slip',
            waitingSlips(
              slipsOf(context),
              symbol: symbol,
              leftOf: SlipMoney.of(context).leftOf,
              loose:
                  money &&
                      (context.watch<StockProvider?>()?.knowsHolds ?? false)
                  ? looseMoney(
                      context.watch<KhataProvider?>()?.khatas ?? const [],
                      context.read<StockProvider>().stockHolds,
                    )
                  : const [],
              now: now,
            ),
          ),
        if (vis.allowsId('transferOrders'))
          fromPart(
            'parcel',
            waitingParcels(
              context.watch<TransferOrderProvider?>()?.orders ?? const [],
              now: now,
            ),
          ),
        if (vis.allowsId('transfer')) _toBring,
        if (vis.allowsId('registerSessions'))
          drawersLeftOpen(days?.openShifts ?? const [], now: now),
        if (money && vis.has(AppPermissions.recordPayments))
          whomToPay(bills, now: now, symbol: symbol),
        if (vis.allowsId('adjust')) _toCount,
        if (vis.allowsId('purchaseOrders')) ...[
          goodsToSee(_tips),
          askedForAgain(AskedFor.instance.items),
        ],
        if (vis.allowsId('productTidy')) _packs,
        if (vis.allowsId('stockTake'))
          if (StockTakeModel.waiting(counts ?? const [], now: now)
              case final open?)
            [
              DayTask(
                id: 'open-count-${open.count.id}',
                about: DayAbout.goods,
                text: open.words,
                button: 'Go on',
                route: AppRoutes.stockTakeCount,
                arguments: open.count,
              ),
            ],
        if (vis.has(AppPermissions.viewRegisterSessions))
          notesForToday(
            days?.closings.where((c) => c.isClosed).firstOrNull,
            now: now,
            symbol: symbol,
          ),
      ].map(
        (list) => [
          for (final task in list)
            if (!_aside!.hides(task.id, now) &&
                // What is done on a page that is switched off cannot be done today.
                pageIsOpen(context, task.route, arguments: task.arguments))
              task,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ShopClock.instance,
      AskedFor.instance,
      HiddenAmounts.instance,
    ]),
    builder: (context, _) => _card(context),
  );

  /// "Yesterday you kept ₹5,835.": the first thing in the morning. Null for whoever
  /// may not see what is earned, while it is only a guess, and after a day that
  /// brought nothing: nobody has to begin with that.
  String? _yesterday(BuildContext context, DateTime now) {
    final vis = FeatureVisibility.watch(context);
    if (!vis.has(AppPermissions.viewReports) ||
        !vis.has(AppPermissions.viewCosts)) {
      return null;
    }
    final report = watchReports(
      context,
      range: ReportRange.of(ReportPreset.yesterday, now: now),
    ).report;
    if (report.profitIsRough || report.netProfit < 1) return null;
    return 'Yesterday you kept '
        '${reportMoney(Money.symbolOf(context), report.netProfit)}.';
  }

  static String _waits(int many) {
    const words = [
      'No', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', //
      'Seven', 'Eight', 'Nine', 'Ten',
    ];
    return switch (many) {
      0 => 'Nothing is waiting. Have a good day.',
      1 => 'One thing waits.',
      _ => '${many < words.length ? words[many] : many} things wait.',
    };
  }

  Widget _card(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    if (_aside == null || !billing.hasLoaded) return const SizedBox.shrink();
    final now = ShopClock.now();
    final day = DaySales.of(watchShopBills(context), now: now);
    // In the evening "Close the day" has the word.
    if (day.bills > 0 &&
        isEvening(now, closingFrom(billing.invoices, now: now))) {
      return const SizedBox.shrink();
    }
    final tasks = _tasks(context, FeatureVisibility.watch(context));
    if (tasks.isEmpty && (day.bills > 0 || !day.everSold)) {
      return const SizedBox.shrink();
    }
    final shown = _all ? tasks : tasks.take(_few).toList();
    final yesterday = day.bills == 0 && day.yesterday > 0
        ? _yesterday(context, now)
        : null;
    return Padding(
      padding: EdgeInsets.only(top: widget.topGap, bottom: widget.bottomGap),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              header: true,
              child: Text(
                'For today',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (tasks.isEmpty || yesterday != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 6, 8),
                child: Text(
                  [?yesterday, _waits(tasks.length)].join(' '),
                  key: const Key('good-morning'),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ),
            _Growing(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, task) in shown.indexed) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 52,
                        color: AppTheme.dividerC(context),
                      ),
                    _TaskRow(
                      task,
                      key: ValueKey(task.id),
                      onDo: () => _do(task),
                      onNotToday: () => _setAside(task, 'Not today.'),
                    ),
                  ],
                ],
              ),
            ),
            if (tasks.length > shown.length)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: AppTheme.flushText,
                  onPressed: () => setState(() => _all = true),
                  child: Text('${tasks.length - shown.length} more'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Makes room for a line, and closes up behind one that goes.
class _Growing extends StatelessWidget {
  const _Growing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 220),
          alignment: Alignment.topCenter,
          curve: Curves.easeOutCubic,
          child: child,
        );
}

class _TaskRow extends StatelessWidget {
  const _TaskRow(
    this.task, {
    super.key,
    required this.onDo,
    required this.onNotToday,
  });

  final DayTask task;
  final VoidCallback onDo;
  final VoidCallback onNotToday;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (task.about) {
      DayAbout.money => (Icons.currency_rupee_rounded, AppTheme.leaf),
      DayAbout.goods => (Icons.inventory_2_rounded, AppTheme.marigoldDeep),
      DayAbout.drawer => (Icons.savings_rounded, AppTheme.rani),
      DayAbout.notes => (Icons.payments_rounded, AppTheme.indigoColor),
    };
    // Each line is heard with its own buttons.
    return Semantics(
      container: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ToyBlock(icon: icon, color: color, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    task.text,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w400,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Wrap(
                    spacing: 14,
                    children: [
                      TextButton(
                        style: _style(null),
                        onPressed: onDo,
                        child: Text(task.button),
                      ),
                      if (task.deed != DayDeed.done)
                        TextButton(
                          style: _style(AppTheme.textSec(context)),
                          onPressed: onNotToday,
                          child: const Text('Not today'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static ButtonStyle _style(Color? color) => TextButton.styleFrom(
    foregroundColor: color,
    padding: const EdgeInsets.symmetric(horizontal: 2),
    minimumSize: const Size(44, 44),
  );
}
