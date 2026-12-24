import 'dart:ui';

/// Draws flat shapes from the same path text the logo and the website use, so
/// the toys look alike everywhere and are changed in one language.
class ToyPen {
  ToyPen(this.canvas);

  final Canvas canvas;
  final Paint _paint = Paint()..isAntiAlias = true;

  Paint _fill(Color color) => _paint
    ..style = PaintingStyle.fill
    ..color = color;

  void path(String d, Color color) => canvas.drawPath(toyPath(d), _fill(color));

  void line(String d, Color color, double width) => canvas.drawPath(
    toyPath(d),
    _paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color,
  );

  void rect(
    double x,
    double y,
    double w,
    double h,
    Color color, [
    double r = 0,
  ]) => canvas.drawRRect(
    RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
    _fill(color),
  );

  void dot(double x, double y, double r, Color color) =>
      canvas.drawCircle(Offset(x, y), r, _fill(color));

  void oval(
    double x,
    double y,
    double rx,
    double ry,
    Color color, [
    double turn = 0,
  ]) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn)
      ..drawOval(
        Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2),
        _fill(color),
      )
      ..restore();
  }
}

/// One wooden toy: its size, and how to draw it standing on its bottom edge.
class Toy {
  const Toy(this.width, this.height, this.draw);

  final double width;
  final double height;
  final void Function(ToyPen pen) draw;
}

final Map<String, Path> _paths = {};

/// Reads SVG path text: M L H V C S A Z, in capitals (from the corner) or small
/// letters (from where the pen is). Enough for the drawings here, no more.
Path toyPath(String d) => _paths[d] ??= _read(d);

Path _read(String d) {
  final path = Path();
  final parts = RegExp(r'[a-zA-Z]|-?\d*\.?\d+').allMatches(d).map((m) => m[0]!);
  final words = parts.toList();
  var i = 0;
  var (x, y, startX, startY) = (0.0, 0.0, 0.0, 0.0);
  var (bendX, bendY) = (0.0, 0.0);
  var command = '';
  double next() => double.parse(words[i++]);

  while (i < words.length) {
    if (RegExp('[a-zA-Z]').hasMatch(words[i])) command = words[i++];
    final fromHere = command == command.toLowerCase();
    final (dx, dy) = fromHere ? (x, y) : (0.0, 0.0);
    switch (command.toUpperCase()) {
      case 'M':
        x = dx + next();
        y = dy + next();
        path.moveTo(x, y);
        (startX, startY) = (x, y);
        // More pairs after a move are lines.
        command = fromHere ? 'l' : 'L';
      case 'L':
        x = dx + next();
        y = dy + next();
        path.lineTo(x, y);
      case 'H':
        x = dx + next();
        path.lineTo(x, y);
      case 'V':
        y = dy + next();
        path.lineTo(x, y);
      case 'C':
        final (x1, y1) = (dx + next(), dy + next());
        final (x2, y2) = (dx + next(), dy + next());
        x = dx + next();
        y = dy + next();
        path.cubicTo(x1, y1, x2, y2, x, y);
        (bendX, bendY) = (2 * x - x2, 2 * y - y2);
      case 'S':
        // Goes on in the direction the last curve came from.
        final (x2, y2) = (dx + next(), dy + next());
        x = dx + next();
        y = dy + next();
        path.cubicTo(bendX, bendY, x2, y2, x, y);
        (bendX, bendY) = (2 * x - x2, 2 * y - y2);
      case 'A':
        final (rx, ry, turn) = (next(), next(), next());
        final (large, clockwise) = (next() == 1, next() == 1);
        x = dx + next();
        y = dy + next();
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: turn,
          largeArc: large,
          clockwise: clockwise,
        );
      case 'Z':
        path.close();
        (x, y) = (startX, startY);
      default:
        throw FormatException('Not a path command: $command', d);
    }
  }
  return path;
}
