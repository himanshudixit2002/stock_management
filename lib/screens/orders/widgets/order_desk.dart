import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../utils/desk.dart';
import '../../../utils/responsive.dart';
import '../../../utils/unit_conversion.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/goods_table.dart';
import '../../../widgets/records.dart';
import '../../../widgets/searchable_picker.dart';
import '../../../widgets/success_overlay.dart';
import 'order_kit.dart';

// The half of the order kit that only a computer shows: the table of a list, the
// panels of a form, and the lines of goods that are typed without the mouse.

/// Says that a step is done. A phone then goes back to the list. Beside its list
/// the record stays open, to show how it stands now.
void showOrderDone(BuildContext context, {required String message}) =>
    showSuccessOverlay(
      context,
      message: message,
      popAfter: !Desk.inPane(context),
    );

/// How wide the right half of a page is. In a small window the goods need the
/// room more.
double orderSideWidth(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 1180 ? 316 : 380;

/// The search and the choices over a list: one line on a computer, and as they
/// always were on a phone.
class OrderListTools extends StatelessWidget {
  const OrderListTools({
    super.key,
    this.search,
    this.chips = const [],
    this.searchOnPhone = false,
  });

  final Widget? search;
  final List<Widget> chips;

  /// Most of these lists are short, and on a phone their search would only push
  /// them down.
  final bool searchOnPhone;

  @override
  Widget build(BuildContext context) {
    if (Desk.of(context)) return ListTools(search: search, chips: chips);
    final side = Responsive.horizontalPadding(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (searchOnPhone && search != null)
          Padding(
            padding: EdgeInsets.fromLTRB(side, 12, side, 4),
            child: search,
          ),
        if (chips.isNotEmpty) OrderChips(children: chips),
      ],
    );
  }
}

/// The search over a list, with a cross to empty it.
class OrderSearch extends StatelessWidget {
  const OrderSearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final desk = Desk.of(context);
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Icon(Icons.search_rounded, size: desk ? 20 : null),
        suffixIcon: controller.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Clear search',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              )
            : null,
        isDense: desk ? true : null,
      ),
      onChanged: onChanged,
    );
  }
}

/// Whether one of [words] holds what was typed in the search.
bool orderFound(String typed, Iterable<String> words) {
  final search = typed.trim().toLowerCase();
  return search.isEmpty || words.any((w) => w.toLowerCase().contains(search));
}

/// The records of a list: a table on a computer, cards on a phone, and [nothing]
/// when the search or a choice leaves none.
class OrderRecords<T> extends StatelessWidget {
  const OrderRecords({
    super.key,
    required this.records,
    required this.columns,
    required this.card,
    required this.idOf,
    required this.onOpen,
    required this.nothing,
    this.figures,
    this.opensFirst = true,
  });

  /// See [Records.opensFirst]. Not for records that open as a form.
  final bool opensFirst;
  final List<T> records;
  final List<RecordColumn<T>> columns;
  final Widget Function(BuildContext context, T record) card;
  final String Function(T record) idOf;
  final void Function(T record) onOpen;
  final Widget nothing;

  /// Over the table of a computer. It goes away with it when one scrolls.
  final Widget? figures;

  @override
  Widget build(BuildContext context) {
    final head = Desk.of(context) ? figures : null;
    if (records.isNotEmpty) {
      return Records<T>(
        records: records,
        columns: columns,
        card: card,
        idOf: idOf,
        opensFirst: opensFirst,
        onOpen: onOpen,
        head: head,
        top: 4,
      );
    }
    if (head == null) return nothing;
    final side = Responsive.horizontalPadding(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: EdgeInsets.fromLTRB(side, 4, side, 0), child: head),
        Expanded(child: nothing),
      ],
    );
  }
}

/// A name, a figure, and its colour when it says something.
typedef OrderFigure = (String name, String value, Color? color);

/// The figures of a list side by side on one low panel, and at its end what one
/// should know. As cards they were as wide as half the window, for two digits.
class OrderFigures extends StatelessWidget {
  const OrderFigures(this.figures, {super.key, this.note = ''});

  final List<OrderFigure> figures;
  final String note;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 11, 16, 12),
    child: Row(
      // The note at the other end, however few figures there are.
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Wrap(
            spacing: 44,
            runSpacing: 8,
            children: [
              for (final (name, value, color) in figures)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                    Text(
                      value,
                      style: AppTheme.display(
                        20,
                        color: color ?? AppTheme.textPri(context),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(width: 24),
          Flexible(
            child: Text(
              note,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppTheme.warning(context),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// How much of it came, was sent or was picked, in a column of a table.
class OrderProgressCell extends StatelessWidget {
  const OrderProgressCell({
    super.key,
    required this.done,
    required this.of,
    this.waiting = true,
  });

  final int done;
  final int of;

  /// Whether the rest is still expected. Nothing of a draft or of a cancelled
  /// order came, and nothing will.
  final bool waiting;

  /// To sort by. Null, at the end, is what never began.
  static double? part(int done, int of, {bool waiting = true}) =>
      of <= 0 || (done <= 0 && !waiting) ? null : done / of;

  @override
  Widget build(BuildContext context) {
    if (part(done, of, waiting: waiting) == null) return const TextCell('');
    if (done >= of) {
      return TextCell('All $of', color: AppTheme.success(context));
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        TextCell('$done of $of'),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: (done / of).clamp(0.0, 1.0),
            minHeight: 5,
            color: AppTheme.primary(context),
            backgroundColor: AppTheme.well(context),
          ),
        ),
      ],
    );
  }
}

/// A panel of a form on a computer. Its fields have names of their own, so many
/// need no [title].
class OrderPanel extends StatelessWidget {
  const OrderPanel({
    super.key,
    this.title,
    this.trailing,
    required this.children,
  });

  final String? title;

  /// A small button at the end of the title.
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: EdgeInsets.fromLTRB(16, title == null ? 18 : 14, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        if (title case final title?)
          SizedBox(
            height: 32,
            child: Row(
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
          ),
        ...children,
      ],
    ),
  );
}

/// [parts] with the room between panels.
List<Widget> orderApart(List<Widget> parts, {double gap = 14}) => [
  for (final (i, part) in parts.indexed) ...[
    if (i > 0) SizedBox(height: gap),
    part,
  ],
];

/// Words in small letters under the button: what it does, and what it does not.
class OrderSmallPrint extends StatelessWidget {
  const OrderSmallPrint(this.words, {super.key});

  final String words;

  @override
  Widget build(BuildContext context) => Text(
    words,
    style: TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppTheme.textSec(context),
    ),
  );
}

/// Where the cursor goes on a page where goods are typed: from the name of a
/// product to how many of it, and with Enter back for the next one.
class OrderCursor {
  /// For the `GoodsSearch`.
  final goods = FocusNode(debugLabel: 'goods search');
  final _many = <Object, FocusNode>{};

  /// For the number of one line. [line] is anything that names it.
  FocusNode many(Object line) =>
      _many.putIfAbsent(line, () => FocusNode(debugLabel: 'how many'));

  void toMany(Object line) => _to(many(line));
  void toGoods() => _to(goods);

  /// When it has been drawn. On a phone it never is.
  void _to(FocusNode field) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (field.context?.mounted ?? false) field.requestFocus();
      });

  void dispose() {
    goods.dispose();
    for (final field in _many.values) {
      field.dispose();
    }
  }
}

/// One of a list, found by typing: who an order is with, or which order. A few
/// letters and Enter, or a click, as the list opens by itself.
///
/// On a phone it is an [OrderPickField], which opens the list over the page.
class OrderFindField extends StatefulWidget {
  const OrderFindField({
    super.key,
    required this.label,
    required this.icon,
    required this.hint,
    required this.items,
    required this.selected,
    required this.name,
    required this.onPicked,
    this.detail = '',
    this.picture,
    this.onClear,
    this.onEmpty,
    this.autofocus = false,
  });

  final String label;

  /// Shown while nothing is picked.
  final IconData icon;
  final String hint;

  /// One that [PickerItem.isAction] stands last, whatever is typed: "Add a new
  /// supplier".
  final List<PickerItem> items;

  /// The value of the picked one, and its name.
  final String? selected;
  final String name;
  final ValueChanged<String> onPicked;

  /// A phone number, or how much is left to send.
  final String detail;

  /// For what is not a person or a firm; 30 wide.
  final Widget? picture;

  /// For one that may stay empty.
  final VoidCallback? onClear;

  /// What Enter does in the box that nobody wrote in. Without it, it opens the
  /// list.
  final VoidCallback? onEmpty;

  /// The cursor is in it when the page opens. The list then waits for a letter, a
  /// click or the arrow down: it lay over a page nobody had looked at yet.
  final bool autofocus;

  @override
  State<OrderFindField> createState() => _OrderFindFieldState();
}

class _OrderFindFieldState extends State<OrderFindField> {
  late final _words = TextEditingController(text: widget.name);
  final _focus = FocusNode(debugLabel: 'found by typing');

  /// Not something to pick, only what there is to say.
  static const _nothing = PickerItem(value: '', label: 'Nothing found');

  @override
  void initState() {
    super.initState();
    _focus.addListener(_cameOrWent);
  }

  @override
  void didUpdateWidget(OrderFindField old) {
    super.didUpdateWidget(old);
    if (widget.name != old.name && widget.name != _words.text) {
      _words.text = widget.name;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _words.dispose();
    super.dispose();
  }

  /// Not opened yet, as the cursor came by itself.
  late bool _waits = widget.autofocus;

  void _cameOrWent() {
    if (_focus.hasFocus) {
      if (!_waits) _open();
    } else if (_words.text != widget.name) {
      // Left half typed. What was picked still stands.
      _words.text = widget.name;
    }
  }

  /// The whole list, with the name marked so that typing replaces it.
  void _open() {
    _waits = false;
    if (_words.text != widget.name) return;
    // The list is only made anew when the words change.
    _words.text = widget.name.isEmpty ? ' ' : '';
    _words.value = TextEditingValue(
      text: widget.name,
      selection: TextSelection(baseOffset: 0, extentOffset: widget.name.length),
    );
  }

  Iterable<PickerItem> _find(TextEditingValue typed) {
    // It is asked as soon as the cursor stands in the box.
    if (_waits && typed.text == widget.name) return const [];
    final search = typed.text.trim().toLowerCase();
    final all = widget.items.where((i) => !i.isAction);
    final actions = widget.items.where((i) => i.isAction);
    final Iterable<PickerItem> found;
    if (search.isEmpty || typed.text == widget.name) {
      // The picked one comes first, so that Enter keeps it.
      found = [
        ...all.where((i) => i.value == widget.selected),
        ...all.where((i) => i.value != widget.selected),
      ];
    } else {
      bool begins(PickerItem i) => i.label.toLowerCase().startsWith(search);
      final some = all
          .where((i) => orderFound(search, [i.label, i.subtitle ?? '']))
          .toList();
      found = [
        ...some.where(begins),
        ...some.where((i) => !begins(i)),
        if (some.isEmpty && actions.isEmpty) _nothing,
      ];
    }
    return [...found.take(60), ...actions];
  }

  void _picked(PickerItem item) {
    if (item.value.isNotEmpty) widget.onPicked(item.value);
  }

  @override
  Widget build(BuildContext context) {
    final picked = widget.name.isNotEmpty;
    return RawAutocomplete<PickerItem>(
      textEditingController: _words,
      focusNode: _focus,
      displayStringForOption: (item) =>
          item.isAction || item.value.isEmpty ? widget.name : item.label,
      optionsBuilder: _find,
      onSelected: _picked,
      fieldViewBuilder: (context, controller, focus, submit) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (!_waits ||
              event is! KeyDownEvent ||
              event.logicalKey != LogicalKeyboardKey.arrowDown) {
            return KeyEventResult.ignored;
          }
          _open();
          return KeyEventResult.handled;
        },
        child: TextField(
          controller: controller,
          focusNode: focus,
          autofocus: widget.autofocus,
          onTap: _open,
          onChanged: (_) => _waits = false,
          onSubmitted: (_) {
            if (_waits) {
              _waits = false;
              focus.requestFocus();
              return widget.onEmpty == null ? _open() : widget.onEmpty!();
            }
            submit();
            // Whoever opened this field sends the cursor on when one was picked.
            focus.requestFocus();
          },
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPri(context),
          ),
          decoration: InputDecoration(
            labelText: widget.label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            hintText: widget.hint,
            helperText: picked && widget.detail.isNotEmpty
                ? widget.detail
                : null,
            helperMaxLines: 3,
            prefixIcon: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: picked
                    ? widget.picture ?? LetterBlock(widget.name, size: 32)
                    : Icon(widget.icon),
              ),
            ),
            suffixIcon: picked && widget.onClear != null
                ? ExcludeFocus(
                    child: IconButton(
                      onPressed: widget.onClear,
                      icon: const Icon(Icons.close_rounded, size: 18),
                      tooltip: 'Clear selection',
                    ),
                  )
                : const Icon(Icons.expand_more_rounded),
          ),
        ),
      ),
      optionsViewBuilder: (context, choose, found) => Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Material(
            elevation: 8,
            color: AppTheme.card(context),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              side: BorderSide(color: AppTheme.dividerC(context)),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (final (i, item) in found.indexed)
                    _FoundOne(
                      item,
                      chosen: AutocompleteHighlightedOption.of(context) == i,
                      picked: item.value == widget.selected,
                      onTap: () => choose(item),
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

class _FoundOne extends StatelessWidget {
  const _FoundOne(
    this.item, {
    required this.chosen,
    required this.picked,
    required this.onTap,
  });

  final PickerItem item;

  /// The one that Enter takes.
  final bool chosen;
  final bool picked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (chosen) {
      // With the arrow keys it can walk out of the list.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Scrollable.ensureVisible(context, alignment: .5);
      });
    }
    final leading =
        item.leading ??
        (item.isAction
            ? Icon(Icons.add_rounded, color: AppTheme.primaryText(context))
            : null);
    return InkWell(
      onTap: onTap,
      child: ColoredBox(
        color: chosen ? AppTheme.primaryTint(context) : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              if (leading != null) ...[
                SizedBox(width: 36, height: 36, child: Center(child: leading)),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: item.isAction
                            ? AppTheme.primaryText(context)
                            : AppTheme.textPri(context),
                      ),
                    ),
                    if (item.subtitle case final words? when words.isNotEmpty)
                      Text(
                        words,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textTer(context),
                        ),
                      ),
                  ],
                ),
              ),
              if (picked && !item.isAction)
                Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: AppTheme.primary(context),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One column of an [OrderTable].
class OrderColumn extends GoodsColumn {
  const OrderColumn(
    super.title, {
    super.width,
    super.end = true,
    this.from = 0,
  });

  /// The product, which takes what is left.
  const OrderColumn.name([super.title = 'Product']) : from = 0;

  /// How wide the table must be for this column. What only tells something goes
  /// before what is typed.
  final double from;
}

/// A [GoodsTable] that also fits a small window: its fields get narrower, and
/// what matters least goes.
class OrderTable extends StatelessWidget {
  const OrderTable({
    super.key,
    required this.columns,
    required this.count,
    required this.cells,
    this.keyOf,
    this.onRemove,
    this.foot,
    this.empty = 'Nothing on it yet. Type a name below.',
  });

  final List<OrderColumn> columns;
  final int count;

  /// One widget for each of [columns], also for those that do not show.
  final List<Widget> Function(BuildContext context, int line) cells;
  final Key Function(int line)? keyOf;
  final void Function(int line)? onRemove;
  final Widget? foot;
  final String empty;

  /// The room a product needs to be told from another one, its toy with it.
  static const double _nameWidth = 200;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final shown = [
        for (final (i, c) in columns.indexed)
          if (box.maxWidth >= c.from) i,
      ];
      final fields = shown.fold(0.0, (sum, i) => sum + (columns[i].width ?? 0));
      final between = 8.0 * (shown.length - 1) + (onRemove == null ? 0 : 40);
      final part = fields == 0
          ? 1.0
          : ((box.maxWidth - between - _nameWidth) / fields).clamp(.72, 1.0);
      return GoodsTable(
        columns: [
          for (final i in shown)
            GoodsColumn(
              columns[i].title,
              width: columns[i].width == null ? null : columns[i].width! * part,
              end: columns[i].end,
            ),
        ],
        count: count,
        cells: (context, line) {
          final all = cells(context, line);
          return [for (final i in shown) all[i]];
        },
        keyOf: keyOf,
        onRemove: onRemove,
        foot: foot,
        empty: empty,
      );
    },
  );
}

/// The product of a line on the page of a record. A name that is cut can be read
/// by pointing at it.
class OrderName extends StatelessWidget {
  const OrderName(this.name, {super.key, this.line, this.lineColor});

  final String name;
  final String? line;
  final Color? lineColor;

  @override
  Widget build(BuildContext context) {
    final words = GoodsName(
      name.isEmpty ? 'Product without a name' : name,
      line: line,
      lineColor: lineColor,
    );
    return name.length <= 40 ? words : Tooltip(message: name, child: words);
  }
}

/// How many, in a column of an [OrderTable]: boxes and loose pieces side by side
/// for what comes in boxes, else one number.
class OrderCountFields extends StatelessWidget {
  const OrderCountFields({
    super.key,
    required this.packs,
    required this.pieces,
    required this.packUnit,
    required this.baseUnit,
    required this.inPacks,
    required this.besidePacks,
    this.focusNode,
    this.validator,
    this.onChanged,
    this.onDone,
  });

  /// The number itself for what does not come in boxes.
  final TextEditingController packs;
  final TextEditingController pieces;
  final String packUnit;
  final String baseUnit;
  final bool inPacks;

  /// Whether another line comes in boxes. Then the pieces stand under pieces.
  final bool besidePacks;
  final FocusNode? focusNode;
  final FormFieldValidator<String>? validator;
  final VoidCallback? onChanged;
  final VoidCallback? onDone;

  static OrderColumn column({required bool packed}) =>
      OrderColumn('How many', width: packed ? 188 : 104);

  @override
  Widget build(BuildContext context) {
    final first = _field('How many', packs, inPacks ? packUnit : baseUnit);
    if (!besidePacks) return first;
    return Row(
      spacing: 6,
      children: [
        Expanded(child: inPacks ? first : const SizedBox.shrink()),
        Expanded(child: inPacks ? _field('Loose', pieces, baseUnit) : first),
      ],
    );
  }

  Widget _field(String label, TextEditingController controller, String unit) =>
      GoodsField(
        controller: controller,
        label: label,
        unit: unit.isEmpty ? null : unit,
        focusNode: controller == packs ? focusNode : null,
        validator: controller == packs ? validator : null,
        onChanged: (_) => onChanged?.call(),
        onDone: onDone,
      );
}

/// Writes into a field of a form when all is built. Its form wants to be built
/// again for that, and cannot in the middle of it.
void _afterBuild(State state, VoidCallback write) =>
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (state.mounted) write();
    });

/// [OrderCountFields] for a page that keeps only the number of pieces.
class OrderCountCell extends StatefulWidget {
  const OrderCountCell({
    super.key,
    required this.quantity,
    required this.onChanged,
    required this.product,
    required this.unit,
    required this.besidePacks,
    this.focusNode,
    this.onDone,
  });

  final int quantity;
  final ValueChanged<int> onChanged;

  /// Knows how many go in a box. Null for one that is gone from the shop.
  final ProductModel? product;
  final String unit;
  final bool besidePacks;
  final FocusNode? focusNode;
  final VoidCallback? onDone;

  @override
  State<OrderCountCell> createState() => _OrderCountCellState();
}

class _OrderCountCellState extends State<OrderCountCell> {
  final _packs = TextEditingController();
  final _pieces = TextEditingController();

  int get _perPack => widget.product?.unitsPerPack ?? 1;
  bool get _inPacks => _perPack > 1;

  int get _typed => toBaseQuantity(
    packs: int.tryParse(_packs.text) ?? 0,
    pieces: _inPacks ? int.tryParse(_pieces.text) ?? 0 : 0,
    unitsPerPack: _perPack,
  );

  @override
  void initState() {
    super.initState();
    _split();
  }

  @override
  void didUpdateWidget(OrderCountCell old) {
    super.didUpdateWidget(old);
    // Only when it was changed from outside: 15 loose pieces must not jump to a
    // box and 3 while they are typed.
    if (widget.quantity != _typed) _afterBuild(this, _split);
  }

  @override
  void dispose() {
    _packs.dispose();
    _pieces.dispose();
    super.dispose();
  }

  void _split() {
    if (!_inPacks) {
      _packs.text = '${widget.quantity}';
      return;
    }
    final parts = splitBaseQuantity(
      baseQuantity: widget.quantity,
      unitsPerPack: _perPack,
    );
    _packs.text = '${parts.packs}';
    _pieces.text = '${parts.pieces}';
  }

  @override
  Widget build(BuildContext context) => OrderCountFields(
    packs: _packs,
    pieces: _pieces,
    packUnit: widget.product?.packUnit ?? '',
    baseUnit: _inPacks ? widget.product!.baseUnit : widget.unit,
    inPacks: _inPacks,
    besidePacks: widget.besidePacks,
    focusNode: widget.focusNode,
    onChanged: () => widget.onChanged(_typed),
    onDone: widget.onDone,
  );
}

/// An amount in a column of an [OrderTable], for a page that keeps the number
/// and not the field.
class OrderNumberCell extends StatefulWidget {
  const OrderNumberCell({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.focusNode,
    this.onDone,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final FocusNode? focusNode;
  final VoidCallback? onDone;

  @override
  State<OrderNumberCell> createState() => _OrderNumberCellState();
}

class _OrderNumberCellState extends State<OrderNumberCell> {
  late final _number = TextEditingController(text: _words);

  String get _words => widget.value == 0
      ? ''
      : plainNumber((widget.value * 100).roundToDouble() / 100);

  @override
  void didUpdateWidget(OrderNumberCell old) {
    super.didUpdateWidget(old);
    // "2." is 2 already, and must not lose its point while "2.5" is typed.
    if (widget.value != old.value &&
        widget.value != (double.tryParse(_number.text) ?? 0)) {
      _afterBuild(this, () => _number.text = _words);
    }
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GoodsField(
    controller: _number,
    label: widget.label,
    decimal: true,
    focusNode: widget.focusNode,
    onChanged: (typed) => widget.onChanged(double.tryParse(typed) ?? 0),
    onDone: widget.onDone,
  );
}

/// A few words in a column of an [OrderTable]: why it came back, what a charge
/// is for.
class OrderWordsCell extends StatefulWidget {
  const OrderWordsCell({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.focusNode,
    this.onDone,
  });

  /// Read out, not drawn: the head of the table says it.
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final String? hint;
  final FocusNode? focusNode;
  final VoidCallback? onDone;

  @override
  State<OrderWordsCell> createState() => _OrderWordsCellState();
}

class _OrderWordsCellState extends State<OrderWordsCell> {
  late final _words = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(OrderWordsCell old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _words.text) {
      _words.text = widget.value;
    }
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: TextField(
      controller: _words,
      focusNode: widget.focusNode,
      style: TextStyle(fontSize: 14, color: AppTheme.textPri(context)),
      decoration: orderCellField(hint: widget.hint),
      onChanged: widget.onChanged,
      onSubmitted: (_) => widget.onDone?.call(),
    ),
  );
}

/// As low as a `GoodsField`, for what else is typed or chosen in a line.
InputDecoration orderCellField({String? hint}) => InputDecoration(
  isDense: true,
  hintText: hint,
  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
);
