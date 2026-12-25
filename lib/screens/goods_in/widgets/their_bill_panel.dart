import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../services/total_check.dart';
import '../../../utils/currency.dart';
import '../../../widgets/animations.dart';
import '../../pos/widgets/pos_ui.dart';
import '../goods_in_controller.dart';
import '../hunch_words.dart';
import '../line_keys.dart';
import 'number_pad.dart';
import 'paying.dart';

/// Which amount the pad writes.
enum _Writes { total, paid }

/// The foot of the supplier's paper: what it comes to, and what they were given.
///
/// One number checks the whole list. When it does not match, the likeliest wrong
/// line is named, and one tap puts it right. It never stops anybody.
class TheirBillPanel extends StatefulWidget {
  const TheirBillPanel({
    super.key,
    required this.controller,
    required this.symbol,
    required this.onClose,
  });

  final GoodsInController controller;
  final String symbol;
  final VoidCallback onClose;

  @override
  State<TheirBillPanel> createState() => _TheirBillPanelState();
}

class _TheirBillPanelState extends State<TheirBillPanel> {
  GoodsInController get c => widget.controller;
  late AmountKeys _total = AmountKeys.of(c.draft.total);
  late AmountKeys _paid = AmountKeys.of(c.draft.paid);
  _Writes _writes = _Writes.total;

  void _type(AmountKeys Function(AmountKeys keys) press) => setState(() {
    if (_writes == _Writes.total) {
      _total = press(_total);
      c.setTotal(_total.value);
      // "All of it" stays all of it.
      if (_paidAll) _payAll();
    } else {
      _paid = press(_paid);
      c.setPaid(_paid.value ?? 0);
    }
  });

  late bool _paidAll = _total.value != null && _paid.value == _total.value;

  void _payAll() {
    _paidAll = true;
    _paid = _total;
    c.setPaid(c.draft.total ?? 0);
  }

  void _follow(Hunch hunch, {bool notHere = false}) =>
      setState(() => c.follow(hunch, notHere: notHere));

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final keyHeight = height < 700 ? 44.0 : 52.0;
    // The number of their bill is typed with the phone's own keyboard.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    final pad = Material(
      color: AppTheme.surface(context),
      elevation: 12,
      shadowColor: AppTheme.toyInk.withValues(alpha: .4),
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppTheme.radiusLG),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * .86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 6, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        container: true,
                        header: true,
                        child: Text(
                          'What does their bill say?',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _amounts(context),
                      const SizedBox(height: 8),
                      BillSays(
                        controller: c,
                        symbol: widget.symbol,
                        onFollow: _follow,
                      ),
                      if (c.draft.total != null && c.shop.makesBills) ...[
                        _paying(context),
                        TheirNumber(controller: c),
                      ],
                    ],
                  ),
                ),
              ),
              if (!typing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(13, 6, 13, 0),
                  child: NumberPad(
                    keyHeight: keyHeight,
                    onFigure: (figure) => _type((k) => k.figure(figure)),
                    onBack: () => _type((k) => k.back()),
                    corner: '.',
                    onCorner: () => _type((k) => k.point()),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: ShimmerButton(
                  label: 'Done',
                  height: height < 700 ? 48 : 54,
                  onPressed: widget.onClose,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return PadByKeyboard(
      onFigure: (figure) => _type((k) => k.figure(figure)),
      onBack: () => _type((k) => k.back()),
      onPoint: () => _type((k) => k.point()),
      onEnter: widget.onClose,
      onEscape: widget.onClose,
      child: pad,
    );
  }

  Widget _amounts(BuildContext context) {
    final list = c.comesTo;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: _Amount(
            text: _total.shown(widget.symbol),
            empty: _total.text.isEmpty,
            active: _writes == _Writes.total,
            label: 'To pay, on the bill',
            onTap: () => setState(() {
              _writes = _Writes.total;
              _total = AmountKeys(_total.text);
            }),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              list.gst > 0 ? 'Your list, with GST' : 'Your list',
              style: TextStyle(fontSize: 13, color: AppTheme.textTer(context)),
            ),
            Text(
              list.sum <= 0 ? '–' : Money.short(widget.symbol, list.sum),
              style: AppTheme.display(18, color: AppTheme.textSec(context)),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ],
    );
  }

  Widget _paying(BuildContext context) {
    final part =
        _writes == _Writes.paid || (c.draft.paid ?? 0) > 0 && !_paidAll;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: PayingChoices(
        controller: c,
        isPart: part,
        partLabel: part && _paid.text.isNotEmpty
            ? _paid.shown(widget.symbol)
            : 'A part',
        onPart: () => setState(() {
          _paidAll = false;
          _writes = _Writes.paid;
          _paid = AmountKeys(_paid.text);
        }),
        onWhole: (all) => setState(() {
          _writes = _Writes.total;
          _paidAll = all;
          _paid = all ? _total : const AmountKeys('');
          c.setPaid(all ? c.draft.total ?? 0 : 0);
        }),
      ),
    );
  }
}

/// What the total says about the list, with the way to put it right. The same
/// words on a phone and on a computer.
class BillSays extends StatelessWidget {
  const BillSays({
    super.key,
    required this.controller,
    required this.symbol,
    required this.onFollow,
  });

  final GoodsInController controller;
  final String symbol;
  final void Function(Hunch hunch, {bool notHere}) onFollow;

  @override
  Widget build(BuildContext context) {
    final check = controller.check;
    if (check == null) {
      return Text(
        'Type the total of their bill. The app checks the whole list with it.',
        style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
      );
    }
    final right = check.state == TotalState.right;
    final said = wordsOfCheck(check, controller, symbol);
    // One new price fits several things, so all of them are named.
    final prices = check.newPrices;
    final hunches = [
      for (final hunch in check.hunches)
        if (prices.length < 2 || hunch is! WrongPrice) hunch,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PosNotice(said, tone: right ? PosTone.success : PosTone.info),
        for (final hunch in hunches) ...[
          const SizedBox(height: 8),
          _HunchCard(
            words: wordsOfHunch(hunch, controller, symbol),
            onDo: () => onFollow(hunch, notHere: _isAsked(hunch)),
            onOther: () => onFollow(hunch),
          ),
        ],
        if (!right && prices.length > 1) ...[
          const SizedBox(height: 10),
          Text(
            'Does one of these cost something else now?',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final price in prices)
                ActionChip(
                  label: Text(
                    '${controller.lineAt(price.index).name} '
                    '${wordsOfHunch(price, controller, symbol).does.replaceFirst('Yes, ', '')}',
                  ),
                  onPressed: () => onFollow(price),
                ),
            ],
          ),
        ],
        if (check.state == TotalState.off)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: AppTheme.flushText,
              onPressed: () => controller.acceptGap(),
              child: Text(
                check.gap < 0
                    ? 'It is right, they gave something off'
                    : 'It is right, something else is on it',
              ),
            ),
          ),
      ],
    );
  }

  static bool _isAsked(Hunch hunch) =>
      hunch is WrongCount && hunch.slip == Slip.asked;
}

class _HunchCard extends StatelessWidget {
  const _HunchCard({
    required this.words,
    required this.onDo,
    required this.onOther,
  });

  final HunchWords words;
  final VoidCallback onDo;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 8, 4),
    decoration: BoxDecoration(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      border: Border.all(color: AppTheme.dividerStrongC(context)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          words.asks,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: AppTheme.textPri(context),
          ),
        ),
        Wrap(
          children: [
            TextButton(
              style: AppTheme.flushText,
              onPressed: onDo,
              child: Text(words.does),
            ),
            if (words.other case final other?)
              TextButton(onPressed: onOther, child: Text(other)),
          ],
        ),
      ],
    ),
  );
}

class _Amount extends StatelessWidget {
  const _Amount({
    required this.text,
    required this.empty,
    required this.active,
    required this.label,
    required this.onTap,
  });

  final String text;
  final bool empty;
  final bool active;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$label, ${empty ? 'nothing yet' : text}',
    excludeSemantics: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        decoration: BoxDecoration(
          color: AppTheme.card(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          border: Border.all(
            color: active
                ? AppTheme.primary(context)
                : AppTheme.inputBorder(context),
            width: active ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textTer(context),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                text,
                style: AppTheme.display(
                  30,
                  height: 1.15,
                  color: empty
                      ? AppTheme.textMute(context)
                      : AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
