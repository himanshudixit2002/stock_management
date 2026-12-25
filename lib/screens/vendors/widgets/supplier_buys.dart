import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/vendor_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_provider.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/purchase_order_provider.dart';
import '../../../providers/vendor_provider.dart';
import '../../../services/supplier_goods.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/product_look.dart';
import '../../../utils/product_search.dart';
import '../../../utils/supplier_list_ui.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/records.dart';
import '../../buying/order_words.dart';
import '../../inventory/widgets/panel_table.dart';
import 'choose_goods_sheet.dart';

/// "What we buy here": each thing with what it costs at this supplier now, what it
/// was before, and who gave it for less.
class BuysHere extends StatefulWidget {
  const BuysHere({super.key, required this.vendor});

  final VendorModel vendor;

  @override
  State<BuysHere> createState() => _BuysHereState();
}

class _BuysHereState extends State<BuysHere> {
  /// A list that can be seen at a glance needs no search.
  static const _short = 8;

  String _search = '';
  bool _all = false;

  /// Worked out once for the same shop, not on every key that is typed.
  Object? _from;
  List<BoughtHere> _goods = const [];

  List<BoughtHere> _boughtHere(BuildContext context) {
    final products = context.watch<ProductProvider>().analyticsProducts;
    final bills = context.watch<BillingProvider>().invoices;
    final orders = context.watch<PurchaseOrderProvider>().orders;
    final suppliers = context.watch<VendorProvider>().vendors;
    final settings = context.watch<BillingSettingsProvider>().settings;
    final now = DateTime.now();
    final from = (
      products,
      bills,
      orders,
      suppliers,
      settings.costIncludesTax,
      widget.vendor.id,
      DateTime(now.year, now.month, now.day),
    );
    if (from == _from) return _goods;
    _from = from;
    return _goods = boughtFrom(
      widget.vendor.id,
      products: products,
      paid: pricesPaid(
        widget.vendor.id,
        bills: bills,
        orders: orders,
        costsHaveGst: settings.costIncludesTax ?? false,
      ),
      suppliers: {for (final one in suppliers) one.id: one},
      now: now,
    );
  }

  @override
  Widget build(BuildContext context) {
    final all = _boughtHere(context);
    final sees = BuyRights.of(context).seesCosts;
    final mayChoose =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.editProducts,
        ) ??
        false;
    final wide = FormSides.fitsIn(context);
    final found = _search.trim().isEmpty
        ? all
        : () {
            final hits = {
              for (final hit in searchProductsRanked([
                for (final one in all) one.product,
              ], _search))
                hit.product.id,
            };
            return [
              for (final one in all)
                if (hits.contains(one.product.id)) one,
            ];
          }();
    final shown = _all || found.length <= _short + 1
        ? found
        : found.take(_short).toList();
    return GlassSectionCard(
      title: all.isEmpty
          ? 'What we buy here'
          : 'What we buy here (${all.length})',
      trailing: mayChoose
          ? TextButton(
              onPressed: () => showChooseGoods(context, widget.vendor),
              child: const Text('Choose'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (all.isEmpty)
            Text(
              mayChoose
                  ? 'Nothing came from them yet. Tap Choose to say what you buy '
                        'here, and it goes on their list when it runs low.'
                  : 'Nothing came from them yet.',
              style: _quiet(context),
            ),
          if (all.length > _short) ...[
            TextField(
              decoration: const InputDecoration(
                hintText: 'Search',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
              ),
              onChanged: (typed) => setState(() => _search = typed),
            ),
            const SizedBox(height: 8),
          ],
          if (all.isNotEmpty && found.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text('You do not buy this here.', style: _quiet(context)),
            ),
          if (wide && found.isNotEmpty)
            _table(context, found, sees: sees)
          else ...[
            for (final (i, one) in shown.indexed) ...[
              if (i > 0) const Divider(height: 1),
              _Bought(one: one, seesCosts: sees),
            ],
            if (shown.length < found.length)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  style: AppTheme.flushText,
                  onPressed: () => setState(() => _all = true),
                  child: Text('Show all ${found.length}'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static TextStyle _quiet(BuildContext context) =>
      TextStyle(fontSize: 14, height: 1.4, color: AppTheme.textSec(context));

  Widget _table(
    BuildContext context,
    List<BoughtHere> goods, {
    required bool sees,
  }) {
    final symbol = Money.symbolOf(context);
    return PanelTable<BoughtHere>(
      records: goods,
      idOf: (one) => one.product.id,
      onOpen: (one) => openFromPage(
        context,
        AppRoutes.productDetail,
        arguments: one.product,
        id: one.product.id,
      ),
      columns: [
        RecordColumn(
          'Product',
          by: (one) => one.product.name.toLowerCase(),
          cell: (_, one) => NameCell(
            one.product.name,
            picture: ProductAvatar.of(one.product, size: 34),
            line: switch (one.cheaper) {
              final other? when sees =>
                '${other.supplier.name} gave it for '
                    '${Money.short(symbol, other.price)}',
              _ => '',
            },
          ),
        ),
        RecordColumn(
          'Left',
          width: 92,
          end: true,
          by: (one) => one.product.quantity,
          cell: (context, one) => FigureCell(
            one.product.quantity <= 0
                ? 'Finished'
                : one.product.formatQuantity(one.product.quantity),
            color: one.product.stockLevel == StockLevel.good
                ? null
                : one.product.stockLevel.color(context),
          ),
        ),
        if (sees) ...[
          RecordColumn(
            'Costs',
            width: 84,
            end: true,
            by: (one) => one.price ?? 0,
            cell: (_, one) => FigureCell(
              one.price == null ? null : Money.short(symbol, one.price!),
            ),
          ),
          RecordColumn(
            'Before',
            width: 92,
            end: true,
            by: (one) => one.moved,
            cell: (context, one) => FigureCell(
              one.before == null
                  ? null
                  : '${one.moved > 0 ? '↑' : '↓'} '
                        '${Money.short(symbol, one.before!)}',
              strong: false,
              color: one.moved > 0
                  ? AppTheme.warning(context)
                  : AppTheme.success(context),
            ),
          ),
        ],
        RecordColumn(
          'Came',
          width: 76,
          from: 560,
          by: (one) => one.day,
          cell: (_, one) => TextCell(
            one.day == null ? '' : AppDates.of('d MMM').format(one.day!),
          ),
        ),
      ],
    );
  }
}

/// One thing on a phone: its toy, its name, and what it costs here.
class _Bought extends StatelessWidget {
  const _Bought({required this.one, required this.seesCosts});

  final BoughtHere one;
  final bool seesCosts;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    final product = one.product;
    final day = one.day;
    final before = one.before;
    final level = product.stockLevel;
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        onTap: () => Navigator.of(
          context,
        ).pushNamed(AppRoutes.productDetail, arguments: product),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              ProductAvatar(look: ProductLook.of(product), size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    if (seesCosts && one.price != null)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text:
                                  '${Money.short(symbol, one.price!)}'
                                  '${day == null ? '' : ' ${dayWords(day)}'}',
                            ),
                            if (before != null)
                              TextSpan(
                                text: ', before ${Money.short(symbol, before)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: one.moved > 0
                                      ? AppTheme.warning(context)
                                      : AppTheme.success(context),
                                ),
                              ),
                          ],
                        ),
                        style: quiet,
                      )
                    else
                      Text(
                        day == null
                            ? 'Has not come yet'
                            : 'Came ${dayWords(day)}',
                        style: quiet,
                      ),
                    if (seesCosts)
                      if (one.cheaper case final other?)
                        Text(
                          '${other.supplier.name} gave it for '
                          '${Money.short(symbol, other.price)}',
                          style: quiet.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.success(context),
                          ),
                        ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                product.quantity <= 0
                    ? 'Finished'
                    : '${product.formatQuantity(product.quantity)} left',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: level == StockLevel.good
                      ? FontWeight.w500
                      : FontWeight.w700,
                  color: level == StockLevel.good
                      ? AppTheme.textSec(context)
                      : level.color(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
