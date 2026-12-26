import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../models/name_slip.dart';
import '../../providers/auth_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/slip_provider.dart';
import '../../providers/stock_provider.dart';
import '../../services/khata_service.dart' show KhataParty;
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/slip_money.dart';
import '../../utils/slip_words.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/khata/khata_data.dart' show KhataRights;
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../orders/widgets/order_kit.dart';
import '../pos/widgets/pos_ui.dart' hide plainNumber;
import 'widgets/slip_actions.dart';
import 'widgets/slip_money_sheet.dart';
import 'widgets/slip_tag.dart';

/// Everything that is tied up for somebody, each bundle with its tag: those that
/// nobody came for on top, then the soonest day.
class KeptAsideScreen extends StatefulWidget {
  const KeptAsideScreen({super.key, this.product = ''});

  /// Only the slips with this product on them, by its id.
  final String product;

  @override
  State<KeptAsideScreen> createState() => _KeptAsideScreenState();
}

enum _Only { all, over, orders }

class _KeptAsideScreenState extends State<KeptAsideScreen> {
  final _search = TextEditingController();
  _Only _only = _Only.all;
  late String _product = widget.product;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewStockHolds,
    featureName: 'Kept aside',
    child: Builder(builder: _buildPage),
  );

  Widget _buildPage(BuildContext context) {
    final stock = context.watch<StockProvider>();
    final all = slipsOf(context);
    final over = all.where((s) => s.isOver()).toList();
    final orders = all.where((s) => s.isOrder).toList();
    final typed = _search.text;
    final shown = [
      for (final slip in switch (_only) {
        _Only.all => all,
        _Only.over => over,
        _Only.orders => orders,
      })
        if (_product.isEmpty || slip.productIds.contains(_product))
          if (orderFound(typed, [
            slip.name,
            slip.phone,
            slip.code,
            // A scanner writes what stands in the code of the printed tag.
            slipCodeOf(slip.id),
            slip.note,
            for (final line in slip.lines) line.productName,
          ]))
            slip,
    ];
    final mayTie =
        context.select<AuthProvider, bool>(
          (a) => a.currentUser?.mayTieSlips ?? false,
        ) &&
        pageIsOpen(context, AppRoutes.stockHold);
    void tie() => context.pushAppRoute(AppRoutes.stockHold);
    final loose = _looseMoney(context, stock);
    final productName = _product.isEmpty
        ? null
        : context.watch<ProductProvider>().productById(_product)?.name;

    return AppScreenScaffold(
      icon: Icons.sell_rounded,
      title: 'Kept aside',
      isLoading: stock.isLoading && all.isEmpty,
      floatingActionButton: mayTie && all.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: tie,
              icon: const Icon(Icons.sell_rounded),
              label: const Text('Keep something'),
            )
          : null,
      isEmpty: all.isEmpty && loose.isEmpty && !stock.isLoading,
      emptyState: EmptyStateWidget(
        icon: Icons.sell_rounded,
        title: 'Nothing is kept aside',
        subtitle:
            'Somebody wants it, but takes it later? Tie it up with their name '
            'on it. Nobody else is sold it by mistake.',
        buttonText: mayTie ? 'Keep something' : null,
        onButtonPressed: mayTie ? tie : null,
      ),
      body: Column(
        children: [
          for (final money in loose.take(3)) _looseNotice(context, money),
          OrderListTools(
            searchOnPhone: all.length > 6,
            search: OrderSearch(
              controller: _search,
              hint: 'Search a name, a thing or a number',
              onChanged: (_) => setState(() {}),
            ),
            chips: [
              if (productName != null)
                InputChip(
                  label: Text(productName),
                  onDeleted: () => setState(() => _product = ''),
                  deleteButtonTooltipMessage: 'Show all',
                ),
              if (over.isNotEmpty || orders.isNotEmpty)
                for (final (only, words) in [
                  (_Only.all, 'All'),
                  if (over.isNotEmpty) (_Only.over, 'Over ${over.length}'),
                  if (orders.isNotEmpty) (_Only.orders, 'For orders'),
                ])
                  FilterChip(
                    label: Text(words),
                    selected: _only == only,
                    onSelected: (_) => setState(() => _only = only),
                  ),
            ],
          ),
          Expanded(
            child: all.isEmpty
                ? const SizedBox.shrink()
                : shown.isEmpty
                ? const EmptyStateWidget(
                    icon: Icons.search_off_rounded,
                    title: 'Nothing found',
                    subtitle: 'Try other words, or tap All.',
                  )
                : Records<NameSlip>(
                    records: shown,
                    columns: _columns(context),
                    idOf: (s) => s.id,
                    opensFirst: true,
                    // An order opens as a page of its own.
                    offers: (s) => !s.isOrder,
                    onOpen: _open,
                    top: 4,
                    rowHeight: 56,
                    head: _overWords(context, over),
                    card: _card,
                  ),
          ),
        ],
      ),
    );
  }

  /// Money that lies for goods which are gone. Only for whoever may decide about it,
  /// and not before the shop's list is here: until then every slip would be missing.
  List<LooseMoney> _looseMoney(BuildContext context, StockProvider stock) =>
      !stock.knowsHolds || !KhataRights.of(context).take
      ? const []
      : looseMoney(context.watch<KhataProvider>().khatas, stock.stockHolds);

  Widget _looseNotice(BuildContext context, LooseMoney money) {
    final party = KhataParty(
      id: money.khata.partyId,
      name: money.khata.partyName,
    );
    final sum = Money.short(Money.symbolOf(context), money.amount);
    final who = party.name.isEmpty ? 'a customer' : party.name;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        0,
        Responsive.horizontalPadding(context),
        10,
      ),
      child: PosNotice(
        '$sum of $who lies here, and nothing is tied up for it any more.',
        tone: PosTone.warning,
        actionLabel: 'What happens with it?',
        onAction: () => askAboutMoney(
          context,
          party: party,
          amount: money.amount,
          slipId: money.slipId,
          why: '$who gave it for goods that are not kept any more.',
          button: 'Done',
        ),
      ),
    );
  }

  /// Goods nobody came for keep others from being sold them. All of them back
  /// with one tap, but never one with somebody's money in it.
  Widget? _overWords(BuildContext context, List<NameSlip> over) {
    if (_only == _Only.orders) return null;
    final user = context.watch<AuthProvider>().currentUser;
    final money = SlipMoney.of(context);
    final loose = [
      for (final slip in over)
        if (!slip.isOrder && (user?.mayUntie(slip) ?? false))
          if (money.isWithoutMoney(slip)) slip,
    ];
    if (loose.length < 2) return null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: PosNotice(
        '${loose.length} people did not come. Their goods can go back on the '
        'shelf.',
        tone: PosTone.warning,
        actionLabel: 'Put all ${loose.length} back',
        onAction: () => _putAllBack(loose),
      ),
    );
  }

  Future<void> _putAllBack(List<NameSlip> slips) async {
    final provider = context.read<SlipProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final went = <NameSlip, Map<String, int>>{};
    for (final slip in slips) {
      final gone = await provider.putBack(
        slip,
        userId: user.uid,
        userName: user.name,
      );
      if (gone == null) break;
      went[slip] = gone;
    }
    if (!mounted) return;
    refreshGoodsOf(context, went.keys);
    if (went.length < slips.length) {
      showErrorSnackBar(context, provider.errorMessage ?? 'It did not work.');
      return;
    }
    showUndoSnackBar(context, 'All ${slips.length} are back.', () async {
      for (final MapEntry(key: slip, value: gone) in went.entries) {
        await provider.keepAgain(
          slip,
          gone,
          userId: user.uid,
          userName: user.name,
        );
      }
      if (mounted) refreshGoodsOf(context, went.keys);
    });
  }

  Widget _card(BuildContext context, NameSlip slip) => SlipTag(
    slip,
    productById: context.read<ProductProvider>().productById,
    symbol: Money.symbolOf(context),
    onTap: () => _open(slip),
    footer: SlipButtons(slip),
  );

  void _open(NameSlip slip) => slip.isOrder
      ? context.pushAppRoute(
          AppRoutes.salesOrderDetail,
          extra: context.read<SalesOrderProvider>().getOrderById(slip.orderId),
        )
      : openRecord(
          context,
          AppRoutes.nameSlip,
          arguments: slip.id,
          id: slip.id,
        );

  List<RecordColumn<NameSlip>> _columns(BuildContext context) {
    final byId = context.read<ProductProvider>().productById;
    final money = SlipMoney.of(context);
    final symbol = Money.symbolOf(context);
    final given = money.givenFor;
    return [
      RecordColumn(
        'For',
        flex: 3,
        by: (s) => s.name.toLowerCase(),
        cell: (_, s) => NameCell(
          s.name,
          picture: ProductAvatar(look: lookOfSlip(s, byId), size: 40),
          line: '${s.goods}: ${SlipTag.sizeOf(s, byId)}',
        ),
      ),
      RecordColumn(
        'Till',
        width: 150,
        by: (s) => s.until,
        cell: (context, s) => s.until == null
            ? const TextCell('')
            : StatusBadge(
                s.untilWords(),
                color: SlipTag.untilColorOf(context, s),
              ),
      ),
      RecordColumn(
        'Phone',
        width: 118,
        from: 1100,
        cell: (_, s) => TextCell(s.phone),
      ),
      RecordColumn(
        'Number',
        width: 84,
        from: 980,
        by: (s) => s.code,
        cell: (_, s) => TextCell(s.code),
      ),
      RecordColumn(
        'Since',
        width: 96,
        from: 860,
        by: (s) => s.since,
        cell: (_, s) => TextCell(AppDates.shortDay.format(s.since)),
      ),
      RecordColumn(
        'Given',
        width: 92,
        from: 700,
        end: true,
        by: (s) => given(s) <= 0 ? null : given(s),
        cell: (_, s) => FigureCell(
          given(s) <= 0 ? null : Money.short(symbol, given(s)),
          strong: false,
        ),
      ),
      RecordColumn(
        'To pay',
        width: 100,
        end: true,
        by: money.leftOf,
        cell: (_, s) => FigureCell(switch (money.leftOf(s)) {
          null => null,
          final left => Money.short(symbol, left),
        }),
      ),
    ];
  }

  @override
  void didUpdateWidget(KeptAsideScreen old) {
    super.didUpdateWidget(old);
    if (old.product != widget.product) _product = widget.product;
  }
}
