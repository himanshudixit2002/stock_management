import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/favorites_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../services/stock_plan.dart';
import '../../utils/category_tree.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/back_rights.dart';
import '../../utils/old_packs.dart';
import '../../utils/racks.dart';
import '../../utils/shop_plan.dart';
import '../../utils/stock_levels.dart';
import '../../utils/stock_places.dart';
import '../../utils/supplier_list_ui.dart';
import '../../widgets/finished_button.dart';
import '../../widgets/barcode_view.dart';
import '../../widgets/floating_nav_padding.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/product_tax_rate_field.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/shimmer_loading.dart';
import '../pos/widgets/pos_ui.dart';
import '../returns/widgets/lay_aside_sheet.dart' deferred as lay_aside;
import '../shelves/rack_sheet.dart';
import 'product_actions.dart';
import 'widgets/old_packs_answer.dart';
import 'widgets/price_sheet.dart';
import 'widgets/quick_stock_sheet.dart';
import '../buying/put_on_list.dart';

/// Everything about one product: what there is, what it earns, how it sells.
///
/// The same on a page of its own and in the panel beside the laptop table.
class ProductPageView extends StatefulWidget {
  const ProductPageView({super.key, required this.product, this.onClose});

  final ProductModel product;

  /// Given when shown beside the list: puts the title and a cross on top.
  final VoidCallback? onClose;

  @override
  State<ProductPageView> createState() => _ProductPageViewState();
}

class _ProductPageViewState extends State<ProductPageView> {
  // Held here, not made in build: every change of any product rebuilds this,
  // and each rebuild used to ask the database for the whole history again.
  late Stream<List<StockTransactionModel>> _history = _load();
  int _shown = _historyStep;

  static const _historyStep = 6;

  ProductModel get _p => widget.product;

  Stream<List<StockTransactionModel>> _load() =>
      context.read<StockProvider>().getProductTransactions(widget.product.id);

  @override
  void didUpdateWidget(ProductPageView old) {
    super.didUpdateWidget(old);
    if (old.product.id != widget.product.id) {
      _history = _load();
      _shown = _historyStep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rights = ProductRights.watch(context);
    final settings = context.watch<SettingsProvider>();
    // From the whole shop, as on "To buy". The history below is only its own
    // and does not say since when the shop writes things down.
    final plan = productPlan(context, _p);
    final shop = context.watch<StockProvider>();
    final shopLoading = shop.isLoading && shop.allTransactions.isEmpty;
    return StreamBuilder<List<StockTransactionModel>>(
      stream: _history,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState == ConnectionState.waiting;
        final history = snapshot.data ?? const <StockTransactionModel>[];
        final stock = _StockCard(
          product: _p,
          plan: plan,
          inPanel: widget.onClose != null,
        );
        final price = settings.pricingEnabled
            ? _PriceCard(
                product: _p,
                canEdit: rights.edit,
                seesCosts: rights.costs,
                oldPacks: loading ? null : OldPacks.of(_p, history),
              )
            : null;
        final selling =
            loading || shopLoading || snapshot.hasError || history.isEmpty
            ? null
            : _PaceCard(product: _p, plan: plan, history: history);
        final places = _p.locationQuantities.isEmpty
            ? null
            : _PlacesCard(product: _p);
        final details = _DetailsCard(product: _p);
        final barcode = _p.barcode.isNotEmpty && settings.barcodeEnabled
            ? _BarcodeCard(product: _p, canPrint: rights.labels)
            : null;
        final past = _HistoryCard(
          product: _p,
          history: history,
          loading: loading,
          failed: snapshot.hasError,
          shown: _shown,
          onMore: () => setState(() => _shown += 20),
        );
        return Column(
          children: [
            if (widget.onClose != null) _panelBar(context, rights),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final wide = box.maxWidth >= 860;
                  final pad = widget.onClose != null
                      ? 14.0
                      : box.maxWidth >= 600
                      ? 24.0
                      : 16.0;
                  return SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      10,
                      pad,
                      // Beside the list, Nova's button floats over the end.
                      widget.onClose != null
                          ? floatingNavContentInset(context) + 24
                          : 32,
                    ),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: wide ? 1200 : 640,
                        ),
                        child: wide
                            ? Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    flex: 6,
                                    child: _stack([
                                      stock,
                                      price,
                                      selling,
                                      past,
                                    ]),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    flex: 5,
                                    child: _stack([places, details, barcode]),
                                  ),
                                ],
                              )
                            : _stack([
                                stock,
                                price,
                                selling,
                                places,
                                details,
                                barcode,
                                past,
                              ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _stack(List<Widget?> cards) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 12,
    children: [for (final card in cards) ?card],
  );

  Widget _panelBar(BuildContext context, ProductRights rights) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 4, 0),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Close',
          onPressed: widget.onClose,
          icon: const Icon(Icons.close_rounded),
        ),
        const Spacer(),
        ...productPageButtons(context, _p, rights),
      ],
    ),
  );
}

/// Heart, edit and the menu, for the top of the page.
List<Widget> productPageButtons(
  BuildContext context,
  ProductModel product,
  ProductRights rights, {
  VoidCallback? onDeleted,
}) {
  final favourite = context.watch<FavoritesProvider>().isFavorite(product.id);
  return [
    IconButton(
      tooltip: favourite ? 'Remove from favourites' : 'Add to favourites',
      onPressed: () {
        HapticFeedback.selectionClick();
        context.read<FavoritesProvider>().toggle(product.id);
      },
      icon: Icon(
        favourite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: favourite ? AppTheme.danger(context) : null,
      ),
    ),
    if (rights.edit)
      IconButton(
        tooltip: 'Edit',
        onPressed: () =>
            context.pushAppRoute(AppRoutes.editProduct, extra: product),
        icon: const Icon(Icons.edit_rounded),
      ),
    PopupMenuButton<ProductAction>(
      tooltip: 'More',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (action) =>
          doProductAction(context, product, action, onDeleted: onDeleted),
      itemBuilder: (context) => productMenuItems(context, product, [
        for (final action in rights.menu())
          if (action != ProductAction.favourite &&
              action != ProductAction.edit &&
              action != ProductAction.stock)
            action,
      ]),
    ),
  ];
}

class _StockCard extends StatelessWidget {
  const _StockCard({
    required this.product,
    required this.plan,
    required this.inPanel,
  });

  final ProductModel product;
  final ProductPlan plan;
  final bool inPanel;

  /// In plain words where this stands, and what to buy.
  String get _sentence {
    final p = product;
    final demand = plan.demand;
    final limit = p.lowStockThreshold;
    final said = [
      if (p.isOutOfStock)
        p.quantity > 0
            ? 'All of it is kept aside. Nothing left to sell.'
            : 'Finished.'
      else if (p.sellableQuantity == 0)
        'None to sell until the rest arrives.',
      if (demand.buyNow) 'Time to buy ${demand.quantity} ${p.baseUnit}.',
      if (demand.buyNow && demand.buyAt == limit)
        'You like to keep more than ${p.formatQuantity(limit)}.',
      if (plan.onTheWay > 0) '${plan.onTheWay} ${p.baseUnit} on the way.',
    ];
    if (said.isNotEmpty) return said.join(' ');
    if (!p.isLowStock) return 'Enough in the shop.';
    if (plan.sells) {
      return 'Few left, but they last ${plan.lasts.toLowerCase()}.';
    }
    return plan.tooEarly ? 'Few left.' : 'Few left, but nobody buys it now.';
  }

  @override
  Widget build(BuildContext context) {
    final p = product;
    // Plenty is on the way, but a customer who asks now gets none.
    final level = p.isInStock && p.sellableQuantity == 0
        ? StockLevel.low
        : p.stockLevel;
    final color = level.color(context);
    final elsewhere = [
      if (p.onTheRoad > 0) '${p.formatQuantity(p.onTheRoad)} on the way',
      if (p.heldQuantity > 0) '${p.formatQuantity(p.heldQuantity)} kept aside',
    ];
    final about = [
      p.categoryWords,
      p.company,
      p.size,
    ].where((s) => s.trim().isNotEmpty).join(' · ');
    final user = context.watch<AuthProvider>().currentUser;
    final modes = QuickStockMode.allowed(user);
    final avatar = ProductAvatar.of(p, size: 56);
    return GlassSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              inPanel
                  ? avatar
                  : Hero(tag: 'product-look-${p.id}', child: avatar),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        p.name,
                        style: TextStyle(
                          fontSize: 19,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    if (about.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          about,
                          style: TextStyle(
                            fontSize: 13.5,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  p.formatQuantity(p.sellableQuantity),
                  style: TextStyle(
                    fontFamily: AppTheme.displayFamily,
                    fontSize: 32,
                    height: 1.1,
                    fontWeight: FontWeight.w700,
                    fontFeatures: AppTheme.tabular,
                    color: color,
                  ),
                ),
              ),
              if (elsewhere.isNotEmpty)
                Flexible(
                  child: Text(
                    elsewhere.join('\n'),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          StockMeter.of(p, height: 10),
          const SizedBox(height: 8),
          Text(
            _sentence,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
          if (BuyRights.of(context).write &&
              (plan.demand.buyNow || !p.isInStock || p.isLowStock))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  minimumSize: const Size(0, 44),
                ),
                onPressed: () => putOnList(context, [p]),
                icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                label: const Text('Put on the list to buy'),
              ),
            ),
          FinishedButton(product: p),
          _actions(context, modes),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context, List<QuickStockMode> modes) {
    final user = context.read<AuthProvider>().currentUser;
    bool can(String key) => user?.hasPermission(key) ?? false;
    final more = [
      if (can(AppPermissions.adjustStock))
        (
          Icons.fact_check_rounded,
          'Count and correct',
          () => showQuickStock(context, product, mode: QuickStockMode.counted),
        ),
      if (can(AppPermissions.transfer))
        (
          Icons.outbox_rounded,
          'Send to another place',
          _go(context, AppRoutes.stockTransfer),
        ),
      if (can(AppPermissions.damage))
        (
          Icons.broken_image_rounded,
          'Damaged or lost',
          _go(context, AppRoutes.damageReport),
        ),
      if (BackRights.of(context).lay &&
          product.sellableQuantity > 0 &&
          context.watch<SettingsProvider>().vendorsEnabled)
        (
          Icons.assignment_return_rounded,
          'Goes back to the supplier',
          () async {
            await lay_aside.loadLibrary();
            if (context.mounted) {
              await lay_aside.showLayAside(context, product: product);
            }
          },
        ),
      if (can(AppPermissions.holdStock))
        (
          Icons.loyalty_rounded,
          'Keep for someone',
          _go(context, AppRoutes.stockHold),
        ),
      if (can(AppPermissions.viewStockHolds) && product.heldQuantity > 0)
        (
          Icons.sell_rounded,
          'See for whom some is kept',
          _go(context, AppRoutes.stockHolds),
        ),
    ];
    final came = modes.contains(QuickStockMode.came);
    final went = modes.contains(QuickStockMode.went);
    if (!came && !went && more.isEmpty) return const SizedBox.shrink();
    const text = TextStyle(
      fontFamily: AppTheme.fontFamily,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        spacing: 8,
        children: [
          if (came)
            Expanded(
              child: FilledButton.icon(
                key: const Key('page-stock-in'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: text,
                ),
                onPressed: () =>
                    showQuickStock(context, product, mode: QuickStockMode.came),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Add stock', maxLines: 1),
                ),
              ),
            ),
          if (went)
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('page-stock-out'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: text,
                ),
                onPressed: () =>
                    showQuickStock(context, product, mode: QuickStockMode.went),
                icon: const Icon(Icons.remove_rounded, size: 20),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Take out', maxLines: 1),
                ),
              ),
            ),
          if (more.isNotEmpty)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More stock work',
              onSelected: (run) => run(),
              itemBuilder: (context) => [
                for (final (icon, label, run) in more)
                  PopupMenuItem(
                    value: run,
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: AppTheme.textSec(context)),
                        const SizedBox(width: 12),
                        Flexible(child: Text(label)),
                      ],
                    ),
                  ),
              ],
              child: Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  border: Border.all(color: AppTheme.dividerStrongC(context)),
                ),
                child: Icon(
                  Icons.more_horiz_rounded,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  VoidCallback _go(BuildContext context, String route) =>
      () => context.pushAppRoute(route, extra: product);
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.product,
    required this.canEdit,
    required this.seesCosts,
    this.oldPacks,
  });

  final ProductModel product;
  final bool canEdit;
  final bool seesCosts;

  /// The new packs cost more, and the old ones are sold first.
  final OldPacks? oldPacks;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final symbol = Money.symbolOf(context);
    String money(double v) => v > 0 ? Money.short(symbol, v) : 'Not set';
    final earns = p.hasPrice && p.hasCost;
    final figures = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: _Figure('You sell at', money(p.sellingPrice))),
        if (!seesCosts && p.mrp > 0)
          Expanded(child: _Figure('MRP', money(p.mrp))),
        if (seesCosts)
          Expanded(child: _Figure('You buy at', money(p.costPrice))),
        if (seesCosts)
          Expanded(
            child: _Figure(
              'You earn',
              earns ? Money.short(symbol, p.profit) : '–',
              color: !earns
                  ? null
                  : p.profit < 0
                  ? AppTheme.danger(context)
                  : AppTheme.success(context),
            ),
          ),
      ],
    );
    final wrong = p.sellsAboveMrp || (seesCosts && p.sellsBelowCost);
    return GlassSectionCard(
      title: 'Price',
      icon: Icons.sell_rounded,
      trailing: canEdit
          ? TextButton(
              onPressed: () => showPriceSheet(context, p),
              child: Text(p.hasPrice ? 'Change' : 'Set a price'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          figures,
          if (wrong) ...[
            const SizedBox(height: 12),
            EarningsLine(
              price: p.sellingPrice,
              cost: seesCosts ? p.costPrice : 0,
              mrp: p.mrp,
              unit: p.baseUnit,
            ),
          ],
          if (oldPacks case final packs?) ...[
            const SizedBox(height: 12),
            _NextPrice(packs, canStart: canEdit),
          ],
          if (seesCosts && (p.mrp > 0 || (p.quantity > 0 && p.hasPrice))) ...[
            const SizedBox(height: 12),
            Text(
              [
                if (p.mrp > 0) 'MRP ${Money.short(symbol, p.mrp)}',
                if (p.quantity > 0 && p.hasPrice)
                  'All of it would sell for '
                      '${Money.short(symbol, p.totalStockValue)}',
              ].join(' · '),
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textTer(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// "₹12 after the old packs. About 7 are left."
class _NextPrice extends StatefulWidget {
  const _NextPrice(this.packs, {required this.canStart});

  final OldPacks packs;
  final bool canStart;

  @override
  State<_NextPrice> createState() => _NextPriceState();
}

class _NextPriceState extends State<_NextPrice> {
  bool _busy = false;

  Future<void> _start() async {
    setState(() => _busy = true);
    final done = await startNextPrice(context, widget.packs.product);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!done) {
      showErrorSnackBar(
        context,
        context.read<ProductProvider>().errorMessage ??
            'Could not save. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final packs = widget.packs;
    final p = packs.product;
    final symbol = Money.symbolOf(context);
    final next = Money.short(symbol, packs.next.selling);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(
        color: AppTheme.primaryTint(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              packs.finished
                  ? '$next is next. The old packs should be finished.'
                  : '$next after the old packs. About '
                        '${p.formatQuantity(packs.left)} with '
                        '${Money.short(symbol, p.mrp)} are left.',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          if (widget.canStart)
            TextButton(
              key: const Key('next-price-now'),
              onPressed: _busy ? null : _start,
              child: Text('$next now'),
            ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 12.5, color: AppTheme.textTer(context)),
      ),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          value,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            fontFeatures: AppTheme.tabular,
            color: color ?? AppTheme.textPri(context),
          ),
        ),
      ),
    ],
  );
}

class _PaceCard extends StatelessWidget {
  const _PaceCard({
    required this.product,
    required this.plan,
    required this.history,
  });

  final ProductModel product;
  final ProductPlan plan;

  /// Its own, newest first.
  final List<StockTransactionModel> history;

  /// "23 days, until 17 Jan", or null when there is nothing left to finish.
  String? get _lasts {
    final days = plan.daysLeft;
    if (!plan.sells || days == null || product.isOutOfStock) return null;
    if (days == 0) return 'Finishes today';
    final until = days > 60 ? null : plan.finishesOn;
    return until == null
        ? plan.lasts
        : '${plan.lasts}, until ${AppDates.of('d MMM').format(until)}';
  }

  @override
  Widget build(BuildContext context) {
    final soon = (plan.daysLeft ?? 99) <= 7;
    final levels = stockLevels(product, history, now: DateTime.now());
    final lastIn = history
        .where((t) => t.type == TransactionType.stockIn && !t.isUndo)
        .firstOrNull
        ?.date;
    return GlassSectionCard(
      title: 'How it goes',
      icon: Icons.trending_up_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _Said(
                  'How fast',
                  plan.tooEarly ? 'Too early to say' : plan.speed,
                  AppTheme.textPri(context),
                ),
              ),
              if (_lasts case final lasts?)
                Expanded(
                  child: _Said(
                    'Will last',
                    lasts,
                    soon
                        ? AppTheme.warning(context)
                        : AppTheme.textPri(context),
                  ),
                ),
            ],
          ),
          // Two bars are not a picture of anything.
          if (levels.length >= 5) ...[
            const SizedBox(height: 14),
            Semantics(
              label: 'Stock over the last ${levels.length} days',
              image: true,
              child: SizedBox(
                height: 56,
                child: CustomPaint(
                  painter: _LevelsPainter(
                    levels: levels,
                    limit: product.lowStockThreshold,
                    good: AppTheme.primary(context),
                    low: AppTheme.warning(context),
                    empty: AppTheme.danger(context),
                    line: AppTheme.dividerStrongC(context),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final text in ['${levels.length} days ago', 'Today'])
                  Flexible(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (lastIn != null) ...[
            const SizedBox(height: 8),
            Text(
              'Last came in on ${AppDates.day.format(lastIn)}',
              style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
            ),
          ],
        ],
      ),
    );
  }
}

class _Said extends StatelessWidget {
  const _Said(this.label, this.text, this.color);

  final String label;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 12.5, color: AppTheme.textTer(context)),
      ),
      const SizedBox(height: 2),
      Text(
        text,
        style: TextStyle(
          fontSize: 15,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    ],
  );
}

/// One bar a day, with a line at the low stock limit.
class _LevelsPainter extends CustomPainter {
  const _LevelsPainter({
    required this.levels,
    required this.limit,
    required this.good,
    required this.low,
    required this.empty,
    required this.line,
  });

  final List<int> levels;
  final int limit;
  final Color good;
  final Color low;
  final Color empty;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final top = math.max(levels.reduce(math.max), math.max(limit, 1)) * 1.05;
    final step = size.width / levels.length;
    final width = step * 0.68;
    for (final (i, level) in levels.indexed) {
      final height = level <= 0 ? 2.0 : math.max(3, size.height * level / top);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * step + (step - width) / 2,
            size.height - height,
            width,
            height.toDouble(),
          ),
          const Radius.circular(2),
        ),
        Paint()
          ..color = level <= 0
              ? empty
              : level <= limit
              ? low
              : good,
      );
    }
    if (limit <= 0) return;
    final y = size.height - size.height * limit / top;
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(x + 3.5, y), paint);
    }
  }

  @override
  bool shouldRepaint(_LevelsPainter old) =>
      old.levels != levels || old.limit != limit || old.good != good;
}

class _PlacesCard extends StatelessWidget {
  const _PlacesCard({required this.product});

  final ProductModel product;

  /// The place, and the rack there. A tap says it, or says another one.
  Widget _place(BuildContext context, String place) {
    final rack = product.rackAt(place);
    final name = TextStyle(fontSize: 14.5, color: AppTheme.textPri(context));
    if (!isShelf(place) ||
        !mayPutOnRack(context.watch<AuthProvider>().currentUser)) {
      return Text(placeAndRack(placeWords(place), rack), style: name);
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(placeWords(place), style: name),
        TextButton(
          key: Key('rack-in-$place'),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 36),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () =>
              sayRackOfProduct(context, product: product, place: place),
          child: Text(rack.isEmpty ? 'Which rack?' : rackSaid(rack)),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = product;
    final places = p.locationQuantities.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final most = places.isEmpty ? 0 : places.first.value;
    return GlassSectionCard(
      title: 'Where it is kept',
      icon: Icons.location_on_rounded,
      child: Column(
        spacing: 12,
        children: [
          for (final MapEntry(key: place, value: count) in places)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: _place(context, place)),
                    if ((p.heldLocationQuantities[place] ?? 0) > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Text(
                          '${p.formatQuantity(p.heldLocationQuantities[place]!)}'
                          ' kept aside',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                      ),
                    Text(
                      p.formatQuantity(count),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: AppTheme.tabular,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: most <= 0 ? 0 : count / most,
                    minHeight: 5,
                    color: AppTheme.primary(context),
                    backgroundColor: AppTheme.well(context),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.product});

  final ProductModel product;

  @override
  Widget build(BuildContext context) {
    final p = product;
    final settings = context.watch<SettingsProvider>();
    final billing = context.watch<BillingSettingsProvider>().settings;
    final rows = [
      ('Category', p.categoryName.isEmpty ? 'No category' : p.categoryWords),
      if (p.company.isNotEmpty) ('Company', p.company),
      if (p.size.isNotEmpty) ('Size or type', p.size),
      for (final MapEntry(:key, :value) in p.variantAttributes.entries)
        (key, value),
      ('Low stock limit', p.formatQuantity(p.lowStockThreshold)),
      if (p.hasPackUnit)
        ('Pack', '1 ${p.packUnit} = ${p.unitsPerPack} ${p.baseUnit}'),
      if (settings.vendorsEnabled && p.preferredVendorName.isNotEmpty)
        ('Supplier', p.preferredVendorName),
      if (settings.vendorsEnabled &&
          p.lastVendorName.isNotEmpty &&
          p.lastVendorName != p.preferredVendorName)
        ('Last bought from', p.lastVendorName),
      if (billing.enableTax)
        (
          '${billing.taxLabel} rate',
          p.taxRate == null
              ? 'Usual, ${taxRateLabel(billing.defaultTaxRate)}'
              : taxRateLabel(p.taxRate!),
        ),
      if (p.hsnCode.isNotEmpty) ('HSN code', p.hsnCode),
    ];
    final quiet = TextStyle(
      fontSize: 12.5,
      height: 1.5,
      color: AppTheme.textTer(context),
    );
    return GlassSectionCard(
      title: 'Details',
      icon: Icons.list_alt_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 4,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.textTer(context),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: Text(
                      value,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (p.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              p.description,
              style: TextStyle(
                fontSize: 14,
                height: 1.45,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Added ${p.createdByName.isEmpty ? '' : 'by ${p.createdByName} '}'
            'on ${AppDates.day.format(p.createdAt)}',
            style: quiet,
          ),
          Text(
            'Changed ${p.updatedByName.isEmpty ? '' : 'by ${p.updatedByName} '}'
            'on ${AppDates.day.format(p.updatedAt)}',
            style: quiet,
          ),
        ],
      ),
    );
  }
}

class _BarcodeCard extends StatefulWidget {
  const _BarcodeCard({required this.product, required this.canPrint});

  final ProductModel product;
  final bool canPrint;

  @override
  State<_BarcodeCard> createState() => _BarcodeCardState();
}

class _BarcodeCardState extends State<_BarcodeCard> {
  final _picture = GlobalKey();
  bool _saving = false;

  /// The app's buttons are as wide as their box unless told otherwise.
  static final _small = OutlinedButton.styleFrom(
    minimumSize: const Size(0, 44),
    padding: const EdgeInsets.symmetric(horizontal: 14),
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final box =
          _picture.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      final image = await box?.toImage(pixelRatio: 4);
      final bytes = await image?.toByteData(format: ui.ImageByteFormat.png);
      image?.dispose();
      if (bytes == null) throw StateError('No picture');
      await file_helper.saveAndShareFile(
        'barcode_${widget.product.barcode}.png',
        bytes.buffer.asUint8List(),
      );
    } catch (_) {
      if (mounted) showErrorSnackBar(context, 'Could not save the barcode');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => GlassSectionCard(
    title: 'Barcode',
    icon: Icons.qr_code_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          child: RepaintBoundary(
            key: _picture,
            child: BarcodeView(code: widget.product.barcode),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              style: _small,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: widget.product.barcode));
                HapticFeedback.selectionClick();
                showInfoSnackBar(context, 'Barcode copied');
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copy'),
            ),
            OutlinedButton.icon(
              style: _small,
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text(_saving ? 'Saving...' : 'Save picture'),
            ),
            if (widget.canPrint)
              OutlinedButton.icon(
                style: _small,
                onPressed: () => context.pushAppRoute(
                  AppRoutes.labelPrint,
                  extra: widget.product,
                ),
                icon: const Icon(Icons.local_offer_rounded, size: 18),
                label: const Text('Print labels'),
              ),
          ],
        ),
      ],
    ),
  );
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.product,
    required this.history,
    required this.loading,
    required this.failed,
    required this.shown,
    required this.onMore,
  });

  final ProductModel product;
  final List<StockTransactionModel> history;
  final bool loading;
  final bool failed;
  final int shown;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => GlassSectionCard(
    title: 'Stock history',
    icon: Icons.history_rounded,
    child: loading
        ? const ShimmerLoading(itemCount: 3, layout: ShimmerLayout.listTile)
        : failed
        ? const PosNotice(
            'Could not load the history. Check your internet.',
            tone: PosTone.warning,
          )
        : history.isEmpty
        ? Text(
            'Nothing yet. Stock that comes in or goes out shows here.',
            style: TextStyle(height: 1.4, color: AppTheme.textTer(context)),
          )
        : Column(
            children: [
              for (final t in history.take(shown))
                _HistoryRow(product: product, change: t),
              if (history.length > shown)
                TextButton(
                  onPressed: onMore,
                  child: Text('Show more (${history.length - shown})'),
                ),
            ],
          ),
  );
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.product, required this.change});

  final ProductModel product;
  final StockTransactionModel change;

  /// With a sign only when stock really went up or down. A correction used to
  /// show a minus also when it added.
  static String amountOf(ProductModel product, StockTransactionModel t) {
    if (t.type == TransactionType.unitConversion) return t.conversionSummary;
    final effect = t.signedEffect;
    final converted = product.unitsConvertedAt;
    final count = converted != null && t.date.isBefore(converted)
        ? '${t.quantity}'
        : product.formatQuantity(t.quantity);
    return switch (effect) {
      null || 0 => count,
      > 0 => '+$count',
      _ => '−$count',
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = change;
    final (icon, color) = switch (t.type) {
      TransactionType.stockIn => (Icons.add_rounded, AppTheme.success(context)),
      TransactionType.stockOut => (
        Icons.remove_rounded,
        AppTheme.primary(context),
      ),
      TransactionType.damage => (
        Icons.broken_image_rounded,
        AppTheme.danger(context),
      ),
      TransactionType.transfer => (
        Icons.swap_horiz_rounded,
        AppTheme.indigo(context),
      ),
      TransactionType.adjustment => (
        Icons.fact_check_rounded,
        AppTheme.warning(context),
      ),
      TransactionType.hold => (Icons.pause_rounded, AppTheme.warning(context)),
      TransactionType.holdRelease => (
        Icons.play_arrow_rounded,
        AppTheme.success(context),
      ),
      TransactionType.unitConversion => (
        Icons.autorenew_rounded,
        AppTheme.violet(context),
      ),
    };
    final about = [
      AppDates.of('d MMM, h:mm a').format(t.date),
      if (t.userName.isNotEmpty) t.userName,
      if (t.place.isNotEmpty) t.place,
      if (t.vendorName.isNotEmpty) t.vendorName,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppTheme.tint(context, color),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 18, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t.reason.isEmpty
                      ? t.typeLabel
                      : '${t.typeLabel} · ${t.reason}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  about,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(
              amountOf(product, t),
              textAlign: TextAlign.right,
              maxLines: 2,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                fontFeatures: AppTheme.tabular,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
