import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/product_model.dart';
import '../../../models/transfer_order_model.dart';
import '../../../providers/product_provider.dart';
import '../../../services/parcel_service.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../../../widgets/brand/toy_house.dart';

/// Two places of the shop with the road between them, and the elephant with the
/// parcel in its crate.
///
/// Where it stands is where the goods are: at the first house while somebody
/// packs, on the road, at the door of the other one when they are there. It
/// rolls only when that has changed.
class ParcelRoad extends StatelessWidget {
  const ParcelRoad({
    super.key,
    required this.from,
    required this.to,
    required this.at,
    this.goods = const [],
    this.height = 132,
    this.startsAt,
    this.happy = false,
    this.onFrom,
    this.onTo,
    this.onTurn,
  });

  /// 0 at the first house, 1 at the second.
  final double at;
  final String from;
  final String to;

  /// Ids from `toys`.
  final List<String> goods;

  /// Of the picture, without the names under it.
  final double height;

  /// Where it comes rolling from when the picture opens. Without it stands there.
  final double? startsAt;
  final bool happy;

  /// For whoever packs: another place, by its name.
  final VoidCallback? onFrom;
  final VoidCallback? onTo;

  /// The other way round.
  final VoidCallback? onTurn;

  static const Duration roll = Duration(milliseconds: 900);

  /// A place as a small house, for a list to choose from.
  static Widget houseOf(String place) => ToyHouse(place, width: 34);

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.peacock,
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        // On a wide window it is still a road one can see along.
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: height, child: _picture(context)),
            ColoredBox(color: AppTheme.sceneFloor, child: _names(context)),
          ],
        ),
      ),
    ),
  );

  Widget _picture(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final house = math.min(height * .72, box.maxWidth * .3);
      final elephant = math.min(height * .58, box.maxWidth * .26);
      const side = 14.0;
      // It stands a little in front of either door.
      final start = side + house * .52;
      final end = math.max(start, box.maxWidth - side - house * .52 - elephant);
      return Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height * .2,
            child: const ColoredBox(color: AppTheme.sceneFloor),
          ),
          Positioned(
            left: side,
            bottom: height * .12,
            child: ToyHouse(from, width: house),
          ),
          Positioned(
            right: side,
            bottom: height * .12,
            child: _Door(to, width: house, open: at >= 1),
          ),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: startsAt ?? at, end: at.clamp(0, 1)),
            duration: reduceMotion(context) ? Duration.zero : roll,
            curve: Curves.easeInOutCubic,
            builder: (context, now, _) => Positioned(
              left: start + (end - start) * now,
              bottom: height * .04,
              child: ToyElephant(
                width: elephant,
                load: ElephantLoad.crate,
                goods: goods,
                rolled: (end - start) * now / elephant,
                happy: happy,
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _names(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
    child: Row(
      children: [
        Expanded(child: _Address('From', from, onTap: onFrom, end: false)),
        if (onTurn case final onTurn?)
          IconButton(
            tooltip: 'The other way round',
            onPressed: onTurn,
            color: AppTheme.cream,
            icon: const Icon(Icons.swap_horiz_rounded, size: 26),
          ),
        Expanded(child: _Address('To', to, onTap: onTo, end: true)),
      ],
    ),
  );
}

/// The house at the other end. Its shutter goes up when the parcel is there.
class _Door extends StatelessWidget {
  const _Door(this.name, {required this.width, required this.open});

  final String name;
  final double width;
  final bool open;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: open ? 1 : 0),
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 600),
    curve: Curves.easeInOutCubic,
    builder: (context, up, _) => ToyHouse(name, width: width, open: up),
  );
}

/// "From Godown", under its house. A button where it can be changed.
class _Address extends StatelessWidget {
  const _Address(this.label, this.place, {required this.end, this.onTap});

  final String label;
  final String place;

  /// It stands at the end of the row.
  final bool end;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final named = place.trim().isNotEmpty;
    final arrow = onTap == null
        ? null
        : const Icon(
            Icons.expand_more_rounded,
            size: 20,
            color: AppTheme.sceneQuiet,
          );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: end
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppTheme.sceneQuiet),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                named ? place : 'Choose a place',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: end ? TextAlign.end : TextAlign.start,
                style: AppTheme.display(
                  16,
                  weight: FontWeight.w700,
                  height: 1.15,
                  color: named ? AppTheme.cream : AppTheme.marigold,
                ),
              ),
            ),
            ?arrow,
          ],
        ),
      ],
    );
    return Semantics(
      button: onTap != null,
      label: '$label: ${named ? place : 'choose a place'}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppTheme.radiusSM),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Align(
                alignment: end ? Alignment.centerRight : Alignment.centerLeft,
                heightFactor: 1,
                child: words,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What lies in the crate, one toy for each piece, the last thing in front. More
/// than six look like six: the crate holds no more.
List<String> toysIn(
  Iterable<(int many, String name, ProductModel? product)> goods,
) => [
  for (final (many, name, product) in goods)
    for (var i = 0; i < math.min(many, 6); i++)
      (product == null ? ProductLook.named(name) : ProductLook.of(product))
              .toy ??
          'box',
];

/// The toys of a parcel that is on the way, or there.
List<String> toysOf(
  TransferOrderModel parcel,
  ProductModel? Function(String id) productById,
) => toysIn([
  for (final line in parcel.lines)
    (line.quantity, line.productName, productById(line.productId)),
]);

/// Tells the lists on this phone what [result] did to the stock. When it had gone
/// through before and only the answer was lost, they are asked again.
void showStockOf(ParcelResult result, ProductProvider products) {
  products.applyStock(result.stock);
  if (!result.alreadySaved) return;
  unawaited(
    products.refreshProductsByIds({
      for (final line in result.parcel.lines) line.productId,
    }),
  );
}

/// Where on the road [parcel] is drawn. Nobody knows it: between the day it left
/// and the day it is due it moves on a little, and it never reaches the door by
/// itself.
double placeOnRoad(TransferOrderModel parcel, {DateTime? now}) {
  if (parcel.status == TransferOrderStatus.received) return 1;
  if (parcel.status != TransferOrderStatus.dispatched) return 0;
  final (left, due) = (parcel.dispatchedAt, parcel.expectedAt);
  if (left == null || due == null || !due.isAfter(left)) return .5;
  final gone = (now ?? DateTime.now()).difference(left).inMinutes;
  final all = due.add(const Duration(hours: 20)).difference(left).inMinutes;
  return (gone / all).clamp(.18, .82);
}
