import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/transfer_order_model.dart';
import '../../../utils/parcel_count.dart';
import '../../../utils/parcel_words.dart';
import '../../orders/widgets/order_kit.dart';
import '../../pos/widgets/pos_ui.dart';
import 'parcel_goods.dart';

/// The goods of a parcel that is being opened, to count along.
///
/// All of it is taken to be there until somebody says otherwise: that is how it
/// is on most days, and then nothing has to be typed. A tap on a line is for the
/// one that is not right.
class OpenParcelLines extends StatefulWidget {
  const OpenParcelLines({
    super.key,
    required this.parcel,
    required this.counts,
    required this.productById,
    required this.onCount,
  });

  final TransferOrderModel parcel;

  /// What was said so far, by the number of the line. One that is not in it is
  /// all there.
  final Map<int, LineCount> counts;
  final ProductModel? Function(String id) productById;
  final void Function(int line, LineCount count) onCount;

  @override
  State<OpenParcelLines> createState() => _OpenParcelLinesState();
}

class _OpenParcelLinesState extends State<OpenParcelLines> {
  /// The line that is open to be put right.
  int? _open;

  /// Whether the missing ones of that line are asked for one kind at a time.
  bool _apart = false;

  @override
  Widget build(BuildContext context) => OrderPanel(
    title: 'Count it',
    children: [
      const OrderSmallPrint('Is something not right? Tap it.'),
      for (final (i, line) in widget.parcel.lines.indexed)
        if (line.inTransitQuantity > 0)
          _CountedLine(
            key: ValueKey(i),
            line: line,
            product: widget.productById(line.productId),
            from: widget.parcel.fromLocation,
            count: widget.counts[i] ?? LineCount.all(line.inTransitQuantity),
            open: _open == i,
            apart: _apart,
            onApart: () => setState(() => _apart = true),
            onTap: () => setState(() {
              _open = _open == i ? null : i;
              _apart = false;
            }),
            onCount: (count) => widget.onCount(i, count),
          ),
    ],
  );
}

class _CountedLine extends StatelessWidget {
  const _CountedLine({
    super.key,
    required this.line,
    required this.product,
    required this.from,
    required this.count,
    required this.open,
    required this.apart,
    required this.onApart,
    required this.onTap,
    required this.onCount,
  });

  final TransferOrderLine line;
  final ProductModel? product;
  final String from;
  final LineCount count;
  final bool open;
  final bool apart;
  final VoidCallback onApart;
  final VoidCallback onTap;
  final ValueChanged<LineCount> onCount;

  String _amount(int many) => parcelAmount(many, line.unit, product);

  @override
  Widget build(BuildContext context) {
    final ink = count.isAll
        ? AppTheme.success(context)
        : AppTheme.warning(context);
    final all = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: OrderLine(
                name: line.productName,
                words: count.isAll
                    ? _amount(count.onTheWay)
                    : saidOf(count, from: from, amountOf: _amount),
                wordsColor: count.isAll ? null : AppTheme.warning(context),
                trailing: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Icon(
                    count.isAll
                        ? Icons.check_circle_rounded
                        : Icons.edit_rounded,
                    size: 26,
                    color: ink,
                  ),
                ),
              ),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 4),
            child: _editor(context),
          ),
      ],
    );
    if (reduceMotion(context)) return all;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: all,
    );
  }

  Widget _editor(BuildContext context) {
    final missing = count.missing;
    final only = count.only;
    final small = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      color: AppTheme.textPri(context),
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          _Ask(
            'How many came?',
            _stepper(
              context,
              count.came,
              (many) => onCount(count.withCame(many)),
              name: 'came',
            ),
          ),
          if (count.extra > 0)
            OrderSmallPrint(
              '${_amount(count.extra)} more than was written on it. They are '
              'taken from $from.',
            ),
          if (missing > 0) ...[
            Text(
              missing == 1
                  ? 'Where is the other one?'
                  : 'Where are the other ${_amount(missing)}?',
              style: small,
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final what in Missing.values)
                  PosChoice(
                    label: _asked(what, from),
                    selected: only == what,
                    onTap: () => onCount(count.withAll(what)),
                  ),
              ],
            ),
            if (missing > 1 && !apart && only != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: onApart,
                  child: const Text('Not all the same'),
                ),
              )
            else if (missing > 1) ...[
              for (final what in const [
                Missing.back,
                Missing.broken,
                Missing.lost,
              ])
                _Ask(
                  _asked(what, from),
                  _stepper(
                    context,
                    count.of(what),
                    (many) => onCount(count.withPart(what, many)),
                    most: missing,
                    name: _asked(what, from).toLowerCase(),
                  ),
                ),
              if (count.of(Missing.later) > 0 && only == null)
                OrderSmallPrint(
                  '${_amount(count.of(Missing.later))} '
                  '${count.of(Missing.later) == 1 ? 'comes' : 'come'} later.',
                ),
            ],
          ],
        ],
      ),
    );
  }

  static String _asked(Missing what, String from) => switch (what) {
    Missing.later => 'Comes later',
    Missing.back => 'Still in $from',
    Missing.broken => 'Broken',
    Missing.lost => 'Lost',
  };

  Widget _stepper(
    BuildContext context,
    int many,
    ValueChanged<int> onChanged, {
    required String name,
    int? most,
  }) => _CountStepper(
    label: product != null && product!.hasPackUnit ? _amount(many) : '$many',
    name: '${line.productName}, $name',
    onLess: many <= 0 ? null : () => onChanged(many - 1),
    onMore: most != null && many >= most ? null : () => onChanged(many + 1),
    onType: () async {
      final typed = await askHowMany(
        context,
        name: line.productName,
        words: '${_amount(count.onTheWay)} were on the way',
        quantity: many,
        product: product,
        unit: line.unit,
      );
      if (typed != null) onChanged(typed);
    },
  );
}

/// "8 pcs came, 1 broken, 1 comes later".
String saidOf(
  LineCount count, {
  required String from,
  required String Function(int many) amountOf,
}) => [
  count.came == 0 ? 'None came' : '${amountOf(count.came)} came',
  if (count.of(Missing.back) case final many when many > 0)
    '$many still in $from',
  if (count.of(Missing.broken) case final many when many > 0) '$many broken',
  if (count.of(Missing.lost) case final many when many > 0) '$many lost',
  if (count.of(Missing.later) case final many when many > 0)
    '$many ${many == 1 ? 'comes' : 'come'} later',
].join(', ');

/// A question and its number beside it, or under it where there is no room.
class _Ask extends StatelessWidget {
  const _Ask(this.question, this.answer);

  final String question;
  final Widget answer;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 6,
    children: [
      Text(
        question,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPri(context),
        ),
      ),
      answer,
    ],
  );
}

/// Minus, a number, plus. Unlike the one of the counter it stops at nothing and
/// has no bin: none came is an answer too.
class _CountStepper extends StatelessWidget {
  const _CountStepper({
    required this.label,
    required this.name,
    required this.onLess,
    required this.onMore,
    required this.onType,
  });

  final String label;
  final String name;
  final VoidCallback? onLess;
  final VoidCallback? onMore;
  final VoidCallback onType;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppTheme.primaryTint(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _button(context, Icons.remove_rounded, 'One less, $name', onLess),
        Semantics(
          button: true,
          label: '$label, $name',
          excludeSemantics: true,
          child: InkWell(
            onTap: onType,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              constraints: const BoxConstraints(minWidth: 34, minHeight: 44),
              alignment: Alignment.center,
              child: Text(
                label,
                style: posFigures.copyWith(
                  fontSize: 15,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ),
        ),
        _button(context, Icons.add_rounded, 'One more, $name', onMore),
      ],
    ),
  );

  Widget _button(
    BuildContext context,
    IconData icon,
    String tooltip,
    VoidCallback? onPressed,
  ) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 20,
        color: onPressed == null
            ? AppTheme.iconMute(context)
            : AppTheme.primaryText(context),
      ),
    ),
  );
}
