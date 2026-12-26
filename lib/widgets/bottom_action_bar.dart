import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/responsive.dart';

/// The button of a page at its bottom edge, always in view: a Scaffold's
/// [Scaffold.bottomNavigationBar], or the end of a [FormColumn].
///
/// It ends where the cards over it end. That room at the sides is in here, and in
/// [maxWidth], so that no page works it out for itself: on a tablet the buttons
/// were 24 wider on each side than what stood above them.
///
/// The slot of a Scaffold offers its child the full height of the screen. A plain
/// [Center] there takes all of it: the buttons float halfway down and the body is
/// left with no height at all, which is how Bulk Stock In, Bulk Edit and the role
/// editor came to show nothing but their buttons. This centres across and stays
/// exactly as tall as [child].
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({super.key, this.maxWidth, required this.child});

  /// How wide the page is, with the room at its sides. Without it, as wide as any
  /// page of one column.
  final double? maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    // Clear of the edge where the device has no bar of its own, and clear of that
    // bar where it has one.
    final own = MediaQuery.paddingOf(context).bottom;
    return SafeArea(
      top: false,
      minimum: EdgeInsets.only(bottom: math.max(12, own + 4)),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth ?? Responsive.formMaxWidth(context),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 0),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Something that stands at the bottom edge inside a page, and not in the slot of
/// its Scaffold. A message would lie on top of it and take the next tap, so while it
/// is there the messages stand over it.
class StandsAtFoot extends StatefulWidget {
  const StandsAtFoot({super.key, required this.child});

  final Widget child;

  static final _all = <_StandsAtFootState>[];

  /// How much of the page that is open it takes, without the bar of the phone.
  static double get height {
    for (final foot in _all.reversed) {
      if (!foot.mounted || !(ModalRoute.isCurrentOf(foot.context) ?? true)) {
        continue;
      }
      final box = foot.context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      return math.max(
        0,
        box.size.height - MediaQuery.paddingOf(foot.context).bottom,
      );
    }
    return 0;
  }

  @override
  State<StandsAtFoot> createState() => _StandsAtFootState();
}

class _StandsAtFootState extends State<StandsAtFoot> {
  @override
  void initState() {
    super.initState();
    StandsAtFoot._all.add(this);
  }

  @override
  void dispose() {
    StandsAtFoot._all.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
