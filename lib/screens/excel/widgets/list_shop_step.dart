import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/lists/list_plan.dart';
import '../../../services/lists/list_words.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/show_sheet.dart';
import '../bring_list_controller.dart';
import 'list_answers.dart';
import 'list_shelf.dart';
import 'list_table.dart';

/// Which goods of the list are shown.
enum ShopView { fresh, known, out }

/// The shop as it will be with this list: the new goods on their boards, and of
/// those it has, what changes.
class ListShopStep extends StatefulWidget {
  const ListShopStep({
    super.key,
    required this.controller,
    required this.money,
    required this.seesCosts,
    this.notes = const [],
    this.button,
  });

  final BringListController controller;
  final String Function(double) money;
  final bool seesCosts;

  /// What has to be said before the goods: the plan is full, a shelf that
  /// somebody else has to make.
  final List<Widget> notes;

  /// "Put 412 in my shop", for the half beside the goods. On a phone it is the
  /// bar under the page.
  final Widget? button;

  @override
  State<ListShopStep> createState() => _ListShopStepState();
}

class _ListShopStepState extends State<ListShopStep> {
  ShopView? _view;

  /// On a computer: a line for each thing, and not the boards.
  bool _table = false;

  ListPlan get _plan => widget.controller.plan!;
  bool get _changesOnly => widget.controller.showsChanges;

  Future<void> _open(ListLine line) async {
    await showSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => ListLineSheet(
        line: line,
        money: widget.money,
        seesCosts: widget.seesCosts,
        onChanged: widget.controller.touch,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fresh = [
      for (final l in _plan.lines)
        if (l.isNew && l.goesIn) l,
    ];
    final known = [
      for (final l in _plan.lines)
        if (!l.isNew && l.goesIn) l,
    ];
    final out = [
      for (final l in _plan.lines)
        if (l.leftOut) l,
    ];
    // In a file of ours the changes are what somebody wants to see.
    final changed = _changesOnly
        ? known.where((l) => !l.write.isEmpty).length
        : 0;
    final views = {
      if (changed > 0) ShopView.known: 'Changed $changed',
      if (fresh.isNotEmpty) ShopView.fresh: 'New ${fresh.length}',
      if (known.isNotEmpty && !_changesOnly)
        ShopView.known: 'You have ${known.length}',
      if (out.isNotEmpty) ShopView.out: 'Left out ${out.length}',
    };
    final view = views.containsKey(_view) ? _view : views.keys.firstOrNull;
    final shown = switch (view) {
      ShopView.fresh => fresh,
      ShopView.known => known,
      ShopView.out => out,
      null => const <ListLine>[],
    };
    final side = Responsive.horizontalPadding(context);
    if (FormSides.fitsIn(context)) {
      return _desk(
        context,
        side,
        fresh.length,
        known.length,
        views,
        view,
        shown,
      );
    }
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 8, side, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _head(context, fresh.length, known.length),
                if (views.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: _chips(views, view),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 12, side, 28),
          sliver: _goods(context, view, shown),
        ),
      ],
    );
  }

  Widget _goods(BuildContext context, ShopView? view, List<ListLine> lines) =>
      switch (view) {
        ShopView.fresh => _shelf(lines),
        null => SliverToBoxAdapter(child: _nothing(context)),
        _ => _rows(context, lines),
      };

  /// The goods on the left, what it comes to and the button on the right.
  Widget _desk(
    BuildContext context,
    double side,
    int fresh,
    int known,
    Map<ShopView, String> views,
    ShopView? view,
    List<ListLine> shown,
  ) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 6, 12, 10),
              child: Row(
                children: [
                  Expanded(child: _chips(views, view)),
                  if (view != null)
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Shelves')),
                        ButtonSegment(value: true, label: Text('Table')),
                      ],
                      selected: {_table},
                      onSelectionChanged: (now) =>
                          setState(() => _table = now.single),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _table && shown.isNotEmpty
                  ? ListTable(
                      key: ValueKey(view),
                      lines: shown,
                      money: widget.money,
                      seesCosts: widget.seesCosts,
                      onOpen: _open,
                      onChanged: widget.controller.touch,
                    )
                  : CustomScrollView(
                      key: ValueKey((view, 'shelf')),
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(side, 0, 12, 28),
                          sliver: _goods(context, view, shown),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      SizedBox(
        width: 372 + side,
        child: ListView(
          primary: false,
          padding: EdgeInsets.fromLTRB(12, 6, side, 28),
          children: [
            _head(context, fresh, known),
            if (widget.button case final button?) ...[
              const SizedBox(height: 22),
              button,
            ],
          ],
        ),
      ),
    ],
  );

  Widget _chips(Map<ShopView, String> views, ShopView? view) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final MapEntry(key: v, value: words) in views.entries)
        ChoiceChip(
          label: Text(words),
          selected: v == view,
          onSelected: (_) => setState(() => _view = v),
        ),
    ],
  );

  Widget _head(BuildContext context, int fresh, int known) {
    final asks = _plan.askCount;
    final waiting = _plan.waitingCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_changesOnly)
          BigQuestion('What you changed', note: _whatChanged(fresh))
        else
          BigQuestion(
            'Your shop with this list',
            note: [
              if (fresh > 0) fresh == 1 ? '1 new thing' : '$fresh new things',
              if (known > 0)
                known == 1 ? '1 you have already' : '$known you have already',
            ].join(', '),
          ),
        ...widget.notes,
        if (_plan.keepsBillPrice)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _plan.shop.gstInPrices!
                  ? 'The GST is added to the prices, as in the rest of your shop.'
                  : 'In your shop the GST comes on top. So the prices are written '
                        'without it, and the customer pays what the list says.',
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        OtherLists(
          widget.controller.otherLists,
          onOpen: widget.controller.showSheet,
        ),
        if (_plan.list.gone case final gone when gone.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              goneFromFile(gone),
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        if (!_changesOnly &&
            _plan.example != null &&
            _plan.way != StockWay.none)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  _plan.way == StockWay.cameIn
                      ? 'The numbers came in now.'
                      : 'The numbers are all you have.',
                  style: TextStyle(
                    fontSize: 15.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
                TextButton(
                  onPressed: widget.controller.askStockAgain,
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
        if (asks == 0 && _plan.hasNews)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _heardAlone(
              AppListRow(
                icon: Icons.sticky_note_2_rounded,
                accent: AppTheme.info(context),
                title: 'Good to know',
                subtitle: 'What did not fit, and was put right',
                onTap: widget.controller.openChecks,
              ),
            ),
          ),
        if (asks > 0)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: _heardAlone(
              AppListRow(
                icon: Icons.visibility_rounded,
                accent: AppTheme.warning(context),
                title: asks == 1
                    ? 'One thing to look at'
                    : '$asks things to look at',
                subtitle: waiting == 0
                    ? 'You can also leave them as they are'
                    : waiting == 1
                    ? 'One waits for your answer'
                    : '$waiting wait for your answer',
                onTap: widget.controller.openChecks,
              ),
            ),
          ),
      ],
    );
  }

  /// A row to tap that is read out without the words around it.
  static Widget _heardAlone(Widget row) =>
      Semantics(container: true, child: RowPanel(children: [row]));

  /// "19 prices, 4 counts, 1 new thing"
  String _whatChanged(int fresh) {
    var (prices, counts, others) = (0, 0, 0);
    for (final line in _plan.lines) {
      if (line.known == null || !line.goesIn) continue;
      final next = line.stockAfter;
      if (next != null && next != line.stockNow) counts++;
      for (final c in line.changes) {
        const {ListField.sell, ListField.mrp, ListField.cost}.contains(c.field)
            ? prices++
            : others++;
      }
    }
    String many(int n, String one, String more) => n == 1 ? one : '$n $more';
    return [
      if (prices > 0) many(prices, '1 price', 'prices'),
      if (counts > 0) many(counts, '1 count', 'counts'),
      if (others > 0) many(others, '1 other thing', 'other things'),
      if (fresh > 0) many(fresh, '1 new product', 'new products'),
    ].join(', ');
  }

  Widget _nothing(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Text(
      _plan.waitingCount > 0
          ? 'Everything in this list waits for your answer.'
          : _changesOnly
          ? 'Nothing was changed in this file.'
          : 'Nothing in this list is new. Your shop has it all already.',
      style: TextStyle(fontSize: 16, color: AppTheme.textSec(context)),
    ),
  );

  Widget _shelf(List<ListLine> lines) => SliverLayoutBuilder(
    builder: (context, box) {
      final shelf = ListShelf(
        context: context,
        width: box.crossAxisExtent,
        lines: lines,
        money: widget.money,
        onTap: _open,
      );
      return SliverList.builder(
        itemCount: shelf.length,
        itemBuilder: shelf.row,
      );
    },
  );

  Widget _rows(BuildContext context, List<ListLine> lines) {
    // What stays as it is comes last.
    final changed = [
      for (final l in lines)
        if (l.leftOut || !l.write.isEmpty) l,
    ];
    final same = lines.length - changed.length;
    return SliverList.builder(
      itemCount: changed.length + (same > 0 ? 1 : 0),
      itemBuilder: (context, i) {
        if (i == changed.length) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              same == 1
                  ? 'One is the same as before.'
                  : '$same are the same as before.',
              style: TextStyle(fontSize: 15, color: AppTheme.textSec(context)),
            ),
          );
        }
        final first = i == 0;
        final last = i == changed.length - 1;
        return Material(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.vertical(
            top: first ? const Radius.circular(AppTheme.radiusLG) : Radius.zero,
            bottom: last
                ? const Radius.circular(AppTheme.radiusLG)
                : Radius.zero,
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (!first)
                Divider(
                  height: 1,
                  indent: 68,
                  color: AppTheme.dividerC(context),
                ),
              _KnownRow(
                line: changed[i],
                money: widget.money,
                seesCosts: widget.seesCosts,
                onTap: () => _open(changed[i]),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// What changes about a thing, as before and after.
List<({String words, String before, String after})> changesOf(
  ListLine line,
  String Function(double) money, {
  required bool seesCosts,
}) {
  String n(Object? v) => v is num
      ? v == v.roundToDouble()
            ? '${v.toInt()}'
            : '$v'
      : '${v ?? ''}';
  // Nothing before it is not worth a word: "Price ₹58".
  String sum(Object? v) => v is num && v > 0 ? money(v.toDouble()) : '';
  String gst(Object? v) => v is num ? '${n(v)}%' : 'usual';
  final now = line.stockNow;
  final next = line.stockAfter;
  return [
    if (next != null && next != now)
      (words: 'Stock', before: '$now', after: '$next ${line.unit}'),
    for (final c in line.changes)
      if (seesCosts ||
          c.field != ListField.cost && c.field != ListField.supplier)
        switch (c.field) {
          ListField.sell => (
            words: 'Price',
            before: sum(c.before),
            after: sum(c.after),
          ),
          ListField.mrp => (
            words: 'MRP',
            before: sum(c.before),
            after: sum(c.after),
          ),
          ListField.cost => (
            words: 'You pay',
            before: sum(c.before),
            after: sum(c.after),
          ),
          ListField.gst => (
            words: 'GST',
            before: gst(c.before),
            after: gst(c.after),
          ),
          _ => (
            words: _names[c.field] ?? '',
            before: n(c.before),
            after: n(c.after),
          ),
        },
  ];
}

const _names = {
  ListField.name: 'Name',
  ListField.hsn: 'HSN',
  ListField.barcode: 'Barcode',
  ListField.category: 'Kind',
  ListField.company: 'Company',
  ListField.size: 'Size',
  ListField.unit: 'Unit',
  ListField.inPack: 'In a box',
  ListField.low: 'Low stock at',
  ListField.supplier: 'Supplier',
  ListField.note: 'Note',
};

class _KnownRow extends StatelessWidget {
  const _KnownRow({
    required this.line,
    required this.money,
    required this.seesCosts,
    required this.onTap,
  });

  final ListLine line;
  final String Function(double) money;
  final bool seesCosts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final changes = changesOf(line, money, seesCosts: seesCosts);
    final quiet = AppTheme.textSec(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 11, 14, 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ProductAvatar.of(line.asProduct, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    line.known?.name ?? line.goods.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  if (line.leftOut)
                    Text(
                      'Not in your shop',
                      style: TextStyle(fontSize: 14, color: quiet),
                    ),
                  if (changes.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Wrap(
                        spacing: 16,
                        runSpacing: 2,
                        children: [
                          for (final c in changes.take(5))
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: '${c.words} '),
                                  if (c.before.isNotEmpty)
                                    TextSpan(text: '${c.before} → '),
                                  TextSpan(
                                    text: c.after,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPri(context),
                                    ),
                                  ),
                                ],
                              ),
                              style: TextStyle(
                                fontSize: 14.5,
                                color: quiet,
                                fontFeatures: AppTheme.tabular,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One thing of the list: what will be saved, to be put right by hand.
class ListLineSheet extends StatefulWidget {
  const ListLineSheet({
    super.key,
    required this.line,
    required this.money,
    required this.seesCosts,
    required this.onChanged,
  });

  final ListLine line;
  final String Function(double) money;
  final bool seesCosts;
  final VoidCallback onChanged;

  @override
  State<ListLineSheet> createState() => _ListLineSheetState();
}

class _ListLineSheetState extends State<ListLineSheet> {
  ListLine get _line => widget.line;

  static String _n(num? v) => v == null
      ? ''
      : v == v.roundToDouble()
      ? '${v.toInt()}'
      : '$v';

  late final _name = TextEditingController(text: _line.goods.name);
  late final _price = TextEditingController(text: _n(_line.sell));
  late final _count = TextEditingController(text: _n(_line.stockSum));

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _count.dispose();
    super.dispose();
  }

  void _done() {
    final price = double.tryParse(_price.text.trim());
    if (price != null && price > 0 && price != _line.sell) _line.sellFor(price);
    final count = int.tryParse(_count.text.trim());
    if (count != null && count != _line.stockSum) _line.countIs(count);
    if (_line.isNew && _name.text.trim() != _line.goods.name) {
      _line.nameIs(_name.text);
    }
    widget.onChanged();
    Navigator.pop(context);
  }

  void _leaveOut(bool out) {
    _line.leaveOut(out);
    widget.onChanged();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final plan = _line.plan;
    final counts = plan.way != StockWay.none || _line.stockSum != null;
    final changes = _line.isNew
        ? const <({String words, String before, String after})>[]
        : changesOf(_line, widget.money, seesCosts: widget.seesCosts);
    final product = _line.asProduct;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        SheetInMiddle.isHere(context) ? 24 : 0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ProductAvatar.of(product, size: 60),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  _line.known?.name ?? _line.goods.name,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(
                    20,
                    weight: FontWeight.w700,
                    height: 1.2,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_line.isNew) ...[
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            const SizedBox(height: 14),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                    LengthLimitingTextInputFormatter(9),
                  ],
                  onSubmitted: (_) => _done(),
                  decoration: const InputDecoration(
                    labelText: 'You sell it for',
                  ),
                ),
              ),
              if (counts) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _count,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(7),
                    ],
                    onSubmitted: (_) => _done(),
                    decoration: InputDecoration(
                      labelText: _line.isNew || _line.isCount
                          ? 'How many you have'
                          : 'How many came in',
                      suffixText: _line.unit,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (changes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final c in changes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(
                        '${c.words}: '
                        '${c.before.isEmpty ? '' : '${c.before} → '}${c.after}',
                        style: TextStyle(
                          fontSize: 15,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                    ),
                ],
              ),
            )
          else if (_rest.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                _rest,
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.45,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _done, child: const Text('Done')),
          const SizedBox(height: 6),
          TextButton(
            onPressed: () => _leaveOut(!_line.leftOut),
            child: Text(_line.leftOut ? 'Bring it after all' : 'Leave it out'),
          ),
        ],
      ),
    );
  }

  String get _rest => [
    if (_line.goods.category.isNotEmpty) _line.goods.category,
    if (_line.goods.size.isNotEmpty) _line.goods.size,
    if (_line.goods.company.isNotEmpty) 'made by ${_line.goods.company}',
    if (_line.mrp case final mrp?) 'MRP ${widget.money(mrp)}',
    if (_line.cost case final cost? when widget.seesCosts)
      'you pay ${widget.money(cost)}',
    if (_line.gst case final gst?) 'GST ${_n(gst)}%',
    if (_line.goods.hsn.isNotEmpty) 'HSN ${_line.goods.hsn}',
    if (_line.goods.barcode.isNotEmpty) 'barcode ${_line.goods.barcode}',
  ].join(', ');
}
