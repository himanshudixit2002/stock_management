import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../guide/guide_parts.dart';
import '../../../models/goods_draft.dart';
import '../../../models/product_model.dart';
import '../../../services/brought_before.dart';
import '../../../services/goods_sums.dart';
import '../../../utils/currency.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';
import '../line_keys.dart';
import 'number_pad.dart';

/// How many came of one thing: its picture, a few boxes for numbers, and the pad.
///
/// Only the first box is needed. Free ones, a price, and what was broken are one
/// tap away, and nobody has to look at them.
class LinePanel extends StatefulWidget {
  const LinePanel({
    super.key,
    required this.keys,
    required this.onKeys,
    required this.onNext,
    required this.onClose,
    required this.nextLabel,
    required this.symbol,
    this.product,
    this.last,
    this.lastPrice,
    this.isTold = false,
    this.seesPrices = true,
    this.busy = false,
    this.onOther,
    this.onRemove,
    this.above,
    this.onlyPrice = false,
    this.onSomethingElse,
  });

  final LineKeys keys;
  final ValueChanged<LineKeys> onKeys;
  final VoidCallback onNext;
  final VoidCallback onClose;
  final String nextLabel;
  final String symbol;

  /// Null for something that is in no list yet.
  final ProductModel? product;
  final BroughtBefore? last;
  final double? lastPrice;

  /// [lastPrice] is what they wrote back that it costs now.
  final bool isTold;
  final bool seesPrices;
  final bool busy;

  /// "Something else came too", where one thing alone is put in.
  final VoidCallback? onOther;
  final VoidCallback? onRemove;

  /// Who brought it and where it goes, where there is no list to say so.
  final Widget? above;

  /// The goods are in, so how many stands fast.
  final bool onlyPrice;

  /// For a line that was read off a bill: it is another product.
  final VoidCallback? onSomethingElse;

  @override
  State<LinePanel> createState() => _LinePanelState();
}

class _LinePanelState extends State<LinePanel> {
  bool _asksWhatWasWrong = false;
  bool get _fixed => widget.onlyPrice;

  LineKeys get keys => widget.keys;
  DraftLine get line => keys.line;

  void _figure(int figure) => widget.onKeys(keys.figure(figure));

  void _corner() =>
      widget.onKeys(keys.slot == Slot.price ? keys.point() : keys.addLoose());

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    // A small phone gets lower keys, never fewer.
    final keyHeight = height < 700 ? 46.0 : 54.0;
    return PadByKeyboard(
      onFigure: _figure,
      onBack: () => widget.onKeys(keys.back()),
      onPoint: () => widget.onKeys(keys.point()),
      onPlus: () => widget.onKeys(keys.goTo(Slot.free)),
      onEnter: widget.busy ? null : widget.onNext,
      onEscape: widget.onClose,
      child: Material(
        color: AppTheme.surface(context),
        elevation: 12,
        shadowColor: AppTheme.toyInk.withValues(alpha: .4),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusLG),
        ),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: height * .82),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _head(context),
                        const SizedBox(height: 10),
                        if (widget.onSomethingElse case final other?
                            when line.said.isNotEmpty)
                          _onTheBill(context, other),
                        if (widget.above case final above?) ...[
                          above,
                          const SizedBox(height: 10),
                        ],
                        _boxes(context),
                        const SizedBox(height: 8),
                        _units(context),
                        ?_note(context),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 6, 13, 0),
                  child: GuideMark(
                    part: GuidePart.pad,
                    when: keys.slot == Slot.paid,
                    child: NumberPad(
                      keyHeight: keyHeight,
                      onFigure: _figure,
                      onBack: () => widget.onKeys(keys.back()),
                      corner: keys.slot == Slot.price
                          ? '.'
                          : keys.canAddLoose
                          ? '+ ${line.unit}'
                          : null,
                      onCorner: _corner,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ShimmerButton(
                        label: widget.busy ? 'One moment' : widget.nextLabel,
                        height: height < 700 ? 48 : 54,
                        onPressed: widget.busy ? null : widget.onNext,
                      ),
                      if (widget.onOther case final other?)
                        TextButton(
                          onPressed: widget.busy ? null : other,
                          child: const Text('Something else came too'),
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

  Widget _head(BuildContext context) {
    final product = widget.product;
    final last = widget.last;
    final facts = [
      if (product == null)
        line.isNote ? 'Not in your list yet' : 'New in your list'
      else
        '${product.formatQuantity(product.shelfQuantity)} left',
      if (line.asked case final asked?)
        'asked for ${LineKeys.wordsOf(line, Count.of(asked, inBox: line.inBox))}'
      else if (last != null && last.pieces > 0)
        'last time ${LineKeys.wordsOf(line, Count.of(last.pieces, inBox: line.inBox))}',
    ];
    // Of a line off a photo it stands with what is printed there.
    final asks = line.said.isEmpty && line.look.isNotEmpty;
    return Row(
      children: [
        ProductAvatar(
          look: product == null
              ? ProductLook.named(line.name)
              : ProductLook.of(product),
          size: 46,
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
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                asks ? line.look : facts.join(', '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: asks
                      ? AppTheme.warning(context)
                      : AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        if (widget.onRemove case final remove?)
          IconButton(
            tooltip: 'Take it off the list',
            onPressed: remove,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
        IconButton(
          tooltip: 'Close',
          onPressed: widget.onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  /// What the paper calls it, and the way out when that is another thing.
  Widget _onTheBill(BuildContext context, VoidCallback other) => Row(
    children: [
      Expanded(
        child: Text(
          'On the bill: ${line.said}'
          '${switch (line.printed) {
            final printed? => ', ${printed.pieces} ${printed.unit}'
                '${printed.free > 0 ? ' + ${printed.free} free' : ''}',
            null => '',
          }}'
          '${line.look.isEmpty ? '' : '\n${line.look}'}',
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: line.look.isEmpty
                ? AppTheme.textSec(context)
                : AppTheme.warning(context),
          ),
        ),
      ),
      TextButton(onPressed: other, child: const Text('Something else')),
    ],
  );

  String _said(Count count) =>
      count.isZero ? '' : LineKeys.wordsOf(line, count);

  /// What the price stands for, short: "₹96 a box".
  String _priceSaid() =>
      keys.priceText.isEmpty ? '' : _per('${widget.symbol}${keys.priceText}');

  String _per(String price) => switch (line.per) {
    PriceFor.piece => '$price each',
    PriceFor.box => '$price a ${line.boxUnit}',
    PriceFor.all => '$price for all',
  };

  /// The price of the last time, for the same as is typed now.
  String _priceHint() {
    final each = widget.lastPrice;
    if (each == null) return keys.slot == Slot.price ? widget.symbol : '–';
    final price = Money.short(
      widget.symbol,
      GoodsSums.paise(switch (line.per) {
        PriceFor.piece => each,
        PriceFor.box => each * line.inBox,
        PriceFor.all => each * line.pieces,
      }),
    );
    return keys.slot == Slot.price ? _per(price) : price;
  }

  Widget _boxes(BuildContext context) {
    final wrong =
        _asksWhatWasWrong || !line.broken.isZero || !line.missing.isZero;
    Widget box(
      Slot slot,
      String label,
      String said, {
      String hint = '0',
      int flex = 1,
      Color? color,
    }) => Expanded(
      flex: flex,
      child: _NumberBox(
        key: slot == Slot.paid ? GuidePart.count : null,
        label: label,
        said: said,
        hint: hint,
        color: color,
        active: keys.slot == slot,
        onTap: _fixed && slot != Slot.price
            ? null
            : () => widget.onKeys(keys.goTo(slot)),
      ),
    );
    return Column(
      children: [
        Row(
          children: [
            box(
              Slot.paid,
              line.asked == null ? 'How many' : 'Came',
              LineKeys.wordsOf(line, line.paid),
              flex: 5,
            ),
            const SizedBox(width: 8),
            box(Slot.free, 'Free', _said(line.free), hint: '–', flex: 3),
            if (widget.seesPrices) ...[
              const SizedBox(width: 8),
              box(
                Slot.price,
                'Price',
                _priceSaid(),
                hint: _priceHint(),
                flex: 5,
              ),
            ],
          ],
        ),
        if (wrong) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              box(
                Slot.broken,
                'Broken',
                _said(line.broken),
                hint: '–',
                color: AppTheme.danger(context),
              ),
              const SizedBox(width: 8),
              box(
                Slot.missing,
                'On the bill, not here',
                _said(line.missing),
                hint: '–',
                color: AppTheme.warning(context),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _units(BuildContext context) {
    final price = keys.slot == Slot.price;
    final chips = price
        ? [
            if (line.hasBox)
              PosChoice(
                label: 'a ${line.boxUnit}',
                selected: line.per == PriceFor.box,
                onTap: () => widget.onKeys(keys.pricePer(PriceFor.box)),
              ),
            PosChoice(
              label: 'each',
              selected: line.per == PriceFor.piece,
              onTap: () => widget.onKeys(keys.pricePer(PriceFor.piece)),
            ),
            PosChoice(
              label: 'for all',
              selected: line.per == PriceFor.all,
              onTap: () => widget.onKeys(keys.pricePer(PriceFor.all)),
            ),
          ]
        : [
            if (line.hasBox) ...[
              PosChoice(
                label: '${line.boxUnit} of ${line.inBox}',
                selected: keys.inBoxes,
                onTap: () => widget.onKeys(keys.unit(boxes: true)),
              ),
              PosChoice(
                label: line.unit,
                selected: !keys.inBoxes,
                onTap: () => widget.onKeys(keys.unit(boxes: false)),
              ),
            ],
          ];
    final asks =
        !_fixed &&
        !price &&
        !_asksWhatWasWrong &&
        line.broken.isZero &&
        line.missing.isZero;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...chips,
        if (asks)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: () {
              setState(() => _asksWhatWasWrong = true);
              widget.onKeys(keys.goTo(Slot.broken));
            },
            child: const Text('Not all OK?'),
          ),
      ],
    );
  }

  /// The one thing worth saying now: a number that cannot be, one that looks like
  /// a slip, or what a line comes to.
  Widget? _note(BuildContext context) {
    final problem = keys.problem;
    final odd = keys.oddBeside(widget.last?.pieces ?? 0);
    final pieces = line.pieces;
    final facts = [
      if (line.paid.boxes > 0) '$pieces ${line.unit}',
      if (widget.seesPrices)
        if (line.amount case final amount?)
          'comes to ${Money.short(widget.symbol, amount)}',
      if (line.per != PriceFor.piece && widget.seesPrices)
        if (line.each case final each?)
          '${Money.short(widget.symbol, GoodsSums.paise(each))} each',
      if (widget.seesPrices && (line.price != null || keys.slot == Slot.price))
        if (widget.lastPrice case final last?)
          widget.isTold
              ? 'they said ${Money.short(widget.symbol, GoodsSums.paise(last))}'
              : '${Money.short(widget.symbol, GoodsSums.paise(last))} the last time',
    ];
    final text = problem ?? odd ?? facts.join(', ');
    if (text.isEmpty) return null;
    final color = problem != null
        ? AppTheme.danger(context)
        : odd != null
        ? AppTheme.warning(context)
        : AppTheme.textSec(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Semantics(
        liveRegion: problem != null || odd != null,
        child: Text(
          text,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: problem != null || odd != null
                ? FontWeight.w600
                : FontWeight.w500,
            color: color,
          ),
        ),
      ),
    );
  }
}

/// One number of the line. The pad writes into the one with the frame.
class _NumberBox extends StatelessWidget {
  const _NumberBox({
    super.key,
    required this.label,
    required this.said,
    required this.hint,
    required this.active,
    required this.onTap,
    this.color,
  });

  final String label;
  final String said;
  final String hint;
  final bool active;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final empty = said.isEmpty;
    return Semantics(
      button: true,
      selected: active,
      label: '$label, ${empty ? 'nothing yet' : said}',
      excludeSemantics: true,
      child: Material(
        color: active ? AppTheme.card(context) : AppTheme.inputFill(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          side: BorderSide(
            color: active
                ? AppTheme.primary(context)
                : AppTheme.inputBorder(context),
            width: active ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 8, 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: active
                        ? AppTheme.primaryText(context)
                        : AppTheme.textTer(context),
                  ),
                ),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    empty ? hint : said,
                    style: AppTheme.display(
                      21,
                      height: 1.2,
                      color: empty
                          ? AppTheme.textMute(context)
                          : color ?? AppTheme.textPri(context),
                    ),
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
