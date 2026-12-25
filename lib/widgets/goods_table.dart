import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/theme.dart';
import '../models/product_model.dart';
import '../utils/currency.dart';
import '../utils/dialogs.dart';
import '../utils/invoice_barcode_scan.dart';
import '../utils/product_look.dart';
import '../utils/product_search.dart';
import 'product_visuals.dart';

/// Type a few letters or scan a code, press Enter, and the product is on the
/// bill. The first match is chosen already; up and down choose another.
///
/// On a computer it stands under the goods of a bill or an order. It took a tap
/// on "Add item", a tap on the empty line and a search over the whole window
/// for each of them.
class GoodsSearch extends StatefulWidget {
  const GoodsSearch({
    super.key,
    required this.products,
    required this.onPicked,
    this.focusNode,
    this.onScan,
    this.hint = 'Add a product: type its name, or scan it',
    this.showPrice = true,
    this.autofocus = false,
    this.staysAfterScan = true,
    this.onNew,
    this.newWords,
  }) : assert((onNew == null) == (newWords == null));

  /// Hands a code that was scanned into some number field of the page to the
  /// search of that page. False when there is none, or no such product.
  static bool scanned(BuildContext field, String code) {
    final here = ModalRoute.of(field);
    for (final search in _GoodsSearchState._shown.reversed) {
      if (search.mounted && identical(search._route, here)) {
        return search._take(code);
      }
    }
    return false;
  }

  /// A scanner goes on with the next code at once, so the cursor stays here. After
  /// a name was typed it goes wherever [onPicked] sends it, mostly to how many.
  /// False where every scan is followed by a number: counting the shelf.
  final bool staysAfterScan;

  final List<ProductModel> products;
  final ValueChanged<ProductModel> onPicked;

  /// For a name that is in no list: Enter hands it over as it was typed. Without it
  /// nothing happens then, and the words stay.
  final ValueChanged<String>? onNew;

  /// What stands under the box for such a name, in two lines.
  final (String, String) Function(String name)? newWords;

  /// To come back here after the quantity has been typed.
  final FocusNode? focusNode;

  /// Opens the camera, for whoever has no scanner.
  final VoidCallback? onScan;
  final String hint;
  final bool showPrice;
  final bool autofocus;

  @override
  State<GoodsSearch> createState() => _GoodsSearchState();
}

class _GoodsSearchState extends State<GoodsSearch> {
  static final List<_GoodsSearchState> _shown = [];
  ModalRoute<dynamic>? _route;

  /// Whether the found ones have the very code that is in the field.
  bool _byCode = false;

  final _words = TextEditingController();
  late final FocusNode _ownFocus = FocusNode(debugLabel: 'goods search');

  FocusNode get _focus => widget.focusNode ?? _ownFocus;

  @override
  void initState() {
    super.initState();
    _shown.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
  }

  @override
  void dispose() {
    _shown.remove(this);
    _words.dispose();
    _ownFocus.dispose();
    super.dispose();
  }

  bool _take(String code) {
    final found = productsWithBarcode(widget.products, code);
    // Two with the same code: here one can choose.
    if (found.length != 1) return false;
    _byCode = true;
    _picked(found.single);
    return true;
  }

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  /// Products, or the name itself when there is none and it may be a new one. A code
  /// from a scanner is no name.
  Iterable<Object> _find(TextEditingValue typed) {
    final words = typed.text.trim();
    if (words.isEmpty) return const [];
    // A scanner types the whole code and Enter faster than anyone can look.
    final scanned = productsWithBarcode(widget.products, words);
    _byCode = scanned.isNotEmpty;
    if (_byCode) return scanned;
    final found = [
      for (final hit in searchProductsRanked(widget.products, words, limit: 8))
        hit.product,
    ];
    return found.isEmpty && widget.onNew != null && _letter.hasMatch(words)
        ? [words]
        : found;
  }

  /// Each pick gets a new field. The old one still has the last product in its
  /// list, and showed it when the cursor came back.
  int _picks = 0;

  void _chosen(Object it) {
    if (it is ProductModel) return _picked(it);
    setState(() => _picks++);
    _words.clear();
    widget.onNew!(it as String);
  }

  void _picked(ProductModel product) {
    final stays = _byCode && widget.staysAfterScan;
    final focus = _focus;
    setState(() => _picks++);
    _words.clear();
    widget.onPicked(product);
    if (!stays) return;
    // After the page has sent the cursor to the number of the new line. With the
    // cursor there the next code became that number.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (focus.context != null) focus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => RawAutocomplete<Object>(
      key: ValueKey(_picks),
      textEditingController: _words,
      focusNode: _focus,
      displayStringForOption: (it) => it is ProductModel ? it.name : '$it',
      optionsBuilder: _find,
      onSelected: _chosen,
      fieldViewBuilder: (context, controller, focus, submit) => TextField(
        key: const Key('goods-search'),
        controller: controller,
        focusNode: focus,
        autofocus: widget.autofocus && _picks == 0,
        onSubmitted: (_) {
          submit();
          // Nothing found: the words stay, and so does the cursor.
          if (controller.text.isNotEmpty) focus.requestFocus();
        },
        decoration: InputDecoration(
          hintText: widget.hint,
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: widget.onScan == null
              ? null
              : ExcludeFocus(
                  child: IconButton(
                    tooltip: 'Scan with the camera',
                    onPressed: widget.onScan,
                    icon: const Icon(Icons.qr_code_scanner_rounded, size: 20),
                  ),
                ),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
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
              constraints: BoxConstraints(
                maxWidth: box.maxWidth,
                maxHeight: 340,
              ),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 4),
                children: [
                  for (final (i, it) in found.indexed)
                    if (it is ProductModel)
                      _Found(
                        it,
                        showPrice: widget.showPrice,
                        chosen: AutocompleteHighlightedOption.of(context) == i,
                        onTap: () => choose(it),
                      )
                    else
                      _New('$it', widget.newWords!('$it'), () => choose(it)),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// The name that was typed, which is in no list.
class _New extends StatelessWidget {
  const _New(this.name, this.words, this.onTap);

  final String name;
  final (String, String) words;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ColoredBox(
      color: AppTheme.primaryTint(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            ProductAvatar(look: ProductLook.named(name), size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    words.$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    words.$2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textTer(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Found extends StatelessWidget {
  const _Found(
    this.product, {
    required this.chosen,
    required this.showPrice,
    required this.onTap,
  });

  final ProductModel product;
  final bool chosen;
  final bool showPrice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ColoredBox(
      color: chosen ? AppTheme.primaryTint(context) : Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        child: Row(
          children: [
            ProductAvatar.of(product, size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    '${product.formatQuantity(product.quantity)} in stock',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: product.quantity <= 0
                          ? AppTheme.danger(context)
                          : AppTheme.textTer(context),
                    ),
                  ),
                ],
              ),
            ),
            if (showPrice && product.sellingPrice > 0) ...[
              const SizedBox(width: 12),
              Text(
                Money.of(context, product.sellingPrice),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: AppTheme.tabular,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// One column of a [GoodsTable].
class GoodsColumn {
  const GoodsColumn(this.title, {this.width, this.end = false});

  final String title;

  /// Null takes what is left. That is the name of the product.
  final double? width;
  final bool end;
}

/// The goods of a bill or an order as a table to type in: a line for each, and
/// the names of the fields once at the top.
class GoodsTable extends StatelessWidget {
  const GoodsTable({
    super.key,
    required this.columns,
    required this.count,
    required this.cells,
    this.keyOf,
    this.onRemove,
    this.note,
    this.foot,
    this.empty = 'Nothing on it yet. Type a name below.',
  });

  final List<GoodsColumn> columns;
  final int count;

  /// One widget for each column.
  final List<Widget> Function(BuildContext context, int line) cells;

  /// So that a line keeps its fields when the one above is taken away.
  final Key Function(int line)? keyOf;
  final void Function(int line)? onRemove;

  /// What there is to say about a line, under it: not so many are there.
  final Widget? Function(BuildContext context, int line)? note;

  /// Under the last line: a [GoodsSearch].
  final Widget? foot;
  final String empty;

  /// What a product needs to be told from another one, its toy with it.
  static const double _nameWidth = 190;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final fixed = columns.fold(0.0, (sum, c) => sum + (c.width ?? 0));
      final room =
          box.maxWidth -
          _nameWidth -
          8 * (columns.length - 1) -
          (onRemove == null ? 0 : 40);
      // In a small window the fields get narrower, not the name.
      return _table(context, fixed == 0 ? 1 : (room / fixed).clamp(.68, 1.0));
    },
  );

  Widget _table(BuildContext context, double part) {
    final head = TextStyle(
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: AppTheme.textTer(context),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (count > 0) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _line(
              [
                for (final c in columns)
                  Text(
                    c.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: c.end ? TextAlign.end : TextAlign.start,
                    style: head,
                  ),
              ],
              null,
              part,
            ),
          ),
          Divider(height: 1, color: AppTheme.dividerC(context)),
        ] else
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              empty,
              style: TextStyle(fontSize: 14, color: AppTheme.textTer(context)),
            ),
          ),
        for (var i = 0; i < count; i++)
          Container(
            key: keyOf?.call(i),
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppTheme.dividerC(context)),
              ),
            ),
            // Always built the same way: the fields of a line lost what was just
            // being typed when a note came or went under them.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _line(cells(context, i), i, part),
                if (note?.call(context, i) case final note?)
                  Padding(
                    // Under the name, not under its toy.
                    padding: const EdgeInsets.only(left: 44, top: 6),
                    child: note,
                  ),
              ],
            ),
          ),
        if (foot case final foot?) ...[
          SizedBox(height: count > 0 ? 14 : 0),
          foot,
        ],
      ],
    );
  }

  Widget _line(List<Widget> cells, int? line, double part) => Row(
    children: [
      for (final (i, c) in columns.indexed) ...[
        if (i > 0) const SizedBox(width: 8),
        if (c.width case final width?)
          SizedBox(
            width: width * part,
            child: c.end
                ? Align(alignment: Alignment.centerRight, child: cells[i])
                : cells[i],
          )
        else
          Expanded(child: cells[i]),
      ],
      if (onRemove != null)
        SizedBox(
          width: 40,
          child: line == null
              ? null
              : ExcludeFocus(
                  // Tab goes from field to field, not through the crosses.
                  child: IconButton(
                    tooltip: 'Remove',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => onRemove!(line),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ),
        ),
    ],
  );
}

/// The product of a line: its toy and its whole name.
class GoodsName extends StatelessWidget {
  const GoodsName(this.name, {super.key, this.line, this.lineColor});

  final String name;
  final String? line;
  final Color? lineColor;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ProductAvatar(look: ProductLook.named(name), size: 34),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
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
            if (line case final line? when line.isNotEmpty)
              Text(
                line,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: lineColor ?? AppTheme.textTer(context),
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

/// A number in a line of a [GoodsTable]. Coming to it marks what is in it, so
/// that typing replaces it, and Enter goes [onDone].
class GoodsField extends StatefulWidget {
  const GoodsField({
    super.key,
    required this.controller,
    required this.label,
    this.focusNode,
    this.unit,
    this.hint = '0',
    this.decimal = false,
    this.validator,
    this.onChanged,
    this.onDone,
  });

  final TextEditingController controller;

  /// Read out, not drawn: the head of the table says it.
  final String label;
  final FocusNode? focusNode;

  /// Small behind the number: "box".
  final String? unit;

  /// In the empty field. Nothing, where 0 is an answer and empty is none.
  final String hint;
  final bool decimal;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onDone;

  @override
  State<GoodsField> createState() => _GoodsFieldState();
}

class _GoodsFieldState extends State<GoodsField> {
  late final FocusNode _own = FocusNode(debugLabel: widget.label);
  FocusNode get _focus => widget.focusNode ?? _own;
  final _scan = ScanCatcher();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_mark);
  }

  void _done() {
    final code = _scan.caught;
    if (code == null) return widget.onDone?.call();
    _scan.begin(widget.controller.text);
    if (GoodsSearch.scanned(context, code)) return;
    showInfoSnackBar(
      context,
      'That was a barcode. Scan it in the search line.',
    );
    widget.onDone?.call();
  }

  @override
  void didUpdateWidget(GoodsField old) {
    super.didUpdateWidget(old);
    final before = old.focusNode ?? _own;
    if (before != _focus) {
      before.removeListener(_mark);
      _focus.addListener(_mark);
    }
  }

  @override
  void dispose() {
    _focus.removeListener(_mark);
    _own.dispose();
    super.dispose();
  }

  void _mark() {
    if (!_focus.hasFocus) return;
    _scan.begin(widget.controller.text);
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.controller.text.length,
    );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: TextFormField(
      controller: widget.controller,
      focusNode: _focus,
      textAlign: TextAlign.end,
      keyboardType: TextInputType.numberWithOptions(decimal: widget.decimal),
      inputFormatters: [
        widget.decimal
            ? FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))
            : FilteringTextInputFormatter.digitsOnly,
        _scan,
      ],
      style: TextStyle(
        fontSize: 14,
        fontFeatures: AppTheme.tabular,
        color: AppTheme.textPri(context),
      ),
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        suffixText: widget.unit == null ? null : ' ${widget.unit}',
        suffixStyle: TextStyle(fontSize: 12, color: AppTheme.textTer(context)),
        // The line has no room for words under a field; it turns red.
        errorStyle: const TextStyle(fontSize: 0, height: .01),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 11,
        ),
      ),
      validator: widget.validator,
      onChanged: widget.onChanged,
      onFieldSubmitted: (_) => _done(),
    ),
  );
}

/// Keeps a barcode out of a field for how many.
///
/// A scanner types wherever the cursor is, and "how many" was 8901234567890 then.
/// Nobody has ten million of a thing: from the eighth figure on it is a code. The
/// field gets back what was in it, and [caught] has the code.
class ScanCatcher extends TextInputFormatter {
  static const int _most = 7;

  String _before = '';
  String _typed = '';

  /// The whole code, once it was one.
  String? get caught => _typed.isEmpty ? null : _typed;

  /// The cursor has come into the field, and [text] is in it.
  void begin(String text) {
    _before = text;
    _typed = '';
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (_typed.isNotEmpty) {
      // The rest of the code. Something shorter is a hand at work again.
      if (newValue.text.length <= oldValue.text.length) {
        _typed = '';
        return newValue;
      }
      // A browser may not have heard yet that the field was set back, and sends
      // everything from the beginning with every figure.
      _typed = newValue.text.startsWith(_typed)
          ? newValue.text
          : _typed + newValue.text.substring(oldValue.text.length);
      return oldValue;
    }
    if (newValue.text.split('.').first.length <= _most) return newValue;
    _typed = newValue.text;
    return TextEditingValue(
      text: _before,
      selection: TextSelection.collapsed(offset: _before.length),
    );
  }
}
