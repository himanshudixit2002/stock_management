import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/goods_in.dart';
import '../../../models/product_model.dart';
import '../../../models/user_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/billing_settings_provider.dart';
import '../../../providers/goods_in_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/vendor_provider.dart';
import '../../../services/goods_in_service.dart';
import '../../../services/goods_sums.dart';
import '../../../services/new_prices.dart';
import '../../../utils/currency.dart';
import '../../../utils/desk.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/goods_message.dart';
import '../../../utils/product_look.dart';
import '../../../utils/whatsapp_share.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/app_bar_title_row.dart';
import '../../../widgets/page_scaffold.dart';
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';
import '../../returns/widgets/back_with_van.dart';
import '../goods_in_screen.dart';
import 'goods_rows.dart';
import 'van_and_shelf.dart';

/// It is in. What that changed in the shop, and the few things worth doing while
/// the van is still there.
class GoodsDoneView extends StatefulWidget {
  const GoodsDoneView({
    super.key,
    required this.done,
    required this.onTakenBack,
    required this.onAnother,
  });

  final GoodsDone done;

  /// Not all of it when some was sold. Then the rest is no list to put in again.
  final void Function({required bool allOfIt}) onTakenBack;
  final VoidCallback onAnother;

  @override
  State<GoodsDoneView> createState() => _GoodsDoneViewState();
}

class _GoodsDoneViewState extends State<GoodsDoneView> {
  GoodsIn get goods => widget.done.goods;
  bool _leaving = false;
  bool _busy = false;
  late final List<NewPrice> _prices = newPrices(goods, widget.done.before);
  late final List<WithoutPrice> _priceless = withoutSellingPrice(
    goods,
    widget.done.before,
  );

  /// Selling prices that were chosen here, by product.
  final _chosen = <String, double>{};

  /// Typed, and nobody has said Enter. Whoever leaves the page meant it as well.
  final _typed = <String, WithoutPrice>{};
  final _typedAs = <String, double>{};
  late final ProductProvider _products;
  late final UserModel _user;

  @override
  void initState() {
    super.initState();
    _products = context.read<ProductProvider>();
    _user = context.read<AuthProvider>().currentUser!;
    // The tempo is seen with the goods on the shelf once, and then it goes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _leaving = true);
    });
  }

  @override
  void dispose() {
    for (final MapEntry(key: id, value: thing) in _typed.entries) {
      unawaited(_save(id, thing.name, _typedAs[id]!));
    }
    super.dispose();
  }

  /// Things of which there was nothing left to sell.
  List<ProductModel> get _backAgain => [
    for (final product in widget.done.before.values)
      if (product.isOutOfStock &&
          goods.lines.any((l) => l.productId == product.id && l.good > 0))
        product,
  ];

  Future<void> _takeBack({bool whatIsLeft = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final provider = context.read<GoodsInProvider>();
    final products = context.read<ProductProvider>();
    try {
      final problem = await _tryBack(provider, products, whatIsLeft);
      if (!mounted) return;
      setState(() => _busy = false);
      if (problem != null) {
        showErrorSnackBar(context, problem);
        return;
      }
      widget.onTakenBack(allOfIt: !whatIsLeft);
    } on GoodsSoldException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.left == 0) {
        showInfoSnackBar(context, 'All of it is sold already.');
        return;
      }
      final yes = await showConfirmDialog(
        context,
        title: 'Some are sold already',
        message: '${e.message} The bill stays, so look at it afterwards.',
        confirmLabel: 'Take ${e.left} back',
        confirmColor: AppTheme.primary(context),
      );
      if (yes && mounted) await _takeBack(whatIsLeft: true);
    }
  }

  Future<String?> _tryBack(
    GoodsInProvider provider,
    ProductProvider products,
    bool whatIsLeft,
  ) => takeBackNow(provider, products, widget.done, whatIsLeft: whatIsLeft);

  Future<void> _tellSupplier() async {
    final language = await whatsAppLanguage(context);
    if (language == null || !mounted) return;
    final phone =
        context
            .read<VendorProvider>()
            .vendors
            .where((v) => v.id == goods.vendorId)
            .firstOrNull
            ?.phone ??
        '';
    final sent = await WhatsAppShare.shareText(
      phone: phone,
      message: goodsProblemsMessage(
        supplier: goods.vendorName,
        shop: context.read<BillingSettingsProvider>().settings.businessName,
        lines: goods.lines,
        billNumber: goods.bill?.number ?? '',
        language: language,
        amount: (line, n) =>
            widget.done.before[line.productId]?.formatQuantity(n) ??
            '$n ${line.unit}',
      ),
    );
    if (!sent && mounted) showErrorSnackBar(context, 'WhatsApp did not open.');
  }

  Future<bool> _save(String id, String name, double next) async =>
      await _products.changeMany(
        kind: 'prices',
        title: 'New price for $name',
        productIds: [id],
        next: (_, _) => {'sellingPrice': next},
        userId: _user.uid,
        userName: _user.name,
      ) !=
      null;

  Future<void> _sellAt(String id, String name, double next) async {
    _typed.remove(id);
    setState(() => _chosen[id] = next);
    if (!await _save(id, name, next) && mounted) {
      setState(() => _chosen.remove(id));
      showErrorSnackBar(context, 'The price could not be changed. Try again.');
    }
  }

  void _type(WithoutPrice thing, double price) {
    if (price <= 0) {
      _typed.remove(thing.id);
      return;
    }
    _typed[thing.id] = thing;
    _typedAs[thing.id] = price;
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final symbol = Money.symbolOf(context);
    final again = _backAgain;
    final mayPrice = user?.hasPermission(AppPermissions.editProducts) ?? false;
    final wrong = goods.broken + goods.missing;
    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const AppBarTitleRow(
          icon: Icons.local_shipping_rounded,
          color: AppTheme.successColor,
          title: 'Goods came in',
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  children: [
                    VanAndShelf(
                      things: _shelf,
                      letter: goods.vendorName,
                      leaving: _leaving,
                    ),
                    const SizedBox(height: 18),
                    Semantics(
                      container: true,
                      header: true,
                      liveRegion: true,
                      child: Text(
                        _headline,
                        style: AppTheme.display(
                          28,
                          color: AppTheme.textPri(context),
                          height: 1.15,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _facts(symbol),
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.45,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                    if (widget.done.isWaiting) ...[
                      const SizedBox(height: 12),
                      PosNotice(
                        'There is no internet. It is safe on this '
                        '${Desk.device(context)} and goes in by itself when the '
                        'internet is back.',
                        tone: PosTone.warning,
                      ),
                    ],
                    ?_leftOut(context),
                    if (again.isNotEmpty) ...[
                      _title(context, 'Back on the shelf'),
                      _toysOf(context, again),
                    ],
                    if (wrong > 0) ...[
                      _title(context, 'Not all was right'),
                      GoodsRows(
                        children: [
                          for (final line in goods.lines)
                            if (line.broken + line.missing > 0)
                              _WrongRow(
                                line: line,
                                product: widget.done.before[line.productId],
                              ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: _tellSupplier,
                          icon: const Icon(Icons.chat_rounded, size: 18),
                          label: Text(
                            goods.vendorName.isEmpty
                                ? 'Tell them on WhatsApp'
                                : 'Tell ${goods.vendorName}',
                          ),
                        ),
                      ),
                      if (!widget.done.isWaiting)
                        BackWithVan(
                          supplierId: goods.vendorId,
                          padding: const EdgeInsets.only(top: 12),
                        ),
                    ],
                    if (_priceless.isNotEmpty &&
                        mayPrice &&
                        !widget.done.isWaiting) ...[
                      _title(
                        context,
                        _priceless.length == 1
                            ? 'What do you sell it for?'
                            : 'What do you sell them for?',
                      ),
                      GoodsRows(
                        children: [
                          for (final thing in _priceless)
                            _PricelessRow(
                              thing: thing,
                              symbol: symbol,
                              seesCost: user?.seesCosts ?? false,
                              chosen: _chosen[thing.id],
                              onTyped: (price) => _type(thing, price),
                              onSellAt: (price) =>
                                  _sellAt(thing.id, thing.name, price),
                            ),
                        ],
                      ),
                    ],
                    if (_prices.isNotEmpty) ...[
                      _title(context, 'They cost something else now'),
                      for (final price in _prices)
                        _PriceCard(
                          price: price,
                          symbol: symbol,
                          mayChange: mayPrice && !widget.done.isWaiting,
                          chosen: _chosen[price.product.id],
                          onSellAt: (next) => _sellAt(
                            price.product.id,
                            price.product.name,
                            next,
                          ),
                        ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: _busy ? null : widget.onAnother,
                          child: const Text('Another delivery'),
                        ),
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.danger(context),
                          ),
                          onPressed: _busy ? null : _takeBack,
                          child: Text(
                            _busy ? 'Taking it back' : 'Take it all back',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: ShimmerButton(
                    label: 'Done',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// What stands in the stock now. Something that is in no list of products yet is
  /// only written down.
  List<GoodsLine> get _in => [
    for (final line in goods.lines)
      if (line.productId.isNotEmpty) line,
  ];
  List<GoodsLine> get _notes => [
    for (final line in goods.lines)
      if (line.productId.isEmpty) line,
  ];

  bool get _mayAdd =>
      context.read<AuthProvider>().currentUser?.hasPermission(
        AppPermissions.addProducts,
      ) ??
      false;

  String get _headline {
    final n = {for (final line in _in) line.productId}.length;
    if (n == 0) return 'It is written down.';
    final what = n == 1 ? '1 thing is' : '$n things are';
    return widget.done.isWaiting
        ? '$what on this ${Desk.device(context)}.'
        : '$what in.';
  }

  String _facts(String symbol) {
    final took = widget.done.took;
    final bill = widget.done.result?.bill;
    final owes = bill?.amountDue ?? 0;
    final name = goods.vendorName.isEmpty ? 'them' : goods.vendorName;
    final pieces = _in.fold(0, (sum, line) => sum + line.good);
    final notes = _notes.map((line) => line.name).join(', ');
    return [
      if (pieces > 0)
        '${pieces == 1 ? 'One piece' : '${Money.number(pieces, symbol: symbol, decimals: 0)} pieces'} on the shelf'
            '${took == null || took.inSeconds < 20
                ? ''
                : took.inMinutes < 1
                ? ', in ${took.inSeconds} seconds'
                : took.inMinutes == 1
                ? ', in a minute'
                : ', in ${took.inMinutes} minutes'}.',
      if (bill != null)
        owes > 0
            ? 'You owe $name ${Money.short(symbol, owes)} for it.'
            : 'It is paid.',
      // Whoever may add products finds the question on their own list.
      if (notes.isNotEmpty && _mayAdd)
        '$notes ${_notes.length == 1 ? 'is' : 'are'} not in your products yet. '
            'You find ${_notes.length == 1 ? 'it' : 'them'} under "Goods that '
            'came".'
      else if (notes.isNotEmpty)
        '$notes ${_notes.length == 1 ? 'is' : 'are'} not in your products yet, so '
            '${_notes.length == 1 ? 'it does' : 'they do'} not count. '
            '${context.read<AuthProvider>().askOwner}.',
      if (goods.pricesLeft)
        'The owner writes the prices later.'
      else if (widget.done.result?.billLeft ?? false)
        'The bill is not made yet. The owner finds it on their list.',
    ].join(' ');
  }

  Widget? _leftOut(BuildContext context) {
    final out = widget.done.result?.leftOut ?? const [];
    if (out.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: PosNotice(
        '${out.map((l) => l.name).join(', ')} could not go in, because it is not '
        'in your products any more.',
        tone: PosTone.warning,
      ),
    );
  }

  Widget _title(BuildContext context, String words) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 22, 0, 10),
    child: Semantics(
      container: true,
      header: true,
      child: Text(words, style: Theme.of(context).textTheme.titleLarge),
    ),
  );

  Widget _toysOf(BuildContext context, List<ProductModel> products) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      for (final product in products.take(12))
        SizedBox(
          width: 92,
          child: Column(
            children: [
              ProductAvatar.of(product, size: 56),
              const SizedBox(height: 4),
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.25,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
          ),
        ),
    ],
  );

  List<OnShelf> get _shelf => [
    for (final line in goods.lines.reversed)
      if (line.good > 0)
        if (_lookOf(line) case final look)
          (
            id: '${line.productId}${line.name}',
            toy: look.toy,
            letter: look.letter,
            paint: look.paint,
          ),
  ];

  ProductLook _lookOf(GoodsLine line) =>
      switch (widget.done.before[line.productId]) {
        final product? => ProductLook.of(product),
        null => ProductLook.named(line.name),
      };
}

class _WrongRow extends StatelessWidget {
  const _WrongRow({required this.line, required this.product});

  final GoodsLine line;
  final ProductModel? product;

  @override
  Widget build(BuildContext context) {
    String count(int n) => product?.formatQuantity(n) ?? '$n ${line.unit}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          ProductAvatar(
            look: product == null
                ? ProductLook.named(line.name)
                : ProductLook.of(product!),
            size: 38,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              line.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            [
              if (line.missing > 0) '${count(line.missing)} not here',
              if (line.broken > 0) '${count(line.broken)} broken',
            ].join('\n'),
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: line.broken > 0
                  ? AppTheme.danger(context)
                  : AppTheme.warning(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Haldiram bhujia, bought at ₹40", and a field for what it is sold for.
class _PricelessRow extends StatefulWidget {
  const _PricelessRow({
    required this.thing,
    required this.symbol,
    required this.seesCost,
    required this.chosen,
    required this.onTyped,
    required this.onSellAt,
  });

  final WithoutPrice thing;
  final String symbol;
  final bool seesCost;
  final double? chosen;
  final ValueChanged<double> onTyped;
  final ValueChanged<double> onSellAt;

  @override
  State<_PricelessRow> createState() => _PricelessRowState();
}

class _PricelessRowState extends State<_PricelessRow> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  double get _price => double.tryParse(_text.text.trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    final thing = widget.thing;
    String money(double value) => Money.short(widget.symbol, value);
    final cost = widget.seesCost ? thing.cost : 0.0;
    final sells = widget.chosen ?? _price;
    final earns = GoodsSums.paise(sells - cost);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          ProductAvatar(
            look: thing.product == null
                ? ProductLook.named(thing.name)
                : ProductLook.of(thing.product!),
            size: 40,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  thing.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  [
                    if (cost > 0) 'bought at ${money(cost)}',
                    if (cost > 0 && sells > 0)
                      earns < 0
                          ? 'you lose ${money(-earns)}'
                          : 'you earn ${money(earns)}',
                    if (thing.mrp > 0) 'MRP ${money(thing.mrp)}',
                  ].join(', '),
                  style: TextStyle(
                    fontSize: 13,
                    color: cost > 0 && sells > 0 && earns < 0
                        ? AppTheme.danger(context)
                        : AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (widget.chosen case final chosen?)
            Text(
              money(chosen),
              style: AppTheme.display(18, color: AppTheme.success(context)),
            )
          else
            SizedBox(
              width: 104,
              child: TextField(
                key: ValueKey('sell-${thing.id}'),
                controller: _text,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                textAlign: TextAlign.end,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                decoration: InputDecoration(
                  hintText: 'Sell at',
                  prefixText: '${widget.symbol} ',
                  isDense: true,
                ),
                onChanged: (_) {
                  setState(() {});
                  widget.onTyped(_price);
                },
                onSubmitted: (_) {
                  if (_price > 0) widget.onSellAt(_price);
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// "You bought at ₹12, now ₹12.50. You sell at ₹14 and earn ₹1.50." with a few
/// other prices to tap. Nothing changes without a tap.
class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.price,
    required this.symbol,
    required this.mayChange,
    required this.chosen,
    required this.onSellAt,
  });

  final NewPrice price;
  final String symbol;
  final bool mayChange;
  final double? chosen;
  final ValueChanged<double> onSellAt;

  @override
  Widget build(BuildContext context) {
    String money(double value) => Money.short(symbol, GoodsSums.paise(value));
    final sells = chosen ?? price.sells;
    final earns = GoodsSums.paise(sells - price.now);
    final dearer = price.now > price.was;
    final words = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProductAvatar.of(price.product, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      price.product.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: 'Bought at ${money(price.was)}, now '),
                          TextSpan(
                            text: money(price.now),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: dearer
                                  ? AppTheme.warning(context)
                                  : AppTheme.success(context),
                            ),
                          ),
                          TextSpan(
                            text: earns < 0
                                ? '. Sold at ${money(sells)} you lose '
                                      '${money(-earns)} on each.'
                                : '. Sold at ${money(sells)} you earn '
                                      '${money(earns)}. It was '
                                      '${money(price.earned)}.',
                          ),
                        ],
                      ),
                      style: words,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (mayChange) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                PosChoice(
                  label: 'Keep ${money(price.sells)}',
                  selected: sells == price.sells,
                  onTap: () => chosen == null ? null : onSellAt(price.sells),
                ),
                for (final idea in price.ideas)
                  PosChoice(
                    label: idea == price.product.mrp
                        ? 'MRP ${money(idea)}'
                        : money(idea),
                    selected: sells == idea,
                    onTap: () => onSellAt(idea),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}
