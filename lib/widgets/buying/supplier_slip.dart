import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../services/buy_lists.dart';
import '../../utils/currency.dart';
import '../brand/toy_block.dart';
import '../product_visuals.dart';
import 'slip_paper.dart';

/// `9 things`, `1 thing`.
String thingsOf(int count) => count == 1 ? '1 thing' : '$count things';

/// The slip of one supplier as it hangs on the page: whose it is, what stands
/// on it, and at the bottom what can be done with it.
class SupplierSlip extends StatelessWidget {
  const SupplierSlip({
    super.key,
    required this.list,
    required this.symbol,
    required this.seesCosts,
    this.most = 5,
    this.onOpen,
    this.foot,
    this.chosen = false,
  });

  final BuyList list;
  final String symbol;

  /// Without it nothing here says what anything costs.
  final bool seesCosts;

  /// So many lines are shown, and how many more there are.
  final int most;
  final VoidCallback? onOpen;
  final Widget? foot;

  /// It is open beside the page.
  final bool chosen;

  bool get _nobody => list.supplierId.isEmpty;

  String get _name => _nobody
      ? 'No supplier yet'
      : list.supplierName.isEmpty
      ? 'Supplier'
      : list.supplierName;

  /// `9 things, about ₹4,300`.
  static String sumOf(
    BuyList list, {
    required String symbol,
    required bool seesCosts,
  }) {
    final about = list.about;
    return [
      list.lines.isEmpty ? 'Nothing now' : thingsOf(list.lines.length),
      if (seesCosts && about > 0) 'about ${Money.short(symbol, about)}',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    // One more line is not worth the words that say there is one more.
    final shown = list.lines.length <= most + 1
        ? list.lines
        : list.lines.take(most).toList();
    final more = list.lines.length - shown.length;
    return SlipPaper(
      seed: list.supplierId.hashCode,
      chosen: chosen,
      onTap: onOpen,
      semanticLabel: _name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          SlipHead(
            name: _name,
            nobody: _nobody,
            under: [Text(sumOf(list, symbol: symbol, seesCosts: seesCosts))],
          ),
          const Divider(height: 1, thickness: 1, color: SlipPaint.rule),
          SlipLines(
            children: [
              for (final (i, line) in shown.indexed)
                SlipLine(number: _nobody ? null : i + 1, child: _Thing(line)),
              if (more > 0)
                SlipLine(
                  height: 36,
                  child: Text(
                    'and $more more',
                    style: const TextStyle(
                      fontSize: 13,
                      color: SlipPaint.quiet,
                    ),
                  ),
                ),
              if (list.notNow.isNotEmpty)
                SlipLine(
                  height: 36,
                  child: Text(
                    '${thingsOf(list.notNow.length)} not now',
                    style: const TextStyle(
                      fontSize: 13,
                      color: SlipPaint.quiet,
                    ),
                  ),
                ),
            ],
          ),
          if (foot case final foot?)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: foot,
            ),
        ],
      ),
    );
  }
}

/// Whose slip it is, at the top of the paper. The whole name stands here: the head
/// of the page has only one line for it.
class SlipHead extends StatelessWidget {
  const SlipHead({
    super.key,
    required this.name,
    this.nobody = false,
    this.under = const [],
    this.stamp,
  });

  final String name;
  final bool nobody;

  /// Small lines under the name.
  final List<Widget> under;
  final Widget? stamp;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
    child: LayoutBuilder(
      builder: (context, box) {
        final beside =
            stamp != null &&
            box.maxWidth / MediaQuery.textScalerOf(context).scale(1) >= 300;
        return Row(
          children: [
            nobody
                ? const ToyBlock(
                    icon: Icons.question_mark_rounded,
                    color: AppTheme.iconMuted,
                  )
                : LetterBlock(name, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: AppTheme.display(
                      17,
                      weight: FontWeight.w700,
                      color: SlipPaint.ink,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 2),
                  DefaultTextStyle.merge(
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: SlipPaint.quiet,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: under,
                    ),
                  ),
                  if (stamp != null && !beside)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: stamp,
                    ),
                ],
              ),
            ),
            if (beside) ...[const SizedBox(width: 12), stamp!],
          ],
        );
      },
    ),
  );
}

/// A thing on a slip, in one line.
class _Thing extends StatelessWidget {
  const _Thing(this.line);

  final BuyLine line;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ProductAvatar.of(line.product, size: 30),
      const SizedBox(width: 9),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              line.product.name,
              maxLines: MediaQuery.textScalerOf(context).scale(1) > 1.2 ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                color: SlipPaint.ink,
              ),
            ),
            // The plan can be wrong, a person before the empty shelf is not.
            if (line.reason == BuyReason.finished)
              Text(
                line.product.finishedByName.trim().isEmpty
                    ? 'Finished'
                    : 'Finished, says ${line.product.finishedByName.trim()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.3,
                  color: SlipPaint.quiet,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Text(
        line.product.formatQuantity(line.quantity),
        style: const TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
          color: SlipPaint.pen,
        ),
      ),
    ],
  );
}
