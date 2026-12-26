import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/delivery.dart';
import '../../../models/purchase_order_model.dart';
import '../../../models/return_model.dart';
import '../../../models/vendor_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/goods_in_provider.dart';
import '../../../providers/return_provider.dart';
import '../../../services/supplier_goods.dart';
import '../../../utils/back_rights.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/give_back.dart';
import '../../../utils/give_back_ui.dart';
import '../../../utils/goods_count.dart';
import '../../../utils/shop_plan.dart';
import '../../../utils/supplier_list_ui.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/glass_panel.dart';
import '../../buying/order_words.dart';

/// What is open between the shop and a supplier: what they are asked for next,
/// what is on the way, and what goes back with their van.
class OpenWithSupplier extends StatelessWidget {
  const OpenWithSupplier({super.key, required this.vendor});

  final VendorModel vendor;

  /// Whoever may look at the lists.
  static bool seesLists(BuildContext context) =>
      context.watch<AuthProvider>().currentUser?.hasPermission(
        AppPermissions.viewPurchaseOrders,
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    void open(String route, Object argument) =>
        Navigator.of(context).pushNamed(route, arguments: argument);
    final rights = BuyRights.of(context);
    final back = BackRights.of(context);
    final symbol = Money.symbolOf(context);
    final lists = shopBuyLists(context);
    final list = lists.of(vendor.id);
    final returns = context.watch<ReturnProvider?>();
    final pile = returns?.pileOf(vendor.id) ?? const <ReturnItem>[];
    final owed = returns?.notSettled(supplierId: vendor.id) ?? const [];
    final sees = seesLists(context);
    final buys = pageIsOpen(context, AppRoutes.buySlip);
    final givesBack = pageIsOpen(context, AppRoutes.returns);
    final many = list?.lines.length ?? 0;

    final rows = [
      if (sees && buys && (many > 0 || rights.write))
        AppListRow(
          icon: Icons.shopping_cart_rounded,
          title: many == 0
              ? 'Nothing to ask them for now'
              : '${thingsOf(many)} to ask them for',
          subtitle: many == 0
              ? 'Tap to put something on their list'
              : [
                  if (rights.seesCosts && list!.about > 0)
                    'About ${Money.short(symbol, list.about)}'
                  else
                    'Look it over and send it',
                ].join(),
          onTap: () => open(AppRoutes.buySlip, vendor.id),
        ),
      if (sees)
        for (final order in lists.onTheWay)
          if (order.vendorId == vendor.id)
            AppListRow(
              icon: Icons.local_shipping_rounded,
              accent: AppDates.isOver(order.expectedDate)
                  ? AppTheme.dangerColor
                  : AppTheme.successColor,
              title: '${thingsOf(leftToCome(order))} on the way',
              subtitle: sentenceOf('${whenOf(order)}, ${dueIn(order)}'),
              onTap: () => open(AppRoutes.purchaseOrderDetail, order.id),
            ),
      // What lies there can go back, also while nothing new is laid there.
      if (pile.isNotEmpty)
        AppListRow(
          icon: Icons.assignment_return_rounded,
          accent: AppTheme.warningColor,
          title: '${pileThings(pile)} to give back',
          subtitle: [
            if (back.seesCosts)
              if (worthAt(context, vendor.id).sum(pile) case final worth
                  when worth > 0)
                'About ${Money.short(symbol, worth)}, with their next van'
              else
                'With their next van'
            else
              'With their next van',
          ].join(),
          onTap: () => openPile(context, vendor.id),
        ),
      for (final visit in owed)
        AppListRow(
          icon: Icons.hourglass_bottom_rounded,
          accent: AppTheme.warningColor,
          title:
              'They took ${visit.items.length == 1 ? visit.items.single.productName : '${visit.items.length} things'} back',
          subtitle:
              'On ${AppDates.of('d MMM').format(visit.takenAt ?? visit.updatedAt)}. '
              'They still owe you for it',
          onTap: () => openPile(context, vendor.id),
        ),
      if (pile.isEmpty && owed.isEmpty && back.lay && givesBack)
        AppListRow(
          icon: Icons.assignment_return_rounded,
          title: 'Nothing to give back',
          subtitle: 'Broken, old or wrong goods wait here for their van',
          onTap: () => openPile(context, vendor.id),
        ),
    ];
    return rows.isEmpty ? const SizedBox.shrink() : RowPanel(children: rows);
  }
}

/// What came before, and which lists were called off: the newest first.
class EarlierWithSupplier extends StatefulWidget {
  const EarlierWithSupplier({super.key, required this.vendor, this.first = 4});

  final VendorModel vendor;

  /// So many are shown until somebody asks for more.
  final int first;

  @override
  State<EarlierWithSupplier> createState() => _EarlierWithSupplierState();
}

class _EarlierWithSupplierState extends State<EarlierWithSupplier> {
  List<Delivery> _came = const [];
  int? _seen;
  bool _all = false;

  /// Also when goods came while the page was open.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final goods = context.watch<GoodsInProvider?>();
    if (goods == null || goods.changes == _seen) return;
    _seen = goods.changes;
    unawaited(_load(goods));
  }

  Future<void> _load(GoodsInProvider goods) async {
    try {
      final came = await goods.service.book.latest(
        vendorId: widget.vendor.id,
        limit: 20,
      );
      if (mounted) setState(() => _came = came);
    } catch (_) {
      // Without internet the lists stand here, and the vans without a list come
      // the next time.
    }
  }

  @override
  Widget build(BuildContext context) {
    final sees = OpenWithSupplier.seesLists(context);
    final mine = [
      if (sees)
        for (final order in shopBuyLists(context).earlier)
          if (order.vendorId == widget.vendor.id) order,
    ];
    final all = earlierVans(mine, _came);
    if (all.isEmpty) return const SizedBox.shrink();
    final shown = _all || all.length <= widget.first + 1
        ? all
        : all.take(widget.first).toList();
    final sum = piecesOn(mine);
    return GlassSectionCard(
      title: 'What came before',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (sum.asked > 0)
            Text(
              sum.came == sum.asked
                  ? 'All ${count(sum.asked)} pieces you asked for on lists came.'
                  : 'You asked for ${count(sum.asked)} pieces on lists, '
                        '${count(sum.came)} came.',
              style: TextStyle(
                fontSize: 14,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          const SizedBox(height: 4),
          for (final (i, van) in shown.indexed) ...[
            if (i > 0) const Divider(height: 1),
            _Van(van: van),
          ],
          if (shown.length < all.length)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                style: AppTheme.flushText,
                onPressed: () => setState(() => _all = true),
                child: Text('Show all ${all.length}'),
              ),
            ),
        ],
      ),
    );
  }

  static String count(int pieces) =>
      Money.number(pieces, symbol: '₹', decimals: 0);
}

class _Van extends StatelessWidget {
  const _Van({required this.van});

  final EarlierVan van;

  @override
  Widget build(BuildContext context) {
    final order = van.order;
    final delivery = van.delivery;
    final seesCosts = BuyRights.of(context).seesCosts;
    final symbol = Money.symbolOf(context);
    final pieces = order == null ? null : piecesOn([order]);
    final amount = !seesCosts
        ? 0.0
        : order == null
        ? delivery!.bill?.total ?? 0
        : order.status != POStatus.received
        ? 0.0
        : context
                  .watch<BillingProvider>()
                  .getInvoiceById(order.invoiceId)
                  ?.grandTotal ??
              worthOf(order);
    final words = order != null
        ? order.status == POStatus.cancelled
              ? thingsOf(order.items.length)
              : pieces!.came == pieces.asked
              ? '${thingsOf(order.items.length)}, all of it'
              : '${_EarlierWithSupplierState.count(pieces.came)} of '
                    '${_EarlierWithSupplierState.count(pieces.asked)} pieces'
        : [
            thingsOf(delivery!.things),
            if (delivery.broken > 0) '${delivery.broken} broken',
            if (delivery.missing > 0) '${delivery.missing} missing',
          ].join(', ');
    return Material(
      // The ripple is drawn on it. Without one it is hidden behind the panel.
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        onTap: order == null && !pageIsOpen(context, AppRoutes.goodsCame)
            ? null
            : () => Navigator.of(context).pushNamed(
                order != null
                    ? AppRoutes.purchaseOrderDetail
                    : AppRoutes.goodsCame,
                arguments: order?.id ?? delivery!.id,
              ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sentenceOf(
                        order != null
                            ? whenOf(order)
                            : 'came ${dayWords(delivery!.at)}',
                      ),
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    Text(
                      words,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ],
                ),
              ),
              if (amount > 0) ...[
                const SizedBox(width: 10),
                Text(
                  Money.short(symbol, amount),
                  style: AppTheme.display(15, color: AppTheme.textPri(context)),
                ),
              ],
              Icon(
                Icons.chevron_right_rounded,
                size: 24,
                color: AppTheme.iconMute(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
