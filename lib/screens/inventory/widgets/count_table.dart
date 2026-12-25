import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/stock_take_model.dart';
import '../../../services/count_sheet.dart';
import '../../../utils/product_look.dart';
import '../../../utils/unit_conversion.dart';
import '../../../widgets/goods_table.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/records.dart';

/// "Right", "4 missing", "2 too many", with its colour.
(String, Color) differenceOf(BuildContext context, int off) => off == 0
    ? ('Right', AppTheme.success(context))
    : off < 0
    ? ('${-off} missing', AppTheme.danger(context))
    : ('$off too many', AppTheme.danger(context));

/// What one should know about a line besides the numbers: some of it is kept
/// aside, some was sold since, or somebody else counted it.
String countNote(CountSheet sheet, StockTakeItem item) {
  final aside = sheet.keptAside(item);
  final since = sheet.movedSince(item);
  return [
    if (!item.counted && aside > 0) '$aside of them kept aside, count them too',
    if (since < 0) '${-since} went out since',
    if (since > 0) '$since came in since',
    if (item.countedBy.isNotEmpty && item.countedBy != sheet.by)
      'counted by ${item.countedBy}',
  ].join(', ');
}

/// One number typed as full boxes and loose pieces. [total] always holds the
/// sum in pieces.
class BoxesAndLoose {
  BoxesAndLoose(this.total, this.inBox) {
    total.addListener(_outside);
    _split();
  }

  final TextEditingController total;
  final int inBox;
  final boxes = TextEditingController();
  final loose = TextEditingController();
  final looseFocus = FocusNode(debugLabel: 'loose pieces');

  /// Its own writing must not come back and turn "15 pcs" into "1 box 5 pcs"
  /// under the cursor.
  bool _writing = false;

  void _outside() {
    if (!_writing) _split();
  }

  void _split() {
    final sum = int.tryParse(total.text.trim());
    if (sum == null) {
      boxes.text = '';
      loose.text = '';
      return;
    }
    final UnitSplit(:packs, :pieces) = splitBaseQuantity(
      baseQuantity: sum,
      unitsPerPack: inBox,
    );
    boxes.text = packs == 0 ? '' : '$packs';
    loose.text = pieces == 0 && packs > 0 ? '' : '$pieces';
  }

  /// One of the two was typed in.
  void typed() {
    final packs = boxes.text.trim();
    final pieces = loose.text.trim();
    _writing = true;
    total.text = packs.isEmpty && pieces.isEmpty
        ? ''
        : '${toBaseQuantity(packs: int.tryParse(packs) ?? 0, pieces: int.tryParse(pieces) ?? 0, unitsPerPack: inBox)}';
    _writing = false;
  }

  void dispose() {
    total.removeListener(_outside);
    boxes.dispose();
    loose.dispose();
    looseFocus.dispose();
  }
}

/// The lines of a stock count as a table to type in: a number, Enter, the next
/// line. The names of the columns stay at the top.
class CountTable extends StatelessWidget {
  const CountTable({
    super.key,
    required this.sheet,
    required this.items,
    required this.textOf,
    required this.focusOf,
    required this.productOf,
    required this.stuck,
    required this.scroll,
    required this.onTyped,
    required this.onDone,
  });

  final CountSheet sheet;
  final List<StockTakeItem> items;

  /// The field of a product: what is typed in it, in single pieces.
  final TextEditingController Function(StockTakeItem item) textOf;
  final FocusNode Function(StockTakeItem item) focusOf;
  final ProductModel? Function(StockTakeItem item) productOf;

  /// Why a number could not be saved, by product.
  final Map<String, String> stuck;
  final ScrollController scroll;
  final ValueChanged<StockTakeItem> onTyped;

  /// Enter was pressed in this line.
  final ValueChanged<int> onDone;

  static double rowHeight(BuildContext context) =>
      56 * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final packed = items.any((i) => productOf(i)?.hasPackUnit ?? false);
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
                      key: ValueKey((i, items[i].productId)),
                      sheet: sheet,
                      item: items[i],
                      product: productOf(items[i]),
                      stuck: stuck[items[i].productId],
                      controller: textOf(items[i]),
                      focus: focusOf(items[i]),
                      packed: packed,
                      roomy: roomy,
                      scale: scale,
                      last: i == items.length - 1,
                      onTyped: () => onTyped(items[i]),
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
    this.quick,
  });

  /// Something in the count comes in boxes, so there is a second field.
  final bool packed;

  /// The buttons have room for words.
  final bool roomy;
  final double scale;
  final Widget name;
  final Widget expected;
  final Widget counted;
  final Widget? loose;
  final Widget difference;
  final Widget? quick;

  /// What all but the name takes, without the gaps.
  static double fixed(bool packed, bool roomy) =>
      76 + 104 + (packed ? 88 : 0) + 92 + (roomy ? 136 : 80);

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
        end(76, expected),
        const SizedBox(width: 14),
        end(104, counted),
        if (packed) ...[const SizedBox(width: 8), end(88, loose)],
        const SizedBox(width: 10),
        end(92, difference),
        const SizedBox(width: 6),
        end(roomy ? 136 : 80, quick),
      ],
    );
  }
}

class _CountRow extends StatefulWidget {
  const _CountRow({
    super.key,
    required this.sheet,
    required this.item,
    required this.product,
    required this.stuck,
    required this.controller,
    required this.focus,
    required this.packed,
    required this.roomy,
    required this.scale,
    required this.last,
    required this.onTyped,
    required this.onDone,
  });

  final CountSheet sheet;
  final StockTakeItem item;
  final ProductModel? product;
  final String? stuck;
  final TextEditingController controller;
  final FocusNode focus;
  final bool packed;
  final bool roomy;
  final double scale;
  final bool last;
  final VoidCallback onTyped;
  final VoidCallback onDone;

  @override
  State<_CountRow> createState() => _CountRowState();
}

class _CountRowState extends State<_CountRow> {
  BoxesAndLoose? _parts;
  bool _here = false;

  @override
  void initState() {
    super.initState();
    _byTheBox();
  }

  @override
  void didUpdateWidget(_CountRow old) {
    super.didUpdateWidget(old);
    // The products can arrive after the count.
    if (_parts?.inBox != _inBox) _byTheBox();
  }

  int? get _inBox => widget.product?.hasPackUnit ?? false
      ? widget.product!.unitsPerPack
      : null;

  void _byTheBox() {
    _parts?.dispose();
    _parts = switch (_inBox) {
      final inBox? => BoxesAndLoose(widget.controller, inBox),
      null => null,
    };
  }

  @override
  void dispose() {
    _parts?.dispose();
    super.dispose();
  }

  void _typed(String _) {
    _parts?.typed();
    widget.onTyped();
  }

  void _write(int count) {
    widget.controller.text = '$count';
    widget.onTyped();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final product = widget.product;
    final parts = _parts;
    final should = widget.sheet.shouldBe(item);
    final difference = item.counted
        ? differenceOf(context, item.difference)
        : null;
    final name = item.productName.isEmpty ? 'No name' : item.productName;
    final note = widget.stuck ?? countNote(widget.sheet, item);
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
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: note.isEmpty ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    if (note.isNotEmpty)
                      Tooltip(
                        message: note,
                        child: Text(
                          note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: widget.stuck == null
                                ? AppTheme.textTer(context)
                                : AppTheme.danger(context),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          expected: FigureCell('$should', strong: false),
          counted: parts != null
              ? GoodsField(
                  controller: parts.boxes,
                  focusNode: widget.focus,
                  label: 'Counted, $name, ${product!.packUnit}',
                  unit: product.packUnit,
                  hint: '',
                  onChanged: _typed,
                  onDone: parts.looseFocus.requestFocus,
                )
              : GoodsField(
                  controller: widget.controller,
                  focusNode: widget.focus,
                  label: 'Counted, $name',
                  unit: product?.baseUnit,
                  hint: '',
                  onChanged: _typed,
                  onDone: widget.onDone,
                ),
          loose: parts == null
              ? null
              : GoodsField(
                  controller: parts.loose,
                  focusNode: parts.looseFocus,
                  label: 'Loose, $name',
                  unit: product!.baseUnit,
                  hint: '',
                  onChanged: _typed,
                  onDone: widget.onDone,
                ),
          difference: difference == null
              ? const TextCell('')
              : FigureCell(difference.$1, color: difference.$2),
          // Tab goes from number to number, not through the buttons.
          quick: ExcludeFocus(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!item.counted && should > 0)
                    _Quick(
                      icon: Icons.check_rounded,
                      words: 'Right',
                      says: '$should is right',
                      roomy: widget.roomy,
                      onTap: () => _write(should),
                    ),
                  if (item.countedQty != 0 || !item.counted)
                    _Quick(
                      icon: Icons.exposure_zero_rounded,
                      words: 'None',
                      says: 'None left',
                      roomy: widget.roomy,
                      onTap: () => _write(0),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One click in place of a number that has to be typed.
class _Quick extends StatelessWidget {
  const _Quick({
    required this.icon,
    required this.words,
    required this.says,
    required this.roomy,
    required this.onTap,
  });

  final IconData icon;
  final String words;
  final String says;
  final bool roomy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: says,
    child: roomy
        ? TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: onTap,
            child: Text(words, maxLines: 1),
          )
        : IconButton(
            onPressed: onTap,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 36, height: 40),
            icon: Icon(icon, size: 20),
          ),
  );
}
