import 'package:flutter/material.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../services/first_day.dart';
import '../../utils/shop_bills.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../../widgets/no_products_yet.dart';
import '../products/widgets/add_products_ways.dart';

/// The top of Home while nothing stands on the shelf: what to do first, and the
/// ways to do it.
///
/// Home of a new shop was "₹0" and four more zeros, and nothing on it said what to
/// begin with.
class FirstProductCard extends StatelessWidget {
  const FirstProductCard({super.key});

  static bool isNext(BuildContext context) =>
      FeatureVisibility.watch(context).has(AppPermissions.addProducts) &&
      NoProductsYet.isSo(context);

  @override
  Widget build(BuildContext context) {
    // A shop that has sold before knows how it goes. Its shelf is only empty.
    final sold = watchShopBills(context).any((b) => b.isSales && !b.isDraft);
    final closesDays = FeatureVisibility.watch(context).isOpen('closeDay');
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            sold
                ? 'Your shelf is empty'
                : 'Put your first product on the shelf',
            style: AppTheme.display(24, color: Colors.white, height: 1.15),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          sold
              ? 'Choose how to bring products in.'
              : 'Then you can make a bill. Choose the way that is easiest for '
                    'you.',
          style: const TextStyle(
            fontSize: 14,
            height: 1.45,
            color: AppTheme.sceneQuiet,
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: AppTheme.peacock,
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, box) {
              final scene = FirstDayScene(
                FirstDay(const {}, closesDays: closesDays),
              );
              if (box.maxWidth < 620) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                      child: words,
                    ),
                    SizedBox(height: 124, child: scene),
                  ],
                );
              }
              return SizedBox(
                height: 176,
                child: Stack(
                  children: [
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: FirstDayScene.floor,
                      child: ColoredBox(color: AppTheme.sceneFloor),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 22, 12, 0),
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: words,
                            ),
                          ),
                        ),
                        SizedBox(width: 380, child: scene),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        RowPanel(children: [AddProductsWays.of(context)]),
      ],
    );
  }
}

/// The elephant with three crates before it: a product, a bill, an evening. One is
/// painted when it is really done, and not before.
class FirstDayScene extends StatelessWidget {
  const FirstDayScene(this.day, {super.key});

  final FirstDay day;

  static const double floor = 34;

  static const _names = {
    FirstThing.product: (
      'Product',
      Icons.inventory_2_rounded,
      AppTheme.successColor,
    ),
    FirstThing.bill: ('Bill', Icons.receipt_long_rounded, AppTheme.dangerColor),
    FirstThing.evening: (
      'Evening',
      Icons.nights_stay_rounded,
      AppTheme.indigoColor,
    ),
  };

  @override
  Widget build(BuildContext context) => Semantics(
    label: [
      for (final thing in day.things)
        'First ${_names[thing]!.$1.toLowerCase()}: '
            '${day.has(thing) ? 'done' : 'to do'}',
    ].join(', '),
    excludeSemantics: true,
    child: LayoutBuilder(
      builder: (context, box) {
        final elephant = (box.maxWidth * .4).clamp(0.0, 148.0);
        return Stack(
          children: [
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: floor,
              child: ColoredBox(color: AppTheme.sceneFloor),
            ),
            Positioned(
              left: 18,
              right: elephant + 22,
              bottom: 0,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final MapEntry(key: thing, value: (name, icon, paint))
                      in _names.entries)
                    if (day.things.contains(thing))
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (day.has(thing))
                              ToyBlock(icon: icon, color: paint)
                            else
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(
                                    color: AppTheme.sceneQuiet,
                                    width: 1.5,
                                  ),
                                ),
                                child: Icon(
                                  icon,
                                  size: 20,
                                  color: AppTheme.sceneQuiet,
                                ),
                              ),
                            SizedBox(
                              height: floor,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  name,
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: day.has(thing)
                                        ? Colors.white
                                        : AppTheme.sceneQuiet,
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
            Positioned(
              right: 14,
              bottom: floor * .4,
              child: ToyElephant(
                width: elephant,
                load: ElephantLoad.crate,
                goods: [
                  if (day.has(FirstThing.product)) 'atta',
                  if (day.has(FirstThing.bill)) 'chai',
                  if (day.has(FirstThing.evening)) 'soap',
                ],
                happy: day.next == null,
              ),
            ),
          ],
        );
      },
    ),
  );
}
