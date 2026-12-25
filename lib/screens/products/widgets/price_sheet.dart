import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/next_price.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../services/change_book.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/old_packs.dart';
import '../../../utils/price_change.dart';
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';

/// Only a price: digits and at most two after the point.
final priceInput = FilteringTextInputFormatter.allow(
  RegExp(r'^\d{0,9}\.?\d{0,2}'),
);

/// The price in [box], or [was] when nobody touched it. ₹100 for a box of 12 is
/// 8.333333 a piece, of which the box shows 8.33: changing only the name of the
/// product used to change its price as well.
double typedPrice(TextEditingController box, double was) =>
    box.text == (was > 0 ? plainNumber(was) : '')
    ? was
    : double.tryParse(box.text) ?? 0;

/// What a shop earns on one piece, or what is wrong with the price.
class EarningsLine extends StatelessWidget {
  const EarningsLine({
    super.key,
    required this.price,
    required this.cost,
    this.mrp = 0,
    this.unit = '',
  });

  final double price;
  final double cost;
  final double mrp;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    // "Each pcs" is nobody's English.
    final each = unit.isEmpty || unit == 'pcs'
        ? ' on each one'
        : ' on each $unit';
    final (tone, text) = switch ((price, cost, mrp)) {
      (final p, _, final m) when m > 0 && p > m + 0.005 => (
        PosTone.danger,
        'This is more than the MRP of ${Money.short(symbol, m)}. '
            'Selling above MRP is not allowed.',
      ),
      (final p, final c, _) when p > 0 && c > 0 && p < c - 0.005 => (
        PosTone.warning,
        'You lose ${Money.short(symbol, c - p)}$each.',
      ),
      (final p, final c, _) when p > 0 && c > 0 => (
        PosTone.success,
        'You earn ${Money.short(symbol, p - c)}$each '
            '(${((p - c) / c * 100).round()}% on what you paid).',
      ),
      _ => (PosTone.info, ''),
    };
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      child: text.isEmpty
          ? const SizedBox(width: double.infinity)
          : PosNotice(text, tone: tone),
    );
  }
}

/// Changes selling price, buying price and MRP without opening the whole form.
Future<void> showPriceSheet(BuildContext context, ProductModel product) async {
  final saved = await showPosPanel<bool>(
    context,
    maxWidth: 440,
    builder: (_) => PriceSheet(product: product),
  );
  if (saved != true || !context.mounted) return;
  final next = context
      .read<ProductProvider>()
      .productById(product.id)
      ?.nextPrice;
  showSuccessSnackBar(
    context,
    next == null || next.since == product.nextPrice?.since
        ? 'Price saved'
        : 'Saved. We ask you when the old packs should be sold.',
  );
}

class PriceSheet extends StatefulWidget {
  const PriceSheet({super.key, required this.product});

  final ProductModel product;

  @override
  State<PriceSheet> createState() => _PriceSheetState();
}

class _PriceSheetState extends State<PriceSheet> {
  late final _price = TextEditingController(
    text: _start(widget.product.sellingPrice),
  );
  late final _cost = TextEditingController(
    text: _start(widget.product.costPrice),
  );
  late final _mrp = TextEditingController(text: _start(widget.product.mrp));
  bool _saving = false;
  String? _error;

  static String _start(double value) => value > 0 ? plainNumber(value) : '';
  static double _read(TextEditingController c) => double.tryParse(c.text) ?? 0;

  @override
  void dispose() {
    _price.dispose();
    _cost.dispose();
    _mrp.dispose();
    super.dispose();
  }

  /// What the new packs sell for, when the MRP that was typed is a higher one.
  /// Whoever sells at the MRP and writes only the new one means both.
  double get _forNewPacks {
    final p = widget.product;
    final typed = typedPrice(_price, p.sellingPrice);
    final mrp = _read(_mrp);
    final atMrp = p.mrp > 0 && (p.sellingPrice - p.mrp).abs() < 0.005;
    return atMrp && typed == p.sellingPrice && mrp > p.mrp + 0.005
        ? mrp
        : typed;
  }

  /// The new price is more than the packs on the shelf say.
  bool get _hasOldPacks =>
      _read(_mrp) > widget.product.mrp + 0.005 &&
      oldPacksWait(widget.product, _forNewPacks);

  /// The old packs are sold at the old price first. "Fix your list" asks when
  /// they should be gone.
  Future<void> _saveForLater() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final p = widget.product;
    final user = context.read<AuthProvider>().currentUser;
    final products = context.read<ProductProvider>();
    final cost = typedPrice(_cost, p.costPrice);
    final next = NextPrice(
      selling: _forNewPacks,
      mrp: _read(_mrp),
      old: p.shelfQuantity,
      since: DateTime.now(),
    );
    final done = await products.changeMany(
      kind: ChangeKind.prices,
      title: '${p.name}, new MRP after the old packs',
      productIds: [p.id],
      next: (_, _) => {
        NextPrice.field: next.toMap(),
        if (cost != p.costPrice) 'costPrice': cost,
      },
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (done != null) {
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _error = products.errorMessage ?? 'Could not save. Try again.';
    });
  }

  /// [selling] in place of the typed one.
  Future<void> _save([double? selling]) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final user = context.read<AuthProvider>().currentUser;
    final products = context.read<ProductProvider>();
    final saved = await products.updateProduct(
      widget.product.copyWith(
        sellingPrice:
            selling ?? typedPrice(_price, widget.product.sellingPrice),
        costPrice: typedPrice(_cost, widget.product.costPrice),
        mrp: typedPrice(_mrp, widget.product.mrp),
        updatedAt: DateTime.now(),
        updatedBy: user?.uid ?? '',
        updatedByName: user?.name ?? '',
      ),
      original: widget.product,
    );
    if (!mounted) return;
    if (saved) {
      HapticFeedback.mediumImpact();
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _error = products.errorMessage ?? 'Could not save. Try again.';
    });
  }

  /// In place of "Save": the shelf still has packs that say less.
  Widget _oldPacks(BuildContext context, String symbol) {
    final p = widget.product;
    final next = Money.short(symbol, _forNewPacks);
    final typed = typedPrice(_price, p.sellingPrice);
    const tall = Size(double.infinity, 50);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'You still have ${p.formatQuantity(p.shelfQuantity)} with '
          '${Money.short(symbol, p.mrp)} on the pack.',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            height: 1.35,
            color: AppTheme.textPri(context),
          ),
        ),
        const SizedBox(height: 10),
        FilledButton(
          key: const Key('price-old-first'),
          style: FilledButton.styleFrom(minimumSize: tall),
          onPressed: _saveForLater,
          child: Text('Sell those first, then $next'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('price-for-all'),
          style: OutlinedButton.styleFrom(minimumSize: tall),
          onPressed: () => _save(_forNewPacks),
          child: Text('$next for all, from now'),
        ),
        // The new MRP changes nothing for whoever goes on selling for less.
        if (typed != _forNewPacks)
          TextButton(
            onPressed: _save,
            child: Text('Go on selling at ${Money.short(symbol, typed)}'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final symbol = Money.symbolOf(context);
    // Ideas and earnings would tell what was paid, too.
    final costs = context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final cost = costs ? _read(_cost) : 0.0;
    final ideas = priceIdeas(cost, mrp: _read(_mrp));
    return PosPanel(
      title: 'Change price',
      footer: _hasOldPacks && !_saving
          ? _oldPacks(context, symbol)
          : SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('price-save'),
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : const Text('Save price'),
              ),
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ProductAvatar.of(widget.product, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          MoneyField(
            fieldKey: const Key('price-selling'),
            controller: _price,
            label: 'You sell at',
            symbol: symbol,
            large: true,
            autofocus: true,
            onChanged: () => setState(() {}),
            onSubmitted: _hasOldPacks ? null : _save,
          ),
          ComingAndGoing(
            children: [
              if (ideas.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final idea in ideas)
                      PosChoice(
                        label: idea == _read(_mrp)
                            ? 'MRP ${Money.short(symbol, idea)}'
                            : Money.short(symbol, idea),
                        selected: _read(_price) == idea,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() => _price.text = plainNumber(idea));
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (costs) ...[
                Expanded(
                  child: MoneyField(
                    fieldKey: const Key('price-cost'),
                    controller: _cost,
                    label: 'You buy at',
                    symbol: symbol,
                    onChanged: () => setState(() {}),
                    onSubmitted: _hasOldPacks ? null : _save,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: MoneyField(
                  fieldKey: const Key('price-mrp'),
                  controller: _mrp,
                  label: 'MRP on the pack',
                  symbol: symbol,
                  onChanged: () => setState(() {}),
                  onSubmitted: _hasOldPacks ? null : _save,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          EarningsLine(
            price: _read(_price),
            cost: cost,
            mrp: _read(_mrp),
            unit: widget.product.baseUnit,
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            PosNotice(_error!, tone: PosTone.danger),
          ],
        ],
      ),
    );
  }
}

/// Room for lines that come and go while a price is typed.
///
/// It is always there, also when empty. On the web with a screen reader on, a
/// line that appears next to a box makes the browser take the box out and put it
/// back, and the cursor is gone: 543 was saved as 5.
class ComingAndGoing extends StatelessWidget {
  const ComingAndGoing({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      // Never nothing at all: a node with no size is left out.
      children: [const SizedBox(height: 1), ...children],
    ),
  );
}

/// An amount of money, with the shop's own currency sign in front.
class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.label,
    required this.symbol,
    this.large = false,
    this.autofocus = false,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction = TextInputAction.done,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final String label;
  final String symbol;
  final bool large;
  final bool autofocus;
  final FocusNode? focusNode;
  final VoidCallback? onChanged;
  final VoidCallback? onSubmitted;
  final TextInputAction textInputAction;

  @override
  Widget build(BuildContext context) => TextField(
    key: fieldKey,
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    textInputAction: textInputAction,
    inputFormatters: [priceInput],
    onChanged: (_) => onChanged?.call(),
    onSubmitted: (_) => onSubmitted?.call(),
    style: TextStyle(
      fontSize: large ? 28 : 16,
      fontWeight: FontWeight.w700,
      fontFeatures: AppTheme.tabular,
      color: AppTheme.textPri(context),
    ),
    decoration: InputDecoration(
      labelText: label,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: '0',
      // Light, or an empty box looks as if somebody wrote a nought.
      hintStyle: TextStyle(
        fontSize: large ? 28 : 16,
        fontWeight: FontWeight.w400,
        color: AppTheme.textTer(context).withValues(alpha: 0.6),
      ),
      prefixText: '$symbol ',
      prefixStyle: TextStyle(
        fontSize: large ? 28 : 16,
        fontWeight: FontWeight.w600,
        color: AppTheme.textTer(context),
      ),
    ),
  );
}
