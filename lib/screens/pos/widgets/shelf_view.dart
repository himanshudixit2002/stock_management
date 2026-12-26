import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../utils/product_look.dart';
import '../../../utils/racks.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/brand/toys.dart';
import '../pos_controller.dart';
import 'pos_ui.dart';
import 'toy_flight.dart';

/// What a product looks like to this counter right now.
class PosStanding {
  PosStanding(PosController pos, ProductModel product)
    : onBill = pos.cart.quantityOf(product.id),
      price = pos.priceFor(product, pos.cart.customerId, 1) {
    final here = pos.freeAt(product, pos.location);
    final places = here > 0 ? const <String>[] : pos.placesWith(product);
    none = here <= 0 && places.isEmpty;
    kept = none ? pos.keptForOthers(product) : 0;
    canSell = !none || kept > 0 || pos.settings().allowSaleBeyondStock;
    if (here > 0) {
      stock = '${product.formatQuantity(here)} left';
      low = here <= product.lowStockThreshold;
    } else if (places.isNotEmpty) {
      stock = places.length == 1 ? 'In ${places.first}' : 'In other places';
      low = false;
    } else {
      stock = kept > 0
          ? '${product.formatQuantity(kept)} kept'
          : onBill > 0
          ? 'None left'
          : product.onTheRoad > 0
          ? 'On the way'
          : 'Out of stock';
      low = true;
    }
    coming = none && kept == 0 && onBill == 0 && product.onTheRoad > 0;
  }

  final int onBill;
  final double price;
  late final String stock;
  late final bool low;
  late final bool none;

  /// None to sell, but so many lie here with somebody's name on them. A tap says
  /// whose.
  late final int kept;

  /// None to sell now, but a parcel with it is not opened yet.
  late final bool coming;
  late final bool canSell;

  String priceLabel(String symbol) =>
      price > 0 ? shortMoney(symbol, price) : 'No price';

  Color color(BuildContext context) => coming
      ? AppTheme.info(context)
      : kept > 0
      ? AppTheme.warning(context)
      : none
      ? AppTheme.danger(context)
      : (low ? AppTheme.warning(context) : AppTheme.textTer(context));

  /// The same on a price tag. That is white by day and by night, and so its
  /// letters are those of the day.
  Color get colorOnTag => coming
      ? AppTheme.infoColor
      : kept > 0
      ? AppTheme.warningColor
      : none
      ? AppTheme.dangerColor
      : (low ? AppTheme.warningColor : AppTheme.textTertiary);

  String describe(ProductModel product, String symbol) => [
    product.name,
    priceLabel(symbol),
    stock,
    if (onBill > 0) '${product.formatQuantity(onBill)} on the bill',
  ].join(', ');
}

/// How big the goods stand. From a window of 1,920 on they are half as big again:
/// people look at that screen from further away, and 14 tiny ones in a row left
/// five shelves empty.
class _Size {
  const _Size._({
    required this.across,
    required this.room,
    required this.toy,
    required this.block,
    required this.name,
    required this.price,
    required this.stock,
  });

  static const _usual = _Size._(
    across: 124,
    room: 78,
    toy: .56,
    block: 56,
    name: 13,
    price: 15,
    stock: 12,
  );
  static const _big = _Size._(
    across: 188,
    room: 122,
    toy: .9,
    block: 80,
    name: 16,
    price: 20,
    stock: 14,
  );

  static _Size of(BuildContext context) =>
      PosLayout.isBig(context) ? _big : _usual;

  /// The least width of one place.
  final double across;

  /// Room for the toy, above its board.
  final double room;

  /// How big a toy is drawn, and a block with a letter.
  final double toy;
  final double block;

  /// The letters on the tag.
  final double name;
  final double price;
  final double stock;
}

/// The products of a wide counter as goods on a shelf, each with its price tag.
///
/// It is the shelf of the website's first page, so the shop somebody played with
/// there is the one they now sell from. The same by day and by night.
class PosShelf extends StatelessWidget {
  const PosShelf({
    super.key,
    required this.products,
    required this.pos,
    required this.symbol,
    required this.onAdd,
    required this.onCustomItem,
    this.marksFirst = false,
  });

  final List<ProductModel> products;
  final PosController pos;
  final String symbol;
  final PosAddFrom onAdd;
  final VoidCallback onCustomItem;

  /// Enter adds the first one, so it is marked while searching.
  final bool marksFirst;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final size = _Size.of(context);
    final tag =
        scaler.scale(size.name) * 2.5 + scaler.scale(size.price) * 1.25 + 14;
    final extent = size.room + _boardHeight + tag + 16;
    return Material(
      color: AppTheme.peacock,
      borderRadius: BorderRadius.circular(AppTheme.radiusLG),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          final across = math.max(
            2,
            box.maxWidth ~/
                scaler.scale(size.across).clamp(size.across, size.across * 1.8),
          );
          // One more place at the end, for something that is not in the list.
          final needed = ((products.length + 1) / across).ceil();
          // The rest of the wall has shelves too, waiting to be filled.
          final fits = box.maxHeight.isFinite ? box.maxHeight ~/ extent : 0;
          return GridView.builder(
            padding: EdgeInsets.zero,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: across,
              mainAxisExtent: extent,
            ),
            itemCount: math.max(needed, fits) * across,
            itemBuilder: (context, i) {
              if (i < products.length) {
                return _Good(
                  key: ValueKey(products[i].id),
                  product: products[i],
                  pos: pos,
                  symbol: symbol,
                  first: marksFirst && i == 0,
                  onTap: (from) => onAdd(products[i], from),
                );
              }
              return i == products.length
                  ? _OtherPlace(onTap: onCustomItem)
                  : const _Place();
            },
          );
        },
      ),
    );
  }
}

const double _boardHeight = 6;

/// One place on the shelf. Each brings its own piece of the board, and side by
/// side they make one from wall to wall.
class _Place extends StatelessWidget {
  const _Place({this.good, this.tag});

  final Widget? good;
  final Widget? tag;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: _Size.of(context).room, child: good),
      const SizedBox(
        height: _boardHeight,
        child: ColoredBox(color: AppTheme.peacockLit),
      ),
      if (tag == null)
        // Nothing stands here, so only the edge of the board is seen.
        const SizedBox(
          height: 9,
          child: ColoredBox(color: AppTheme.peacockDeep),
        )
      else
        Expanded(
          child: ColoredBox(
            color: AppTheme.peacockDeep,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 5, 5, 11),
              child: tag,
            ),
          ),
        ),
    ],
  );
}

class _Good extends StatefulWidget {
  const _Good({
    super.key,
    required this.product,
    required this.pos,
    required this.symbol,
    required this.onTap,
    required this.first,
  });

  final ProductModel product;
  final PosController pos;
  final String symbol;
  final ValueChanged<Rect?> onTap;
  final bool first;

  @override
  State<_Good> createState() => _GoodState();
}

class _GoodState extends State<_Good> {
  final _picture = GlobalKey();
  bool _down = false;

  void _tap() {
    final box = _picture.currentContext?.findRenderObject() as RenderBox?;
    widget.onTap(
      box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final standing = PosStanding(widget.pos, product);
    final look = ProductLook.of(product);
    final rack = product.rackAt(widget.pos.location);
    return Semantics(
      button: true,
      label: [
        standing.describe(product, widget.symbol),
        if (rack.isNotEmpty) rackSaid(rack),
      ].join(', '),
      excludeSemantics: true,
      onTap: _tap,
      child: Tooltip(
        // Only where the name is cut short.
        message: product.name.length > 30 ? product.name : '',
        waitDuration: const Duration(milliseconds: 700),
        excludeFromSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: _tap,
            onHighlightChanged: (down) => setState(() => _down = down),
            child: _Place(
              good: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  AnimatedScale(
                    scale: _down ? .86 : 1,
                    alignment: Alignment.bottomCenter,
                    duration: reduceMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 120),
                    curve: Curves.easeOutBack,
                    child: Opacity(
                      // Finished: what is left of it is a shadow.
                      opacity: standing.canSell ? 1 : .32,
                      child: KeyedSubtree(
                        key: _picture,
                        child: look.toy == null
                            ? LetterBlock(
                                look.letter,
                                size: _Size.of(context).block,
                                paint: look.paint,
                              )
                            : _StandingToy(look.toy!),
                      ),
                    ),
                  ),
                  if (standing.onBill > 0)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: _OnBill(standing.onBill),
                    ),
                  // Where to reach for it.
                  if (isRackCode(rack))
                    Positioned(
                      top: 7,
                      left: 9,
                      child: Text(
                        rack,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: _Size.of(context).stock,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.sceneQuiet,
                        ),
                      ),
                    ),
                ],
              ),
              tag: _PriceTag(
                product: product,
                standing: standing,
                symbol: widget.symbol,
                marked: widget.first,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All toys at one scale, so that a sack is bigger than a bar of soap, but none
/// bigger than its place.
class _StandingToy extends StatelessWidget {
  const _StandingToy(this.id);

  final String id;

  @override
  Widget build(BuildContext context) {
    final toy = toys[id]!;
    final size = _Size.of(context);
    final scale = [
      size.toy,
      (size.room - 12) / toy.height,
      (size.across - 32) / toy.width,
    ].reduce(math.min);
    return ToyView(id, height: toy.height * scale);
  }
}

/// White in both themes, as paper is.
class _PriceTag extends StatelessWidget {
  const _PriceTag({
    required this.product,
    required this.standing,
    required this.symbol,
    required this.marked,
  });

  final ProductModel product;
  final PosStanding standing;
  final String symbol;
  final bool marked;

  @override
  Widget build(BuildContext context) {
    final ink = standing.canSell ? AppTheme.toyInk : AppTheme.textTertiary;
    final size = _Size.of(context);
    // "5 box 10 pcs left" was written in letters of 7 to make it fit.
    final stock = standing.stock.length > 13 && standing.stock.endsWith(' left')
        ? standing.stock.substring(0, standing.stock.length - 5)
        : standing.stock;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
        // The next thing Enter does.
        border: marked ? Border.all(color: AppTheme.marigold, width: 3) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Text(
              product.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: size.name,
                height: 1.18,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
          Row(
            children: [
              // As much as it needs, up to a little over half.
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: size.across * .5),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    standing.priceLabel(symbol),
                    style: AppTheme.display(
                      size.price,
                      height: 1.25,
                      color: ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    stock,
                    style: TextStyle(
                      fontSize: size.stock,
                      fontWeight: standing.low
                          ? FontWeight.w600
                          : FontWeight.w400,
                      color: standing.colorOnTag,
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
}

/// How many of it are on the bill.
class _OnBill extends StatelessWidget {
  const _OnBill(this.count);

  final int count;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 26, minHeight: 24),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppTheme.cream,
      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
    ),
    child: Text('$count', style: AppTheme.display(14, color: AppTheme.toyInk)),
  );
}

/// An empty place at the end, for something that is not in the list.
class _OtherPlace extends StatelessWidget {
  const _OtherPlace({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Other item, by name and price',
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const Key('pos-other-item'),
        onTap: onTap,
        child: _Place(
          good: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 54,
              height: 54,
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                border: Border.all(color: const Color(0x8CFFF6E5), width: 2),
              ),
              child: const Icon(
                Icons.add_rounded,
                size: 24,
                color: AppTheme.cream,
              ),
            ),
          ),
          tag: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Other item',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: _Size.of(context).name,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.cream,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
