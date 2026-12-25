import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/stock_transaction_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_places.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart';
import 'report_data.dart';
import 'reports_screen.dart' show RankRow;
import 'widgets/report_kit.dart';
import '../../widgets/show_sheet.dart';

/// What was spoiled, broken or thrown away, and what it cost the shop.
class DamageHistoryScreen extends StatefulWidget {
  const DamageHistoryScreen({super.key});

  @override
  State<DamageHistoryScreen> createState() => _DamageHistoryScreenState();
}

class _DamageHistoryScreenState extends State<DamageHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<StockProvider>().loadDamage();
    });
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.damage,
    featureName: 'Damage report',
    child: ReportScope(builder: _page),
  );

  Widget _page(BuildContext context) {
    final range = ReportDays.instance.range;
    final before = range.before;
    final all = [
      for (final t in context.watch<StockProvider>().reportTransactions)
        if (t.type == TransactionType.damage) t,
    ];
    // What was lost, in money, says what the goods cost.
    final costs = FeatureVisibility.watch(
      context,
    ).has(AppPermissions.viewCosts);
    final products = {
      for (final p in context.watch<ProductProvider>().analyticsProducts)
        p.id: p,
    };
    double lost(StockTransactionModel t) =>
        t.quantity *
        (t.unitCostAtSale ?? products[t.productId]?.costPrice ?? 0);
    final rows = [
      for (final t in all)
        if (range.contains(t.date)) t,
    ]..sort((a, b) => b.date.compareTo(a.date));
    final symbol = Money.symbolOf(context);
    final money = rows.fold(0.0, (a, t) => a + lost(t));
    double fair(StockTransactionModel t) =>
        fairCount(products[t.productId]?.baseUnit ?? '', t.quantity);
    final pieces = piecesText(rows.fold(0.0, (a, t) => a + fair(t)));
    final was = before == null
        ? 0.0
        : all
              .where((t) => before.contains(t.date))
              .fold(0.0, (a, t) => a + lost(t));

    // By what it cost, or by how much it was for whoever may not see that.
    double weight(StockTransactionModel t) => costs ? lost(t) : fair(t);
    final byItem = <String, (String, int, double)>{};
    final byReason = <String, double>{};
    for (final t in rows) {
      final (_, q, m) = byItem[t.productId] ?? ('', 0, 0.0);
      byItem[t.productId] = (
        products[t.productId]?.name ?? t.productName,
        q + t.quantity,
        m + weight(t),
      );
      final reason = t.reason.trim().isEmpty ? 'No reason given' : t.reason;
      byReason[reason] = (byReason[reason] ?? 0) + weight(t);
    }
    final items = byItem.entries.toList()
      ..sort((a, b) => b.value.$3.compareTo(a.value.$3));
    String amount(String productId, int count) =>
        goodsCount(products[productId]?.baseUnit ?? '', count, pieces: true);
    final reasons = byReason.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final desk = ReportPage.onDesk(context);
    final answer = [
      if (rows.isNotEmpty) ...[
        ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Lost, ${range.dates}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textSec(context),
                ),
              ),
              Text(
                costs ? reportMoney(symbol, money) : pieces,
                style: TextStyle(
                  fontFamily: AppTheme.displayFamily,
                  fontSize: 34,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.danger(context),
                ),
              ),
              if (costs)
                Text(
                  [
                    pieces,
                    if (was > 0.5)
                      '${reportMoney(symbol, was)} in the days before',
                  ].join(', '),
                  style: TextStyle(
                    fontSize: 13.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
            ],
          ),
        ),
        ReportCard(
          title: 'What was lost the most',
          child: Column(
            children: [
              for (final e in items.take(6))
                RankRow(
                  look: products[e.key] == null
                      ? ProductLook.named(e.value.$1)
                      : ProductLook.of(products[e.key]!),
                  name: e.value.$1,
                  share: items.first.value.$3 <= 0
                      ? 0
                      : e.value.$3 / items.first.value.$3,
                  value: costs
                      ? reportMoney(symbol, e.value.$3)
                      : amount(e.key, e.value.$2),
                  hint: costs ? amount(e.key, e.value.$2) : null,
                  onTap: _open(context, products[e.key]),
                ),
            ],
          ),
        ),
        if (reasons.length > 1)
          ReportCard(
            title: 'Why',
            child: Column(
              children: [
                for (final e in reasons.take(6))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            e.key,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                        ),
                        Text(
                          costs
                              ? reportMoney(symbol, e.value)
                              : piecesText(e.value),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            fontFeatures: AppTheme.tabular,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    ];
    return ReportPage(
      title: 'Damage report',
      maxWidth: desk ? ReportPage.widest : 860,
      // Nothing to hide from somebody who sees pieces.
      actions: [if (costs) const HideAmountsButton()],
      side: answer,
      table: !desk || rows.isEmpty
          ? null
          : (context, foot) =>
                _table(context, rows, products, costs ? lost : null, foot),
      children: [
        if (rows.isEmpty)
          const ReportCard(
            child: NothingHere(
              icon: Icons.thumb_up_alt_rounded,
              text: 'Nothing was damaged in these days. Well done.',
            ),
          )
        else ...[
          ...answer,
          ReportCard(
            title: rows.length == 1 ? '1 entry' : '${rows.length} entries',
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
            child: Column(
              children: [
                for (final (i, t) in rows.take(80).indexed) ...[
                  if (i > 0)
                    Divider(height: 1, color: AppTheme.dividerC(context)),
                  _DamageTile(
                    txn: t,
                    lost: costs ? reportMoney(symbol, lost(t)) : null,
                    amount: amount(t.productId, t.quantity),
                    look: products[t.productId] == null
                        ? ProductLook.named(t.productName)
                        : ProductLook.of(products[t.productId]!),
                    onTap: _open(context, products[t.productId]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Every entry in columns, day by day. Without [lost] it says nothing of money.
  Widget _table(
    BuildContext context,
    List<StockTransactionModel> rows,
    Map<String, ProductModel> products,
    double Function(StockTransactionModel t)? lost,
    Widget? foot,
  ) {
    final symbol = Money.symbolOf(context);
    String amount(StockTransactionModel t, {bool pieces = false}) => goodsCount(
      products[t.productId]?.baseUnit ?? '',
      t.quantity,
      pieces: pieces,
    );
    final places = context.watch<SettingsProvider>().locations.length;
    ProductLook look(StockTransactionModel t) => products[t.productId] == null
        ? ProductLook.named(t.productName)
        : ProductLook.of(products[t.productId]!);
    return Records<StockTransactionModel>(
      records: rows,
      idOf: (t) => t.id,
      top: 4,
      foot: foot,
      onOpen: (t) => _open(context, products[t.productId], id: t.id)?.call(),
      card: (context, t) => ReportCard(
        padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
        child: _DamageTile(
          txn: t,
          lost: lost == null ? null : reportMoney(symbol, lost(t)),
          amount: amount(t, pieces: true),
          look: look(t),
          onTap: _open(context, products[t.productId], id: t.id),
        ),
      ),
      columns: [
        RecordColumn(
          'Item',
          flex: 3,
          by: (t) => t.productName.toLowerCase(),
          cell: (context, t) => NameCell(
            t.productName.isEmpty ? 'Removed item' : t.productName,
            picture: ProductAvatar(look: look(t), size: 36),
            line: [
              if (!Records.roomFor(context, 620))
                AppDates.of('d MMM').format(t.date),
              if (places > 1 && !Records.roomFor(context, 860)) t.place,
            ].where((w) => w.isNotEmpty).join(', '),
          ),
        ),
        RecordColumn(
          'When',
          width: 116,
          from: 620,
          by: (t) => t.date,
          cell: (_, t) => TextCell(AppDates.of('d MMM, h:mm a').format(t.date)),
        ),
        RecordColumn(
          'Why',
          by: (t) => t.reason.toLowerCase(),
          cell: (_, t) =>
              Tooltip(message: t.reason.trim(), child: TextCell(t.reason)),
        ),
        if (places > 1)
          RecordColumn(
            'Where',
            width: 110,
            from: 860,
            by: (t) => t.place.toLowerCase(),
            cell: (_, t) => TextCell(t.place),
          ),
        RecordColumn(
          'Who',
          width: 110,
          from: 720,
          by: (t) => t.userName.toLowerCase(),
          cell: (_, t) => TextCell(t.userName),
        ),
        RecordColumn(
          'Pieces',
          width: 58,
          end: true,
          by: (t) =>
              fairCount(products[t.productId]?.baseUnit ?? '', t.quantity),
          cell: (_, t) => FigureCell(amount(t), strong: lost == null),
        ),
        if (lost != null)
          RecordColumn(
            'Lost',
            width: 92,
            end: true,
            by: lost,
            cell: (context, t) => FigureCell(
              reportMoney(symbol, lost(t)),
              color: AppTheme.danger(context),
            ),
          ),
        if (places > 1 && _mayCorrect(context))
          RecordColumn(
            '',
            width: 40,
            cell: (context, t) => IconButton(
              tooltip: 'Change the place',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.edit_location_alt_rounded, size: 20),
              onPressed: () => _changePlace(context, t),
            ),
          ),
      ],
    );
  }

  static VoidCallback? _open(
    BuildContext context,
    ProductModel? product, {
    String? id,
  }) => product == null
      ? null
      : () => openRecord(
          context,
          AppRoutes.productDetail,
          arguments: product,
          id: id ?? product.id,
        );
}

/// The rules let only owners write in the history, so nobody else is offered to
/// change a place.
bool _mayCorrect(BuildContext context) =>
    context.watch<AuthProvider>().currentUser?.isAdmin ?? false;

Future<void> _changePlace(
  BuildContext context,
  StockTransactionModel txn,
) async {
  final stockProvider = context.read<StockProvider>();
  final settingsProvider = context.read<SettingsProvider>();
  final productProvider = context.read<ProductProvider>();

  final settingsLocations = settingsProvider.locations;
  final productLocations = productProvider.availableLocationsFromProducts;
  final allLocations = <String>{
    ...settingsLocations,
    ...productLocations,
    if (txn.location.isNotEmpty && isShelf(txn.location)) txn.location,
  }.toList()..sort();

  final loc = await showSheet<String>(
    context: context,
    constraints: Responsive.sheetConstraints(context),
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DamageLocationSheet(
      productName: txn.productName,
      currentLocation: txn.location,
      allLocations: allLocations,
    ),
  );
  if (loc == null || loc.isEmpty || loc == txn.location || !context.mounted) {
    return;
  }
  final ok = await stockProvider.updateTransactionLocation(txn.id, loc);
  if (context.mounted && !ok) {
    showInfoSnackBar(
      context,
      stockProvider.errorMessage ?? 'Could not change the place',
    );
  }
}

class _DamageTile extends StatelessWidget {
  const _DamageTile({
    required this.txn,
    required this.lost,
    required this.amount,
    required this.look,
    this.onTap,
  });

  final StockTransactionModel txn;

  /// In money. Null for whoever may not see what goods cost.
  final String? lost;

  /// How much of it.
  final String amount;
  final ProductLook look;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final places = context.watch<SettingsProvider>().locations.length;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            ProductAvatar(look: look, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txn.productName.isEmpty ? 'Removed item' : txn.productName,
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
                      if (lost != null) amount,
                      if (txn.reason.trim().isNotEmpty) txn.reason.trim(),
                      if (places > 1 && txn.location.isNotEmpty) txn.location,
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  Text(
                    [
                      AppDates.of('d MMM, h:mm a').format(txn.date),
                      if (txn.userName.isNotEmpty) txn.userName,
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              lost ?? amount,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                fontFeatures: AppTheme.tabular,
                color: AppTheme.danger(context),
              ),
            ),
            if (places > 1 && _mayCorrect(context))
              IconButton(
                tooltip: 'Change the place',
                icon: const Icon(Icons.edit_location_alt_rounded, size: 20),
                onPressed: () => _changePlace(context, txn),
              )
            else
              const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

class _DamageLocationSheet extends StatefulWidget {
  final String productName;
  final String currentLocation;
  final List<String> allLocations;

  const _DamageLocationSheet({
    required this.productName,
    required this.currentLocation,
    required this.allLocations,
  });

  @override
  State<_DamageLocationSheet> createState() => _DamageLocationSheetState();
}

class _DamageLocationSheetState extends State<_DamageLocationSheet> {
  final _customController = TextEditingController();

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  void _submitCustom() {
    final loc = _customController.text.trim();
    if (loc.isEmpty || loc == widget.currentLocation) return;
    Navigator.pop(context, loc);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppTheme.radiusXL),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SheetPages(
            initialChildSize: 0.5,
            minChildSize: 0.35,
            maxChildSize: 0.85,
            expand: false,
            builder: (_, scrollController) => Column(
              children: [
                const SizedBox(height: 10),
                const SheetHandle(width: 40),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 10, 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.edit_location_alt_rounded,
                        color: AppTheme.primary(context),
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Where was it damaged?',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPri(context),
                              ),
                            ),
                            Text(
                              widget.productName,
                              style: TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSec(context),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                if (widget.currentLocation.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Row(
                      children: [
                        Text(
                          'Current: ',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.primary(
                              context,
                            ).withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            widget.currentLocation,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primary(context),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const Divider(height: 1),
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    children: [
                      ...widget.allLocations.map((loc) {
                        final isCurrent = loc == widget.currentLocation;
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            isCurrent
                                ? Icons.location_on_rounded
                                : Icons.location_on_outlined,
                            color: isCurrent
                                ? AppTheme.primary(context)
                                : AppTheme.textTer(context),
                            size: 22,
                          ),
                          title: Text(
                            loc,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: isCurrent
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isCurrent
                                  ? AppTheme.primary(context)
                                  : AppTheme.textPri(context),
                            ),
                          ),
                          trailing: isCurrent
                              ? Icon(
                                  Icons.check_rounded,
                                  color: AppTheme.primary(context),
                                  size: 20,
                                )
                              : null,
                          onTap: isCurrent
                              ? null
                              : () => Navigator.pop(context, loc),
                        );
                      }),
                      const Divider(height: 16),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'Or another place:',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _customController,
                              textInputAction: TextInputAction.done,
                              scrollPadding: const EdgeInsets.only(bottom: 100),
                              onSubmitted: (_) => _submitCustom(),
                              decoration: const InputDecoration(
                                hintText: 'Name of the place',
                                isDense: true,
                              ),
                              textCapitalization: TextCapitalization.words,
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            onPressed: _submitCustom,
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(72, 48),
                            ),
                            child: const Text('Set'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
