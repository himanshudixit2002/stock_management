import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/lists/rate_list.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/form_sides.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/records.dart';
import '../bring_list_controller.dart';
import 'check_card.dart';
import 'list_answers.dart';
import 'list_start_step.dart' show ListProblem;
import 'rate_row.dart';

/// What got dearer in the list of a supplier.
///
/// A wholesaler sends twelve hundred prices. Here are only the things this shop
/// has, those that moved most first, each with what is left of it now and a price
/// tag that keeps what was earned. Stock is not touched, and the page says so.
class RatesStep extends StatefulWidget {
  const RatesStep({
    super.key,
    required this.controller,
    required this.money,
    required this.symbol,
    this.notes = const [],
    this.button,
  });

  final BringListController controller;
  final String Function(double) money;
  final String symbol;

  /// What has to be said before the prices.
  final List<Widget> notes;

  /// "Save 23 new prices", for the half beside the prices. On a phone it is the
  /// bar under the page.
  final Widget? button;

  @override
  State<RatesStep> createState() => _RatesStepState();
}

class _RatesStepState extends State<RatesStep> {
  /// Which of the quiet groups are open.
  final Set<String> _open = {};

  RatePlan get _plan => widget.controller.rates!;
  String Function(double) get _money => widget.money;

  void _do(VoidCallback act) {
    HapticFeedback.selectionClick();
    act();
    widget.controller.touch();
  }

  Future<void> _line(RateLine line) => openRateLine(
    context,
    plan: _plan,
    line: line,
    money: _money,
    onChanged: widget.controller.touch,
  );

  static const _groups = [
    (RateMove.dearer, 'Got dearer'),
    (RateMove.cheaper, 'Got cheaper'),
    (RateMove.newMrp, 'Another MRP on the pack'),
    (RateMove.first, 'No price until now'),
  ];

  @override
  Widget build(BuildContext context) =>
      FormSides.fitsIn(context) ? _desk(context) : _phone(context);

  // --------------------------------------------------------------------- a phone

  Widget _phone(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final asking = _plan.asking;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 8, side, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _head(context),
                ...widget.notes,
                if (_plan.newPrices > 0) ...[
                  const SizedBox(height: 14),
                  _asCosts(context),
                ],
                if (asking.isNotEmpty) ..._asks(context, asking),
              ],
            ),
          ),
        ),
        for (final (move, title) in _groups)
          if (_plan.of(move) case final lines when lines.isNotEmpty) ...[
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, 24, side, 0),
              sliver: SliverToBoxAdapter(
                child: CheckTitle('$title: ${lines.length}'),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: _panel(lines.length, (context, i) {
                final line = lines[i];
                return RateRow(
                  key: ValueKey(line.product.id),
                  line: line,
                  money: _money,
                  symbol: widget.symbol,
                  onOpen: () => _line(line),
                  onChanged: widget.controller.touch,
                );
              }),
            ),
          ],
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 22, side, 28),
          sliver: SliverToBoxAdapter(child: _rest(context)),
        ),
      ],
    );
  }

  /// Rows on one card, built as they come into view.
  Widget _panel(int count, IndexedWidgetBuilder row) => SliverList.builder(
    itemCount: count,
    itemBuilder: (context, i) {
      const round = Radius.circular(AppTheme.radiusLG);
      return Material(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.vertical(
          top: i == 0 ? round : Radius.zero,
          bottom: i == count - 1 ? round : Radius.zero,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            if (i > 0)
              Divider(height: 1, indent: 70, color: AppTheme.dividerC(context)),
            row(context, i),
          ],
        ),
      );
    },
  );

  // ------------------------------------------------------------------ a computer

  /// The prices as a table, and beside it what it comes to with the button.
  Widget _desk(BuildContext context) => LayoutBuilder(
    // In a small window the names need the room more.
    builder: (context, box) =>
        _table(context, box.maxWidth < 1040 ? 312.0 : 372.0),
  );

  Widget _table(BuildContext context, double beside) {
    final side = Responsive.horizontalPadding(context);
    final lines = [for (final (move, _) in _groups) ..._plan.of(move)];
    final asking = _plan.asking;
    final titles = {
      for (final (move, title) in _groups)
        move: '$title: ${_plan.of(move).length}',
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Records<RateLine>(
            records: lines,
            idOf: (l) => l.product.id,
            top: 0,
            bottom: 28,
            rowHeight: 62,
            onOpen: _line,
            groupOf: (l) => titles[l.move] ?? '',
            head: asking.isEmpty
                ? null
                : Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: _asks(context, asking),
                    ),
                  ),
            foot: lines.isEmpty
                ? Padding(
                    padding: EdgeInsets.all(side),
                    child: Text(
                      'Nothing else to do here.',
                      style: TextStyle(
                        fontSize: 15.5,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  )
                : null,
            columns: _columns(),
            // This half is always wide enough for the table.
            card: (context, l) =>
                ListTile(title: Text(l.product.name), onTap: () => _line(l)),
          ),
        ),
        SizedBox(
          width: beside + side,
          child: ListView(
            primary: false,
            padding: EdgeInsets.fromLTRB(12, 6, side, 28),
            children: [
              _head(context),
              ...widget.notes,
              const SizedBox(height: 16),
              if (_plan.newPrices > 0) ...[
                _asCosts(context),
                const SizedBox(height: 16),
              ],
              ?widget.button,
              const SizedBox(height: 18),
              _rest(context),
            ],
          ),
        ),
      ],
    );
  }

  /// Under the name: what the pack says now. In a small window it is also the
  /// place for what the thing is sold for.
  String _below(RateLine l, {required bool roomy}) {
    final words = RateWords(l, _money);
    if (!l.isTheirs) return words.keeping;
    if (words.printed.isNotEmpty) return words.printed;
    if (l.sellsAtMrp)
      return roomy ? 'sold at the MRP' : 'MRP ${words.money(l.sells)}';
    return roomy || l.sells <= 0 ? '' : 'sold at ${words.money(l.sells)}';
  }

  /// From here the table has a column for what a thing is sold for.
  static const double _room = 680;

  List<RecordColumn<RateLine>> _columns() => [
    RecordColumn(
      'Name',
      flex: 5,
      by: (l) => l.product.name.toLowerCase(),
      cell: (context, l) => NameCell(
        l.product.name,
        picture: ProductAvatar.of(l.product, size: 38),
        line: _below(l, roomy: Records.roomFor(context, _room)),
      ),
    ),
    RecordColumn(
      'You pay',
      width: 138,
      end: true,
      by: (l) => l.share,
      cell: (context, l) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: PriceMove(line: l, words: RateWords(l, _money), size: 16),
      ),
    ),
    RecordColumn(
      'Price',
      width: 92,
      end: true,
      from: _room,
      by: (l) => l.sells,
      cell: (context, l) => FigureCell(
        l.sells > 0 ? RateWords(l, _money).money(l.sells) : null,
        strong: false,
      ),
    ),
    RecordColumn(
      'You keep',
      width: 118,
      end: true,
      from: 820,
      by: (l) => l.keepsWithout ?? 0,
      cell: (context, l) {
        final words = RateWords(l, _money);
        final (keeps, kept) = (l.keepsWithout, l.kept);
        if (keeps == null) return const TextCell('');
        final loses = keeps < -.005;
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text.rich(
            TextSpan(
              children: [
                if (kept != null && !samePrice(kept, keeps))
                  TextSpan(text: '${words.money(kept)} → '),
                TextSpan(
                  text: words.money(keeps),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: loses
                        ? AppTheme.danger(context)
                        : AppTheme.textPri(context),
                  ),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 14.5,
              fontFeatures: AppTheme.tabular,
              color: AppTheme.textSec(context),
            ),
          ),
        );
      },
    ),
    RecordColumn(
      'New price',
      width: 148,
      end: true,
      by: (l) => l.sellNext ?? 0,
      cell: (context, l) => !SellAt.fits(l)
          ? const TextCell('')
          : SellAt(
              line: l,
              money: _money,
              symbol: widget.symbol,
              onChanged: widget.controller.touch,
              bare: true,
            ),
    ),
  ];

  // --------------------------------------------------------------------- in both

  Widget _head(BuildContext context) {
    final plan = _plan;
    final quiet = TextStyle(
      fontSize: 15.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    final (dearer, cheaper) = (
      plan.of(RateMove.dearer).length,
      plan.of(RateMove.cheaper).length,
    );
    final printed = plan.of(RateMove.newMrp).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            LetterBlock(plan.supplierName, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.supplierName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.display(
                      19,
                      weight: FontWeight.w700,
                      height: 1.2,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    AppDates.of('d MMMM yyyy').format(plan.day),
                    style: quiet,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        BigQuestion(
          dearer + cheaper == 0
              ? printed > 0
                    ? printed == 1
                          ? 'One has another MRP'
                          : '$printed have another MRP'
                    : plan.of(RateMove.first).isNotEmpty
                    ? 'New prices for your things'
                    : plan.boughtHere == 0
                    ? 'You do not have any of these things'
                    : 'Nothing got dearer'
              : [
                  if (dearer > 0) '$dearer got dearer',
                  if (cheaper > 0)
                    dearer > 0 ? '$cheaper cheaper' : '$cheaper got cheaper',
                ].join(', '),
          note: [
            if (plan.boughtHere > 0)
              plan.boughtHere == 1
                  ? 'You buy 1 thing from this list.'
                  : 'You buy ${plan.boughtHere} things from this list.',
            'Only prices change here. Your stock stays as it is.',
          ].join(' '),
        ),
        if (plan.gstLooksWrong)
          ListProblem(
            'Nearly every price moved by as much as the GST. Maybe GST is '
            '${plan.inList! ? 'not' : 'already'} in these prices.',
          ),
        if (plan.inList case final inside?)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                inside
                    ? 'GST is in these prices.'
                    : 'GST comes on top of these prices.',
                style: quiet,
              ),
              TextButton(
                onPressed: widget.controller.askGstAgain,
                child: const Text('Change'),
              ),
            ],
          ),
      ],
    );
  }

  /// On by default, and it says what it does.
  Widget _asCosts(BuildContext context) => Material(
    color: AppTheme.card(context),
    borderRadius: BorderRadius.circular(AppTheme.radiusLG),
    clipBehavior: Clip.antiAlias,
    child: CheckboxListTile(
      key: const Key('rates-as-costs'),
      value: _plan.usesAsCosts,
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.fromLTRB(8, 4, 14, 4),
      onChanged: (yes) => _do(() => _plan.useAsCosts(yes ?? false)),
      title: Text(
        'Use these as your buying prices',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppTheme.textPri(context),
        ),
      ),
      subtitle: Text(
        'For what you buy from ${_plan.supplierName}.',
        style: TextStyle(fontSize: 14.5, color: AppTheme.textSec(context)),
      ),
    ),
  );

  // ------------------------------------------------------------------- questions

  List<Widget> _asks(BuildContext context, List<RateLine> asking) {
    final boxes = [
      for (final l in asking)
        if (l.ask == RateAsk.box) l,
    ];
    final twice = [
      for (final l in asking)
        if (l.ask == RateAsk.twice) l,
    ];
    final sure = [
      for (final l in boxes)
        if (l.likelyBox != null) l,
    ];
    final shown = _open.contains('boxes') ? boxes : boxes.take(6).toList();
    return [
      if (boxes.isNotEmpty) ...[
        const SizedBox(height: 22),
        CheckTitle(
          'Is this for a box?',
          note:
              'These prices are far from the last ones. They wait for your '
              'answer.',
        ),
        if (sure.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                style: smallAnswer,
                onPressed: () => _do(() {
                  for (final line in sure) {
                    line.isForBox(line.likelyBox!);
                  }
                }),
                child: Text(
                  sure.length == boxes.length
                      ? 'All ${sure.length} are for a box'
                      : '${sure.length} of them are for a box',
                ),
              ),
            ),
          ),
        for (final line in shown) _box(line),
        if (shown.length < boxes.length)
          TextButton(
            onPressed: () => setState(() => _open.add('boxes')),
            child: Text('Show ${boxes.length - shown.length} more'),
          ),
      ],
      if (twice.isNotEmpty) ...[
        const SizedBox(height: 22),
        const CheckTitle(
          'More than once in the list',
          note: 'Which price is it for yours?',
        ),
        for (final line in twice) _twice(line),
      ],
    ];
  }

  Widget _box(RateLine line) {
    final words = RateWords(line, _money);
    final likely = line.likelyBox;
    final old = line.was > 0 ? line.was : line.product.costPrice;
    final now = line.now ?? 0;
    // The shop counts boxes, and the list has the price of one piece.
    final piece = old > 0 && now < old;
    return CheckCard(
      key: ValueKey(('box', line.product.id)),
      product: line.product,
      name: line.product.name,
      says: [
        old > 0
            ? '${words.each(old)} before, ${words.each(now)} in the list.'
            : '${words.each(now)} in the list'
                  '${line.sells > 0 ? ', and you sell it at ${words.each(line.sells)}' : ''}.',
        if (piece) 'Is this for one out of a box?',
      ].join(' '),
      answers: [
        if (likely != null)
          FilledButton(
            style: smallAnswer,
            onPressed: () => _do(() => line.isForBox(likely)),
            child: Text(
              piece ? 'Yes, $likely are in a box' : 'Yes, a box of $likely',
            ),
          ),
        OutlinedButton(
          style: smallAnswer,
          onPressed: () => _do(line.isForOne),
          child: const Text('No, for one'),
        ),
        NumberAnswer(
          hint: 'Box of',
          onDone: (n) => _do(() => line.isForBox(n.round())),
        ),
      ],
    );
  }

  Widget _twice(RateLine line) => CheckCard(
    key: ValueKey(('twice', line.product.id)),
    product: line.product,
    name: line.product.name,
    answers: [
      for (final row in line.choices)
        OutlinedButton(
          style: smallAnswer,
          onPressed: () => _do(() => line.takeRow(row)),
          child: Text(
            [
              _money(row.cost!),
              if ((row.mrp ?? 0) > 0) 'MRP ${_money(row.mrp!)}',
            ].join(', '),
          ),
        ),
    ],
  );

  // -------------------------------------------------------- what matters less

  Widget _rest(BuildContext context) {
    final plan = _plan;
    final same = plan.of(RateMove.same);
    final elsewhere = plan.elsewhere;
    final out = plan.leftOut;
    final chosen = plan.chosen.length;
    final quiet = TextStyle(
      fontSize: 15,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    String names(Iterable<String> all) {
      final list = all.toList();
      return [
        ...list.take(3),
        if (list.length > 3) '${list.length - 3} more',
      ].join(', ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (plan.alike.isNotEmpty ||
            elsewhere.isNotEmpty ||
            plan.others.isNotEmpty ||
            out.isNotEmpty)
          RowPanel(
            children: [
              if (plan.alike.isNotEmpty)
                AppListRow(
                  icon: Icons.help_rounded,
                  accent: AppTheme.warning(context),
                  title: plan.alike.length == 1
                      ? 'One looks like yours'
                      : '${plan.alike.length} look like yours',
                  subtitle: 'Is it the same?',
                  onTap: widget.controller.openGuesses,
                ),
              if (plan.others.isNotEmpty)
                AppListRow(
                  icon: Icons.add_shopping_cart_rounded,
                  accent: AppTheme.primaryColor,
                  title: plan.others.length == 1
                      ? 'One more thing'
                      : '${_many(plan.others.length)} more things',
                  subtitle: chosen == 0
                      ? 'You do not sell them yet'
                      : chosen == 1
                      ? 'One is chosen'
                      : '$chosen are chosen',
                  onTap: widget.controller.openOthers,
                ),
              if (elsewhere.isNotEmpty)
                _group(
                  context,
                  'elsewhere',
                  icon: Icons.storefront_rounded,
                  accent: AppTheme.indigoColor,
                  title: elsewhere.length == 1
                      ? 'One from others'
                      : '${elsewhere.length} from others',
                  subtitle: 'See who is cheaper',
                ),
              if (out.isNotEmpty)
                _group(
                  context,
                  'out',
                  icon: Icons.block_rounded,
                  accent: AppTheme.iconMute(context),
                  title: out.length == 1
                      ? 'One stays as it is'
                      : '${out.length} stay as they are',
                  subtitle: names(out.map((l) => l.product.name)),
                ),
            ],
          ),
        if (_open.contains('elsewhere'))
          for (final line in elsewhere)
            _Quiet(line: line, words: _whoIsCheaper(line), onTap: null),
        if (_open.contains('out'))
          for (final line in out)
            _Quiet(
              line: line,
              words: ('Tap it to take the new price after all', false),
              onTap: () => _line(line),
            ),
        if (same.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
            child: Text(
              same.length == 1
                  ? '${same.single.product.name} costs the same as before.'
                  : '${same.length} cost the same as before.',
              style: quiet,
            ),
          ),
        if (plan.priceless.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
            child: Text(
              plan.priceless.length == 1
                  ? '${plan.priceless.single.name} has no price in this list.'
                  : '${plan.priceless.length} of yours have no price in this '
                        'list: ${names(plan.priceless.map((p) => p.name))}.',
              style: quiet,
            ),
          ),
      ],
    );
  }

  /// A row that opens what stands behind it, on the same page.
  Widget _group(
    BuildContext context,
    String id, {
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
  }) {
    final open = _open.contains(id);
    return AppListRow(
      icon: icon,
      accent: accent,
      title: title,
      subtitle: open ? 'Close' : subtitle,
      showChevron: false,
      trailing: Icon(
        open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        color: AppTheme.iconMute(context),
      ),
      onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
    );
  }

  /// "Sharma Agency ₹138, here ₹135, ₹3 less here", and whether it is less.
  (String, bool) _whoIsCheaper(RateLine line) {
    final product = line.product;
    final words = RateWords(line, _money);
    final (now, paid) = (line.now ?? 0, product.costPrice);
    final who = [
      product.lastVendorName,
      product.preferredVendorName,
      'Now',
    ].firstWhere((name) => name.isNotEmpty);
    final less = paid > 0 && now < paid && !samePrice(now, paid);
    return (
      [
        if (paid > 0) '$who ${words.each(paid)}',
        'here ${words.each(now)}',
        if (less) '${words.money(paid - now)} less here',
        if (paid > 0 && now > paid && !samePrice(now, paid))
          '${words.money(now - paid)} more here',
      ].join(', '),
      less,
    );
  }

  static String _many(int n) =>
      n < 1000 ? '$n' : '${n ~/ 1000},${'${n % 1000}'.padLeft(3, '0')}';
}

/// A thing nothing happens to, with one line about it.
class _Quiet extends StatelessWidget {
  const _Quiet({required this.line, required this.words, required this.onTap});

  final RateLine line;

  /// And whether it is good news.
  final (String, bool) words;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (text, good) = words;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            child: Row(
              children: [
                ProductAvatar.of(line.product, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        line.product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          fontWeight: good ? FontWeight.w600 : FontWeight.w400,
                          color: good
                              ? AppTheme.success(context)
                              : AppTheme.textSec(context),
                        ),
                      ),
                    ],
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
