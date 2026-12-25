import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../utils/currency.dart';
import '../../../utils/price_change.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/goods_table.dart' show ScanCatcher;
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart' show plainNumber;
import 'price_sheet.dart' show MoneyField, priceInput;

/// What one should know about the new price of [p], in words, and whether it is
/// something to look at.
(String, Color?) priceNote(
  BuildContext context,
  PricePlan plan,
  ProductModel p,
  NewPrice price,
  String symbol,
) {
  String money(double sum) => Money.short(symbol, sum);
  final amber = AppTheme.warning(context);
  if (plan.leftOut.contains(p.id)) return ('Stays as it is', null);
  final by = plan.percent ? '${plainNumber(plan.amount)}%' : money(plan.amount);
  final note = switch (price.note) {
    PriceNote.aboveMrp => (
      'More than the MRP of ${money(p.mrp)}',
      AppTheme.danger(context),
    ),
    PriceNote.farOff => (
      'Much ${price.next < price.now ? 'less' : 'more'} than '
          '${money(price.now)}. Is it right?',
      AppTheme.danger(context),
    ),
    PriceNote.belowCost => (
      'Less than the ${money(p.costPrice)} you paid',
      AppTheme.danger(context),
    ),
    PriceNote.stopsAtMrp => (
      price.changes
          ? 'Stops at the MRP of ${money(p.mrp)}'
          : 'Is at the MRP of ${money(p.mrp)} already',
      amber,
    ),
    PriceNote.nothingLeft => ('Nothing would be left of it', amber),
    PriceNote.tooSmall => (
      'Stays the same, $by is less than ${money(plan.rounding == PriceRounding.none ? .01 : plan.rounding.step)}',
      amber,
    ),
    PriceNote.noPrice => ('Has no price yet', amber),
    PriceNote.jumps => (
      'That is ${((price.next - price.now).abs() / price.now * 100).round()}%, '
          'because it is made round',
      amber,
    ),
    null => ('', null),
  };
  if (note.$1.isNotEmpty) return note;
  if (plan.field == PriceField.mrp && price.changes) {
    final selling = plan.sellingWith(p, price.next);
    if ((selling - p.sellingPrice).abs() >= 0.005) {
      return ('You sell it at ${money(selling)} then', null);
    }
    if (p.hasPrice) return ('You sell it at ${money(p.sellingPrice)}', null);
  }
  return ('', null);
}

/// One product whose price changes, on a phone. A tap opens it, to write another
/// price or to leave this one out.
class PriceLine extends StatelessWidget {
  const PriceLine({
    super.key,
    required this.product,
    required this.plan,
    required this.price,
    required this.symbol,
    required this.open,
    required this.controller,
    required this.focus,
    required this.last,
    required this.onOpen,
    required this.onTyped,
    required this.onLeave,
    required this.onMrpToo,
    required this.onNext,
  });

  final ProductModel product;
  final PricePlan plan;
  final NewPrice price;
  final String symbol;
  final bool open;
  final TextEditingController controller;
  final FocusNode focus;

  /// Nothing comes after it: the button closes it.
  final bool last;
  final VoidCallback onOpen;
  final VoidCallback onTyped;

  /// Leaves this one as it is, or takes it in again.
  final VoidCallback onLeave;

  /// The MRP is the price that was typed.
  final VoidCallback onMrpToo;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final (note, tone) = priceNote(context, plan, product, price, symbol);
    final out = plan.leftOut.contains(product.id);
    final typed = plan.typed.containsKey(product.id);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        border: open
            ? Border.all(color: AppTheme.primary(context), width: 2)
            : null,
      ),
      child: GlassCard(
        onTap: open ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  ProductAvatar.of(product, size: 40),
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
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            note,
                            style: TextStyle(
                              fontSize: 12.5,
                              height: 1.3,
                              fontWeight: tone == null
                                  ? FontWeight.w400
                                  : FontWeight.w600,
                              color: tone ?? AppTheme.textSec(context),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  BeforeAfter(price: price, symbol: symbol),
                ],
              ),
              if (open) ...[
                const SizedBox(height: 14),
                MoneyField(
                  fieldKey: Key('price-of-${product.id}'),
                  controller: controller,
                  focusNode: focus,
                  label: switch (plan.field) {
                    PriceField.selling => 'New selling price',
                    PriceField.cost => 'New buying price',
                    PriceField.mrp => 'MRP on the new pack',
                  },
                  symbol: symbol,
                  large: true,
                  textInputAction: last
                      ? TextInputAction.done
                      : TextInputAction.next,
                  onChanged: onTyped,
                  onSubmitted: onNext,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        children: [
                          if (price.note == PriceNote.aboveMrp)
                            TextButton(
                              style: _small,
                              onPressed: onMrpToo,
                              child: Text(
                                'The MRP is '
                                '${Money.short(symbol, plan.typed[product.id]!)} '
                                'now too',
                              ),
                            )
                          else if (out || typed || price.changes)
                            TextButton(
                              style: _small,
                              onPressed: onLeave,
                              child: Text(
                                out
                                    ? 'Change it after all'
                                    : price.now > 0
                                    ? 'Leave it at '
                                          '${Money.short(symbol, price.now)}'
                                    : 'Leave it as it is',
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(84, 46),
                      ),
                      onPressed: onNext,
                      child: Text(last ? 'Done' : 'Next', maxLines: 1),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static final _small = TextButton.styleFrom(
    minimumSize: const Size(0, 46),
    padding: const EdgeInsets.symmetric(horizontal: 10),
  );
}

/// "₹10 → ₹11", or only "₹10" for what stays.
class BeforeAfter extends StatelessWidget {
  const BeforeAfter({super.key, required this.price, required this.symbol});

  final NewPrice price;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final before = Text(
      price.now > 0 ? Money.short(symbol, price.now) : '–',
      style: TextStyle(
        fontSize: price.changes ? 13 : 15,
        fontWeight: price.changes ? FontWeight.w500 : FontWeight.w600,
        fontFeatures: AppTheme.tabular,
        color: AppTheme.textTer(context),
      ),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * .4,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            before,
            if (price.changes) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 15,
                  color: AppTheme.iconMute(context),
                ),
              ),
              AnimatedSwitcher(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                child: Text(
                  Money.short(symbol, price.next),
                  key: ValueKey(price.next),
                  style: AppTheme.display(
                    17,
                    weight: FontWeight.w700,
                    color: AppTheme.primaryText(context),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The same lines as a table to type in, on a computer: a price, Enter, the next
/// one. Take the tick away, and a product stays as it is.
class PriceTable extends StatelessWidget {
  const PriceTable({
    super.key,
    required this.products,
    required this.plan,
    required this.priceOf,
    required this.symbol,
    required this.textOf,
    required this.focusOf,
    required this.scroll,
    required this.onTyped,
    required this.onLeave,
    required this.onMrpToo,
    required this.onDone,
    required this.onCode,
  });

  final List<ProductModel> products;
  final PricePlan plan;
  final NewPrice Function(ProductModel p) priceOf;
  final String symbol;
  final TextEditingController Function(ProductModel p) textOf;
  final FocusNode Function(ProductModel p) focusOf;
  final ScrollController scroll;
  final ValueChanged<ProductModel> onTyped;
  final ValueChanged<ProductModel> onLeave;
  final ValueChanged<ProductModel> onMrpToo;

  /// Enter was pressed in this line.
  final ValueChanged<int> onDone;

  /// A scanner typed a code into a price.
  final ValueChanged<String> onCode;

  static double rowHeight(BuildContext context) =>
      58 * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final withMrp =
          plan.field != PriceField.mrp &&
          box.maxWidth >= 620 &&
          products.any((p) => p.mrp > 0);
      Text title(String words) => Text(
        words,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppTheme.textTer(context),
        ),
      );
      final height = (44 + products.length * rowHeight(context)).clamp(
        0.0,
        box.maxHeight,
      );
      return Align(
        alignment: Alignment.topCenter,
        child: Container(
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppTheme.card(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            border: Border.all(color: AppTheme.dividerC(context)),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                Container(
                  height: 42,
                  padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
                  decoration: BoxDecoration(
                    color: AppTheme.surface(context),
                    border: Border(
                      bottom: BorderSide(color: AppTheme.dividerC(context)),
                    ),
                  ),
                  child: _Cells(
                    tick: const SizedBox.shrink(),
                    name: title('Product'),
                    mrp: withMrp ? title('MRP') : null,
                    now: title('Now'),
                    next: title(
                      plan.field == PriceField.mrp ? 'New MRP' : 'New price',
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: products.length,
                    itemExtent: rowHeight(context),
                    itemBuilder: (context, i) {
                      final p = products[i];
                      return _PriceRow(
                        key: ValueKey(p.id),
                        product: p,
                        plan: plan,
                        price: priceOf(p),
                        symbol: symbol,
                        withMrp: withMrp,
                        controller: textOf(p),
                        focus: focusOf(p),
                        last: i == products.length - 1,
                        onTyped: () => onTyped(p),
                        onLeave: () => onLeave(p),
                        onMrpToo: () => onMrpToo(p),
                        onDone: () => onDone(i),
                        onCode: onCode,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _Cells extends StatelessWidget {
  const _Cells({
    required this.tick,
    required this.name,
    required this.mrp,
    required this.now,
    required this.next,
  });

  final Widget tick;
  final Widget name;
  final Widget? mrp;
  final Widget now;
  final Widget next;

  @override
  Widget build(BuildContext context) {
    final letters = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);
    Widget end(double width, Widget child) => SizedBox(
      width: width * letters,
      child: Align(alignment: Alignment.centerRight, child: child),
    );
    return Row(
      children: [
        SizedBox(width: 42, child: tick),
        Expanded(child: name),
        if (mrp case final mrp?) ...[const SizedBox(width: 12), end(76, mrp)],
        const SizedBox(width: 12),
        end(80, now),
        const SizedBox(width: 14),
        end(128, next),
      ],
    );
  }
}

class _PriceRow extends StatefulWidget {
  const _PriceRow({
    super.key,
    required this.product,
    required this.plan,
    required this.price,
    required this.symbol,
    required this.withMrp,
    required this.controller,
    required this.focus,
    required this.last,
    required this.onTyped,
    required this.onLeave,
    required this.onMrpToo,
    required this.onDone,
    required this.onCode,
  });

  final ProductModel product;
  final PricePlan plan;
  final NewPrice price;
  final String symbol;
  final bool withMrp;
  final TextEditingController controller;
  final FocusNode focus;
  final bool last;
  final VoidCallback onTyped;
  final VoidCallback onLeave;
  final VoidCallback onMrpToo;
  final VoidCallback onDone;
  final ValueChanged<String> onCode;

  @override
  State<_PriceRow> createState() => _PriceRowState();
}

class _PriceRowState extends State<_PriceRow> {
  final _scan = ScanCatcher();

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_mark);
  }

  @override
  void didUpdateWidget(_PriceRow old) {
    super.didUpdateWidget(old);
    if (old.focus == widget.focus) return;
    old.focus.removeListener(_mark);
    widget.focus.addListener(_mark);
  }

  @override
  void dispose() {
    widget.focus.removeListener(_mark);
    super.dispose();
  }

  /// Coming to a price marks it, so that typing replaces it.
  void _mark() {
    if (widget.focus.hasFocus) {
      _scan.begin(widget.controller.text);
      widget.controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.controller.text.length,
      );
    }
    if (mounted) setState(() {});
  }

  void _done() {
    final code = _scan.caught;
    if (code == null) return widget.onDone();
    _scan.begin(widget.controller.text);
    widget.onCode(code);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final price = widget.price;
    final symbol = widget.symbol;
    final (note, tone) = priceNote(context, widget.plan, p, price, symbol);
    final figure = TextStyle(
      fontSize: 14,
      fontFeatures: AppTheme.tabular,
      color: AppTheme.textSec(context),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 0, 16, 0),
      decoration: BoxDecoration(
        color: widget.focus.hasFocus ? AppTheme.primaryTint(context) : null,
        border: Border(
          bottom: widget.last
              ? BorderSide.none
              : BorderSide(color: AppTheme.dividerC(context)),
        ),
      ),
      child: _Cells(
        // Tab goes from price to price.
        tick: ExcludeFocus(
          child: Checkbox(
            value: !widget.plan.leftOut.contains(p.id),
            semanticLabel: 'Change ${p.name}',
            onChanged: (_) => widget.onLeave(),
          ),
        ),
        name: Row(
          children: [
            ProductAvatar.of(p, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.name,
                    maxLines: note.isEmpty ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.25,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (price.note == PriceNote.aboveMrp)
                    ExcludeFocus(
                      child: InkWell(
                        onTap: widget.onMrpToo,
                        child: Text(
                          'More than the MRP. The MRP is '
                          '${Money.short(symbol, widget.plan.typed[p.id]!)} '
                          'now too',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                            color: AppTheme.danger(context),
                          ),
                        ),
                      ),
                    )
                  else if (note.isNotEmpty)
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: tone ?? AppTheme.textTer(context),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        mrp: widget.withMrp
            ? Text(p.mrp > 0 ? Money.short(symbol, p.mrp) : '–', style: figure)
            : null,
        now: Text(
          price.now > 0 ? Money.short(symbol, price.now) : '–',
          style: figure,
        ),
        next: TextField(
          key: Key('price-of-${p.id}'),
          controller: widget.controller,
          focusNode: widget.focus,
          textAlign: TextAlign.end,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          inputFormatters: [_scan, priceInput],
          onChanged: (_) => widget.onTyped(),
          onEditingComplete: () {},
          onSubmitted: (_) => _done(),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            fontFeatures: AppTheme.tabular,
            color: price.changes
                ? AppTheme.primaryText(context)
                : AppTheme.textTer(context),
          ),
          decoration: InputDecoration(
            isDense: true,
            prefixText: '$symbol ',
            hintText: price.now > 0 ? plainNumber(price.now) : '',
            hintStyle: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w400,
              color: AppTheme.textTer(context).withValues(alpha: .6),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 11,
            ),
          ),
        ),
      ),
    );
  }
}
