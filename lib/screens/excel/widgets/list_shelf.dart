import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../services/lists/list_plan.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toys.dart';

/// The goods of a list as they will stand in the shop: on boards, each with its
/// price tag, and a painted sign over every kind.
///
/// The same wall as the counter's, so nobody has to learn what it is. Built row
/// by row: a list can have some thousand things.
class ListShelf {
  ListShelf({
    required BuildContext context,
    required double width,
    required this.lines,
    required this.money,
    required this.onTap,
  }) : _scaler = MediaQuery.textScalerOf(context),
       _across = math.max(
         2,
         width ~/ MediaQuery.textScalerOf(context).scale(108).clamp(108, 210),
       ) {
    final byKind = <String, List<ListLine>>{};
    for (final line in lines) {
      (byKind[line.asProduct.categoryName.trim().toLowerCase()] ??= []).add(
        line,
      );
    }
    byKind.forEach((_, goods) {
      final name = goods.first.asProduct.categoryName.trim();
      // One kind for everything needs no sign.
      if (byKind.length > 1 || name.isNotEmpty) {
        _rows.add((sign: name.isEmpty ? 'Other goods' : name, goods: goods));
      }
      for (var i = 0; i < goods.length; i += _across) {
        _rows.add((
          sign: '',
          goods: goods.sublist(i, math.min(i + _across, goods.length)),
        ));
      }
    });
  }

  final List<ListLine> lines;
  final String Function(double) money;
  final ValueChanged<ListLine> onTap;
  final TextScaler _scaler;
  final int _across;
  final List<({String sign, List<ListLine> goods})> _rows = [];

  static const double _room = 74;
  static const double _board = 6;

  int get length => _rows.length;

  Widget row(BuildContext context, int i) {
    final (:sign, :goods) = _rows[i];
    final last = i == _rows.length - 1;
    if (sign.isNotEmpty) return _sign(sign, goods.length, first: i == 0);
    // Whole pixels, or a line of the page shows between two boards.
    final tag = (_scaler.scale(12.5) * 2.5 + _scaler.scale(15) * 1.3 + 14)
        .ceilToDouble();
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top: i == 0 ? const Radius.circular(AppTheme.radiusLG) : Radius.zero,
        bottom: last ? const Radius.circular(AppTheme.radiusLG) : Radius.zero,
      ),
      child: SizedBox(
        height: _room + _board + tag + 16,
        // The wall is one piece behind all places. Drawn place by place, a line
        // of the page showed between two of them.
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: _room,
                  child: ColoredBox(color: AppTheme.peacock),
                ),
                SizedBox(
                  height: _board,
                  child: ColoredBox(color: AppTheme.peacockLit),
                ),
                Expanded(child: ColoredBox(color: AppTheme.peacockDeep)),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var n = 0; n < _across; n++)
                  Expanded(
                    child: n < goods.length
                        ? _good(context, goods[n], (i * 3 + n) % 14)
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sign(String name, int count, {required bool first}) => Container(
    height: (_scaler.scale(15) * 1.25 + (first ? 28 : 34)).ceilToDouble(),
    padding: EdgeInsets.fromLTRB(12, first ? 14 : 20, 12, 2),
    decoration: BoxDecoration(
      color: AppTheme.peacock,
      borderRadius: first
          ? const BorderRadius.vertical(top: Radius.circular(AppTheme.radiusLG))
          : null,
    ),
    alignment: Alignment.centerLeft,
    child: Semantics(
      container: true,
      header: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
        decoration: BoxDecoration(
          color: AppTheme.cream,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text.rich(
          TextSpan(
            text: name,
            children: [
              TextSpan(
                text: '  $count',
                style: const TextStyle(color: AppTheme.textTertiary),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTheme.display(
            15,
            weight: FontWeight.w700,
            height: 1.25,
            color: AppTheme.toyInk,
          ),
        ),
      ),
    ),
  );

  Widget _good(BuildContext context, ListLine line, int turn) {
    final product = line.asProduct;
    final price = product.sellingPrice;
    final count = line.stockAfter;
    final priceWords = price > 0 ? money(price) : 'No price';
    final countWords = count == null ? '' : '$count ${product.baseUnit}';
    return Semantics(
      button: true,
      label: [
        product.name,
        priceWords,
        if (countWords.isNotEmpty) countWords,
      ].join(', '),
      excludeSemantics: true,
      onTap: () => onTap(line),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () => onTap(line),
          child: _Place(
            good: _Dropping(
              turn: turn,
              child: StandingGood(ProductLook.of(product)),
            ),
            tag: _Tag(
              name: product.size.isEmpty || product.name.contains(product.size)
                  ? product.name
                  : '${product.name} ${product.size}',
              price: priceWords,
              count: countWords,
              noPrice: price <= 0,
            ),
          ),
        ),
      ),
    );
  }
}

/// A toy at the scale all toys share, or the letter of a thing whose name says
/// nothing, standing on its lower edge.
class StandingGood extends StatelessWidget {
  const StandingGood(this.look, {super.key, this.scale = 1});

  final ProductLook look;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final id = look.toy;
    if (id == null) {
      return LetterBlock(look.letter, size: 50 * scale, paint: look.paint);
    }
    final toy = toys[id]!;
    final k = [.54, 64 / toy.height, 88 / toy.width].reduce(math.min) * scale;
    return ToyView(id, height: toy.height * k);
  }
}

/// One place on the board: the thing stands on it, its price tag hangs below.
class _Place extends StatelessWidget {
  const _Place({required this.good, required this.tag});

  final Widget good;
  final Widget tag;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        height: ListShelf._room,
        child: Align(alignment: Alignment.bottomCenter, child: good),
      ),
      const SizedBox(height: ListShelf._board),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 5, 4, 11),
          child: tag,
        ),
      ),
    ],
  );
}

/// Falls the last bit of the way onto its board, once.
class _Dropping extends StatelessWidget {
  const _Dropping({required this.turn, required this.child});

  /// The later its turn, the later it falls.
  final int turn;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final wait = turn * .045;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      builder: (context, t, child) {
        final own = Curves.easeOutBack.transform(
          ((t - wait) / (1 - wait)).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: own.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - own) * -26),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// White in both themes, as paper is.
class _Tag extends StatelessWidget {
  const _Tag({
    required this.name,
    required this.price,
    required this.count,
    required this.noPrice,
  });

  final String name;
  final String price;
  final String count;
  final bool noPrice;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(7, 5, 7, 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(9),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.18,
              fontWeight: FontWeight.w600,
              color: AppTheme.toyInk,
            ),
          ),
        ),
        Row(
          children: [
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  price,
                  style: AppTheme.display(
                    15,
                    weight: FontWeight.w700,
                    height: 1.25,
                    color: noPrice ? AppTheme.dangerColor : AppTheme.toyInk,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  count,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.textTertiary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
