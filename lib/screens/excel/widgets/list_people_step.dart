import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/lists/list_reader.dart' show LeftWhy;
import '../../../services/lists/list_words.dart' show ListField;
import '../../../services/lists/people_plan.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/show_sheet.dart';
import '../../products/widgets/price_sheet.dart' show priceInput;
import '../bring_list_controller.dart';
import 'check_card.dart';
import 'list_answers.dart';
import 'list_right_step.dart' show owesWords;

/// The people of a list, with what stands open: who is new, and who is there
/// already.
class ListPeopleStep extends StatefulWidget {
  const ListPeopleStep({
    super.key,
    required this.controller,
    required this.money,
    required this.symbol,
    this.notes = const [],
  });

  final BringListController controller;
  final String Function(double) money;
  final String symbol;
  final List<Widget> notes;

  @override
  State<ListPeopleStep> createState() => _ListPeopleStepState();
}

class _ListPeopleStepState extends State<ListPeopleStep> {
  final _find = TextEditingController();

  PeoplePlan get _plan => widget.controller.people!;

  /// It is a file of ours: only what was changed in it is shown.
  bool get _changesOnly => widget.controller.showsChanges;
  String Function(double) get _money => widget.money;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  void _do(VoidCallback act) {
    HapticFeedback.selectionClick();
    act();
    widget.controller.touch();
  }

  Future<void> _open(PersonLine line) => showSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _PersonSheet(
      line: line,
      symbol: widget.symbol,
      onChanged: widget.controller.touch,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final going = [
      for (final l in plan.goingIn)
        if (!_changesOnly || l.changes) l,
    ];
    final known = going.where((l) => l.known != null).length;
    final fresh = going.length - known;
    final (:toGet, :toGive) = plan.sums;
    final side = Responsive.horizontalPadding(context);
    final words = _find.text.toLowerCase().trim();
    final shown = [
      for (final line in plan.lines)
        if ((!line.waits || line.leftOut) &&
            (!_changesOnly || line.changes || line.leftOut))
          if (words.isEmpty ||
              line.name.toLowerCase().contains(words) ||
              line.phone.contains(words))
            line,
    ];
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 8, side, 14),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_changesOnly)
                  BigQuestion(
                    'What you changed',
                    note: shown.isEmpty && words.isEmpty
                        ? 'Nothing was changed in this file.'
                        : [
                            if (known > 0)
                              known == 1
                                  ? '1 is changed'
                                  : '$known are changed',
                            if (fresh > 0)
                              fresh == 1 ? '1 is new' : '$fresh are new',
                          ].join(', '),
                  )
                else
                  BigQuestion(
                    'The people of your shop',
                    note: [
                      if (fresh > 0) fresh == 1 ? '1 is new' : '$fresh are new',
                      if (known > 0)
                        known == 1
                            ? '1 is there already'
                            : '$known are there already',
                    ].join(', '),
                  ),
                OtherLists(
                  widget.controller.otherLists,
                  onOpen: widget.controller.showSheet,
                ),
                if (toGet > 0 || toGive > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Wrap(
                      spacing: 28,
                      runSpacing: 10,
                      children: [
                        if (toGet > 0) _Sum('They owe you', _money(toGet)),
                        if (toGive > 0) _Sum('You owe', _money(toGive)),
                      ],
                    ),
                  ),
                ...widget.notes,
                ..._asks(),
                ..._news(context),
                if ((_changesOnly ? going : plan.lines).length > 12)
                  Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: TextField(
                      controller: _find,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Find somebody',
                        prefixIcon: const Icon(Icons.search_rounded),
                        suffixIcon: _find.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear',
                                onPressed: () => setState(_find.clear),
                                icon: const Icon(Icons.close_rounded),
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 28),
          sliver: SliverList.builder(
            itemCount: shown.length,
            itemBuilder: (context, i) => _PersonRow(
              key: ObjectKey(shown[i]),
              line: shown[i],
              showSide: plan.isMixed,
              money: _money,
              first: i == 0,
              last: i == shown.length - 1,
              onOpen: () => _open(shown[i]),
              onOut: () => _do(() => shown[i].leftOut = !shown[i].leftOut),
            ),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------- questions

  List<Widget> _asks() {
    final asking = _plan.asking;
    final twice = _plan.twice;
    return [
      if (asking.isNotEmpty) ...[
        const SizedBox(height: 22),
        CheckTitle(
          'Is it the same person?',
          note: asking.length == 1
              ? 'They wait for your answer.'
              : '${asking.length} wait for your answer.',
        ),
        for (final line in asking.take(8))
          CheckCard(
            key: ObjectKey(line),
            picture: LetterBlock(line.name, size: 46),
            name: line.name,
            says: [
              'In the list',
              if (line.phone.isNotEmpty) line.phone,
              if (line.old != 0) owesWords(line, _money),
            ].join(', '),
            below: [
              for (final person in line.maybe)
                _InShop(
                  person,
                  money: _money,
                  onSame: () => _do(() => line.isSameAs(person)),
                ),
            ],
            answers: [
              OutlinedButton(
                style: smallAnswer,
                onPressed: () => _do(() => line.isSameAs(null)),
                child: const Text('No, somebody else'),
              ),
            ],
          ),
      ],
      if (twice.isNotEmpty) ...[
        const SizedBox(height: 22),
        const CheckTitle(
          'More than once in the list',
          note: 'Left as it is, the amounts are added up.',
        ),
        for (final line in twice.take(8))
          CheckCard(
            key: ValueKey(('twice', line)),
            picture: LetterBlock(line.name, size: 46),
            name: line.name,
            says: _amounts(line),
            answers: [
              FilledButton(
                style: smallAnswer,
                onPressed: () => _do(line.takeTogether),
                child: Text('${_money(line.together.abs())} together'),
              ),
              OutlinedButton(
                style: smallAnswer,
                onPressed: () => _do(line.takeLast),
                child: Text(
                  'Only the last, ${_money(line.amounts.last.abs())}',
                ),
              ),
            ],
          ),
      ],
    ];
  }

  String _amounts(PersonLine line) {
    final all = [
      for (final a in line.amounts.take(6))
        '${a < 0 ? '-' : ''}${_money(a.abs())}',
    ];
    final more = line.amounts.length - all.length;
    return more > 0
        ? '${all.join(', ')} and $more more'
        : '${all.take(all.length - 1).join(', ')} and ${all.last}';
  }

  // -------------------------------------------------------------- only to know

  List<Widget> _news(BuildContext context) {
    final odd = _plan.odd;
    final gone = widget.controller.list!.gone;
    final sums = [
      for (final l in _plan.lines)
        if (l.sumTyped) l.name,
    ];
    final nameless = [
      for (final row in widget.controller.list!.left)
        if (row.why == LeftWhy.noName && row.text.trim().isNotEmpty) row,
    ];
    if ([...odd, ...nameless, ...gone, ...sums].isEmpty) return const [];
    String names(Iterable<String> all) => [
      ...all.take(3),
      if (all.length > 3) '${all.length - 3} more',
    ].join(', ');
    final quiet = TextStyle(
      fontSize: 15,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    return [
      const SizedBox(height: 22),
      const CheckTitle('Good to know'),
      if (sums.isNotEmpty)
        Text(
          'What is open does not change with a file. For that take money, or '
          'write a bill: ${names(sums)}.',
          style: quiet,
        ),
      if (gone.isNotEmpty) Text(goneFromFile(gone, people: true), style: quiet),
      if (odd.isNotEmpty)
        Text(
          odd.length == 1
              ? 'The phone or GST number of ${odd.single.name} cannot be right. '
                    'It is kept as a note.'
              : '${odd.length} phone or GST numbers cannot be right. They are '
                    'kept as a note: ${names(odd.map((l) => l.name))}.',
          style: quiet,
        ),
      if (nameless.isNotEmpty)
        Text(
          nameless.length == 1
              ? 'Line ${nameless.single.row} has no name and stays out.'
              : '${nameless.length} lines have no name and stay out: '
                    '${names(nameless.map((r) => 'line ${r.row}'))}.',
          style: quiet,
        ),
    ];
  }
}

class _Sum extends StatelessWidget {
  const _Sum(this.words, this.amount);

  final String words;
  final String amount;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        words,
        style: TextStyle(fontSize: 14.5, color: AppTheme.textSec(context)),
      ),
      Text(
        amount,
        style: AppTheme.display(24, color: AppTheme.textPri(context)),
      ),
    ],
  );
}

/// Somebody of the shop it could be.
class _InShop extends StatelessWidget {
  const _InShop(this.person, {required this.money, required this.onSame});

  final KnownPerson person;
  final String Function(double) money;
  final VoidCallback onSame;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Material(
      color: AppTheme.well(context),
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person.name,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    [
                      'In your shop',
                      if (person.phone.isNotEmpty) person.phone,
                      if (person.open.abs() >= .005)
                        (person.open > 0) != person.supplier
                            ? 'owes you ${money(person.open.abs())}'
                            : 'you owe ${money(person.open.abs())}',
                    ].join(', '),
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              style: smallAnswer,
              onPressed: onSame,
              child: const Text('The same'),
            ),
          ],
        ),
      ),
    ),
  );
}

const _fields = {
  ListField.name: 'Name',
  ListField.phone: 'Phone',
  ListField.email: 'Email',
  ListField.address: 'Address',
  ListField.gstin: 'GSTIN',
  ListField.note: 'Note',
};

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.line,
    required this.showSide,
    required this.money,
    required this.first,
    required this.last,
    required this.onOpen,
    required this.onOut,
  });

  final PersonLine line;

  /// Customers and suppliers stand in one list, so it is said of each.
  final bool showSide;
  final String Function(double) money;
  final bool first;
  final bool last;
  final VoidCallback onOpen;
  final VoidCallback onOut;

  /// What the khata says once the list is in, where something is open already.
  String get _then {
    final known = line.known;
    if (known == null || line.leftOut) return '';
    if (line.isThere) return 'That is in here already';
    final others = known.open - known.old;
    if (line.old == 0 || known.open.abs() < .005) return '';
    final after = line.openAfter;
    final sum = money(after.abs());
    final then = after.abs() < .005
        ? 'nothing is open'
        : (after > 0) != line.isSupplier
        ? 'they owe you $sum'
        : 'you owe them $sum';
    return known.old.abs() >= .005 && others.abs() < .005
        ? 'It says ${money(known.old.abs())} now. After this, $then'
        : 'With the bills that are here, $then';
  }

  @override
  Widget build(BuildContext context) {
    final known = line.known;
    // What was changed says enough of somebody.
    final plain = line.changed.isEmpty;
    final about = [
      if (line.old != 0) owesWords(line, money),
      if (plain && line.phone.isNotEmpty) line.phone,
      if (known != null && plain)
        known.name == line.name ? 'there already' : 'there as ${known.name}',
      if (showSide) line.isSupplier ? 'supplier' : 'customer',
      if (line.leftOut) 'left out',
    ].join(', ');
    const round = Radius.circular(AppTheme.radiusLG);
    final quiet = TextStyle(
      fontSize: 14.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return Material(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.vertical(
        top: first ? round : Radius.zero,
        bottom: last ? round : Radius.zero,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          if (!first)
            Divider(height: 1, indent: 68, color: AppTheme.dividerC(context)),
          Opacity(
            opacity: line.leftOut ? .5 : 1,
            child: InkWell(
              onTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 4, 9),
                child: Row(
                  children: [
                    LetterBlock(line.name),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.25,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          for (final c in line.changed)
                            Text(
                              '${_fields[c.field]} '
                              '${c.before.isEmpty ? '' : '${c.before} → '}'
                              '${c.after}',
                              style: quiet,
                            ),
                          if (about.isNotEmpty) Text(about, style: quiet),
                          if (_then.isNotEmpty) Text(_then, style: quiet),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: line.leftOut
                          ? 'Bring them after all'
                          : 'Leave out',
                      onPressed: onOut,
                      icon: Icon(
                        line.leftOut ? Icons.add_rounded : Icons.close_rounded,
                        size: 20,
                        color: AppTheme.iconMute(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One person of the list, to be put right by hand.
class _PersonSheet extends StatefulWidget {
  const _PersonSheet({
    required this.line,
    required this.symbol,
    required this.onChanged,
  });

  final PersonLine line;
  final String symbol;
  final VoidCallback onChanged;

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  PersonLine get _line => widget.line;

  static String _plain(double v) => v == 0
      ? ''
      : v == v.roundToDouble()
      ? '${v.round()}'
      : v.toStringAsFixed(2);

  late final _name = TextEditingController(text: _line.name);
  late final _phone = TextEditingController(text: _line.phone);
  late final _open = TextEditingController(text: _plain(_line.old.abs()));

  /// Without an amount it is what is usual: a customer owes the shop.
  late bool _theyOwe = _line.theyOwe ?? !_line.isSupplier;
  late bool _supplier = _line.isSupplier;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _open.dispose();
    super.dispose();
  }

  void _done() {
    final sum = double.tryParse(_open.text.trim()) ?? 0;
    final open = _theyOwe != _line.isSupplier ? sum : -sum;
    _line.isSo(
      name: _line.known == null ? _name.text : null,
      phone: _phone.text == _line.phone ? null : _phone.text,
      open: open == _line.old ? null : open,
    );
    _line.isOnSide(supplier: _supplier);
    widget.onChanged();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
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
            LetterBlock(_line.name, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                _line.known?.name ?? _line.name,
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
        if (_line.known == null) ...[
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Name'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final supplier in const [false, true])
                ChoiceChip(
                  label: Text(supplier ? 'Supplier' : 'Customer'),
                  selected: _supplier == supplier,
                  onSelected: (_) => setState(() => _supplier = supplier),
                ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[\d+ ]')),
            LengthLimitingTextInputFormatter(16),
          ],
          decoration: const InputDecoration(labelText: 'Phone'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _open,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [priceInput],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: 'Open in the old book',
            prefixText: '${widget.symbol} ',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final they in const [true, false])
              ChoiceChip(
                label: Text(
                  they ? 'They have to pay me' : 'I have to pay them',
                ),
                selected: _theyOwe == they,
                onSelected: (_) => setState(() => _theyOwe = they),
              ),
          ],
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _done, child: const Text('Done')),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () {
            _line.leftOut = !_line.leftOut;
            widget.onChanged();
            Navigator.pop(context);
          },
          child: Text(
            _line.leftOut ? 'Bring them after all' : 'Leave them out',
          ),
        ),
      ],
    ),
  );
}
