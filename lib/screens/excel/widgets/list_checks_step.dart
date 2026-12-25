import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/lists/list_cells.dart';
import '../../../services/lists/list_plan.dart';
import '../../../services/lists/list_words.dart';
import '../bring_list_controller.dart';
import 'check_card.dart';
import 'list_answers.dart';

/// What somebody should look at before a list goes in, solved where it stands.
///
/// The same questions stand together, and what holds for all of them is one tap.
class ListChecksStep extends StatefulWidget {
  const ListChecksStep({
    super.key,
    required this.controller,
    required this.money,
  });

  final BringListController controller;
  final String Function(double) money;

  @override
  State<ListChecksStep> createState() => _ListChecksStepState();
}

class _ListChecksStepState extends State<ListChecksStep> {
  /// Questions of one kind that are shown at once.
  static const int _step = 12;
  final Map<CheckKind, int> _shown = {};

  /// Ended GST rates that are looked at one by one.
  final Set<(double, double)> _oneByOne = {};

  ListPlan get _plan => widget.controller.plan!;
  String Function(double) get _money => widget.money;

  void _do(VoidCallback act) {
    HapticFeedback.selectionClick();
    act();
    // Nothing left to look at, and nothing to read: back to the shop by itself.
    if (_plan.askCount == 0 && !_plan.hasNews) {
      widget.controller.openShop();
    } else {
      widget.controller.touch();
    }
  }

  @override
  Widget build(BuildContext context) {
    final checks = _plan.toCheck;
    List<ListLine> having(CheckKind kind) => [
      for (final MapEntry(key: line, value: kinds) in checks.entries)
        if (kinds.contains(kind)) line,
    ];
    final asks = _plan.askCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BigQuestion(
          asks == 0
              ? 'All looked at'
              : asks == 1
              ? 'One thing to look at'
              : '$asks things to look at',
          note: asks == 0
              ? widget.controller.showsChanges
                    ? 'The changes are ready.'
                    : 'Your list is ready.'
              : _plan.waitingCount == 0
              ? 'What you leave open goes in as it is.'
              : _plan.waitingCount == 1
              ? 'One of them waits for your answer and stays out until then.'
              : '${_plan.waitingCount} of them wait for your answer and stay '
                    'out until then.',
        ),
        for (final kind in CheckKind.values)
          if (having(kind) case final lines
              when lines.isNotEmpty && !kind.isNews)
            ..._group(context, kind, lines),
        ..._news(context, having),
      ],
    );
  }

  List<Widget> _group(
    BuildContext context,
    CheckKind kind,
    List<ListLine> lines,
  ) {
    if (kind == CheckKind.oldGst) return _oldGst(context, lines);
    if (kind == CheckKind.boxPrice) return _boxPrice(lines);
    final shown = _shown[kind] ?? _step;
    final (title, note) = _words(kind, lines.length);
    final forAll = _forAll(kind, lines);
    return [
      const SizedBox(height: 26),
      CheckTitle(title, note: note),
      if (forAll != null && lines.length > 1)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(alignment: Alignment.centerLeft, child: forAll),
        ),
      for (final line in lines.take(shown)) _card(context, kind, line),
      if (lines.length > shown)
        TextButton(
          onPressed: () => setState(() => _shown[kind] = shown + 40),
          child: Text('Show ${lines.length - shown} more'),
        ),
    ];
  }

  /// Asked with one of them, and it holds for all.
  List<Widget> _boxPrice(List<ListLine> lines) {
    final line = lines.first;
    final (:price, :inBox) = line.boxPrice;
    return [
      const SizedBox(height: 26),
      CheckTitle(
        'The price of a box, or of one?',
        note: lines.length == 1
            ? null
            : 'The answer holds for all ${lines.length} that come in boxes.',
      ),
      CheckCard(
        key: ValueKey((CheckKind.boxPrice, line)),
        product: line.asProduct,
        name: line.goods.name,
        says: 'Comes $inBox in a box. The list says ${_money(price)}.',
        answers: [
          _answer(
            '${_money(price)} for the box, ${_money(price / inBox)} for one',
            () => _plan.pricesAreForBox(true),
          ),
          _answer(
            '${_money(price)} for one',
            () => _plan.pricesAreForBox(false),
            quiet: true,
          ),
        ],
      ),
    ];
  }

  static (String, String?) _words(CheckKind kind, int count) => switch (kind) {
    CheckKind.alike => (
      'Is it the same?',
      'These look like goods you have already.',
    ),
    CheckKind.boxes => ('How many are in one?', null),
    CheckKind.moved => (
      'Is this from before or after?',
      'Something was sold or came in since the file was made.',
    ),
    CheckKind.twice => ('More than once in the list', null),
    CheckKind.jump => (
      'A very different price',
      'Maybe it is the price of a whole box. Until you say so, the old price '
          'stays.',
    ),
    CheckKind.noPrice => (
      count == 1 ? 'One has no price' : '$count have no price',
      'You can write it now, or later in the shop.',
    ),
    CheckKind.belowCost => ('Sold for less than you pay', null),
    CheckKind.aboveMrp => ('Sold for more than the MRP', null),
    CheckKind.sizeGuess => (
      'Sizes that Excel had changed',
      'Excel made a date of them. I think they are these.',
    ),
    _ => ('', null),
  };

  /// One answer for all of a kind.
  Widget? _forAll(CheckKind kind, List<ListLine> lines) => switch (kind) {
    CheckKind.alike => OutlinedButton(
      style: smallAnswer,
      onPressed: () => _do(() {
        for (final line in lines) {
          line.isSameAs(line.alike.first);
        }
      }),
      child: Text('All ${lines.length} are the same'),
    ),
    CheckKind.moved => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (words, before) in const [
          ('I counted them all now', false),
          ('I counted them all before', true),
        ])
          OutlinedButton(
            style: smallAnswer,
            onPressed: () => _do(() {
              for (final line in lines) {
                line.typedBefore(before);
              }
            }),
            child: Text(words),
          ),
      ],
    ),
    CheckKind.belowCost => OutlinedButton(
      style: smallAnswer,
      onPressed: () => _do(() {
        for (final line in lines) {
          line.swapPrices();
        }
      }),
      child: const Text('Swap the two prices in all of them'),
    ),
    CheckKind.sizeGuess => OutlinedButton(
      style: smallAnswer,
      onPressed: () => _do(() {
        for (final line in lines) {
          line.sizeIs(line.goods.size);
        }
      }),
      child: const Text('All sizes are right'),
    ),
    _ => null,
  };

  Widget _card(BuildContext context, CheckKind kind, ListLine line) {
    final name = line.known?.name ?? line.goods.name;
    return switch (kind) {
      CheckKind.alike => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: line.goods.name,
        says: [
          'In the list',
          if (line.sell case final sell?) _money(sell),
        ].join(', '),
        below: [
          for (final p in line.alike)
            YourOwn(
              p,
              money: _money,
              onSame: () => _do(() => line.isSameAs(p)),
            ),
        ],
        answers: [
          _answer('No, another one', () => line.isSameAs(null), quiet: true),
        ],
      ),
      CheckKind.boxes => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says: _boxWords(line),
        answers: [
          for (final n in const [6, 10, 12, 24])
            _answer('$n', () => line.boxHolds(n), quiet: true),
          NumberAnswer(
            hint: 'Other',
            onDone: (n) => _do(() => line.boxHolds(n.round())),
          ),
        ],
      ),
      CheckKind.moved => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says:
            '${line.movedFrom.before} when the file was made, '
            '${line.movedFrom.now} now. You wrote ${line.movedFrom.typed}.',
        answers: [
          _answer(
            'There are ${line.movedFrom.typed} now',
            () => line.typedBefore(false),
          ),
          _answer(
            'It was before: ${line.stockIfMoved} now',
            () => line.typedBefore(true),
            quiet: true,
          ),
          _answer(
            'Leave it at ${line.movedFrom.now}',
            line.keepStock,
            quiet: true,
          ),
        ],
      ),
      CheckKind.boxPrice => const SizedBox.shrink(),
      CheckKind.twice => _twice(line, name),
      CheckKind.jump => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says:
            '${_money(line.known!.sellingPrice)} now, ${_money(line.sell!)} in '
            'the list',
        answers: [
          _answer('${_money(line.sell!)} is right', line.priceIsRight),
          _answer(
            'Keep ${_money(line.known!.sellingPrice)}',
            line.keepPrice,
            quiet: true,
          ),
        ],
      ),
      CheckKind.noPrice => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says: line.goods.strange[ListField.sell] == null
            ? 'There is no price for it in the list.'
            : 'The list says “${line.goods.strange[ListField.sell]}”.',
        answers: [
          NumberAnswer(
            hint: 'Price',
            decimal: true,
            before: _money(0).replaceAll(RegExp(r'[\d.,\s]'), ''),
            onDone: (n) => _do(() => line.sellFor(n)),
          ),
        ],
      ),
      CheckKind.belowCost => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says:
            'You sell it for ${_money(line.asProduct.sellingPrice)} and pay '
            '${_money(line.cost ?? line.known?.costPrice ?? 0)}.',
        answers: [
          if (line.goods.sell != null && line.goods.cost != null)
            _answer('Swap the two', line.swapPrices),
          _answer('It is right', line.priceIsRight, quiet: true),
        ],
      ),
      CheckKind.aboveMrp => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says:
            '${_money(line.asProduct.sellingPrice)}, and the pack says '
            '${_money(line.asProduct.mrp)}.',
        answers: [
          _answer(
            'Sell at ${_money(line.asProduct.mrp)}',
            () => line.sellFor(line.asProduct.mrp),
          ),
          _answer('It is right', line.priceIsRight, quiet: true),
        ],
      ),
      CheckKind.sizeGuess => CheckCard(
        key: ValueKey((kind, line)),
        product: line.asProduct,
        name: name,
        says: 'Size ${line.goods.size}',
        answers: [
          _answer('Right', () => line.sizeIs(line.goods.size)),
          TextAnswer(
            hint: 'Another size',
            onDone: (text) => _do(() => line.sizeIs(text)),
          ),
        ],
      ),
      _ => const SizedBox.shrink(),
    };
  }

  static String _boxWords(ListLine line) {
    final row = line.rows.firstWhere(
      (r) => countUnitOf(r.unit)?.holds ?? false,
      orElse: () => line.rows.first,
    );
    final unit = line.known?.baseUnit ?? 'pcs';
    final many = row.stock == row.stock?.roundToDouble()
        ? '${row.stock!.toInt()}'
        : '${row.stock}';
    return 'The list says $many ${row.unit}. How many $unit are in one '
        '${row.unit}?';
  }

  Widget _twice(ListLine line, String name) {
    final (:together, :last) = line.twiceSums;
    final lines = line.rows.length;
    final all = _answer(
      '$together ${line.unit} together',
      () => line.take(Twice.together),
      quiet: line.isSameLine,
    );
    final one = _answer(
      line.isSameLine
          ? 'It is one, $last ${line.unit}'
          : 'Only the last, $last ${line.unit}',
      () => line.take(Twice.last),
      quiet: !line.isSameLine,
    );
    return CheckCard(
      key: ValueKey((CheckKind.twice, line)),
      product: line.asProduct,
      name: name,
      says: line.isSameLine
          ? 'The very same line ${lines == 2 ? 'twice' : '$lines times'}.'
          : '$lines lines, not the same.',
      answers: line.isSameLine ? [one, all] : [all, one],
    );
  }

  Widget _answer(String text, VoidCallback act, {bool quiet = false}) => quiet
      ? OutlinedButton(
          style: smallAnswer,
          onPressed: () => _do(act),
          child: Text(text),
        )
      : FilledButton(
          style: smallAnswer,
          onPressed: () => _do(act),
          child: Text(text),
        );

  static String _short(String text) =>
      text.length > 40 ? '${text.substring(0, 38)}…' : text;

  static String _names(List<ListLine> lines) => [
    ...lines.take(3).map((l) => l.known?.name ?? l.goods.name),
    if (lines.length > 3) '${lines.length - 3} more',
  ].join(', ');

  // --------------------------------------------------------------- ended rates

  List<Widget> _oldGst(BuildContext context, List<ListLine> lines) {
    final groups = <(double, double), List<ListLine>>{};
    for (final line in lines) {
      (groups[(line.goods.gst!, line.suggestedGst)] ??= []).add(line);
    }
    String rate(double r) => r == r.roundToDouble() ? '${r.toInt()}%' : '$r%';
    return [
      for (final MapEntry(key: (old, now), value: goods) in groups.entries) ...[
        const SizedBox(height: 26),
        CheckTitle(
          '${rate(old)} GST has ended',
          note:
              '${_names(goods)} ${goods.length == 1 ? 'has' : 'have'} '
              '${rate(old)} in the list. '
              '${now == 40 ? 'Cold drinks and tobacco have' : 'Most things with it have'} '
              '${rate(now)} now.',
        ),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton(
              style: smallAnswer,
              onPressed: () => _do(() => _plan.gstBecomes(old, now, now)),
              child: Text(
                goods.length == 1 ? rate(now) : '${rate(now)} for all',
              ),
            ),
            for (final other in const [5.0, 18.0, 40.0])
              if (other != now)
                OutlinedButton(
                  style: smallAnswer,
                  onPressed: () => _do(() => _plan.gstBecomes(old, now, other)),
                  child: Text(rate(other)),
                ),
            if (goods.length > 1 && !_oneByOne.contains((old, now)))
              TextButton(
                onPressed: () => setState(() => _oneByOne.add((old, now))),
                child: const Text('Look one by one'),
              ),
          ],
        ),
        if (_oneByOne.contains((old, now))) ...[
          const SizedBox(height: 12),
          for (final line in goods.take(60))
            CheckCard(
              key: ValueKey((CheckKind.oldGst, line)),
              product: line.asProduct,
              name: line.goods.name,
              answers: [
                for (final r in const [0.0, 5.0, 18.0, 40.0])
                  _answer(rate(r), () => line.gstIs(r), quiet: r != now),
              ],
            ),
        ],
      ],
    ];
  }

  // -------------------------------------------------------------- only to know

  List<Widget> _news(
    BuildContext context,
    List<ListLine> Function(CheckKind) having,
  ) {
    final half = having(CheckKind.half);
    final less = having(CheckKind.lessThanNone);
    final cut = having(CheckKind.cutCode);
    final loose = half.where((l) => l.isNew).length;
    final nameless = _plan.nameless;

    final rows = [
      if (nameless.isNotEmpty)
        (
          '${nameless.length == 1 ? 'One line has no name and stays out' : '${nameless.length} lines have no name and stay out'}: '
              '${[for (final row in nameless.take(3)) 'line ${row.row} (${_short(row.text)})', if (nameless.length > 3) '${nameless.length - 3} more'].join(', ')}.',
          null,
        ),
      if (half.isNotEmpty)
        (
          'Only whole numbers fit. The part behind the point is left out: '
              '${_names(half)}.',
          loose >= 2
              ? TextButton(
                  onPressed: () => _do(() => _plan.inGrams(true)),
                  child: const Text('Count loose goods in grams'),
                )
              : null,
        ),
      if (_plan.countInGrams)
        (
          'Loose goods are counted in grams. You still sell them by the kilo.',
          TextButton(
            onPressed: () => _do(() => _plan.inGrams(false)),
            child: const Text('Count whole kilos'),
          ),
        ),
      if (less.isNotEmpty)
        (
          'Less than nothing in the old app. They start with 0: ${_names(less)}.',
          null,
        ),
      if (cut.isNotEmpty)
        (
          'Excel had cut the barcode short, so they come without one: '
              '${_names(cut)}.',
          null,
        ),
    ];
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: 26),
      const CheckTitle('Good to know'),
      for (final (text, button) in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.45,
                  color: AppTheme.textSec(context),
                ),
              ),
              ?button,
            ],
          ),
        ),
    ];
  }
}
