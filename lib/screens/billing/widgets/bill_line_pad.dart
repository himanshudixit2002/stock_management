import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../guide/guide_parts.dart';
import '../../../models/billing_settings_model.dart';
import '../../../utils/buyer_habits.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/product_visuals.dart';
import '../../goods_in/widgets/number_pad.dart';
import '../../pos/widgets/pos_ui.dart';
import '../bill_form.dart';
import '../bill_keys.dart';
import 'bill_goods.dart';

/// How many of one thing, and at what price: a few boxes for numbers, and the pad.
///
/// Only the first box has to be looked at. The price is there already, and what is
/// known about it stands below.
class BillLinePad extends StatelessWidget {
  const BillLinePad({
    super.key,
    required this.form,
    required this.keys,
    required this.settings,
    required this.places,
    required this.onChanged,
    required this.onNext,
    required this.onClose,
    required this.onRemove,
    this.nextLabel = 'Next',
  });

  final BillForm form;
  final BillKeys keys;
  final BillingSettings settings;

  /// The places of the shop, when goods can leave from more than one.
  final List<String> places;

  /// Another box was chosen. What is typed the form tells by itself.
  final VoidCallback onChanged;
  final VoidCallback onNext;
  final VoidCallback onClose;
  final VoidCallback onRemove;
  final String nextLabel;

  BillLine get line => keys.line;
  String get _symbol => Money.symbolOrFallback(settings.currencySymbol);

  void _typed() => keys.slot == BillSlot.packs || keys.slot == BillSlot.loose
      ? form.manyChanged(line)
      : form.changed();

  void _figure(int figure) {
    keys.figure(figure);
    _typed();
  }

  void _back() {
    keys.back();
    _typed();
  }

  void _point() {
    keys.point();
    form.changed();
  }

  void _goTo(BillSlot slot) {
    keys.goTo(slot);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final low = height < 700;
    return PadByKeyboard(
      onFigure: _figure,
      onBack: _back,
      onPoint: _point,
      onEnter: onNext,
      onEscape: onClose,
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
            constraints: BoxConstraints(maxHeight: height * .86),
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
                        _boxes(context),
                        const SizedBox(height: 8),
                        _chips(context),
                        ?_note(context),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 6, 13, 0),
                  child: GuideMark(
                    part: keys.slot == BillSlot.price
                        ? GuidePart.padPrice
                        : GuidePart.pad,
                    when: const {
                      BillSlot.packs,
                      BillSlot.price,
                    }.contains(keys.slot),
                    child: NumberPad(
                      keyHeight: low ? 46 : 54,
                      onFigure: _figure,
                      onBack: _back,
                      corner: keys.takesPoint
                          ? '.'
                          : keys.slot == BillSlot.packs && line.hasPacks
                          ? '+ ${line.baseUnit}'
                          : null,
                      onCorner: keys.takesPoint
                          ? _point
                          : () => _goTo(BillSlot.loose),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: ShimmerButton(
                    key: const Key('bill-pad-next'),
                    label: nextLabel,
                    height: low ? 48 : 54,
                    onPressed: onNext,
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
    final product = form.productById(line.productId);
    final place = form.placeOf(line);
    final tied = form.tiedUpOf(line.productId);
    final facts = product == null
        ? 'Not in your list'
        // "0 pcs in the shop" stood here, with theirs lying on the counter.
        : tied > 0
        ? '${line.wordsOf(tied)} tied up for them'
        : places.length > 1
        ? '${line.wordsOf(product.availableAtLocation(place))} in $place'
        : '${line.wordsOf(product.availableQuantity)} left';
    return Row(
      children: [
        ProductAvatar(look: ProductLook.named(line.name), size: 46),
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
                facts,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Take it off the bill',
          onPressed: onRemove,
          icon: const Icon(Icons.delete_outline_rounded),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  Widget _boxes(BuildContext context) {
    Widget box(
      BillSlot slot,
      String label,
      String said, {
      String hint = '0',
      int flex = 4,
    }) => Expanded(
      flex: flex,
      child: PadBox(
        key: switch (slot) {
          BillSlot.packs => GuidePart.count,
          BillSlot.price => GuidePart.price,
          _ => null,
        },
        label: label,
        said: said,
        hint: hint,
        active: keys.slot == slot,
        onTap: () => _goTo(slot),
      ),
    );
    String unit(String text, String unit) => text.isEmpty ? '' : '$text $unit';
    const gap = SizedBox(width: 8);
    return Row(
      children: [
        box(
          BillSlot.packs,
          'How many',
          unit(line.packs.text, line.hasPacks ? line.packUnit : line.baseUnit),
        ),
        if (line.hasPacks) ...[
          gap,
          box(
            BillSlot.loose,
            'Loose',
            unit(line.loose.text, line.baseUnit),
            hint: '–',
            flex: 3,
          ),
        ],
        gap,
        box(
          BillSlot.price,
          line.hasPacks ? 'Price, ${line.priceWords}' : 'Price',
          line.asksPrice ? '' : '$_symbol${line.price.text}',
          hint: _symbol,
        ),
        if (settings.enableDiscounts) ...[
          gap,
          box(
            BillSlot.off,
            'Off',
            line.discount.text.isEmpty ? '' : '${line.discount.text}%',
            hint: '–',
            flex: 2,
          ),
        ],
      ],
    );
  }

  Widget _chips(BuildContext context) {
    final chips = switch (keys.slot) {
      BillSlot.packs || BillSlot.loose => _manyChips(),
      BillSlot.price => _priceChips(),
      BillSlot.off => [
        for (final off in const [5, 10, 15])
          PosChoice(
            label: '$off%',
            selected: line.discountPercent == off,
            onTap: () {
              line.discount.text = '$off';
              form.changed();
            },
          ),
      ],
      BillSlot.gst => [
        for (final rate in const [0, 5, 18, 40])
          PosChoice(
            label: '$rate%',
            selected: line.taxRate == rate,
            onTap: () {
              line.tax.text = '$rate';
              form.changed();
            },
          ),
      ],
    };
    final quiet = TextButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 8),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ...chips,
        if (places.length > 1 && form.movesGoods && line.productId.isNotEmpty)
          Builder(
            builder: (context) => TextButton.icon(
              style: quiet,
              onPressed: () => _askPlace(context),
              icon: const Icon(Icons.place_rounded, size: 18),
              label: Text('From ${form.placeOf(line)}'),
            ),
          ),
        if (settings.enableTax && keys.slot != BillSlot.gst)
          TextButton(
            style: quiet,
            onPressed: () => _goTo(BillSlot.gst),
            child: Text(
              '${settings.taxLabel.isEmpty ? 'Tax' : settings.taxLabel} '
              '${line.tax.text.isEmpty ? '0' : line.tax.text}%',
            ),
          ),
      ],
    );
  }

  List<Widget> _manyChips() {
    final before = form.habits.pieces[line.productId] ?? 0;
    return [
      if (before > 0 && before != line.pieces)
        PosChoice(
          label: '${line.wordsOf(before)}, as last time',
          selected: false,
          onTap: () {
            line.pieces = before;
            keys.goTo(BillSlot.packs);
            form.manyChanged(line);
          },
        ),
    ];
  }

  List<Widget> _priceChips() {
    final last = line.last;
    Widget chip(String words, double each, {double off = 0}) => PosChoice(
      label: words,
      selected: false,
      onTap: () {
        line
          ..show(each)
          ..discount.text = BillLine.figure(off);
        keys.goTo(BillSlot.price);
        form.changed();
      },
    );
    return [
      if (line.hasPacks) ...[
        PosChoice(
          label: BillLine.forOne(line.packUnit),
          selected: line.perBox,
          onTap: () {
            line.pricePer(box: true);
            keys.goTo(BillSlot.price);
            form.changed();
          },
        ),
        PosChoice(
          label: BillLine.forOne(line.baseUnit),
          selected: !line.perBox,
          onTap: () {
            line.pricePer(box: false);
            keys.goTo(BillSlot.price);
            form.changed();
          },
        ),
      ],
      if (last != null && (last.net - line.net).abs() >= 0.005)
        chip('Last time ${_price(last.net)}', last.price, off: last.discount),
      if (line.usual > 0 && (line.usual - line.net).abs() >= 0.005)
        chip(
          line.isAgreed
              ? 'Agreed ${_price(line.usual)}'
              : 'Usual ${_price(line.usual)}',
          line.usual,
        ),
    ];
  }

  String _price(double each) => Money.short(
    _symbol,
    double.parse(
      (each * (line.perBox ? line.unitsPerPack : 1)).toStringAsFixed(2),
    ),
  );

  Future<void> _askPlace(BuildContext context) async {
    final place = await askBillPlace(
      context,
      places: places,
      now: form.placeOf(line),
      title: 'Where does it leave from?',
    );
    if (place != null) form.setLinePlace(line, place);
  }

  /// The one thing worth saying now: too few, too cheap, or what it comes to.
  Widget? _note(BuildContext context) {
    if (form.shorts[line] case final short?) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: BillShortNote(
          form: form,
          line: line,
          short: short,
          severalPlaces: places.length > 1,
          isAllowed: settings.allowSaleBeyondStock,
        ),
      );
    }
    final last = line.last;
    final facts = [
      if (line.hasPacks) '${line.pieces} ${line.baseUnit}',
      if (line.amount > 0) 'comes to ${Money.withSymbol(_symbol, line.amount)}',
      if (last != null && _isTheirs(last))
        'the same price as on ${AppDates.shortDay.format(last.on)}',
    ];
    if (facts.isEmpty) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        facts.join(', '),
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: AppTheme.textSec(context),
        ),
      ),
    );
  }

  bool _isTheirs(LastPrice last) =>
      (last.net - line.net).abs() < 0.005 &&
      (line.net - line.usual).abs() >= 0.005;
}

/// One number of a line. The pad writes into the one with the frame.
class PadBox extends StatelessWidget {
  const PadBox({
    super.key,
    required this.label,
    required this.said,
    required this.hint,
    required this.active,
    required this.onTap,
  });

  final String label;
  final String said;
  final String hint;
  final bool active;
  final VoidCallback onTap;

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
            padding: const EdgeInsets.fromLTRB(9, 6, 7, 7),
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
                          : AppTheme.textPri(context),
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

/// Which place goods leave from. Null when nobody chose.
Future<String?> askBillPlace(
  BuildContext context, {
  required List<String> places,
  required String now,
  required String title,
}) => showPosPanel<String>(
  context,
  builder: (context) => PosPanel(
    title: title,
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final place in places)
          PosChoice(
            label: place,
            selected: place == now,
            onTap: () => Navigator.pop(context, place),
          ),
      ],
    ),
  ),
);
