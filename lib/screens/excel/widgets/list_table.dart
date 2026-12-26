import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/lists/list_plan.dart';
import '../../../widgets/goods_table.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/records.dart';
import 'list_shop_step.dart' show changesOf;

/// The goods of a list on a computer: one line each, and price and number can be
/// typed over where they stand.
class ListTable extends StatelessWidget {
  const ListTable({
    super.key,
    required this.lines,
    required this.money,
    required this.seesCosts,
    required this.onOpen,
    required this.onChanged,
  });

  /// Either all new, or all known.
  final List<ListLine> lines;
  final String Function(double) money;
  final bool seesCosts;
  final ValueChanged<ListLine> onOpen;
  final VoidCallback onChanged;

  static String _sized(ListLine line) {
    final p = line.asProduct;
    return p.size.isEmpty || p.name.contains(p.size)
        ? p.name
        : '${p.name} ${p.size}';
  }

  RecordColumn<ListLine> get _name => RecordColumn(
    'Name',
    flex: 5,
    by: (l) => l.asProduct.name.toLowerCase(),
    cell: (context, l) => NameCell(
      _sized(l),
      picture: ProductAvatar.of(l.asProduct, size: 40),
      line: [
        l.asProduct.categoryName,
        l.asProduct.company,
      ].where((s) => s.isNotEmpty).join(', '),
    ),
  );

  List<RecordColumn<ListLine>> _fresh() {
    bool any(bool Function(ListLine) has) => lines.any(has);
    return [
      _name,
      RecordColumn(
        'How many',
        width: 118,
        end: true,
        by: (l) => l.stockSum ?? 0,
        cell: (context, l) => _TypedCell(
          label: 'How many of ${l.goods.name}',
          value: l.stockSum,
          unit: l.unit,
          onDone: (n) {
            l.countIs(n.round());
            onChanged();
          },
        ),
      ),
      RecordColumn(
        'Price',
        width: 118,
        end: true,
        by: (l) => l.sell ?? 0,
        cell: (context, l) => _TypedCell(
          label: 'Price of ${l.goods.name}',
          value: l.sell,
          decimal: true,
          onDone: (n) {
            if (n > 0) l.sellFor(n);
            onChanged();
          },
        ),
      ),
      if (seesCosts && any((l) => l.cost != null))
        RecordColumn(
          'You pay',
          width: 104,
          end: true,
          from: 720,
          by: (l) => l.cost ?? 0,
          cell: (context, l) =>
              FigureCell(l.cost == null ? null : money(l.cost!), strong: false),
        ),
      if (any((l) => l.mrp != null))
        RecordColumn(
          'MRP',
          width: 80,
          end: true,
          from: 780,
          by: (l) => l.mrp ?? 0,
          cell: (context, l) =>
              FigureCell(l.mrp == null ? null : money(l.mrp!), strong: false),
        ),
      if (any((l) => l.gst != null))
        RecordColumn(
          'GST',
          width: 58,
          end: true,
          from: 860,
          by: (l) => l.gst ?? 0,
          cell: (context, l) => FigureCell(
            l.gst == null ? null : '${_n(l.gst!)}%',
            strong: false,
          ),
        ),
    ];
  }

  static String _n(num v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

  List<RecordColumn<ListLine>> _known() {
    ({String before, String after})? change(ListLine l, String words) {
      for (final c in changesOf(l, money, seesCosts: seesCosts)) {
        if (c.words == words) return (before: c.before, after: c.after);
      }
      return null;
    }

    Widget cell(BuildContext context, ListLine l, String words) {
      final c = change(l, words);
      if (c == null) return const TextCell('');
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Text.rich(
          TextSpan(
            children: [
              if (c.before.isNotEmpty) TextSpan(text: '${c.before} → '),
              TextSpan(
                text: c.after,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
          ),
          style: TextStyle(
            fontSize: 14,
            fontFeatures: AppTheme.tabular,
            color: AppTheme.textSec(context),
          ),
        ),
      );
    }

    return [
      _name,
      RecordColumn(
        'Stock',
        width: 150,
        end: true,
        by: (l) => l.stockAfter ?? l.stockNow,
        cell: (context, l) => cell(context, l, 'Stock'),
      ),
      RecordColumn(
        'Price',
        width: 140,
        end: true,
        by: (l) => l.sell ?? 0,
        cell: (context, l) => cell(context, l, 'Price'),
      ),
      if (seesCosts)
        RecordColumn(
          'You pay',
          width: 140,
          end: true,
          from: 760,
          cell: (context, l) => cell(context, l, 'You pay'),
        ),
      RecordColumn(
        'Also',
        flex: 3,
        from: 900,
        cell: (context, l) => TextCell(
          [
            for (final c in changesOf(l, money, seesCosts: seesCosts))
              if (!const {'Stock', 'Price', 'You pay'}.contains(c.words))
                '${c.words} ${c.after}',
          ].join(', '),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => Records<ListLine>(
    records: lines,
    idOf: (l) => '${identityHashCode(l)}',
    top: 0,
    rowHeight: 56,
    onOpen: onOpen,
    columns: lines.every((l) => l.isNew) ? _fresh() : _known(),
    // This half is always wide enough for the table.
    card: (context, l) =>
        ListTile(title: Text(l.goods.name), onTap: () => onOpen(l)),
  );
}

/// A number in a table that can be typed over. It counts once the field is left.
class _TypedCell extends StatefulWidget {
  const _TypedCell({
    required this.label,
    required this.value,
    this.unit,
    this.decimal = false,
    required this.onDone,
  });

  final String label;
  final num? value;
  final String? unit;
  final bool decimal;
  final ValueChanged<double> onDone;

  @override
  State<_TypedCell> createState() => _TypedCellState();
}

class _TypedCellState extends State<_TypedCell> {
  late final _text = TextEditingController(text: _written);
  final _focus = FocusNode();

  String get _written => switch (widget.value) {
    null => '',
    final v => ListTable._n(v),
  };

  @override
  void initState() {
    super.initState();
    _focus.addListener(_left);
  }

  @override
  void didUpdateWidget(_TypedCell old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != _written) _text.text = _written;
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_left)
      ..dispose();
    _text.dispose();
    super.dispose();
  }

  void _left() {
    if (_focus.hasFocus) return;
    final typed = double.tryParse(_text.text.trim());
    if (typed == null || typed == widget.value) return;
    widget.onDone(typed);
  }

  @override
  Widget build(BuildContext context) => GoodsField(
    controller: _text,
    label: widget.label,
    focusNode: _focus,
    unit: widget.unit,
    decimal: widget.decimal,
    onDone: _focus.nextFocus,
  );
}
