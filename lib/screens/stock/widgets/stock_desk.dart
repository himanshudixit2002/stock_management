import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../guide/guide_parts.dart';
import '../../../models/product_model.dart';
import '../../../models/stock_transaction_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/stock_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/stock_places.dart';
import '../../../utils/unit_conversion.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/goods_table.dart';
import '../../../widgets/product_visuals.dart';
import '../stock_words.dart';

// The stock forms on a computer: typed from top to bottom with Enter, and beside
// them what one had to look up before. On a phone each form has its own fields,
// for the thumb.

/// Whether a table has room beside a second half. With Nova open too, a page is
/// wide enough for two halves of a form, but not for the columns of a table.
bool tableFitsBeside(BuildContext context, {double from = 1000}) =>
    FormSides.fitsIn(context) && MediaQuery.sizeOf(context).width >= from;

/// What the page of a stock form keeps for a computer: the fields the cursor
/// goes through, and the products to look in.
mixin StockByKeys<T extends StatefulWidget> on State<T> {
  final searchFocus = FocusNode(debugLabel: 'product');
  final placeFocus = FocusNode(debugLabel: 'first place');
  final quantityFocus = FocusNode(debugLabel: 'how many');

  List<ProductModel> _known = const [];

  /// [now], or while they are loaded again after saving, those from before. Who
  /// types the next name right away would find nothing.
  List<ProductModel> lastKnown(List<ProductModel> now) =>
      now.isEmpty ? _known : _known = now;

  /// When the next picture is drawn: the field may only just be coming.
  void cursorTo(FocusNode field) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && field.context != null) field.requestFocus();
      });

  /// After the product: the place when there is one to choose, or how many. Only
  /// on a computer; on a phone the keyboard would jump up.
  void cursorAfterProduct(bool Function() placeMissing) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !FormSides.fitsIn(context)) return;
        final field = placeMissing() && placeFocus.context != null
            ? placeFocus
            : quantityFocus;
        if (field.context != null) field.requestFocus();
      });

  @override
  void dispose() {
    searchFocus.dispose();
    placeFocus.dispose();
    quantityFocus.dispose();
    super.dispose();
  }
}

/// A white panel with a heading.
class DeskPanel extends StatelessWidget {
  const DeskPanel({
    super.key,
    required this.children,
    this.title,
    this.trailing,
    this.gap = 18,
  });

  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  /// Between [children].
  final double gap;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
        ],
        for (final (i, child) in children.indexed) ...[
          if (i > 0) SizedBox(height: gap),
          child,
        ],
      ],
    ),
  );
}

/// The name of a field over it, for one that is not a text field.
class DeskLabel extends StatelessWidget {
  const DeskLabel(this.text, {super.key, required this.child, this.error});

  final String text;
  final Widget child;

  /// What is wrong, in red under it.
  final String? error;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        text,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppTheme.textSec(context),
        ),
      ),
      const SizedBox(height: 8),
      child,
      if (error case final error?) ...[
        const SizedBox(height: 6),
        Text(
          error,
          style: TextStyle(fontSize: 13, color: AppTheme.danger(context)),
        ),
      ],
    ],
  );
}

/// A [GoodsSearch], once there is something to search in. What is typed while the
/// products still load would find nothing, also when they are there.
class DeskGoodsSearch extends StatefulWidget {
  const DeskGoodsSearch({
    super.key,
    required this.products,
    required this.onPicked,
    required this.focusNode,
    this.autofocus = true,
    this.showPrice = false,
    this.hint = 'Add a product: type its name, or scan it',
  });

  final List<ProductModel> products;
  final ValueChanged<ProductModel> onPicked;
  final FocusNode focusNode;
  final bool autofocus;
  final bool showPrice;
  final String hint;

  @override
  State<DeskGoodsSearch> createState() => _DeskGoodsSearchState();
}

class _DeskGoodsSearchState extends State<DeskGoodsSearch> {
  /// Each pick gets a new field. The old one still has the last product in its
  /// list, and showed it when the cursor came back.
  int _picks = 0;

  @override
  Widget build(BuildContext context) => widget.products.isEmpty
      ? const TextField(
          enabled: false,
          decoration: InputDecoration(
            hintText: 'Loading your products…',
            prefixIcon: Icon(Icons.search_rounded),
            isDense: true,
          ),
        )
      : GoodsSearch(
          key: ValueKey(_picks),
          products: widget.products,
          onPicked: (product) {
            setState(() => _picks++);
            widget.onPicked(product);
          },
          focusNode: widget.focusNode,
          autofocus: widget.autofocus && _picks == 0,
          showPrice: widget.showPrice,
          hint: widget.hint,
        );
}

/// The product of a stock form: typed or scanned right in the page, and when it
/// is there, its picture and name with a way to take another.
class StockProductField extends StatelessWidget {
  const StockProductField({
    super.key,
    required this.product,
    required this.products,
    required this.onPicked,
    required this.focusNode,
    this.onClear,
    this.error,
  });

  final ProductModel? product;
  final List<ProductModel> products;
  final ValueChanged<ProductModel> onPicked;
  final FocusNode focusNode;

  /// Null when the page is for this product only.
  final VoidCallback? onClear;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final product = this.product;
    if (product == null) {
      return DeskLabel(
        'Product',
        error: error,
        child: DeskGoodsSearch(
          products: products,
          onPicked: onPicked,
          focusNode: focusNode,
          hint: 'Type its name, or scan it',
        ),
      );
    }
    return Row(
      children: [
        ProductAvatar.of(product, size: 56),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.display(
                  17,
                  height: 1.25,
                  color: AppTheme.textPri(context),
                ),
              ),
              Text(
                [
                  product.kindLabel,
                  if (product.company.isNotEmpty) product.company,
                  if (product.size.isNotEmpty) product.size,
                ].join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: AppTheme.textTer(context),
                ),
              ),
            ],
          ),
        ),
        if (onClear case final onClear?) ...[
          const SizedBox(width: 12),
          // Tab goes on to the next field, not to this.
          ExcludeFocus(
            child: TextButton(onPressed: onClear, child: const Text('Change')),
          ),
        ],
      ],
    );
  }
}

/// The places as buttons with what is there, so that choosing one is a click and
/// not a list to open. A shop with many places keeps the list, [many].
class StockPlaces extends StatelessWidget {
  const StockPlaces({
    super.key,
    required this.label,
    required this.places,
    required this.chosen,
    required this.onChosen,
    required this.many,
    this.line,
    this.onNew,
    this.error,
    this.help,
    this.focusNode,
  });

  final String label;
  final List<String> places;
  final String? chosen;

  /// With null when the chosen one is clicked again.
  final ValueChanged<String?> onChosen;
  final Widget many;

  /// What is at a place, short: "28 pcs".
  final String? Function(String place)? line;
  final VoidCallback? onNew;
  final String? error;
  final String? help;

  /// Of the first place, to come here from the product.
  final FocusNode? focusNode;

  static const _most = 8;

  @override
  Widget build(BuildContext context) {
    if (places.length > _most) return many;
    return DeskLabel(
      label,
      error: error,
      child: GuideMark(
        part: GuidePart.places,
        when: chosen == null || chosen!.isEmpty,
        child: _choices(context),
      ),
    );
  }

  Widget _choices(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (i, place) in places.indexed)
            ChoiceChip(
              focusNode: i == 0 ? focusNode : null,
              label: Text.rich(
                TextSpan(
                  text: place,
                  children: [
                    if (line?.call(place) case final line?)
                      TextSpan(
                        text: '  $line',
                        style: const TextStyle(fontWeight: FontWeight.w400),
                      ),
                  ],
                ),
              ),
              selected: place == chosen,
              onSelected: (on) => onChosen(on ? place : null),
            ),
          if (onNew case final onNew?)
            ActionChip(
              avatar: const Icon(Icons.add_rounded, size: 18),
              label: const Text('A new place'),
              onPressed: onNew,
            ),
        ],
      ),
      if (help case final help?) ...[
        const SizedBox(height: 8),
        Text(
          help,
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
      ],
    ],
  );
}

/// Boxes and loose pieces typed apart, with their sum in [total].
class _Parts {
  _Parts(this.total, this._perPack) {
    total.addListener(_split);
    _split();
  }

  final TextEditingController total;
  final packs = TextEditingController();
  final pieces = TextEditingController();
  final piecesFocus = FocusNode(debugLabel: 'loose pieces');

  int _perPack;
  set perPack(int now) {
    if (now == _perPack) return;
    _perPack = now;
    _split();
  }

  /// While a part is typed, the total written for it must not come back and
  /// split the parts anew under the cursor.
  bool _typing = false;

  void _split() {
    if (_perPack <= 1 || _typing) return;
    final parts = splitBaseQuantity(
      baseQuantity: int.tryParse(total.text) ?? 0,
      unitsPerPack: _perPack,
    );
    _put(packs, parts.packs == 0 ? '' : '${parts.packs}');
    _put(pieces, parts.pieces == 0 ? '' : '${parts.pieces}');
  }

  void join() {
    final sum = toBaseQuantity(
      packs: int.tryParse(packs.text) ?? 0,
      pieces: int.tryParse(pieces.text) ?? 0,
      unitsPerPack: _perPack,
    );
    _typing = true;
    _put(total, packs.text.isEmpty && pieces.text.isEmpty ? '' : '$sum');
    _typing = false;
  }

  static void _put(TextEditingController field, String text) {
    if (field.text == text) return;
    field.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void dispose() {
    total.removeListener(_split);
    packs.dispose();
    pieces.dispose();
    piecesFocus.dispose();
  }
}

/// How many, in one line of a `GoodsTable`: a number, or for goods in boxes the
/// boxes and the loose pieces beside each other.
class LineHowMany extends StatefulWidget {
  const LineHowMany({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.product,
    required this.onDone,
    this.onChanged,
    this.validator,
  });

  /// How wide the column must be, with goods in boxes among the lines and
  /// without.
  static double widthFor(Iterable<ProductModel?> products) =>
      products.any((p) => p?.hasPackUnit ?? false) ? 216 : 120;

  /// Holds the total in base units.
  final TextEditingController controller;
  final FocusNode focusNode;
  final ProductModel product;
  final VoidCallback onDone;
  final VoidCallback? onChanged;
  final FormFieldValidator<String>? validator;

  @override
  State<LineHowMany> createState() => _LineHowManyState();
}

class _LineHowManyState extends State<LineHowMany> {
  late final _Parts _parts;

  @override
  void initState() {
    super.initState();
    _parts = _Parts(widget.controller, widget.product.unitsPerPack);
  }

  @override
  void didUpdateWidget(LineHowMany old) {
    super.didUpdateWidget(old);
    _parts.perPack = widget.product.unitsPerPack;
  }

  @override
  void dispose() {
    _parts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    if (!product.hasPackUnit) {
      return SizedBox(
        width: 120,
        child: GoodsField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          label: 'How many',
          unit: product.baseUnit,
          validator: widget.validator,
          onChanged: (_) => widget.onChanged?.call(),
          onDone: widget.onDone,
        ),
      );
    }
    void typed(String _) {
      _parts.join();
      widget.onChanged?.call();
    }

    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: GoodsField(
            controller: _parts.packs,
            focusNode: widget.focusNode,
            label: 'How many',
            unit: product.packUnit,
            validator: (_) => widget.validator?.call(widget.controller.text),
            onChanged: typed,
            onDone: _parts.piecesFocus.requestFocus,
          ),
        ),
        Expanded(
          child: GoodsField(
            controller: _parts.pieces,
            focusNode: _parts.piecesFocus,
            label: 'Loose',
            unit: product.baseUnit,
            validator: (_) => widget.validator?.call(widget.controller.text),
            onChanged: typed,
            onDone: widget.onDone,
          ),
        ),
      ],
    );
  }
}

/// How many, typed: one number, or boxes and loose pieces. Enter goes from the
/// boxes to the pieces, and from there [onDone].
///
/// [controller] holds the total in base units, as in a `QuantityStepper`.
class StockHowMany extends StatefulWidget {
  const StockHowMany({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onDone,
    this.product,
    this.label = 'How many',
    this.validator,
  });

  final TextEditingController controller;

  /// Of the first field, to come here from the product.
  final FocusNode focusNode;
  final VoidCallback onDone;
  final ProductModel? product;
  final String label;
  final FormFieldValidator<String>? validator;

  @override
  State<StockHowMany> createState() => _StockHowManyState();
}

class _StockHowManyState extends State<StockHowMany> {
  late _Parts _parts;

  int get _perPack => widget.product?.unitsPerPack ?? 1;
  bool get _packed => _perPack > 1;

  @override
  void initState() {
    super.initState();
    _parts = _Parts(widget.controller, _perPack);
  }

  @override
  void didUpdateWidget(StockHowMany old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _parts.dispose();
      _parts = _Parts(widget.controller, _perPack);
    }
    _parts.perPack = _perPack;
  }

  @override
  void dispose() {
    _parts.dispose();
    super.dispose();
  }

  void _add(int by) {
    final sum = (int.tryParse(widget.controller.text) ?? 0) + by;
    if (sum >= 0) _Parts._put(widget.controller, '$sum');
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.product?.baseUnit ?? 'pcs';
    return FormField<String>(
      validator: (_) => widget.validator?.call(widget.controller.text),
      builder: (field) {
        Widget number(
          TextEditingController controller,
          FocusNode focus,
          String unit,
          VoidCallback onDone,
        ) => _Number(
          controller: controller,
          focusNode: focus,
          label: '${widget.label.replaceAll(' *', '')}, $unit',
          unit: unit,
          wrong: field.hasError,
          onChanged: () {
            // What was wrong is set right by typing.
            if (field.hasError) field.reset();
            if (_packed) _parts.join();
          },
          onDone: onDone,
        );

        return DeskLabel(
          widget.label,
          error: field.errorText,
          child: Wrap(
            spacing: 8,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _step(Icons.remove_rounded, 'One less', -1),
              if (_packed) ...[
                number(
                  _parts.packs,
                  widget.focusNode,
                  widget.product!.packUnit,
                  _parts.piecesFocus.requestFocus,
                ),
                number(_parts.pieces, _parts.piecesFocus, base, widget.onDone),
              ] else
                number(
                  widget.controller,
                  widget.focusNode,
                  base,
                  widget.onDone,
                ),
              _step(Icons.add_rounded, 'One more', 1),
              for (final by
                  in _packed
                      ? [_perPack, _perPack * 2, _perPack * 5]
                      : const [5, 10, 25, 50, 100])
                ExcludeFocus(
                  child: ActionChip(
                    label: Text('+$by'),
                    onPressed: () => _add(by),
                  ),
                ),
              if (_packed)
                ValueListenableBuilder(
                  valueListenable: widget.controller,
                  builder: (context, total, _) => Text(
                    '= ${int.tryParse(total.text) ?? 0} $base',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _step(IconData icon, String tip, int by) => ExcludeFocus(
    child: Tooltip(
      message: tip,
      child: PlayfulPressable(
        onTap: () => _add(by),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        // The blocks of the same form on a phone.
        child: ToyBlock(
          icon: icon,
          size: 40,
          color: by > 0 ? AppTheme.leaf : AppTheme.peacockLit,
        ),
      ),
    ),
  );
}

/// A big number to type. Coming to it marks what is in it, so that typing
/// replaces it.
class _Number extends StatefulWidget {
  const _Number({
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.unit,
    required this.wrong,
    required this.onChanged,
    required this.onDone,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String unit;
  final bool wrong;
  final VoidCallback onChanged;
  final VoidCallback onDone;

  @override
  State<_Number> createState() => _NumberState();
}

class _NumberState extends State<_Number> {
  final _scan = ScanCatcher();

  void _done() {
    if (_scan.caught == null) return widget.onDone();
    _scan.begin(widget.controller.text);
    showInfoSnackBar(
      context,
      'That was a barcode. Save this product first, then scan the next one.',
    );
  }

  @override
  void initState() {
    super.initState();
    widget.focusNode.addListener(_mark);
  }

  @override
  void didUpdateWidget(_Number old) {
    super.didUpdateWidget(old);
    if (old.focusNode == widget.focusNode) return;
    old.focusNode.removeListener(_mark);
    widget.focusNode.addListener(_mark);
  }

  @override
  void dispose() {
    widget.focusNode.removeListener(_mark);
    super.dispose();
  }

  void _mark() {
    if (!widget.focusNode.hasFocus) return;
    _scan.begin(widget.controller.text);
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.controller.text.length,
    );
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 148 * MediaQuery.textScalerOf(context).scale(1),
    child: Semantics(
      label: widget.label,
      child: TextField(
        controller: widget.controller,
        focusNode: widget.focusNode,
        textAlign: TextAlign.end,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, _scan],
        style: AppTheme.display(20, color: AppTheme.textPri(context)),
        decoration: InputDecoration(
          isDense: true,
          hintText: '0',
          // The unit is there before anything is typed.
          floatingLabelBehavior: FloatingLabelBehavior.always,
          suffixText: ' ${widget.unit}',
          suffixStyle: TextStyle(
            fontSize: 14,
            color: AppTheme.textSec(context),
          ),
          // The words stand under all of the line.
          enabledBorder: widget.wrong
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  borderSide: BorderSide(color: AppTheme.danger(context)),
                )
              : null,
        ),
        onChanged: (_) => widget.onChanged(),
        // Enter does not let go of the field; what comes next takes the cursor.
        onEditingComplete: () {},
        onSubmitted: (_) => _done(),
      ),
    ),
  );
}

/// What there is of the product, and what there will be after saving: in all,
/// and at each place.
class StockAhead extends StatelessWidget {
  const StockAhead({super.key, required this.product, this.change = const {}});

  final ProductModel? product;

  /// What saving does to each place: more, or less than nothing.
  final Map<String, int> change;

  static const _most = 8;

  @override
  Widget build(BuildContext context) {
    final product = this.product;
    final quiet = TextStyle(
      fontSize: 14,
      height: 1.4,
      color: AppTheme.textTer(context),
    );
    if (product == null) {
      return DeskPanel(
        title: 'In stock',
        children: [
          Text(
            'Choose a product. Then you see here how many there are.',
            style: quiet,
          ),
        ],
      );
    }
    final moves = {
      for (final MapEntry(key: place, value: by) in change.entries)
        if (by != 0) place: by,
    };
    final sum = moves.values.fold(0, (a, b) => a + b);
    String words(int n) => product.formatQuantity(math.max(0, n));
    int at(String place) => product.locationQuantities[place] ?? 0;
    final free = product.availableQuantity + sum;
    final limit = product.lowStockThreshold;
    final level = StockMeter.levelOf(free, limit);
    final has = [
      for (final MapEntry(key: place, value: count)
          in product.locationQuantities.entries)
        if (count > 0) place,
    ];
    // With many places, what changes must still be among those shown.
    final places = {
      if (has.length > _most) ...moves.keys,
      ...has,
      ...moves.keys,
    };

    return DeskPanel(
      title: 'In stock',
      gap: 12,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _Figure(
                'Now',
                words(product.quantity),
                color: sum == 0
                    ? AppTheme.textPri(context)
                    : AppTheme.textSec(context),
              ),
            ),
            if (sum != 0) ...[
              const SizedBox(width: 12),
              Expanded(
                child: _Figure(
                  'After saving',
                  words(product.quantity + sum),
                  color: level == StockLevel.good
                      ? AppTheme.textPri(context)
                      : level.color(context),
                ),
              ),
            ],
          ],
        ),
        StockMeter(available: free, limit: limit, animate: false),
        if (places.length > 1 || moves.isNotEmpty)
          Column(
            children: [
              for (final (i, place) in places.take(_most).indexed) ...[
                if (i > 0)
                  Divider(height: 1, color: AppTheme.dividerC(context)),
                _PlaceLine(
                  placeWords(place),
                  now: words(at(place)),
                  then: moves[place] == null
                      ? null
                      : words(at(place) + moves[place]!),
                ),
              ],
              if (places.length > _most)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'and ${places.length - _most} more places',
                    style: quiet,
                  ),
                ),
            ],
          ),
        if (product.heldQuantity > 0 || limit > 0 || level == StockLevel.out)
          Text(
            [
              if (product.heldQuantity > 0)
                '${words(product.heldQuantity)} kept aside.',
              switch (level) {
                StockLevel.out => 'Nothing left to sell.',
                StockLevel.low => 'This is low. The limit is ${words(limit)}.',
                StockLevel.good when limit > 0 =>
                  'Low stock limit: ${words(limit)}.',
                StockLevel.good => '',
              },
            ].join(' ').trim(),
            style: level == StockLevel.good
                ? quiet
                : quiet.copyWith(color: level.color(context)),
          ),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.figure, {required this.color});

  final String label;
  final String figure;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(figure, style: AppTheme.display(20, color: color)),
      ),
    ],
  );
}

/// A place, what is there, and what will be there.
class _PlaceLine extends StatelessWidget {
  const _PlaceLine(this.place, {required this.now, this.then});

  final String place;
  final String now;
  final String? then;

  @override
  Widget build(BuildContext context) {
    final moves = then != null;
    final figure = TextStyle(
      fontSize: 14,
      fontFeatures: AppTheme.tabular,
      color: AppTheme.textSec(context),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              place,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: moves ? FontWeight.w600 : FontWeight.w400,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(now, style: figure),
          if (then case final then?) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                semanticLabel: 'then',
                color: AppTheme.iconMute(context),
              ),
            ),
            Text(
              then,
              style: figure.copyWith(
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The last changes of [product], or all of today when none is chosen: a second
/// look at what has just been saved.
class StockChanges extends StatelessWidget {
  const StockChanges({super.key, this.product, this.most = 6});

  final ProductModel? product;
  final int most;

  @override
  Widget build(BuildContext context) {
    final product = this.product;
    final user = context.watch<AuthProvider>().currentUser;
    // Who may not open the history sees what they did themselves.
    final all = user?.hasPermission(AppPermissions.viewReports) ?? false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final rows = context
        .watch<StockProvider>()
        .allTransactions
        .where(
          (t) =>
              (all || t.userId == user?.uid) &&
              (product == null
                  ? !t.date.isBefore(today)
                  : t.productId == product.id),
        )
        .take(most)
        .toList();
    return DeskPanel(
      title: product == null ? 'Today' : 'Last changes',
      trailing: all && pageIsOpen(context, AppRoutes.transactionHistory)
          ? TextButton(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.transactionHistory),
              child: const Text('All stock changes'),
            )
          : null,
      gap: 0,
      children: [
        if (rows.isEmpty)
          Text(
            product == null
                ? 'What you save today stands here.'
                : 'Nothing has changed lately.',
            style: TextStyle(fontSize: 14, color: AppTheme.textTer(context)),
          ),
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) Divider(height: 1, color: AppTheme.dividerC(context)),
          _ChangeLine(row, withName: product == null),
        ],
      ],
    );
  }
}

class _ChangeLine extends StatelessWidget {
  const _ChangeLine(this.change, {required this.withName});

  final StockTransactionModel change;
  final bool withName;

  static String _sentence(String words) =>
      '${words[0].toUpperCase()}${words.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final day = dayHeading(change.date);
    final facts = [
      if (withName) _sentence(change.happened),
      if (change.place.isNotEmpty) change.place,
      if (withName)
        AppDates.time.format(change.date)
      else if (day == 'Today' || day == 'Yesterday')
        day
      else
        AppDates.shortDay.format(change.date),
      if (!withName && change.userName.isNotEmpty) change.userName,
    ].join(', ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (withName) ...[
            ProductAvatar(
              look: lookOf(context, change.productId, change.productName),
              size: 32,
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  withName ? change.productTitle : _sentence(change.happened),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                Text(
                  facts,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppTheme.textTer(context),
                  ),
                ),
              ],
            ),
          ),
          if (change.figure case final figure?) ...[
            const SizedBox(width: 10),
            Text(
              figure,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                fontFeatures: AppTheme.tabular,
                color: change.color(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Says what was saved, on a page that stays for the next one. At once, not
/// after the message about the one before.
void showSaved(BuildContext context, String message) {
  ScaffoldMessenger.of(context).clearSnackBars();
  showSuccessSnackBar(context, message);
}

/// Lets Enter say yes to the question that [ask] opens. After typing how many
/// and pressing Enter, one had to reach for the mouse for it.
Future<bool> yesByEnter(
  BuildContext context,
  Future<bool> Function() ask,
) async {
  if (!Desk.of(context)) return ask();
  final navigator = Navigator.of(context, rootNavigator: true);
  var asking = true;
  bool onKey(KeyEvent event) {
    final key = event.logicalKey;
    if (event is! KeyDownEvent ||
        (key != LogicalKeyboardKey.enter &&
            key != LogicalKeyboardKey.numpadEnter)) {
      return false;
    }
    // On one of the two buttons, Enter presses that one.
    if (FocusManager.instance.primaryFocus is! FocusScopeNode) return false;
    navigator.pop(true);
    return true;
  }

  // From the next picture on: the Enter that opened the question is not the
  // answer to it.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (asking) HardwareKeyboard.instance.addHandler(onKey);
  });
  try {
    return await ask();
  } finally {
    asking = false;
    HardwareKeyboard.instance.removeHandler(onKey);
  }
}
