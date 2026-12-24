import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../widgets/brand/toy_road.dart';

/// The top of every setup step: the road to the shop, and the way out.
class SetupRoad extends StatelessWidget {
  const SetupRoad({
    super.key,
    required this.progress,
    required this.name,
    this.goods = const [],
    this.arrived = false,
    this.trailing,
    this.leading,
  });

  final double progress;
  final String name;
  final List<String> goods;
  final bool arrived;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.peacock,
    child: SafeArea(
      bottom: false,
      child: Stack(
        children: [
          Semantics(
            label: 'Setup, ${(progress * 100).round()} percent done',
            child: ToyRoad(
              height: MediaQuery.sizeOf(context).height < 700 ? 148 : 176,
              progress: progress,
              name: name,
              goods: goods,
              arrived: arrived,
            ),
          ),
          // On a phone the stall fills the right-hand side, so both stand left.
          Positioned(
            left: 6,
            right: MediaQuery.sizeOf(context).width < 700 ? null : 8,
            top: 4,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                leading ?? const SizedBox.shrink(),
                trailing ?? const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
