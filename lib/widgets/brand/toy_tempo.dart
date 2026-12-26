import 'dart:ui';

import '../../config/theme.dart';
import 'toy_pen.dart';

/// The little three-wheeled carrier that brings the goods to every shop, with
/// [load] boxes on its tray, three at most. It stands on the bottom of [toyTempo].
const Size toyTempo = Size(150, 104);

/// The round field on its side, for the first letter of whose it is.
const Rect toyTempoSign = Rect.fromLTWH(88, 50, 30, 30);

void paintTempo(ToyPen p, {required int load}) {
  const body = AppTheme.rani, shadow = Color(0xFFA9254A);
  const tray = AppTheme.sky, rail = Color(0xFF4AA7C4);
  const tyre = Color(0xFF04222B);
  // What is still on it, behind the side of the tray.
  const boxes = [(72.0, 30.0), (100.0, 26.0), (84.0, 8.0)];
  for (final (x, y) in boxes.take(load)) {
    p.rect(x, y, 26, 22, const Color(0xFFD9A15B), 2);
    p.rect(x + 10, y, 6, 22, const Color(0xFFC4833A));
  }
  // Chassis, then the tray with its rail.
  p.rect(20, 80, 124, 8, tyre, 3);
  p.rect(62, 44, 84, 38, tray, 5);
  p.rect(62, 44, 84, 8, rail, 4);
  p.rect(62, 74, 84, 8, rail, 4);
  p.dot(103, 65, 15, AppTheme.cream);
  // The cabin leans forward, with a big window.
  p.path('M4 82V56C4 34 16 20 36 20h18a8 8 0 0 1 8 8v54z', body);
  p.path('M4 66h58v16H4z', shadow);
  p.path('M14 52c2-14 10-22 22-22h6v22z', AppTheme.cream);
  p.rect(47, 30, 9, 22, AppTheme.cream, 2);
  p.rect(14, 14, 50, 8, shadow, 4);
  p.dot(11, 73, 4.5, AppTheme.cream);
  // Three wheels; one of the two at the back is behind the other.
  p.dot(26, 91, 13, tyre);
  p.dot(26, 91, 5, AppTheme.creamShade);
  p.dot(118, 91, 13, tyre);
  p.dot(118, 91, 5, AppTheme.creamShade);
}
