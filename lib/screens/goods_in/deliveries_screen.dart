import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/delivery.dart';
import '../../models/goods_in.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/goods_in_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/goods_in_service.dart';
import '../../services/goods_sums.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../utils/goods_message.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_rights.dart';
import '../../utils/whatsapp_share.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../pos/widgets/pos_ui.dart';
import '../stock/stock_words.dart';

import 'widgets/goods_rows.dart';

/// The state of a delivery in a word or two, or null when there is nothing to
/// say.
(String, Color)? stateOfDelivery(BuildContext context, Delivery delivery) =>
    delivery.takenBack
    ? ('Taken back', AppTheme.textTer(context))
    : delivery.isOpen
    ? (
        delivery.pricesLeft ? 'Prices are missing' : 'Something is left to do',
        AppTheme.warning(context),
      )
    : delivery.broken + delivery.missing > 0
    ? ('Not all was right', AppTheme.danger(context))
    : null;

/// Goods that came earlier, the latest first. With [openId] one of them.
class DeliveriesScreen extends StatelessWidget {
  const DeliveriesScreen({super.key, this.openId = ''});

  final String openId;

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: goodsInRights,
    featureName: 'Old deliveries',
    child: openId.isEmpty ? const _Deliveries() : _OneDelivery(openId),
  );
}

class _Deliveries extends StatefulWidget {
  const _Deliveries();

  @override
  State<_Deliveries> createState() => _DeliveriesState();
}

class _DeliveriesState extends State<_Deliveries> {
  List<Delivery>? _all;
  String _problem = '';
  int _limit = 30;
  int? _seen;

  /// Also when one of them changed in the page beside this list.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final changes = context.watch<GoodsInProvider>().changes;
    if (changes == _seen) return;
    _seen = changes;
    _load();
  }

  Future<void> _load() async {
    try {
      final all = await context.read<GoodsInProvider>().service.book.latest(
        limit: _limit,
      );
      if (!mounted) return;
      setState(() {
        _all = all;
        _problem = '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _problem = friendlyError(
          e,
          fallback: 'Could not load what came. Try again.',
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<GoodsInProvider>();
    final seesPrices =
        context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final symbol = Money.symbolOf(context);
    final all = _all;
    String count(int n) => Money.number(n, symbol: symbol, decimals: 0);
    String sum(Delivery d) =>
        seesPrices && d.bill != null ? Money.short(symbol, d.bill!.total) : '';
    String facts(Delivery d) => [
      '${d.things} ${d.things == 1 ? 'thing' : 'things'}',
      '${count(d.pieces)} pieces',
      if (d.byName.isNotEmpty) d.byName,
    ].join(', ');
    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      iconColor: AppTheme.successColor,
      title: 'Old deliveries',
      isLoading: all == null && _problem.isEmpty,
      isEmpty:
          (all?.isEmpty ?? false) &&
          provider.waiting.isEmpty &&
          _problem.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.local_shipping_rounded,
        title: 'No deliveries yet',
        // Older stock did come in, only not on this page.
        subtitle: 'New deliveries stand here. Older ones are in Stock changes.',
        buttonText: pageIsOpen(context, AppRoutes.goodsIn)
            ? 'Goods came in'
            : null,
        onButtonPressed: () => Navigator.pushReplacementNamed(
          context,
          AppRoutes.goodsIn,
          arguments: const GoodsInStart(),
        ),
      ),
      body: _problem.isNotEmpty && all == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: PosNotice(
                  _problem,
                  tone: PosTone.danger,
                  actionLabel: 'Try again',
                  onAction: _load,
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: Records<Delivery>(
                records: all ?? const [],
                idOf: (d) => d.id,
                groupOf: (d) => dayHeading(d.at),
                opensFirst: true,
                onOpen: (d) => openRecord(
                  context,
                  AppRoutes.goodsCame,
                  arguments: d.id,
                  id: d.id,
                ),
                head: provider.waiting.isEmpty
                    ? null
                    : Column(
                        children: [
                          for (final waiting in provider.waiting)
                            _WaitingCard(waiting: waiting, onDone: _load),
                        ],
                      ),
                foot: (all?.length ?? 0) < _limit
                    ? null
                    : Center(
                        child: TextButton(
                          onPressed: () {
                            _limit += 30;
                            _load();
                          },
                          child: const Text('Show more'),
                        ),
                      ),
                columns: [
                  RecordColumn(
                    'Who brought it',
                    flex: 3,
                    by: (d) => d.vendorName.toLowerCase(),
                    cell: (context, d) => NameCell(
                      d.vendorName.isEmpty ? 'Nobody written' : d.vendorName,
                      picture: LetterBlock(d.vendorName, size: 32),
                      line: Records.roomFor(context, 860) ? '' : facts(d),
                    ),
                  ),
                  RecordColumn(
                    'Things',
                    width: 80,
                    end: true,
                    from: 860,
                    by: (d) => d.things,
                    cell: (_, d) => FigureCell('${d.things}'),
                  ),
                  RecordColumn(
                    'Pieces',
                    width: 90,
                    end: true,
                    from: 860,
                    by: (d) => d.pieces,
                    cell: (_, d) => FigureCell(count(d.pieces)),
                  ),
                  RecordColumn(
                    'Who counted',
                    width: 150,
                    from: 940,
                    by: (d) => d.byName.toLowerCase(),
                    cell: (_, d) => TextCell(d.byName),
                  ),
                  RecordColumn(
                    'State',
                    width: 170,
                    by: (d) => stateOfDelivery(context, d)?.$1,
                    cell: (context, d) => switch (stateOfDelivery(context, d)) {
                      (final words, final color) => StatusBadge(
                        words,
                        color: color,
                      ),
                      null => const SizedBox.shrink(),
                    },
                  ),
                  if (seesPrices)
                    RecordColumn(
                      'Their bill',
                      width: 110,
                      end: true,
                      by: (d) => d.bill?.total,
                      cell: (_, d) => FigureCell(sum(d)),
                    ),
                ],
                card: (context, d) => RecordCard(
                  leading: LetterBlock(d.vendorName, size: 40),
                  title: d.vendorName.isEmpty ? 'Nobody written' : d.vendorName,
                  subtitle: facts(d),
                  amount: sum(d).isEmpty ? null : sum(d),
                  note: AppDates.time.format(d.at),
                  badges: [
                    if (stateOfDelivery(context, d) case (
                      final words,
                      final color,
                    ))
                      StatusBadge(words, color: color),
                  ],
                  onTap: () => openRecord(
                    context,
                    AppRoutes.goodsCame,
                    arguments: d.id,
                    id: d.id,
                  ),
                ),
              ),
            ),
    );
  }
}

/// A delivery that is still on this phone: it waits for the internet, or somebody
/// has to look at it.
class _WaitingCard extends StatelessWidget {
  const _WaitingCard({required this.waiting, required this.onDone});

  final WaitingGoods waiting;
  final VoidCallback onDone;

  Future<void> _throwAway(
    BuildContext context,
    GoodsInProvider provider,
  ) async {
    // The card is gone with the delivery.
    final app = Navigator.of(context).context;
    final products = context.read<ProductProvider>();
    final goods = waiting.goods;
    final keepIt = await provider.forget(goods.id);
    // The lists of this phone have counted these goods since they were typed.
    unawaited(
      products.refreshProductsByIds({
        for (final line in goods.lines)
          if (line.productId.isNotEmpty) line.productId,
      }),
    );
    if (!app.mounted) return;
    showUndoSnackBar(
      app,
      '${goods.things == 1 ? 'One thing is' : '${goods.things} things are'} '
      'thrown away',
      () => unawaited(keepIt()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<GoodsInProvider>();
    final goods = waiting.goods;
    final name = goods.vendorName.isEmpty ? 'A delivery' : goods.vendorName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RecordCard(
        leading: LetterBlock(name, size: 40),
        title: name,
        subtitle: waiting.needsAttention
            ? waiting.error
            : '${goods.things == 1 ? 'One thing waits' : '${goods.things} things wait'} '
                  'on this ${Desk.device(context)} for the internet.',
        badges: [
          StatusBadge(
            waiting.needsAttention ? 'Look at this' : 'Not sent yet',
            color: waiting.needsAttention
                ? AppTheme.danger(context)
                : AppTheme.warning(context),
          ),
        ],
        footer: waiting.needsAttention
            ? Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      try {
                        await provider.sendNow(goods.id, again: true);
                        onDone();
                      } catch (e) {
                        if (!context.mounted) return;
                        showErrorSnackBar(
                          context,
                          friendlyError(
                            e,
                            fallback: 'These goods could not go in.',
                          ),
                        );
                      }
                    },
                    child: const Text('Put it in as well'),
                  ),
                  TextButton(
                    onPressed: () => _throwAway(context, provider),
                    child: const Text('It is in already, throw it away'),
                  ),
                ],
              )
            : null,
      ),
    );
  }
}

class _OneDelivery extends StatefulWidget {
  const _OneDelivery(this.id);

  final String id;

  @override
  State<_OneDelivery> createState() => _OneDeliveryState();
}

class _OneDeliveryState extends State<_OneDelivery> {
  Delivery? _delivery;
  bool _gone = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final delivery = await context.read<GoodsInProvider>().service.book.read(
        widget.id,
      );
      if (!mounted) return;
      // Their bill can have been typed under Billing, for these goods.
      final bill = context.read<BillingProvider>().billOfDelivery(widget.id);
      setState(() {
        _delivery = bill == null || (delivery?.billId ?? '').isNotEmpty
            ? delivery
            : delivery?.copyWith(billId: bill.id);
        _gone = delivery == null;
      });
    } catch (_) {
      if (mounted) setState(() => _gone = true);
    }
  }

  Future<void> _takeBack({bool whatIsLeft = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final provider = context.read<GoodsInProvider>();
    final products = context.read<ProductProvider>();
    try {
      final back = await provider.takeBack(_delivery!, whatIsLeft: whatIsLeft);
      products
        ..applyStock(back.stock)
        ..applyFields(back.fields);
      if (!mounted) return;
      showSuccessSnackBar(
        context,
        back.sold.isEmpty
            ? 'Taken back. The stock is as it was.'
            : '${back.pieces} pieces went back.',
      );
      await _load();
    } on GoodsSoldException catch (e) {
      if (!mounted) return;
      if (e.left == 0) {
        showInfoSnackBar(context, 'All of it is sold already.');
      } else if (await showConfirmDialog(
        context,
        title: 'Some are sold already',
        message: '${e.message} The bill stays, so look at it afterwards.',
        confirmLabel: 'Take ${e.left} back',
        confirmColor: AppTheme.primary(context),
      )) {
        if (mounted) setState(() => _busy = false);
        await _takeBack(whatIsLeft: true);
      }
    } catch (e) {
      if (!mounted) return;
      showErrorSnackBar(
        context,
        friendlyError(e, fallback: 'These goods could not be taken back.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askTakeBack() async {
    final delivery = _delivery!;
    final pieces = piecesOf(delivery.putIn);
    final yes = await showConfirmDialog(
      context,
      title: 'Take it all back?',
      message: pieces == 0
          ? 'Nothing of it is in the stock, so only this paper goes.'
          : '${pieces == 1 ? 'One piece leaves' : '$pieces pieces leave'} the '
                'stock again. The buying prices'
                '${delivery.orderId.isEmpty ? '' : ' and the order'} are as they '
                'were before'
                '${delivery.billId.isEmpty ? '' : ', and the bill is cancelled'}'
                '.',
      confirmLabel: 'Take it back',
    );
    if (yes && mounted) await _takeBack();
  }

  Future<void> _tellSupplier() async {
    final delivery = _delivery!;
    final language = await whatsAppLanguage(context);
    if (language == null || !mounted) return;
    final products = context.read<ProductProvider>();
    final sent = await WhatsAppShare.shareText(
      phone:
          context
              .read<VendorProvider>()
              .vendors
              .where((v) => v.id == delivery.vendorId)
              .firstOrNull
              ?.phone ??
          '',
      message: goodsProblemsMessage(
        supplier: delivery.vendorName,
        shop: context.read<BillingSettingsProvider>().settings.businessName,
        lines: delivery.lines,
        billNumber: delivery.bill?.number ?? '',
        language: language,
        amount: (line, n) =>
            products.productById(line.productId)?.formatQuantity(n) ??
            '$n ${line.unit}',
      ),
    );
    if (!sent && mounted) showErrorSnackBar(context, 'WhatsApp did not open.');
  }

  @override
  Widget build(BuildContext context) {
    final delivery = _delivery;
    final user = context.watch<AuthProvider>().currentUser;
    final sees = user?.seesCosts ?? false;
    final symbol = Money.symbolOf(context);
    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      iconColor: AppTheme.successColor,
      title: delivery == null || delivery.vendorName.isEmpty
          ? 'Old deliveries'
          : delivery.vendorName,
      maxWidth: PageWidths.one,
      isLoading: delivery == null && !_gone,
      isEmpty: _gone,
      emptyState: const EmptyStateWidget(
        icon: Icons.local_shipping_rounded,
        title: 'This delivery is not here',
        subtitle: 'It may be from another shop, or there is no internet.',
      ),
      bottomNavigationBar: switch (_next(delivery, sees)) {
        final next? => BottomActionBar(
          child: ShimmerButton(label: next, onPressed: _goOn),
        ),
        null => null,
      },
      body: delivery == null
          ? const SizedBox.shrink()
          : _body(context, delivery, sees: sees, symbol: symbol),
    );
  }

  /// To the page for goods: to write what is left open, or to put it right.
  Future<void> _goOn() async {
    await Navigator.pushNamed(
      context,
      AppRoutes.goodsIn,
      arguments: GoodsInStart(
        deliveryId: widget.id,
        isAgain: _delivery!.takenBack,
      ),
    );
    if (mounted) await _load();
  }

  /// Their bill can be written down here. Not where the order has one already.
  bool _mayWriteBill(BuildContext context, Delivery delivery) {
    final user = context.read<AuthProvider>().currentUser;
    final order = delivery.orderId.isEmpty
        ? null
        : context.watch<PurchaseOrderProvider>().getOrderById(delivery.orderId);
    return delivery.waitsForBill &&
        !delivery.isOpen &&
        (order?.invoiceId ?? '').isEmpty &&
        context.watch<BillingSettingsProvider>().billingEnabled &&
        (user?.hasPermission(AppPermissions.createInvoices) ?? false);
  }

  /// What there is to do with it next, if anything.
  static String? _next(Delivery? delivery, bool seesPrices) => delivery == null
      ? null
      : delivery.takenBack
      ? (delivery.stayed > 0 ? null : 'Put it right, and in again')
      : !delivery.isOpen || !seesPrices
      ? null
      : delivery.pricesLeft
      ? 'Write the prices'
      : 'Finish it';

  Widget _body(
    BuildContext context,
    Delivery delivery, {
    required bool sees,
    required String symbol,
  }) {
    final state = stateOfDelivery(context, delivery);
    final bill = delivery.bill;
    final wrong = delivery.broken + delivery.missing > 0;
    final products = context.watch<ProductProvider>();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            LetterBlock(delivery.vendorName, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${delivery.things} ${delivery.things == 1 ? 'thing' : 'things'}'
                    '${sees && bill != null ? ', ${Money.short(symbol, bill.total)}' : ''}',
                    style: AppTheme.display(
                      20,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    [
                      AppDates.dayTime.format(delivery.at),
                      if (delivery.byName.isNotEmpty) delivery.byName,
                      if (delivery.place.isNotEmpty) delivery.place,
                      if (bill != null && bill.number.isNotEmpty)
                        'their bill ${bill.number}',
                    ].join(', '),
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (state != null) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: StatusBadge(state.$1, color: state.$2),
          ),
        ],
        const SizedBox(height: 16),
        GoodsRows(
          children: [
            for (final line in delivery.lines)
              _CameRow(
                line: line,
                product: products.productById(line.productId),
                symbol: symbol,
                seesPrices: sees,
                isBack: delivery.takenBack,
              ),
          ],
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            if (wrong && !delivery.takenBack)
              OutlinedButton.icon(
                onPressed: _tellSupplier,
                icon: const Icon(Icons.chat_rounded, size: 18),
                label: Text(
                  delivery.vendorName.isEmpty
                      ? 'Tell them on WhatsApp'
                      : 'Tell ${delivery.vendorName}',
                ),
              ),
            if (sees && _mayWriteBill(context, delivery))
              OutlinedButton.icon(
                onPressed: _goOn,
                icon: const Icon(Icons.receipt_rounded, size: 18),
                label: const Text('Write down their bill'),
              ),
            if (sees && delivery.billId.isNotEmpty)
              OutlinedButton(
                onPressed: () => Navigator.pushNamed(
                  context,
                  AppRoutes.invoiceDetail,
                  arguments: delivery.billId,
                ),
                child: const Text('Open the bill'),
              ),
            if (!delivery.takenBack)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.danger(context),
                ),
                onPressed: _busy ? null : _askTakeBack,
                child: Text(_busy ? 'Taking it back' : 'Take it all back'),
              ),
          ],
        ),
      ],
    );
  }
}

class _CameRow extends StatelessWidget {
  const _CameRow({
    required this.line,
    required this.product,
    required this.symbol,
    required this.seesPrices,
    required this.isBack,
  });

  final GoodsLine line;
  final ProductModel? product;
  final String symbol;
  final bool seesPrices;

  /// It is not in the stock any more.
  final bool isBack;

  @override
  Widget build(BuildContext context) {
    String count(int n) => product?.formatQuantity(n) ?? '$n ${line.unit}';
    final amount = line.amount;
    // Something that is in no list of products is not in the stock.
    final isIn = line.productId.isNotEmpty && !isBack;
    final facts = [
      if (line.productId.isEmpty) 'not in your list yet',
      if (seesPrices && amount != null && line.paid > 0)
        '${Money.short(symbol, GoodsSums.paise(amount / line.paid))} each',
      if (line.free > 0) '${count(line.free)} free',
      if (line.missing > 0) '${count(line.missing)} not here',
      if (line.broken > 0) '${count(line.broken)} broken',
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          ProductAvatar(
            look: product == null
                ? ProductLook.named(line.name)
                : ProductLook.of(product!),
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (facts.isNotEmpty)
                  Text(
                    facts,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textTer(context),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                isIn ? '+${count(line.good)}' : count(line.good),
                style: AppTheme.display(
                  16,
                  color: isIn
                      ? AppTheme.success(context)
                      : AppTheme.textSec(context),
                ),
              ),
              if (seesPrices && amount != null)
                Text(
                  Money.short(symbol, amount),
                  style: TextStyle(
                    fontSize: 13,
                    fontFeatures: AppTheme.tabular,
                    color: AppTheme.textSec(context),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
