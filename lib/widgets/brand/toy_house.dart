import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../utils/main_place.dart';
import 'toy_pen.dart';

/// A place of the shop as a painted house: a stall for where things are sold, a
/// shed for a godown, a small house for goods kept at home.
class ToyHouse extends StatelessWidget {
  const ToyHouse(this.name, {super.key, this.width = 96, this.open = 1});

  final String name;
  final double width;

  /// How far its shutter or door is up. Only looks: a closed one is just a
  /// place nothing leaves from right now.
  final double open;

  static double heightFor(double width) => width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(width, heightFor(width)),
      painter: _HousePainter(placeKindOf(name), open),
    ),
  );
}

class _HousePainter extends CustomPainter {
  const _HousePainter(this.kind, this.open);

  final PlaceKind kind;
  final double open;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    final pen = ToyPen(canvas);
    switch (kind) {
      case PlaceKind.counter:
        paintStall(pen, open);
      case PlaceKind.storeRoom:
        _shed(pen);
      case PlaceKind.home:
        _home(pen);
    }
  }

  void _shed(ToyPen pen) {
    pen
      ..path('M0 40L60 6l60 34v8H0z', AppTheme.rani)
      ..path('M8 46h104v74H8z', AppTheme.creamShade)
      ..rect(20, 58, 80, 62, AppTheme.peacockDeep, 3)
      // Crates in the dark, on two boards.
      ..rect(26, 64, 22, 18, AppTheme.marigold, 3)
      ..rect(52, 68, 18, 14, AppTheme.cream, 3)
      ..rect(74, 62, 20, 20, AppTheme.leaf, 3)
      ..rect(20, 82, 80, 5, AppTheme.marigoldDeep)
      ..rect(26, 94, 30, 26, AppTheme.cream, 3)
      ..rect(60, 100, 34, 20, AppTheme.marigold, 3)
      ..rect(50, 24, 20, 12, AppTheme.cream, 3);
    if (open < 1) {
      final h = 62 * (1 - open);
      pen.rect(20, 58, 80, h, const Color(0xFFCFBB90));
      for (var y = 64.0; y < 58 + h - 3; y += 9) {
        pen.rect(20, y, 80, 2, const Color(0xFFB39D6C));
      }
    }
  }

  // Its door is always shut. Whether somebody is there shows in the windows.
  void _home(ToyPen pen) => pen
    ..rect(86, 16, 12, 26, AppTheme.marigoldDeep, 2)
    ..path('M4 60L60 12l56 48-6 7L60 24 10 67z', AppTheme.rani)
    ..path('M16 60L60 23l44 37v60H16z', AppTheme.cream)
    ..rect(46, 76, 28, 44, AppTheme.peacockDeep, 3)
    ..dot(68, 99, 2.4, AppTheme.marigold)
    ..rect(24, 74, 15, 15, _window, 2)
    ..rect(81, 74, 15, 15, _window, 2);

  Color get _window =>
      Color.lerp(AppTheme.peacockDeep, AppTheme.marigold, open)!;

  @override
  bool shouldRepaint(_HousePainter old) => old.kind != kind || old.open != open;
}

/// The stall of a shop, 120 wide and high. [up]: how far its shutter is up.
void paintStall(ToyPen pen, double up) {
  pen
    // Posts, and the dark inside.
    ..rect(8, 44, 104, 76, AppTheme.peacockDeep)
    // Something to sell.
    ..rect(22, 74, 16, 24, AppTheme.rani, 3)
    ..rect(43, 80, 22, 18, AppTheme.cream, 3)
    ..rect(70, 70, 13, 28, AppTheme.leaf, 3)
    ..rect(88, 82, 14, 16, AppTheme.marigold, 3);
  if (up < 1) {
    final h = 54 * (1 - up);
    pen.rect(14, 44, 92, h, AppTheme.creamShade);
    for (var y = 50.0; y < 44 + h - 3; y += 9) {
      pen.rect(14, y, 92, 2, const Color(0xFFCFBB90));
    }
  }
  pen
    ..rect(4, 98, 112, 12, AppTheme.marigoldDeep, 3)
    ..rect(10, 108, 100, 12, const Color(0xFFB85F05))
    ..rect(0, 0, 120, 28, AppTheme.marigold, 6);
  // The awning, a stripe and a scallop at a time.
  for (var i = 0; i < 6; i++) {
    final color = i.isEven ? AppTheme.rani : AppTheme.cream;
    pen
      ..rect(i * 20, 28, 20, 14, color)
      ..path('M${i * 20} 42h20a10 9 0 0 1-20 0z', color);
  }
}
