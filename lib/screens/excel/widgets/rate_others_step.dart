import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../services/lists/rate_list.dart';
import '../../../utils/product_look.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/product_visuals.dart';
import '../../products/widgets/price_sheet.dart' show priceInput;
import '../bring_list_controller.dart';
import 'check_card.dart';
import 'list_answers.dart';

/// What of a rate list is nearly called like something of the shop: the same one?
class RateGuessesStep extends StatelessWidget {
  const RateGuessesStep({
    super.key,
    required this.controller,
    required this.money,
  });

  final BringListController controller;
  final String Function(double) money;

  void _do(VoidCallback act) {
    HapticFeedback.selectionClick();
    act();
    // Nothing left to say: back to the prices by itself.
    controller.rates!.alike.isEmpty
        ? controller.openRates()
        : controller.touch();
  }

  @override
  Widget build(BuildContext context) {
    final plan = controller.rates!;
    final all = plan.alike;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BigQuestion(
          'Is it the same?',
          note:
              'You say it once. The next list of ${plan.supplierName} knows it.',
        ),
        const SizedBox(height: 14),
        // More of them come up as the first ones are answered.
        for (final line in all.take(12))
          CheckCard(
            key: ValueKey(line),
            product: line.asProduct,
            name: line.goods.name,
            says: [
              'In the list',
              if (line.goods.cost case final cost?) money(cost),
              if (line.goods.mrp case final mrp?) 'MRP ${money(mrp)}',
            ].join(', '),
            below: [
              for (final product in line.alike)
                YourOwn(
                  product,
                  money: money,
                  onSame: () => _do(() => plan.isSame(line, product)),
                ),
            ],
            answers: [
              OutlinedButton(
                style: smallAnswer,
                onPressed: () => _do(() => plan.isOther(line)),
                child: const Text('No, another one'),
              ),
            ],
          ),
        if (all.length > 12)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${all.length - 12} more follow.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: AppTheme.textSec(context)),
            ),
          ),
      ],
    );
  }
}

/// What of a rate list the shop does not sell, to choose from. What is ticked
/// comes in with its price, and with nothing in stock.
class RateOthersStep extends StatefulWidget {
  const RateOthersStep({
    super.key,
    required this.controller,
    required this.money,
    required this.symbol,
  });

  final BringListController controller;
  final String Function(double) money;
  final String symbol;

  @override
  State<RateOthersStep> createState() => _RateOthersStepState();
}

class _RateOthersStepState extends State<RateOthersStep> {
  final _find = TextEditingController();
  String _kind = '';

  RatePlan get _plan => widget.controller.rates!;

  @override
  void dispose() {
    _find.dispose();
    super.dispose();
  }

  static String _kindOf(RateOther other) => other.goods.category.isNotEmpty
      ? other.goods.category
      : other.goods.company;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final all = _plan.others;
    final kinds = <String, int>{};
    for (final other in all) {
      final kind = _kindOf(other);
      if (kind.isNotEmpty) kinds[kind] = (kinds[kind] ?? 0) + 1;
    }
    final words = _find.text.toLowerCase().split(' ').where((w) => w != '');
    final shown = [
      for (final other in all)
        if (_kind.isEmpty || _kindOf(other) == _kind)
          if ('${other.name} ${_kindOf(other)}'.toLowerCase() case final text
              when words.every(text.contains))
            other,
    ];
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 8, side, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const BigQuestion(
                  'Do you want to sell some of these?',
                  note:
                      'What you tick comes into your shop with its price, and '
                      'with nothing in stock yet.',
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _find,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Find one of ${all.length}',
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
                if (kinds.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 8,
                        children: [
                          for (final MapEntry(key: kind, value: n)
                              in (kinds.entries.toList()
                                    ..sort((a, b) => b.value - a.value))
                                  .take(20))
                            ChoiceChip(
                              label: Text('$kind $n'),
                              selected: _kind == kind,
                              onSelected: (yes) =>
                                  setState(() => _kind = yes ? kind : ''),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (shown.isEmpty)
                  Text(
                    'None of them is called like this.',
                    style: TextStyle(
                      fontSize: 15.5,
                      color: AppTheme.textSec(context),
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
            itemBuilder: (context, i) {
              const round = Radius.circular(AppTheme.radiusLG);
              return Material(
                color: AppTheme.card(context),
                borderRadius: BorderRadius.vertical(
                  top: i == 0 ? round : Radius.zero,
                  bottom: i == shown.length - 1 ? round : Radius.zero,
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: 104,
                        color: AppTheme.dividerC(context),
                      ),
                    _OtherRow(
                      key: ObjectKey(shown[i]),
                      other: shown[i],
                      kind: _kindOf(shown[i]),
                      money: widget.money,
                      symbol: widget.symbol,
                      onChanged: widget.controller.touch,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _OtherRow extends StatefulWidget {
  const _OtherRow({
    super.key,
    required this.other,
    required this.kind,
    required this.money,
    required this.symbol,
    required this.onChanged,
  });

  final RateOther other;
  final String kind;
  final String Function(double) money;
  final String symbol;
  final VoidCallback onChanged;

  @override
  State<_OtherRow> createState() => _OtherRowState();
}

class _OtherRowState extends State<_OtherRow> {
  late final _price = TextEditingController(text: _written);

  RateOther get _other => widget.other;

  String get _written {
    final price = _other.sells ?? 0;
    return price <= 0
        ? ''
        : price == price.roundToDouble()
        ? '${price.round()}'
        : price.toStringAsFixed(2);
  }

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  void _tick() {
    HapticFeedback.selectionClick();
    _other.choose(!_other.chosen);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final other = _other;
    final on = other.chosen;
    return InkWell(
      onTap: _tick,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 14, 8),
        child: Row(
          children: [
            Checkbox(
              value: on,
              semanticLabel: other.name,
              onChanged: (_) => _tick(),
            ),
            ProductAvatar(
              look: ProductLook.named(
                other.goods.name,
                category: other.goods.category,
              ),
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    other.name,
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
                    [
                      if (other.cost case final cost?)
                        'you pay ${widget.money(cost)}',
                      if (other.mrp case final mrp?) 'MRP ${widget.money(mrp)}',
                      if (widget.kind.isNotEmpty) widget.kind,
                    ].join(', '),
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                  if (on)
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 4),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 200),
                        child: TextField(
                          controller: _price,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            priceInput,
                            LengthLimitingTextInputFormatter(9),
                          ],
                          onChanged: (text) {
                            other.sellFor(double.tryParse(text.trim()));
                            widget.onChanged();
                          },
                          decoration: InputDecoration(
                            isDense: true,
                            labelText: 'You sell it for',
                            prefixText: '${widget.symbol} ',
                          ),
                        ),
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
