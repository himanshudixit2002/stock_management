import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../services/shelves.dart';
import '../../utils/product_look.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toys.dart';

/// A shelf on the wall: a board, the toys of what stands on it, and its name on
/// the edge below.
///
/// They are the shop's own goods, what sells most in front, so a wall looks like
/// this shop and no other, and fills up while somebody tidies.
class ShelfBoard extends StatelessWidget {
  const ShelfBoard({
    super.key,
    required this.shelf,
    required this.kind,
    this.onTap,
    this.chosen = false,
    this.waiting = false,
    this.fresh = const {},
    this.stillInTheAir = false,
    this.rack = '',
    this.on = '',
  });

  final Shelf shelf;
  final ShelfKind kind;
  final VoidCallback? onTap;

  /// Its goods are open beside the wall.
  final bool chosen;

  /// Goods are held over it.
  final bool waiting;

  /// Goods that came just now. They stand in front, and drop onto the board.
  final Set<String> fresh;

  /// The [fresh] ones are on their way over. Their places are kept free.
  final bool stillInTheAir;

  /// The number of the rack, like "A3".
  final String rack;

  /// For a small shelf that was searched for: the name of its big one.
  final String on;

  @override
  Widget build(BuildContext context) {
    final low = shelf.low;
    final count = shelf.goods.length;
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.2,
      color: AppTheme.sceneQuiet.withValues(alpha: .95),
    );
    return Semantics(
      button: onTap != null,
      selected: chosen,
      label: [
        shelf.name,
        count == 1 ? '1 product' : '$count products',
        if (low > 0) '$low low',
        if (rack.isNotEmpty) 'Rack $rack',
        for (final small in shelf.small) small.name,
      ].join(', '),
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: waiting
            ? AppTheme.sceneBand
            : chosen
            ? AppTheme.sceneFloor
            : AppTheme.peacock,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _room,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ToyRow(
                    goods: shelf.goods,
                    fresh: fresh,
                    stillInTheAir: stillInTheAir,
                    lead: kind == ShelfKind.company
                        ? LetterBlock(
                            shelf.name,
                            size: 40,
                            paint: _onWall(LetterBlock.paintOf(shelf.name)),
                          )
                        : null,
                  ),
                ),
              ),
              Container(
                height: 6,
                color: chosen || waiting
                    ? AppTheme.sceneQuiet
                    : AppTheme.peacockLit,
              ),
              ColoredBox(
                color: AppTheme.peacockDeep,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 7, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: _NameTag(shelf.name)),
                          const SizedBox(width: 10),
                          Text(
                            [
                              '$count',
                              if (low > 0) '$low low',
                              if (on.isNotEmpty) 'on $on',
                            ].join(' · '),
                            maxLines: 1,
                            style: quiet,
                          ),
                          if (rack.isNotEmpty) ...[
                            const SizedBox(width: 12),
                            const Spacer(),
                            Text(
                              rack,
                              style: AppTheme.display(
                                15,
                                color: AppTheme.cream,
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (shelf.small.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          [
                            for (final small in shelf.small)
                              '${small.name} ${small.goods.length}',
                          ].join('   '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: quiet,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const double _room = 66;
}

/// A small shelf on the big one that is open: "Cream" on "Biscuits".
class SmallBoard extends StatelessWidget {
  const SmallBoard({
    super.key,
    required this.shelf,
    required this.onTap,
    this.waiting = false,
  });

  final Shelf shelf;
  final VoidCallback onTap;

  /// Goods are held over it.
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    final count = shelf.goods.length;
    return Semantics(
      button: true,
      label: '${shelf.name}, ${count == 1 ? '1 product' : '$count products'}',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: waiting ? AppTheme.sceneBand : AppTheme.peacock,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 44,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: ToyRow(goods: shelf.goods, tallest: 36),
                ),
              ),
              Container(
                height: 4,
                color: waiting ? AppTheme.sceneQuiet : AppTheme.peacockLit,
              ),
              ColoredBox(
                color: AppTheme.peacockDeep,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          shelf.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '$count',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppTheme.sceneQuiet,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Peacock on the peacock wall could not be seen.
Color _onWall(Color paint) =>
    ToyBlock.paintFor(paint) == AppTheme.peacock ? AppTheme.sky : paint;

/// White in both themes, as paper is.
class _NameTag extends StatelessWidget {
  const _NameTag(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    ),
    child: Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 15,
        height: 1.25,
        fontWeight: FontWeight.w600,
        color: AppTheme.toyInk,
      ),
    ),
  );
}

/// As many toys as fit side by side, standing on the ground, and how many more
/// there are.
class ToyRow extends StatelessWidget {
  const ToyRow({
    super.key,
    required this.goods,
    this.fresh = const {},
    this.stillInTheAir = false,
    this.lead,
    this.tallest = 54,
  });

  final List<ProductModel> goods;
  final Set<String> fresh;
  final bool stillInTheAir;

  /// Stands in front of all.
  final Widget? lead;
  final double tallest;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final line = [
        for (final p in goods)
          if (fresh.contains(p.id)) p,
        for (final p in goods)
          if (!fresh.contains(p.id)) p,
      ];
      const gap = 9.0;
      var room = box.maxWidth - (lead == null ? 0 : 40 + gap);
      final toys = <Widget>[];
      for (final (i, p) in line.indexed) {
        final (toy, width) = _standing(p);
        // The last place is for "+23".
        final spare = i == line.length - 1 ? 0 : 44;
        if (room - width < spare) break;
        room -= width + gap;
        toys.add(
          !fresh.contains(p.id)
              ? toy
              : stillInTheAir
              ? Opacity(opacity: 0, child: toy)
              : _Dropped(after: toys.length, child: toy),
        );
      }
      final more = line.length - toys.length;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: gap,
        children: [
          ?lead,
          ...toys,
          if (more > 0)
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '+$more',
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.sceneQuiet,
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  /// All toys at one scale, so that a sack is bigger than a bar of soap.
  (Widget, double) _standing(ProductModel product) {
    final look = ProductLook.of(product);
    if (look.toy case final id?) {
      final toy = toys[id]!;
      final scale = [tallest / 134, tallest / toy.height, 60 / toy.width];
      final height = toy.height * math.max(.36, scale.first).clamp(0, scale[1]);
      return (ToyView(id, height: height), toy.width * height / toy.height);
    }
    final size = tallest * .66;
    return (
      LetterBlock(look.letter, size: size, paint: _onWall(look.paint)),
      size,
    );
  }
}

/// A toy that comes from above and settles.
class _Dropped extends StatelessWidget {
  const _Dropped({required this.after, required this.child});

  final int after;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    final wait = after * 55;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + wait),
      builder: (context, t, child) {
        final own = ((t * (380 + wait) - wait) / 380).clamp(0.0, 1.0);
        return Opacity(
          opacity: own == 0 ? 0 : 1,
          child: Transform.translate(
            offset: Offset(0, -46 * (1 - Curves.bounceOut.transform(own))),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// Says what was done, on a small shelf of its own where the goods arrive, and
/// lets it be put back for ten seconds. After that it still stands under "Last
/// changes".
void showShelvesDone(
  BuildContext context, {
  required String said,
  required VoidCallback? onPutBack,
  List<ProductModel> goods = const [],
}) {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final wide = MediaQuery.sizeOf(context).width >= 600;
  messenger.showSnackBar(
    SnackBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      margin: wide ? null : const EdgeInsets.fromLTRB(12, 0, 12, 14),
      width: wide ? 460 : null,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 10),
      content: Container(
        clipBehavior: Clip.antiAlias,
        // Over the wall it would be one more shelf without a frame.
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: Border.all(color: AppTheme.bg(context), width: 3),
        ),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        child: ColoredBox(
          color: AppTheme.peacock,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (goods.isNotEmpty) ...[
                SizedBox(
                  height: 60,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: ToyRow(
                      goods: goods,
                      fresh: {for (final p in goods) p.id},
                      tallest: 46,
                    ),
                  ),
                ),
                Container(height: 5, color: AppTheme.peacockLit),
              ],
              ColoredBox(
                color: AppTheme.peacockDeep,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          said,
                          maxLines: 8,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            height: 1.3,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (onPutBack != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.cream,
                            minimumSize: const Size(48, 44),
                          ),
                          onPressed: () {
                            messenger.hideCurrentSnackBar();
                            onPutBack();
                          },
                          child: const Text('Put back'),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
