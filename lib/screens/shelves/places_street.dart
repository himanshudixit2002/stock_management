import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../utils/place_names.dart';
import '../../widgets/brand/toy_elephant.dart';
import '../../widgets/brand/toy_house.dart';

final _grouped = NumberFormat.decimalPattern('en_IN');

/// "1 piece", "1,414 pieces".
String piecesSaid(int count) =>
    count == 1 ? '1 piece' : '${_grouped.format(count)} pieces';

/// The shop's places as painted houses along a road.
///
/// The elephant stands at the one bills take goods from. When that changes it
/// walks over, so nobody has to read which one it is now.
/// Nor does a house ever jump: they stand in the order of [places], and stay
/// there as long as the page is open, whatever gets another name, is closed, or
/// becomes the one the elephant walks to.
class PlacesStreet extends StatefulWidget {
  const PlacesStreet({
    super.key,
    required this.places,
    required this.main,
    required this.onTap,
    this.chosen,
    this.below,
    this.closed = const [],
  });

  final List<String> places;

  /// Places that were closed. They stand at the end, with their shutter down.
  final List<String> closed;

  /// Empty while nobody has said it: then the elephant is not there yet.
  final String main;

  /// Null where nothing can be changed.
  final ValueChanged<String>? onTap;

  /// The one that is open below the street.
  final String? chosen;

  /// A few words under the name: "62 goods".
  final String Function(String place)? below;

  static const double _house = 92;
  static const double _elephant = 56;

  @override
  State<PlacesStreet> createState() => _PlacesStreetState();
}

class _PlacesStreetState extends State<PlacesStreet> {
  /// The houses from left to right.
  List<String> _street = const [];

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(PlacesStreet old) {
    super.didUpdateWidget(old);
    _build();
  }

  void _build() {
    final there = [...widget.places, ...widget.closed];
    // The house of a place that is called something else now.
    String? now(String place) {
      if (there.contains(place)) return place;
      final name = PlaceNames.now.of(place);
      return there.contains(name) && !_street.contains(name) ? name : null;
    }

    final stay = {for (final place in _street) ?now(place)};
    _street = [...stay, ...there.where((place) => !stay.contains(place))];
  }

  @override
  Widget build(BuildContext context) {
    final PlacesStreet(:main, :closed, :chosen, :below, :onTap) = widget;
    const house = PlacesStreet._house, elephant = PlacesStreet._elephant;
    final street = _street;
    final at = street.indexOf(main);
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final least = math.max(house + 26, scaler.scale(98));
        final stop = math.max(
          least,
          math.min(box.maxWidth / street.length, 168.0),
        );
        final width = stop * street.length;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(width, box.maxWidth.isFinite ? box.maxWidth : 0),
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                // The road runs on behind the last house.
                Positioned(
                  left: 0,
                  right: 0,
                  top: house + 8,
                  height: 12,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppTheme.isDark(context)
                          ? AppTheme.peacockLit
                          : AppTheme.creamShade,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: Stack(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final place in street)
                            SizedBox(
                              width: stop,
                              child: _Stop(
                                place,
                                main: place == main,
                                chosen: place == chosen,
                                isClosed: closed.contains(place),
                                below: closed.contains(place)
                                    ? 'Closed'
                                    : below?.call(place) ?? '',
                                onTap: onTap,
                              ),
                            ),
                        ],
                      ),
                      if (at >= 0)
                        TweenAnimationBuilder<double>(
                          tween: Tween(end: at.toDouble()),
                          duration: reduceMotion(context)
                              ? Duration.zero
                              : Duration(
                                  milliseconds: 420 + 60 * street.length,
                                ),
                          curve: Curves.easeInOutCubic,
                          builder: (context, there, _) => Positioned(
                            left:
                                stop * (there + .5) +
                                house / 2 -
                                elephant * .62,
                            top: house + 14 - ToyElephant.heightFor(elephant),
                            child: IgnorePointer(
                              child: ToyElephant(
                                width: elephant,
                                rolled: there * stop / elephant,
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
      },
    );
  }
}

class _Stop extends StatelessWidget {
  const _Stop(
    this.place, {
    required this.main,
    required this.chosen,
    required this.isClosed,
    required this.below,
    required this.onTap,
  });

  final String place;
  final bool isClosed;
  final bool main;
  final bool chosen;
  final String below;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    selected: chosen || main,
    label: [
      place,
      if (below.isNotEmpty) below,
      if (main) 'Bills take goods from here',
    ].join('. '),
    onTap: onTap == null ? null : () => onTap!(place),
    excludeSemantics: true,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: Key('place-$place'),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        onTap: onTap == null ? null : () => onTap!(place),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Column(
            children: [
              const SizedBox(height: 8),
              ToyHouse(
                place,
                width: PlacesStreet._house,
                open: isClosed ? 0 : 1,
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: chosen
                    ? BoxDecoration(
                        color: AppTheme.primary(context),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusPill,
                        ),
                      )
                    : null,
                child: Text(
                  place,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                    color: chosen
                        ? Theme.of(context).colorScheme.onPrimary
                        : AppTheme.textPri(context),
                  ),
                ),
              ),
              if (below.isNotEmpty)
                Text(
                  below,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
