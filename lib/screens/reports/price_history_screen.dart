import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/price_history_model.dart';
import '../../models/product_model.dart';
import '../../providers/price_history_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/product_look.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import 'widgets/report_kit.dart';

/// Which prices changed, newest first, for everything or for one item.
///
/// It used to open empty and wait for a product to be chosen, so nobody saw that
/// a supplier had quietly put up a price.
class PriceHistoryScreen extends StatefulWidget {
  const PriceHistoryScreen({super.key});

  @override
  State<PriceHistoryScreen> createState() => _PriceHistoryScreenState();
}

class _PriceHistoryScreenState extends State<PriceHistoryScreen> {
  ProductModel? _product;
  int _shown = 40;

  /// Only what the shop buys at, or only what it sells at. On a computer.
  bool? _buying;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await showProductPicker(
      context: context,
      products: context.read<ProductProvider>().analyticsProducts,
      selectedProductId: _product?.id,
    );
    if (picked != null && mounted) setState(() => _product = picked);
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewReports,
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final provider = context.watch<PriceHistoryProvider>();
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    final symbol = Money.symbolOf(context);
    final product = _product;
    final rows = [
      for (final h in provider.history)
        if (product == null || h.productId == product.id) h,
    ];
    if (ReportPage.onDesk(context) &&
        !provider.isLoading &&
        provider.history.isNotEmpty) {
      return _desk(context, provider, products, symbol);
    }
    final groups = <String, List<PriceHistoryModel>>{};
    for (final h in rows.take(_shown)) {
      (groups[AppDates.of('EEEE, d MMM yyyy').format(h.timestamp)] ??= []).add(
        h,
      );
    }
    return ReportPage(
      title: 'Price changes',
      showDays: false,
      maxWidth: 760,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const Key('price-pick'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  alignment: Alignment.centerLeft,
                ),
                onPressed: _pick,
                icon: const Icon(Icons.search_rounded, size: 20),
                label: Text(
                  product?.name ?? 'All items. Tap to choose one',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (product != null)
              IconButton(
                tooltip: 'Show all items',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() => _product = null),
              ),
          ],
        ),
        if (provider.errorMessage != null)
          ProviderErrorBanner(message: provider.errorMessage!),
        if (provider.isLoading)
          const ShimmerLoading(itemCount: 4)
        else if (rows.isEmpty)
          ReportCard(
            child: NothingHere(
              icon: Icons.sell_rounded,
              text: product == null
                  ? 'No price has changed yet.\nWhen you or a supplier changes '
                        'one, it is kept here.'
                  : 'The price of ${product.name} has not changed.',
            ),
          )
        else ...[
          for (final g in groups.entries)
            ReportCard(
              title: g.key,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Column(
                children: [
                  for (final h in g.value)
                    _Change(
                      change: h,
                      product: products[h.productId],
                      symbol: symbol,
                      onTap: product != null || products[h.productId] == null
                          ? null
                          : () => setState(
                              () => _product = products[h.productId],
                            ),
                    ),
                ],
              ),
            ),
          if (rows.length > _shown)
            TextButton(
              onPressed: () => setState(() => _shown += 60),
              child: Text('Show more (${rows.length - _shown} left)'),
            ),
        ],
      ],
    );
  }

  /// All changes in columns, day by day, with a search over them in place of a
  /// list to choose from.
  Widget _desk(
    BuildContext context,
    PriceHistoryProvider provider,
    Map<String, ProductModel> products,
    String symbol,
  ) {
    final q = _search.text.trim().toLowerCase();
    final product = _product;
    String name(PriceHistoryModel h) {
      final name = products[h.productId]?.name ?? h.productName;
      return name.isEmpty ? 'Removed item' : name;
    }

    final rows = [
      for (final h in provider.history)
        if ((product == null || h.productId == product.id) &&
            (_buying == null || (h.field == 'costPrice') == _buying) &&
            (q.isEmpty ||
                name(h).toLowerCase().contains(q) ||
                h.changedByName.toLowerCase().contains(q)))
          h,
    ];
    void open(PriceHistoryModel h) {
      if (products[h.productId] case final p?) {
        openRecord(context, AppRoutes.productDetail, arguments: p, id: h.id);
      }
    }

    final error = provider.errorMessage;
    return ReportPage(
      title: 'Price changes',
      showDays: false,
      maxWidth: FormSides.widest,
      tools: ListTools(
        search: TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search an item or a person',
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
        ),
        chips: [
          for (final (words, buying) in const [
            ('All prices', null),
            ('You buy at', true),
            ('You sell at', false),
          ])
            ChoiceChip(
              label: Text(words),
              selected: _buying == buying,
              onSelected: (_) => setState(() => _buying = buying),
            ),
          if (product != null)
            InputChip(
              // A long name would push its cross out of sight.
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: Text(product.name, overflow: TextOverflow.ellipsis),
              ),
              selected: true,
              showCheckmark: false,
              deleteIconColor: Theme.of(context).colorScheme.onPrimary,
              deleteButtonTooltipMessage: 'Show all items',
              onPressed: () => setState(() => _product = null),
              onDeleted: () => setState(() => _product = null),
            ),
        ],
      ),
      table: rows.isEmpty
          ? null
          : (context, foot) => Records<PriceHistoryModel>(
              records: rows,
              idOf: (h) => h.id,
              groupOf: (h) =>
                  AppDates.of('EEEE, d MMM yyyy').format(h.timestamp),
              onOpen: open,
              top: 4,
              head: error == null ? null : ProviderErrorBanner(message: error),
              foot: foot,
              card: (_, h) => ReportCard(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _Change(
                  change: h,
                  product: products[h.productId],
                  symbol: symbol,
                  onTap: () => open(h),
                ),
              ),
              columns: _columns(products, name, symbol),
            ),
      children: [
        if (error != null) ProviderErrorBanner(message: error),
        const ReportCard(
          child: NothingHere(
            icon: Icons.search_off_rounded,
            text: 'No price change found. Try other words.',
          ),
        ),
      ],
    );
  }

  List<RecordColumn<PriceHistoryModel>> _columns(
    Map<String, ProductModel> products,
    String Function(PriceHistoryModel h) name,
    String symbol,
  ) => [
    RecordColumn(
      'Item',
      flex: 3,
      by: (h) => name(h).toLowerCase(),
      cell: (context, h) => NameCell(
        name(h),
        picture: ProductAvatar(
          look: products[h.productId] == null
              ? ProductLook.named(name(h))
              : ProductLook.of(products[h.productId]!),
          size: 36,
        ),
        line: Records.roomFor(context, 700) ? null : _which(h),
      ),
    ),
    RecordColumn(
      'Which price',
      width: 100,
      from: 700,
      by: _which,
      cell: (_, h) => TextCell(_which(h)),
    ),
    RecordColumn(
      'Before',
      width: 96,
      end: true,
      by: (h) => h.oldValue <= 0 ? null : h.oldValue,
      cell: (_, h) => FigureCell(
        h.oldValue <= 0 ? null : Money.short(symbol, h.oldValue),
        strong: false,
      ),
    ),
    RecordColumn(
      'Now',
      width: 96,
      end: true,
      by: (h) => h.newValue,
      cell: (_, h) => FigureCell(Money.short(symbol, h.newValue)),
    ),
    RecordColumn(
      'Change',
      width: 82,
      end: true,
      by: _Percent.of,
      cell: (_, h) => _Percent(h),
    ),
    RecordColumn(
      'By',
      width: 150,
      from: 820,
      by: (h) => h.changedByName.toLowerCase(),
      cell: (_, h) => TextCell(h.changedByName),
    ),
    RecordColumn(
      'When',
      width: 116,
      from: 940,
      by: (h) => h.timestamp,
      cell: (_, h) =>
          TextCell(AppDates.of('d MMM, h:mm a').format(h.timestamp)),
    ),
    RecordColumn(
      '',
      width: 40,
      cell: (context, h) => _product != null || products[h.productId] == null
          ? const SizedBox.shrink()
          : IconButton(
              tooltip: 'Only this item',
              visualDensity: VisualDensity.compact,
              icon: Icon(
                Icons.filter_alt_outlined,
                size: 19,
                color: AppTheme.iconMute(context),
              ),
              onPressed: () => setState(() => _product = products[h.productId]),
            ),
    ),
  ];

  static String _which(PriceHistoryModel h) =>
      h.field == 'costPrice' ? 'You buy at' : 'You sell at';
}

/// How much a price went up or down, green when that is good for the shop.
class _Percent extends StatelessWidget {
  const _Percent(this.change);

  final PriceHistoryModel change;

  /// With its sign, to sort by. Null for a first price.
  static double? of(PriceHistoryModel h) =>
      h.oldValue <= 0 ? null : (h.newValue - h.oldValue) / h.oldValue * 100;

  @override
  Widget build(BuildContext context) {
    final percent = of(change);
    if (percent == null) {
      return Text(
        'First price',
        style: TextStyle(fontSize: 12.5, color: AppTheme.textSec(context)),
      );
    }
    final up = change.newValue > change.oldValue;
    // Paying more is bad for the shop, earning more is good.
    final good = change.field == 'costPrice' ? !up : up;
    final color = good ? AppTheme.success(context) : AppTheme.warning(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
          size: 14,
          color: color,
        ),
        Text(
          '${percent.abs().round()}%',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _Change extends StatelessWidget {
  const _Change({
    required this.change,
    required this.product,
    required this.symbol,
    this.onTap,
  });

  final PriceHistoryModel change;
  final ProductModel? product;
  final String symbol;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final h = change;
    final buying = h.field == 'costPrice';
    final name = product?.name ?? h.productName;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            ProductAvatar(
              look: product == null
                  ? ProductLook.named(name)
                  : ProductLook.of(product!),
              size: 38,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? 'Removed item' : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    [
                      buying ? 'You buy at' : 'You sell at',
                      if (h.changedByName.isNotEmpty) 'by ${h.changedByName}',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AmountText(
                  most: 0.4,
                  h.oldValue <= 0
                      ? Money.short(symbol, h.newValue)
                      : '${Money.short(symbol, h.oldValue)} → '
                            '${Money.short(symbol, h.newValue)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.textPri(context),
                  ),
                ),
                _Percent(h),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
