import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/price_history_model.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/price_history_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/change_book.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/on_open.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../inventory/widgets/panel_table.dart';
import 'widgets/change_rows.dart';
import 'widgets/prices_changed.dart' show putBackWords;

/// What was changed for many products at once, with the way back, and under it
/// the prices that were changed one at a time.
///
/// It took the place of "Price changes": that had a line for each of 700
/// products, showed the last 500 of them, and could take nothing back.
class WhatChangedScreen extends StatefulWidget {
  const WhatChangedScreen({super.key});

  @override
  State<WhatChangedScreen> createState() => _WhatChangedScreenState();
}

class _WhatChangedScreenState extends State<WhatChangedScreen> {
  /// The change that is being put back.
  String? _busy;

  /// Every price of one product, in place of everybody's.
  ProductModel? _product;
  List<PriceHistoryModel>? _ofProduct;

  Future<void> _load() => context.read<PriceHistoryProvider>().open();

  Future<void> _putBack(ProductChange change) async {
    if (_busy != null) return;
    final products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    setState(() => _busy = change.id);
    final back = await products.putBackChange(
      change.id,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    setState(() => _busy = null);
    if (back == null || back.interrupted != null) {
      showErrorSnackBar(
        context,
        products.errorMessage ?? 'Could not put it back. Try again.',
      );
    } else {
      // The shop's list of companies can have changed with it.
      if (change.kind == ChangeKind.shelf) {
        unawaited(context.read<SettingsProvider>().refresh());
      }
      showSuccessSnackBar(
        context,
        change.kind == ChangeKind.gone
            ? back.returned.isEmpty
                  ? '${change.title} is in your products already.'
                  : '${change.title} is back.'
            : putBackWords(
                back,
                change.isReturn
                    ? 'It is changed again.'
                    : 'It is as it was before.',
              ),
      );
    }
    await _load();
  }

  Future<void> _pickProduct() async {
    final picked = await showProductPicker(
      context: context,
      products: context.read<ProductProvider>().analyticsProducts,
      selectedProductId: _product?.id,
    );
    if (picked != null && mounted) await _only(picked);
  }

  Future<void> _only(ProductModel? product) async {
    setState(() {
      _product = product;
      _ofProduct = null;
    });
    if (product == null) return;
    try {
      final rows = await context.read<PriceHistoryProvider>().pricesOf(
        product.id,
      );
      if (mounted && _product?.id == product.id) {
        setState(() => _ofProduct = rows);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _ofProduct = const []);
      showErrorSnackBar(context, 'Could not load the prices of this product.');
    }
  }

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: const [
      AppPermissions.viewReports,
      AppPermissions.editProducts,
      AppPermissions.bulkEdit,
    ],
    featureName: 'What was changed',
    child: OnOpen(
      action: (context) => unawaited(_load()),
      child: Builder(builder: _page),
    ),
  );

  Widget _page(BuildContext context) {
    final provider = context.watch<PriceHistoryProvider>();
    final sees = ChangeSight.of(context);
    final nothing = provider.changes.isEmpty && provider.history.isEmpty;
    final error = provider.errorMessage;
    return AppScreenScaffold(
      icon: Icons.history_rounded,
      iconColor: AppTheme.indigoColor,
      title: 'What was changed',
      maxWidth: FormSides.widest,
      isLoading: provider.isLoading,
      shimmerLayout: ShimmerLayout.listTile,
      isEmpty: nothing,
      emptyState: error != null
          ? EmptyStateWidget(
              icon: Icons.cloud_off_rounded,
              title: 'This did not load',
              subtitle: error,
              buttonText: 'Try again',
              onButtonPressed: _load,
            )
          : const EmptyStateWidget(
              icon: Icons.history_rounded,
              title: 'Nothing was changed yet',
              subtitle:
                  'When you change many products at once, it stands here, and '
                  'you can put it back any day.',
            ),
      body: RefreshIndicator(
        color: AppTheme.primary(context),
        onRefresh: _load,
        child: Records<ProductChange>(
          records: provider.changes,
          idOf: (change) => change.id,
          top: 4,
          bottom: 24,
          rowHeight: 62,
          onOpen: (change) => _show(change, sees),
          head: error == null
              ? null
              : ProviderErrorBanner(message: error, onRetry: _load),
          columns: _columns(context, sees),
          card: (context, change) => _card(context, change, sees),
          foot: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (provider.hasMoreChanges)
                Center(
                  child: TextButton(
                    onPressed: provider.isLoadingMore
                        ? null
                        : provider.moreChanges,
                    child: const Text('Show older ones'),
                  ),
                ),
              _single(context, provider, sees),
            ],
          ),
        ),
      ),
    );
  }

  // -- Many at once -----------------------------------------------------------

  static (IconData, Color) _face(BuildContext context, ProductChange change) =>
      switch (change.kind) {
        ChangeKind.gone => (Icons.delete_rounded, AppTheme.danger(context)),
        ChangeKind.together => (Icons.edit_rounded, AppTheme.indigoColor),
        ChangeKind.list => (
          Icons.table_rows_rounded,
          AppTheme.success(context),
        ),
        ChangeKind.shelf => (Icons.shelves, AppTheme.primary(context)),
        _ => (Icons.sell_rounded, AppTheme.warning(context)),
      };

  /// "today, 4:10 pm", "yesterday, 9:02 am", "12 Dec 2026".
  static String _when(DateTime at) => switch (-AppDates.daysUntil(at)) {
    <= 0 => 'today, ${AppDates.time.format(at)}',
    1 => 'yesterday, ${AppDates.time.format(at)}',
    _ => AppDates.day.format(at),
  };

  static String _many(ProductChange change) => change.kind == ChangeKind.gone
      ? 'Deleted'
      : change.count == 1
      ? '1 product'
      : '${change.count} products';

  Widget _button(BuildContext context, ProductChange change, ChangeSight sees) {
    if (change.putBack) {
      return Text(
        'Put back already',
        style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
      );
    }
    if (!sees.mayPutBack(change)) return const SizedBox.shrink();
    final busy = _busy == change.id;
    final again = change.isReturn;
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: _busy != null ? null : () => _putBack(change),
      icon: Icon(again ? Icons.redo_rounded : Icons.undo_rounded, size: 18),
      label: Text(
        busy
            ? 'One moment...'
            : again
            ? 'Do it again'
            : 'Put back',
        maxLines: 1,
      ),
    );
  }

  Widget _card(BuildContext context, ProductChange change, ChangeSight sees) {
    final (icon, color) = _face(context, change);
    final few = sees.few(change);
    return RecordCard(
      leading: ToyBlock(icon: icon, color: color, size: 40),
      title: sees.titleOf(change),
      subtitle: [
        '${_many(change)}, ${_when(change.at)}',
        if (change.byName.isNotEmpty) 'by ${change.byName}',
      ].join('\n'),
      onTap: sees.mayOpen(change) ? () => _show(change, sees) : null,
      footer: few.isEmpty && !change.putBack && !sees.mayPutBack(change)
          ? null
          : Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Text(
                    few,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
                _button(context, change, sees),
              ],
            ),
    );
  }

  List<RecordColumn<ProductChange>> _columns(
    BuildContext context,
    ChangeSight sees,
  ) => [
    RecordColumn(
      'What',
      flex: 5,
      by: (change) => sees.titleOf(change).toLowerCase(),
      cell: (context, change) {
        final (icon, color) = _face(context, change);
        return NameCell(
          sees.titleOf(change),
          picture: ToyBlock(icon: icon, color: color, size: 40),
          line: sees.few(change),
        );
      },
    ),
    RecordColumn(
      'How many',
      width: 110,
      from: 640,
      by: (change) => change.count,
      cell: (_, change) => TextCell(_many(change)),
    ),
    RecordColumn(
      'Who',
      width: 130,
      from: 820,
      by: (change) => change.byName.toLowerCase(),
      cell: (_, change) => TextCell(change.byName),
    ),
    RecordColumn(
      'When',
      width: 140,
      by: (change) => change.at,
      cell: (_, change) => TextCell(_when(change.at)),
    ),
    RecordColumn(
      '',
      width: 150,
      cell: (context, change) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: _button(context, change, sees),
      ),
    ),
  ];

  void _show(ProductChange change, ChangeSight sees) {
    if (!sees.mayOpen(change)) return;
    unawaited(
      showChange(
        context,
        change,
        sees,
        onPutBack: change.putBack || !sees.mayPutBack(change)
            ? null
            : () => _putBack(change),
      ),
    );
  }

  // -- One price at a time ----------------------------------------------------

  Widget _single(
    BuildContext context,
    PriceHistoryProvider provider,
    ChangeSight sees,
  ) {
    final product = _product;
    final all = product == null ? provider.history : _ofProduct;
    final rows = [
      for (final h in all ?? const <PriceHistoryModel>[])
        if (sees.costs || h.field != 'costPrice') h,
    ];
    final side = Responsive.horizontalPadding(context);
    final desk = Desk.of(context);
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    return Padding(
      // On a phone the list has its own room at the sides.
      padding: desk
          ? EdgeInsets.fromLTRB(side, 18, side, 0)
          : const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  product == null ? 'One price at a time' : product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(width: 8),
              product == null
                  ? TextButton.icon(
                      key: const Key('changes-one'),
                      onPressed: _pickProduct,
                      icon: const Icon(Icons.search_rounded, size: 20),
                      label: const Text('Find a product'),
                    )
                  : IconButton(
                      tooltip: 'Show all products',
                      onPressed: () => _only(null),
                      icon: const Icon(Icons.close_rounded),
                    ),
            ],
          ),
          const SizedBox(height: 8),
          if (all == null)
            const ShimmerLoading(itemCount: 3)
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                product == null
                    ? 'No single price has changed yet.'
                    : 'Its price has not changed.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          else if (desk)
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: PanelTable<PriceHistoryModel>(
                records: rows,
                idOf: (h) => h.id,
                first: 25,
                onOpen: (h) => _open(context, products[h.productId], h.id),
                columns: _priceColumns(context, products),
              ),
            )
          else
            for (final (day, some) in _byDay(rows)) ...[
              RecordGroupName(day),
              GlassPanel(
                useContentVariant: true,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Column(
                  children: [
                    for (final (i, h) in some.indexed) ...[
                      if (i > 0)
                        Divider(height: 1, color: AppTheme.dividerC(context)),
                      PriceMoved(
                        h,
                        product: products[h.productId],
                        onTap: product != null || products[h.productId] == null
                            ? null
                            : () => _only(products[h.productId]),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          if (product == null && provider.hasMore)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextButton(
                  onPressed: provider.isLoadingMore
                      ? null
                      : provider.morePrices,
                  child: const Text('Show older prices'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _open(BuildContext context, ProductModel? product, String id) {
    if (product == null) return;
    openRecord(context, AppRoutes.productDetail, arguments: product, id: id);
  }

  static List<(String, List<PriceHistoryModel>)> _byDay(
    List<PriceHistoryModel> rows,
  ) {
    final days = <String, List<PriceHistoryModel>>{};
    for (final h in rows) {
      (days[AppDates.of('EEEE, d MMM yyyy').format(h.timestamp)] ??= []).add(h);
    }
    return [for (final MapEntry(:key, :value) in days.entries) (key, value)];
  }

  List<RecordColumn<PriceHistoryModel>> _priceColumns(
    BuildContext context,
    Map<String, ProductModel> products,
  ) {
    final symbol = Money.symbolOf(context);
    String name(PriceHistoryModel h) {
      final name = products[h.productId]?.name ?? h.productName;
      return name.isEmpty ? 'Deleted product' : name;
    }

    return [
      RecordColumn(
        'Product',
        flex: 3,
        by: (h) => name(h).toLowerCase(),
        cell: (_, h) => NameCell(
          name(h),
          picture: ProductAvatar(
            look: products[h.productId] == null
                ? ProductLook.named(name(h))
                : ProductLook.of(products[h.productId]!),
            size: 32,
          ),
        ),
      ),
      RecordColumn(
        'Which price',
        width: 100,
        from: 640,
        by: (h) => PriceMoved.which(h.field),
        cell: (_, h) => TextCell(PriceMoved.which(h.field)),
      ),
      RecordColumn(
        'Before',
        width: 90,
        end: true,
        by: (h) => h.oldValue <= 0 ? null : h.oldValue,
        cell: (_, h) => FigureCell(
          h.oldValue <= 0 ? null : Money.short(symbol, h.oldValue),
          strong: false,
        ),
      ),
      RecordColumn(
        'Now',
        width: 90,
        end: true,
        by: (h) => h.newValue,
        cell: (_, h) => FigureCell(Money.short(symbol, h.newValue)),
      ),
      RecordColumn(
        'Change',
        width: 82,
        end: true,
        by: PercentMoved.of,
        cell: (_, h) => PercentMoved(h),
      ),
      RecordColumn(
        'Who',
        width: 120,
        from: 820,
        by: (h) => h.changedByName.toLowerCase(),
        cell: (_, h) => TextCell(h.changedByName),
      ),
      RecordColumn(
        'When',
        width: 126,
        from: 720,
        by: (h) => h.timestamp,
        cell: (_, h) =>
            TextCell(AppDates.of('d MMM, h:mm a').format(h.timestamp)),
      ),
    ];
  }
}
