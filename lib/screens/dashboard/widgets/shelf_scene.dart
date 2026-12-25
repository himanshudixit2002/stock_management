import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../utils/category_tree.dart';
import '../../../utils/goods_count.dart';
import '../../../utils/name_order.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toys.dart';
import 'dashboard_panel.dart' show countFormat;

/// One pile on the shelf: all goods of one category, or a single product in a
/// shop that has not sorted its goods into categories.
class ShelfPile {
  const ShelfPile({
    required this.name,
    required this.pieces,
    required this.biggest,
    this.products = 1,
    this.categoryId,
  });

  factory ShelfPile._of(List<ProductModel> kind) {
    final biggest = kind.reduce((a, b) => _fair(b) > _fair(a) ? b : a);
    return ShelfPile(
      name: biggest.kindLabel,
      pieces: roundCount(kind.fold(0.0, (sum, p) => sum + _fair(p))),
      products: kind.length,
      biggest: biggest,
      categoryId: biggest.bigCategoryId,
    );
  }

  static double _fair(ProductModel p) => fairCount(p.baseUnit, p.quantity);

  /// All [goods] in piles, the biggest first.
  static List<ShelfPile> sorted(List<ProductModel> goods) {
    final kinds = <String, List<ProductModel>>{};
    for (final p in goods) {
      final kind = p.categoryId.isEmpty ? p.categoryName : p.bigCategoryId;
      (kinds[kind] ??= []).add(p);
    }
    return [
      if (kinds.length > 1)
        for (final kind in kinds.values) ShelfPile._of(kind)
      else
        // One pile with everything in it would say nothing.
        for (final p in goods)
          ShelfPile(name: p.name, pieces: roundCount(_fair(p)), biggest: p),
    ]..sort((a, b) {
      final more = b.pieces.compareTo(a.pieces);
      return more != 0 ? more : compareNames(a.name, b.name);
    });
  }

  final String name;
  final int pieces;

  /// How many products are in it.
  final int products;

  /// The product there is most of.
  final ProductModel biggest;

  /// Null when the pile is one product.
  final String? categoryId;

  /// Its toy, by the ids in `lib/widgets/brand/toys.dart`. Where the name of the
  /// category says nothing, what is mostly in it does.
  String get toy =>
      (categoryId == null ? null : ProductLook.named(name).toy) ??
      ProductLook.of(biggest).toy ??
      'box';
}

const double _board = 6;

/// In the measure the toys are drawn in.
final double _tallestToy = toys.values
    .map((toy) => toy.height)
    .reduce(math.max);

/// What the shop holds right now: how many pieces, and the biggest categories
/// as piles of crates on a shelf. The same by day and by night.
class ShelfScene extends StatelessWidget {
  const ShelfScene({
    super.key,
    required this.piles,
    required this.pieces,
    this.withLoose = false,
    this.facts = const [],
    this.onOpen,
  });

  /// The biggest first. As many as fit are shown.
  final List<ShelfPile> piles;

  /// Null while the goods are not here yet.
  final int? pieces;

  /// Some of it is weighed, and a kilo counts as one.
  final bool withLoose;

  /// A few lines of plain words under the count.
  final List<String> facts;
  final ValueChanged<ShelfPile>? onOpen;

  @override
  Widget build(BuildContext context) {
    final words = _Words(pieces: pieces, withLoose: withLoose, facts: facts);
    return RepaintBoundary(
      child: Material(
        color: AppTheme.peacock,
        borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth < 620
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
                      child: words,
                    ),
                    _Shelf(piles: piles, width: box.maxWidth, onOpen: onOpen),
                  ],
                )
              : _Shelf(
                  piles: piles,
                  width: box.maxWidth,
                  onOpen: onOpen,
                  words: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 18, 12, 14),
                    child: words,
                  ),
                ),
        ),
      ),
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.pieces,
    required this.withLoose,
    required this.facts,
  });

  final int? pieces;
  final bool withLoose;
  final List<String> facts;

  @override
  Widget build(BuildContext context) {
    const quiet = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.sceneQuiet,
    );
    final format = countFormat(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'On your shelves',
          style: quiet.copyWith(fontWeight: FontWeight.w600),
        ),
        if (pieces case final pieces?)
          TweenAnimationBuilder<double>(
            tween: Tween(end: pieces.toDouble()),
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: format(value.round()),
                      style: AppTheme.display(44, color: Colors.white),
                    ),
                    TextSpan(
                      text: withLoose
                          ? ' pieces and kilos'
                          : pieces == 1
                          ? ' piece'
                          : ' pieces',
                      style: quiet.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          Container(
            width: 150,
            height: 34,
            margin: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: AppTheme.sceneFloor,
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            ),
          ),
        const SizedBox(height: 2),
        for (final fact in facts) Text(fact, style: quiet),
      ],
    );
  }
}

/// The piles on their board, with name and count on the floor below.
class _Shelf extends StatefulWidget {
  const _Shelf({
    required this.piles,
    required this.width,
    required this.onOpen,
    this.words,
  });

  final List<ShelfPile> piles;
  final double width;
  final ValueChanged<ShelfPile>? onOpen;

  /// Beside the piles where there is room. The board goes on under them.
  final Widget? words;

  @override
  State<_Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<_Shelf> {
  /// The pile under the finger.
  int? _down;

  @override
  Widget build(BuildContext context) {
    final words = widget.words;
    final left = words == null ? 10.0 : math.min(340.0, widget.width * .42);
    final right = words == null ? 10.0 : 20.0;
    final room = widget.width - left - right;
    // The places are narrow. Larger letters than this would only be cut off, and
    // a tap opens the same names in a list.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);
    final fits = (room / scaler.scale(58)).floor().clamp(2, 6);
    final piles = widget.piles.take(fits).toList();
    final slot = math.min(
      room / (piles.isEmpty ? math.min(5, fits) : piles.length),
      150.0,
    );
    final roomy = slot >= 100;
    final crates = roomy ? 104.0 : 92.0;
    final toyScale = (slot / 168).clamp(.34, .52);
    final height =
        crates + _tallestToy * toyScale + (words == null ? 0.0 : 14.0);
    final most = piles.isEmpty ? 0 : piles.first.pieces;

    Widget places(CrossAxisAlignment align, Widget Function(int i) place) =>
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: align,
          children: [
            for (var i = 0; i < piles.length; i++)
              SizedBox(width: slot, child: place(i)),
          ],
        );

    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: left,
                  child: words == null
                      ? null
                      : ConstrainedBox(
                          // From the top, however few the words are.
                          constraints: BoxConstraints(minHeight: height),
                          child: words,
                        ),
                ),
                SizedBox(
                  width: room,
                  height: height,
                  child: ExcludeSemantics(
                    child: places(
                      CrossAxisAlignment.end,
                      (i) => _Pile(
                        pile: piles[i],
                        slot: slot,
                        toyScale: toyScale,
                        height: most <= 0 || piles[i].pieces <= 0
                            ? 0
                            : math.max(8, crates * piles[i].pieces / most),
                        pressed: _down == i,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(
              height: _board,
              child: ColoredBox(color: AppTheme.peacockDeep),
            ),
            ColoredBox(
              color: AppTheme.sceneFloor,
              child: Padding(
                padding: EdgeInsets.fromLTRB(left, 7, right, 12),
                child: piles.isEmpty
                    ? SizedBox(height: scaler.scale(34))
                    : ExcludeSemantics(
                        child: _labels(piles, slot, scaler, roomy, places),
                      ),
              ),
            ),
          ],
        ),
        Positioned(
          left: left,
          right: right,
          top: 0,
          bottom: 0,
          child: Material(
            type: MaterialType.transparency,
            child: places(
              CrossAxisAlignment.stretch,
              (i) => _touch(context, i, piles[i]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _labels(
    List<ShelfPile> piles,
    double slot,
    TextScaler scaler,
    bool roomy,
    Widget Function(CrossAxisAlignment, Widget Function(int i)) places,
  ) {
    TextStyle style(double size) => TextStyle(
      fontFamily: AppTheme.fontFamily,
      fontSize: size,
      height: 1.22,
      fontWeight: FontWeight.w500,
      color: AppTheme.sceneQuiet,
    );
    final size = roomy ? 13.0 : 12.0;
    // "Electronics" is broken after the c when it does not fit, so all names get
    // a little smaller for the longest word.
    var longest = 1.0;
    for (final pile in piles) {
      for (final word in pile.name.split(' ')) {
        final painter = TextPainter(
          text: TextSpan(text: word, style: style(size)),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        longest = math.max(longest, painter.width);
        painter.dispose();
      }
    }
    final fitting = size * ((slot - 6) / longest).clamp(.84, 1.0);
    final format = countFormat(context);
    return places(
      CrossAxisAlignment.start,
      (i) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1),
        child: Column(
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                format(piles[i].pieces),
                textScaler: scaler,
                style: AppTheme.display(
                  roomy ? 17 : 15,
                  weight: FontWeight.w700,
                  height: 1.25,
                  color: Colors.white,
                ),
              ),
            ),
            Text(
              piles[i].name,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              textScaler: scaler,
              style: style(fitting),
            ),
          ],
        ),
      ),
    );
  }

  /// From the toy down to the name, one place to touch.
  Widget _touch(BuildContext context, int i, ShelfPile pile) {
    final open = widget.onOpen;
    final format = countFormat(context);
    final counts = [
      pile.pieces == 1 ? '1 piece' : '${format(pile.pieces)} pieces',
      if (pile.products > 1) '${format(pile.products)} products',
    ].join(', ');
    return Semantics(
      button: open != null,
      label: '${pile.name}, $counts',
      child: Tooltip(
        // In full here. Under the pile a long name is cut short.
        message: '${pile.name}: $counts',
        excludeFromSemantics: true,
        child: InkWell(
          onTap: open == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  open(pile);
                },
          onHighlightChanged: (down) => setState(() => _down = down ? i : null),
          focusColor: const Color(0x29FFFFFF),
          hoverColor: const Color(0x14FFFFFF),
          highlightColor: const Color(0x14FFFFFF),
          splashColor: const Color(0x24FFFFFF),
        ),
      ),
    );
  }
}

/// Crates on top of each other, as high as the category's share of the goods,
/// and its toy standing on them.
class _Pile extends StatelessWidget {
  const _Pile({
    required this.pile,
    required this.slot,
    required this.toyScale,
    required this.height,
    required this.pressed,
  });

  final ShelfPile pile;
  final double slot;
  final double toyScale;
  final double height;
  final bool pressed;

  static const double _gap = 2;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final id = pile.toy;
    final toy = toys[id]!;
    final width = math.min(64.0, slot * .68);
    // Whole crates only. They are a little flatter or taller instead, so that
    // the pile is exactly as high as its share.
    final usual = width * .2 + 8;
    final rows = math.max(1, ((height + _gap) / usual).round());
    final crate = height <= 0 ? usual : (height + _gap) / rows;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedScale(
          scale: pressed && !still ? .88 : 1,
          alignment: Alignment.bottomCenter,
          duration: still ? Duration.zero : const Duration(milliseconds: 140),
          curve: Curves.easeOutBack,
          child: Opacity(
            // Finished: what is left of it is a shadow.
            opacity: pile.pieces > 0 ? 1 : .32,
            child: ToyView(
              id,
              height: toy.height * math.min(toyScale, (slot - 6) / toy.width),
            ),
          ),
        ),
        TweenAnimationBuilder<double>(
          tween: Tween(end: height),
          duration: still ? Duration.zero : const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (context, now, _) => CustomPaint(
            size: Size(width, now),
            painter: _CratesPainter(crate, _gap),
          ),
        ),
      ],
    );
  }
}

class _CratesPainter extends CustomPainter {
  const _CratesPainter(this.crate, this.gap);

  /// One crate with the gap over it.
  final double crate;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final wood = Paint()..color = AppTheme.peacockLit;
    final tape = Paint()..color = AppTheme.sceneBand;
    for (var bottom = size.height; bottom > .5; bottom -= crate) {
      final box = Rect.fromLTRB(
        0,
        math.max(0, bottom - crate + gap),
        size.width,
        bottom,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(3)),
        wood,
      );
      if (box.height > 9) {
        canvas.drawRect(Rect.fromLTWH(size.width / 2 - 4, box.top, 8, 6), tape);
      }
    }
  }

  @override
  bool shouldRepaint(_CratesPainter old) => old.crate != crate;
}
