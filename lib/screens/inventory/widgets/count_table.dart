import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/stock_take_model.dart';
import '../../../utils/product_look.dart';
import '../../../utils/unit_conversion.dart';
import '../../../widgets/goods_table.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/records.dart';

/// "Matches", "4 missing", "2 too many", with its colour.
(String, Color) differenceOf(BuildContext context, int off) => off == 0
    ? ('Matches', AppTheme.success(context))
    : off < 0
    ? ('${-off} missing', AppTheme.danger(context))
    : ('$off too many', AppTheme.danger(context));

/// The lines of a stock count as a table to type in: a number, Enter, the next
/// line. The names of the columns stay at the top.
class CountTable extends StatelessWidget {
  const CountTable({
    super.key,
    required this.items,
    required this.controllers,
    required this.focusOf,
    required this.productOf,
    required this.scroll,
    required this.onChanged,
    required this.onDone,
  });

  final List<StockTakeItem> items;

  /// The number typed for each line, in single pieces.
  final List<TextEditingController> controllers;
  final FocusNode Function(int line) focusOf;
  final ProductModel? Function(int line) productOf;
  final ScrollController scroll;
  final VoidCallback onChanged;

  /// Enter was pressed in this line.
  final ValueChanged<int> onDone;

  static double rowHeight(BuildContext context) =>
      56 * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final packed = [
        for (var i = 0; i < items.length; i++) productOf(i),
      ].any((p) => p?.hasPackUnit ?? false);
      final roomy = box.maxWidth >= 700;
      // Big letters need wider fields, as long as the names keep their room.
      final scale = math.min(
        MediaQuery.textScalerOf(context).scale(1),
        (box.maxWidth - 32 - 48 - 130) / _Line.fixed(packed, roomy),
      );
      final head = TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: AppTheme.textTer(context),
      );
      Text title(String words) => Text(
        words,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: head,
      );
      // As long as its lines, and no longer than there is room for.
      final height = math.min(
        box.maxHeight,
        44 + items.length * rowHeight(context),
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
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: AppTheme.surface(context),
                    border: Border(
                      bottom: BorderSide(color: AppTheme.dividerC(context)),
                    ),
                  ),
                  child: _Line(
                    packed: packed,
                    roomy: roomy,
                    scale: scale,
                    name: title('Product'),
                    expected: title('Should be'),
                    counted: title('Counted'),
                    loose: title('Loose'),
                    difference: title('Difference'),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: scroll,
                    itemCount: items.length,
                    itemExtent: rowHeight(context),
                    itemBuilder: (context, i) => _CountRow(
                      key: ValueKey(i),
                      item: items[i],
                      product: productOf(i),
                      controller: controllers[i],
                      focus: focusOf(i),
                      packed: packed,
                      roomy: roomy,
                      scale: scale,
                      last: i == items.length - 1,
                      onChanged: onChanged,
                      onDone: () => onDone(i),
                    ),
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

class _Line extends StatelessWidget {
  const _Line({
    required this.packed,
    required this.roomy,
    required this.scale,
    required this.name,
    required this.expected,
    required this.counted,
    required this.difference,
    this.loose,
    this.zero,
  });

  /// Something in the count comes in boxes, so there is a second field.
  final bool packed;

  /// "Mark as Zero" has room for its words.
  final bool roomy;
  final double scale;
  final Widget name;
  final Widget expected;
  final Widget counted;
  final Widget? loose;
  final Widget difference;
  final Widget? zero;

  /// What all but the name takes, without the gaps.
  static double fixed(bool packed, bool roomy) =>
      68 + 104 + (packed ? 88 : 0) + 92 + (roomy ? 112 : 40);

  @override
  Widget build(BuildContext context) {
    Widget end(double width, Widget? child) => SizedBox(
      width: width * scale,
      child: child == null
          ? null
          : Align(alignment: Alignment.centerRight, child: child),
    );
    return Row(
      children: [
        Expanded(child: name),
        const SizedBox(width: 10),
        end(68, expected),
        const SizedBox(width: 14),
        end(104, counted),
        if (packed) ...[const SizedBox(width: 8), end(88, loose)],
        const SizedBox(width: 10),
        end(92, difference),
        const SizedBox(width: 6),
        end(roomy ? 112 : 40, zero),
      ],
    );
  }
}

class _CountRow extends StatefulWidget {
  const _CountRow({
    super.key,
    required this.item,
    required this.product,
    required this.controller,
    required this.focus,
    required this.packed,
    required this.roomy,
    required this.scale,
    required this.last,
    required this.onChanged,
    required this.onDone,
  });

  final StockTakeItem item;
  final ProductModel? product;
  final TextEditingController controller;
  final FocusNode focus;
  final bool packed;
  final bool roomy;
  final double scale;
  final bool last;
  final VoidCallback onChanged;
  final VoidCallback onDone;

  @override
  State<_CountRow> createState() => _CountRowState();
}

class _CountRowState extends State<_CountRow> {
  /// For what comes in boxes: full boxes and loose pieces. The controller of
  /// the line always holds the sum in pieces.
  final _packs = TextEditingController();
  final _loose = TextEditingController();
  final _looseFocus = FocusNode(debugLabel: 'loose pieces');

  /// Its own writing must not come back and turn "15 pcs" into "1 box 5 pcs"
  /// under the cursor.
  bool _writing = false;
  bool _here = false;

  bool get _inPacks => widget.product?.hasPackUnit ?? false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changedOutside);
    _split();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changedOutside);
    _packs.dispose();
    _loose.dispose();
    _looseFocus.dispose();
    super.dispose();
  }

  void _changedOutside() {
    if (!_writing) _split();
  }

  void _split() {
    if (!_inPacks) return;
    final total = int.tryParse(widget.controller.text.trim());
    if (total == null) {
      _packs.text = '';
      _loose.text = '';
      return;
    }
    final UnitSplit(:packs, :pieces) = splitBaseQuantity(
      baseQuantity: total,
      unitsPerPack: widget.product!.unitsPerPack,
    );
    _packs.text = packs == 0 ? '' : '$packs';
    _loose.text = pieces == 0 && packs > 0 ? '' : '$pieces';
  }

  void _sum(String _) {
    final packs = _packs.text.trim();
    final loose = _loose.text.trim();
    _writing = true;
    widget.controller.text = packs.isEmpty && loose.isEmpty
        ? ''
        : '${toBaseQuantity(packs: int.tryParse(packs) ?? 0, pieces: int.tryParse(loose) ?? 0, unitsPerPack: widget.product!.unitsPerPack)}';
    _writing = false;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final product = widget.product;
    final typed = widget.controller.text;
    final difference = typed.isEmpty
        ? null
        : differenceOf(context, (int.tryParse(typed) ?? 0) - item.expectedQty);
    final name = item.productName.isEmpty ? 'No name' : item.productName;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (here) => setState(() => _here = here),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: _here ? AppTheme.primaryTint(context) : null,
          border: Border(
            bottom: widget.last
                ? BorderSide.none
                : BorderSide(color: AppTheme.dividerC(context)),
          ),
        ),
        child: _Line(
          packed: widget.packed,
          roomy: widget.roomy,
          scale: widget.scale,
          name: Row(
            children: [
              product == null
                  ? ProductAvatar(
                      look: ProductLook.named(item.productName),
                      size: 36,
                    )
                  : ProductAvatar.of(product, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
          expected: FigureCell('${item.expectedQty}', strong: false),
          counted: _inPacks
              ? GoodsField(
                  controller: _packs,
                  focusNode: widget.focus,
                  label: 'Counted, $name, ${product!.packUnit}',
                  unit: product.packUnit,
                  onChanged: _sum,
                  onDone: _looseFocus.requestFocus,
                )
              : GoodsField(
                  controller: widget.controller,
                  focusNode: widget.focus,
                  label: 'Counted, $name',
                  unit: product?.baseUnit,
                  onChanged: (_) => widget.onChanged(),
                  onDone: widget.onDone,
                ),
          loose: !_inPacks
              ? null
              : GoodsField(
                  controller: _loose,
                  focusNode: _looseFocus,
                  label: 'Loose, $name',
                  unit: product!.baseUnit,
                  onChanged: _sum,
                  onDone: widget.onDone,
                ),
          difference: difference == null
              ? const TextCell('')
              : FigureCell(difference.$1, color: difference.$2),
          // Tab goes from number to number, not through the buttons.
          zero: ExcludeFocus(
            child: widget.roomy
                ? TextButton(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _zero,
                    child: const Text('Mark as Zero', maxLines: 1),
                  )
                : IconButton(
                    tooltip: 'Mark as Zero',
                    onPressed: _zero,
                    icon: const Icon(Icons.exposure_zero_rounded, size: 20),
                  ),
          ),
        ),
      ),
    );
  }

  void _zero() {
    widget.controller.text = '0';
    widget.onChanged();
  }
}
