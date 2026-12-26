import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../brand/toy_pen.dart' show toyPath;
import 'chiku_pose.dart';

/// Chiku's paint. Flat, like every toy in the shop.
abstract final class Fur {
  static const fur = Color(0xFFC27743);
  static const shade = Color(0xFFA45D33);
  static const dark = Color(0xFF7E4527);
  static const light = Color(0xFFD8925C);
  static const paw = Color(0xFF925330);
  static const cream = Color(0xFFFFF3DF);
  static const cream2 = Color(0xFFF0D9B5);
  static const ink = Color(0xFF07333F);
  static const iris = Color(0xFF1B6474);
  static const pink = Color(0xFFF2A08F);
  static const ear = Color(0xFFEFA590);
  static const nut = Color(0xFFFFC247);
  static const nut2 = Color(0xFFE8961E);
  static const tongue = Color(0xFFE9677A);
  static const throat = Color(0xFF7A2331);
  static const heart = Color(0xFFD93A5E);
  static const gold = Color(0xFFFFA91F);
  static const white = Color(0xFFFFFFFF);
}

/// What he wears. Every drawing hangs on his pose, so it moves with him.
class Dress {
  const Dress({this.scarf, this.hat, this.wear, this.hold});

  /// The cloth and its shadow side.
  final (Color, Color)? scarf;
  final void Function(ChikuPen pen, Pose p)? hat;
  final void Function(ChikuPen pen, Pose p)? wear;
  final void Function(ChikuPen pen, Pose p)? hold;

  static const rani = (Color(0xFFD93A5E), Color(0xFFA9254A));
  static const leaf = (Color(0xFF1F9D6B), Color(0xFF157A52));
  static const sky = (Color(0xFF3FA9C9), Color(0xFF2A7F9B));
  static const gold = (Color(0xFFFFA91F), Color(0xFFD0820A));
  static const violet = (Color(0xFF7A5BB5), Color(0xFF5A4391));
}

class ChikuPen {
  ChikuPen(this.canvas);

  final Canvas canvas;
  final Paint _paint = Paint();
  double alpha = 1;

  Color _seen(Color k) =>
      alpha >= 1 ? k : k.withValues(alpha: k.a * math.max(0, alpha));

  void shape(Path path, Color k) => canvas.drawPath(
    path,
    _paint
      ..style = PaintingStyle.fill
      ..color = _seen(k),
  );

  void oval(
    double x,
    double y,
    double rx,
    double ry,
    Color k, [
    double turn = 0,
  ]) {
    if (rx <= 0 || ry <= 0) return;
    _paint
      ..style = PaintingStyle.fill
      ..color = _seen(k);
    if (turn == 0) {
      canvas.drawOval(_box(x, y, rx, ry), _paint);
      return;
    }
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn)
      ..drawOval(_box(0, 0, rx, ry), _paint)
      ..restore();
  }

  /// Four numbers are a line, six a bend, eight a line with two bends.
  void line(List<double> at, double width, Color k) {
    final path = Path()..moveTo(at[0], at[1]);
    switch (at.length) {
      case 6:
        path.quadraticBezierTo(at[2], at[3], at[4], at[5]);
      case 8:
        path.cubicTo(at[2], at[3], at[4], at[5], at[6], at[7]);
      default:
        path.lineTo(at[2], at[3]);
    }
    stroke(path, width, k);
  }

  void stroke(Path path, double width, Color k) => canvas.drawPath(
    path,
    _paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = _seen(k),
  );

  void block(double x, double y, double w, double h, Color k, [double r = 0]) =>
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
        _paint
          ..style = PaintingStyle.fill
          ..color = _seen(k),
      );

  void heart(double x, double y, double s, Color k) {
    canvas
      ..save()
      ..translate(x, y)
      ..scale(s);
    shape(_heart, k);
    canvas.restore();
  }

  void peanut(double x, double y, [double turn = 0, double s = 1]) {
    canvas
      ..save()
      ..translate(x, y)
      ..rotate(turn)
      ..scale(s);
    oval(-7.5, 0, 10.5, 9.5, Fur.nut2);
    oval(7.5, 0, 11.5, 10.5, Fur.nut2);
    oval(-8, -1.2, 9.6, 8.2, Fur.nut);
    oval(7, -1.3, 10.6, 9.2, Fur.nut);
    for (final (a, b) in const [
      (-11.0, -3.0),
      (-6.0, 2.0),
      (4.0, -4.0),
      (9.0, 1.0),
      (3.0, 3.0),
    ]) {
      line([a, b, a + 3, b], 1.8, Fur.nut2);
    }
    canvas.restore();
  }

  static final Path _heart = toyPath(
    'M0 .9C-1.5 -.1 -.95 -1.1 0 -.35C.95 -1.1 1.5 -.1 0 .9Z',
  );
}

Rect _box(double x, double y, double rx, double ry) =>
    Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2);

double _mix(double a, double b, double k) => a + (b - a) * k;
double _in(double v, [double a = 0, double b = 1]) =>
    v < a ? a : (v > b ? b : v);

final Path _body = toyPath(
  'M0 -84C24 -84 31 -60 37 -36C44 -9 36 0 0 0C-36 0 -44 -9 -37 -36C-31 -60 -24 -84 0 -84Z',
);
final Path _long = toyPath(
  'M-56 -34C-60 -62 -22 -70 8 -66C40 -62 56 -50 52 -32C48 -14 14 -16 -14 -15C-40 -14 -54 -18 -56 -34Z',
);
final Path _ear = toyPath('M-16 6C-22 -14 -13 -33 3 -41C15 -33 22 -13 16 6Z');
final Path _earIn = toyPath('M-9 4C-12 -10 -6 -23 3 -29C10 -22 13 -9 9 4Z');
final Path _tuft = toyPath(
  'M-12 4C-13 -5 -10 -12 -3 -17C-4 -12 -2 -9 0 -8C1 -14 6 -19 14 -20C10 -14 11 -9 12 4Z',
);
final Path _tuft2 = toyPath('M2 4C6 -6 12 -11 21 -11C17 -6 16 -1 16 4Z');

/// A shape with a hole: what is left is the shadow side.
Path _around(Rect whole, Rect hole) => Path()
  ..fillType = PathFillType.evenOdd
  ..addRect(whole)
  ..addOval(hole);

final Path _bodyShade = _around(
  const Rect.fromLTWH(-60, -100, 120, 110),
  _box(-6, -42, 37, 48),
);

// ---------------------------------------------------------------- the tail

/// Seven places from root to tip: x, y and how thick. By mood.
const List<double> _tailUp = [
  18.0,
  -15,
  18,
  62,
  -8,
  38,
  95,
  -38,
  54,
  97,
  -88,
  64,
  82,
  -132,
  66,
  90,
  -174,
  58,
  122,
  -186,
  40,
];
const List<double> _tailRun = [
  -46.0,
  -38,
  17,
  -80,
  -32,
  32,
  -112,
  -52,
  46,
  -126,
  -90,
  52,
  -122,
  -130,
  50,
  -140,
  -162,
  42,
  -166,
  -160,
  30,
];
const List<double> _tailAsk = [
  18.0,
  -15,
  16,
  58,
  -6,
  26,
  88,
  -30,
  31,
  88,
  -74,
  33,
  126,
  -106,
  35,
  116,
  -164,
  36,
  62,
  -168,
  32,
];
const List<double> _tailBang = [
  18.0,
  -15,
  15,
  60,
  -12,
  24,
  80,
  -48,
  34,
  82,
  -96,
  42,
  82,
  -142,
  48,
  82,
  -182,
  48,
  82,
  -208,
  40,
];
const List<double> _tailCurl = [
  18.0,
  -13,
  18,
  64,
  -7,
  44,
  74,
  -34,
  60,
  34,
  -46,
  62,
  -10,
  -38,
  56,
  -42,
  -24,
  44,
  -56,
  -15,
  28,
];

const _joints = 7, _steps = 7;
const _points = (_joints - 1) * _steps + 1;

/// Where the tail is now. `lag` is how far each place still trails behind him.
Float64List tailNodes(Pose p, Float64List? lag) {
  final out = Float64List(_joints * 3);
  for (var i = 0; i < _joints; i++) {
    final at = i * 3, f = i / 6;
    var (x, y, w) = (_tailUp[at], _tailUp[at + 1], _tailUp[at + 2]);
    void towards(List<double> o, double k) {
      if (k <= 0) return;
      x = _mix(x, o[at], k);
      y = _mix(y, o[at + 1], k);
      w = _mix(w, o[at + 2], k);
    }

    towards(_tailAsk, p[B.ask]);
    towards(_tailBang, p[B.bang]);
    towards(_tailCurl, p[B.curl]);
    towards(_tailRun, p[B.run]);
    final a =
        (p[B.tail] * .5 + p[B.wag] * math.sin(p[B.beat] - f * 2.1) * .34) * f;
    final (ox, oy) = p[B.run] > .5 ? (-46.0, -38.0) : (18.0, -15.0);
    final (dx, dy) = (x - ox, y - oy);
    x =
        ox +
        dx * math.cos(a) -
        dy * math.sin(a) +
        (lag == null ? 0 : lag[i * 4]);
    y =
        oy +
        dx * math.sin(a) +
        dy * math.cos(a) +
        (lag == null ? 0 : lag[i * 4 + 1]);
    out[at] = x;
    out[at + 1] = y;
    out[at + 2] = w * p[B.fluff];
  }
  return out;
}

Float64List _smooth(Float64List n) {
  final out = Float64List(_points * 3);
  var o = 0;
  for (var i = 0; i < _joints - 1; i++) {
    final a = math.max(0, i - 1) * 3,
        b = i * 3,
        c = (i + 1) * 3,
        d = math.min(_joints - 1, i + 2) * 3;
    for (var j = 0; j < _steps; j++) {
      final t = j / _steps, u = t * t, v = u * t;
      for (var k = 0; k < 3; k++) {
        out[o++] =
            .5 *
            (2 * n[b + k] +
                (-n[a + k] + n[c + k]) * t +
                (2 * n[a + k] - 5 * n[b + k] + 4 * n[c + k] - n[d + k]) * u +
                (-n[a + k] + 3 * n[b + k] - 3 * n[c + k] + n[d + k]) * v);
      }
    }
  }
  for (var k = 0; k < 3; k++) {
    out[o++] = n[(_joints - 1) * 3 + k];
  }
  return out;
}

void _ribbon(
  ChikuPen pen,
  Float64List s,
  double scale,
  Color k, [
  double off = 0,
  double from = 0,
  double to = 1,
]) {
  final first = (from * (_points - 1)).floor(),
      last = (to * (_points - 1)).ceil();
  final path = Path();
  final n = last - first + 1;
  final rx = Float64List(n), ry = Float64List(n);
  var (lx, ly) = (0.0, 0.0);
  for (var i = first; i <= last; i++) {
    final q = math.min(_points - 1, i + 1) * 3,
        o = math.max(0, i - 1) * 3,
        at = i * 3;
    var nx = -(s[q + 1] - s[o + 1]), ny = s[q] - s[o];
    final l = math.sqrt(nx * nx + ny * ny);
    if (l > 0) {
      nx /= l;
      ny /= l;
    }
    final w = s[at + 2] * scale / 2,
        x = s[at] + nx * off * s[at + 2],
        y = s[at + 1] + ny * off * s[at + 2];
    (lx, ly) = (x + nx * w, y + ny * w);
    i == first ? path.moveTo(lx, ly) : path.lineTo(lx, ly);
    rx[i - first] = x - nx * w;
    ry[i - first] = y - ny * w;
  }
  final e = last * 3, m = math.max(0, last - 1) * 3;
  final turn = math.atan2(s[e + 1] - s[m + 1], s[e] - s[m]);
  path.arcTo(
    Rect.fromCircle(
      center: Offset((lx + rx[n - 1]) / 2, (ly + ry[n - 1]) / 2),
      radius: math.max(.1, s[e + 2] * scale / 2),
    ),
    turn + math.pi / 2,
    -math.pi,
    false,
  );
  for (var i = n - 1; i >= 0; i--) {
    path.lineTo(rx[i], ry[i]);
  }
  pen.shape(path..close(), k);
}

void _drawTail(ChikuPen pen, Pose p, Float64List? lag) {
  if (p[B.fluff] < .06) return;
  final s = _smooth(tailNodes(p, lag));
  _ribbon(pen, s, 1, Fur.shade);
  _ribbon(pen, s, .8, Fur.fur, -.07);
  _ribbon(pen, s, .13, Fur.cream, .02, .1, .95);
  _ribbon(pen, s, .1, Fur.cream, -.27, .2, .86);
  _ribbon(pen, s, .1, Fur.cream, .3, .2, .86);
}

// ---------------------------------------------------------------- the head

Path headShape(double puff) {
  final c = puff * 9;
  return Path()
    ..moveTo(0, -51)
    ..cubicTo(35, -51, 57, -32, 60, -1)
    ..cubicTo(63 + c, 27, 44 + c, 47, 0, 47)
    ..cubicTo(-44 - c, 47, -63 - c, 27, -60, -1)
    ..cubicTo(-57, -32, -35, -51, 0, -51)
    ..close();
}

void _drawEar(ChikuPen pen, int side, Pose p) {
  final a = side < 0 ? p[B.earL] : p[B.earR];
  final c = pen.canvas
    ..save()
    ..translate(side * 36 - p[B.yaw] * 7, -36 - p[B.pitch] * 3)
    ..scale(side.toDouble(), 1)
    ..rotate(.2 + a * .6)
    ..scale(1, 1 - math.max(0, a) * .1);
  pen
    ..line(const [1, -37, 0, -43, -3, -47], 4, Fur.dark)
    ..line(const [4, -38, 5, -44, 5, -49], 4.5, Fur.dark)
    ..shape(_ear, side > 0 ? Fur.shade : Fur.fur);
  if (side > 0) {
    c
      ..save()
      ..clipPath(_ear);
    pen.oval(-5, -14, 17, 28, Fur.fur);
    c.restore();
  }
  pen.shape(_earIn, Fur.ear);
  c
    ..save()
    ..clipPath(_earIn);
  pen.oval(1, 5, 9, 9, Fur.cream);
  c
    ..restore()
    ..restore();
}

void _drawEye(ChikuPen pen, int side, Pose p) {
  final c = pen.canvas;
  final near = side * p[B.yaw], big = p[B.big];
  final wide = _in(1 - math.max(0, near) * .3, .4) * big;
  final shut = math.max(0, side > 0 ? p[B.wink] : -p[B.wink]);
  final open = p[B.open] * (1 - shut);
  c
    ..save()
    ..translate(side * 27 + p[B.yaw] * 12, -3 + p[B.pitch] * 8);
  if (p[B.dizzy] > .5) {
    final path = Path();
    for (var i = 0; i < 34; i++) {
      final a = i * .42 + p[B.beat], r = i * .4;
      i == 0
          ? path.moveTo(0, 0)
          : path.lineTo(math.cos(a) * r, math.sin(a) * r);
    }
    pen.stroke(path, 2.8, Fur.ink);
    c.restore();
    return;
  }
  if (p[B.love] > .5) {
    pen
      ..heart(0, 1, 13.5 * (1 + .08 * math.sin(p[B.beat] * 1.4)), Fur.heart)
      ..oval(-5, -4, 2.8, 2.2, Fur.white, -.6);
    c.restore();
    return;
  }
  if (p[B.joy] > .5 || open < .14) {
    if (p[B.joy] > .5) {
      pen.line([-11 * wide, 4, 0, -12, 11 * wide, 4], 5.2, Fur.ink);
    } else {
      pen
        ..line([-11 * wide, 0, 0, 7.5, 11 * wide, 0], 5.2, Fur.ink)
        ..line([-10 * wide * side, 2, -14 * wide * side, 5], 2.6, Fur.ink);
    }
    c.restore();
    return;
  }
  c.scale(wide, 1);
  final ry = 16.5 * big * math.max(1, open), rx = 13.2 * big;
  pen
    ..oval(0, 0, rx + 3, ry + 2.5, Fur.cream2)
    ..oval(0, 0, rx, ry, Fur.ink);
  final ex = (p[B.lx] - side * p[B.cross] * 1.3) * 4.2, ey = p[B.ly] * 4.6;
  c
    ..save()
    ..clipPath(Path()..addOval(_box(0, 0, rx, ry)));
  pen
    ..oval(ex, ey + 8, 10.5, 8.5, Fur.iris)
    ..oval(ex, ey + 1, 8.5, 9.5, Fur.ink)
    ..oval(ex - 4.2, ey - 6, 5.2, 5.7, Fur.white, -.3)
    ..oval(ex + 4.6, ey + 5.6, 2.3, 2.4, Fur.white);
  if (p[B.wet] > .05) {
    pen.oval(
      ex - 1,
      ey + 11,
      8 * p[B.wet],
      3.5 * p[B.wet],
      const Color(0xFFBFE9F2),
    );
  }
  c.restore();
  if (open < .94) {
    // The lid comes down from above, softer on the outside.
    final yl = -ry - 3 + (2 * ry + 4) * (1 - open),
        b = 3 + 5 * (1 - open),
        soft = side * 2.6;
    c
      ..save()
      ..clipPath(Path()..addOval(_box(0, 0, rx + 3.6, ry + 3.1)));
    pen
      ..shape(
        Path()
          ..moveTo(-rx - 5, -ry - 6)
          ..lineTo(rx + 5, -ry - 6)
          ..lineTo(rx + 5, yl - b + soft)
          ..quadraticBezierTo(0, yl + b, -rx - 5, yl - b - soft)
          ..close(),
        Fur.fur,
      )
      ..line(
        [-rx - 5, yl - b - soft, 0, yl + b, rx + 5, yl - b + soft],
        4.2,
        Fur.ink,
      );
    c.restore();
  }
  c.restore();
}

void _drawMouth(ChikuPen pen, Pose p) {
  final x = p[B.yaw] * 20, y = 17 + p[B.pitch] * 11;
  pen
    ..oval(x, y - 6, 6.8, 4.8, Fur.ink)
    ..oval(x - 2, y - 7.6, 2.2, 1.3, const Color(0xFF5E8E99));
  final s = p[B.smile], o = p[B.mouth], round = p[B.round];
  if (round > .25) {
    pen.oval(x, y + 10, 5 * round + 1, 6.5 * round + 1, Fur.throat);
    return;
  }
  final teeth = p[B.teeth] > .5;
  if (o > .08) {
    final w = 13 + s * 5, h = 5 + o * 15, top = y + 4 - s * 1.5;
    final lips = Path()
      ..moveTo(x - w, top)
      ..quadraticBezierTo(x, y + 7, x + w, top)
      ..quadraticBezierTo(x + w * .92, y + 4 + h, x, y + 5 + h)
      ..quadraticBezierTo(x - w * .92, y + 4 + h, x - w, top)
      ..close();
    pen.shape(lips, Fur.throat);
    pen.canvas
      ..save()
      ..clipPath(lips);
    pen.oval(x, y + 7 + h, w * .72, h * .55, Fur.tongue);
    if (teeth) {
      pen
        ..block(x - 5.5, y + 3, 5.2, 6.5, Fur.white, 1.5)
        ..block(x + .3, y + 3, 5.2, 6.5, Fur.white, 1.5);
    }
    pen.canvas.restore();
    return;
  }
  if (teeth) {
    pen
      ..block(x - 4.5, y + 3, 4.3, 5.5, Fur.white, 1.3)
      ..block(x + .2, y + 3, 4.3, 5.5, Fur.white, 1.3);
  }
  final d = 6 * s;
  pen
    ..line([x, y - 1, x, y + 2.5], 2.8, Fur.ink)
    ..line(
      [x - 11, y + 3 - d * .35, x - 6, y + 4 + d * .9, x, y + 2.5],
      3,
      Fur.ink,
    )
    ..line(
      [x, y + 2.5, x + 6, y + 4 + d * .9, x + 11, y + 3 - d * .35],
      3,
      Fur.ink,
    );
}

void _drawHead(ChikuPen pen, Pose p, Dress o) {
  final c = pen.canvas;
  final yaw = p[B.yaw], pitch = p[B.pitch], puff = p[B.puff];
  final head = headShape(puff);
  c
    ..save()
    ..translate(p[B.hx], -116 + p[B.hy])
    ..rotate(p[B.tilt]);
  _drawEar(pen, -1, p);
  _drawEar(pen, 1, p);
  pen.shape(head, Fur.fur);
  c
    ..save()
    ..clipPath(head);
  pen
    ..shape(
      _around(
        const Rect.fromLTWH(-90, -80, 180, 160),
        _box(-7 - yaw * 4, -9, 61 + puff * 8, 53),
      ),
      Fur.shade,
    )
    ..oval(-22 - yaw * 8, -38, 16, 7, Fur.light, -.45);
  final mx = yaw * 17, my = pitch * 9;
  pen.shape(
    Path()
      ..moveTo(mx, 4 + my)
      ..cubicTo(mx + 10, -9 + my, mx + 40, -6 + my, mx + 41 + puff * 6, 14 + my)
      ..cubicTo(mx + 42 + puff * 8, 38 + my, mx + 20, 48 + my, mx, 48 + my)
      ..cubicTo(
        mx - 20,
        48 + my,
        mx - 42 - puff * 8,
        38 + my,
        mx - 41 - puff * 6,
        14 + my,
      )
      ..cubicTo(mx - 40, -6 + my, mx - 10, -9 + my, mx, 4 + my)
      ..close(),
    Fur.cream,
  );
  c.restore();
  for (final (sx, len) in const [(-13.0, 14.0), (0.0, 19.0), (13.0, 14.0)]) {
    final top = -47 + sx.abs() * .22;
    pen.line(
      [sx - yaw * 9, top, sx * .92 - yaw * 6, top + len + pitch * 3],
      5.4,
      Fur.cream,
    );
  }
  c
    ..save()
    ..translate(-yaw * 5, -48)
    ..rotate(p[B.swing] * .5);
  pen
    ..shape(_tuft2, Fur.shade)
    ..shape(_tuft, Fur.fur);
  c.restore();
  if (p[B.blush] > 0) {
    pen.alpha = _in(p[B.blush]);
    pen
      ..oval(
        -42 + yaw * 15 - puff * 4,
        15 + pitch * 8,
        10.5 * (1 + math.min(0, yaw) * .3),
        6.8,
        Fur.pink,
      )
      ..oval(
        42 + yaw * 15 + puff * 4,
        15 + pitch * 8,
        10.5 * (1 - math.max(0, yaw) * .3),
        6.8,
        Fur.pink,
      );
    pen.alpha = 1;
  }
  _drawEye(pen, -1, p);
  _drawEye(pen, 1, p);
  final brow = p[B.brow], up = p[B.browUp];
  if (brow.abs() > .08 || up > .08) {
    for (final s in const [-1, 1]) {
      final x = s * 27 + yaw * 12,
          y = -27 - up * 7 + pitch * 7,
          a = s * brow * -6;
      pen.line([x - s * 8, y - a, x, y - 2.5, x + s * 8, y + a], 4.2, Fur.dark);
    }
  }
  _drawMouth(pen, p);
  if (p[B.pencil] > .5) {
    c
      ..save()
      ..translate(45 - yaw * 9, -43)
      ..rotate(-.32);
    pen
      ..block(-20, -3.5, 33, 7, Fur.gold)
      ..block(-20, .6, 33, 2.9, const Color(0xFFD0820A))
      ..block(-28, -3.5, 9, 7, Fur.heart, 3)
      ..shape(toyPath('M13 -3.5L23 0L13 3.5Z'), Fur.cream)
      ..oval(21, 0, 2.2, 1.5, Fur.ink);
    c.restore();
  }
  o.hat?.call(pen, p);
  c.restore();
}

// ---------------------------------------------------------------- the rest

void _drawArm(ChikuPen pen, int side, Pose p) {
  final hx = side < 0 ? p[B.alx] : p[B.arx],
      hy = side < 0 ? p[B.aly] : p[B.ary];
  final sx = side * 25 + p[B.lean] * 20, sy = -64.0;
  final far = math.sqrt((hx - sx) * (hx - sx) + (hy - sy) * (hy - sy));
  final mx = (sx + hx) / 2 + side * (9 + math.max(0, 20 - far) * .4),
      my = (sy + hy) / 2 + 6;
  pen
    ..line([sx, sy, mx, my, hx, hy], 15.5, Fur.shade)
    ..line([sx - 1, sy - 1.5, mx - 1, my - 1.5, hx, hy - 1], 11.5, Fur.fur)
    ..oval(hx, hy, 8.8, 8.2, Fur.dark)
    ..line([hx - 3, hy + 2, hx - 3.5, hy + 6], 2, Fur.shade)
    ..line([hx + 2, hy + 2.5, hx + 2.5, hy + 6.5], 2, Fur.shade);
}

void _drawArms(ChikuPen pen, Pose p) {
  _drawArm(pen, -1, p);
  _drawArm(pen, 1, p);
  if (p[B.nut] > .5) {
    pen.peanut(
      (p[B.alx] + p[B.arx]) / 2,
      (p[B.aly] + p[B.ary]) / 2 - 3,
      -.2,
      .95,
    );
  }
}

void _drawScarf(ChikuPen pen, Pose p, (Color, Color) cloth) {
  final c = pen.canvas;
  final w = p[B.swing] * .7;
  c
    ..save()
    ..translate(p[B.hx] * .5, -79 + p[B.hy] * .25)
    ..rotate(p[B.tilt] * .35)
    ..save()
    ..translate(17, 5)
    ..rotate(.12 + w);
  pen.shape(_scarfEnd2, cloth.$2);
  c
    ..restore()
    ..save()
    ..translate(10, 6)
    ..rotate(-.1 + w * .8);
  pen.shape(_scarfEnd, cloth.$1);
  for (final (a, b) in const [
    (-4.0, 6.0),
    (3.0, 12.0),
    (-5.0, 18.0),
    (2.0, 23.0),
  ]) {
    pen.oval(a, b, 1.7, 1.7, Fur.cream);
  }
  c.restore();
  pen.shape(_scarf, cloth.$1);
  for (final (a, b) in const [
    (-26.0, 3.0),
    (-14.0, 8.0),
    (0.0, 10.0),
    (14.0, 8.0),
    (26.0, 3.0),
  ]) {
    pen.oval(a, b, 1.9, 1.9, Fur.cream);
  }
  pen.oval(13, 8, 8.5, 7.5, cloth.$2);
  c.restore();
}

final Path _scarf = Path()
  ..moveTo(-35, -7)
  ..quadraticBezierTo(0, 11, 35, -7)
  ..quadraticBezierTo(39, 5, 29, 9)
  ..quadraticBezierTo(0, 23, -29, 9)
  ..quadraticBezierTo(-39, 5, -35, -7)
  ..close();
final Path _scarfEnd = Path()
  ..moveTo(-8, -4)
  ..quadraticBezierTo(-12, 14, -9, 27)
  ..lineTo(6, 28)
  ..quadraticBezierTo(9, 12, 8, -4)
  ..close();
final Path _scarfEnd2 = Path()
  ..moveTo(-8, -4)
  ..quadraticBezierTo(-11, 18, -6, 32)
  ..lineTo(8, 34)
  ..quadraticBezierTo(9, 14, 8, -4)
  ..close();

/// On four legs, from the side: along an edge, or up a wall.
void _drawRun(ChikuPen pen, Pose p, Dress o) {
  final c = pen.canvas;
  final f = p[B.phase],
      b = math.sin(f * 2) * 3.5,
      st = 1 + math.sin(f * 2 + .6) * .05;
  c
    ..save()
    ..translate(0, b)
    ..scale(st, 2 - st);
  void leg(double ox, double ph, Color k, {bool back = false}) {
    final a = math.sin(f + ph), l = math.max(0.0, math.cos(f + ph));
    final kx = ox + a * 13 + (back ? -5 : 4),
        ky = -17 - l * 7,
        ex = ox + a * 25,
        ey = -3 - l * 11 - b;
    pen
      ..line([ox, -30, kx, ky, ex, ey], 13, k)
      ..oval(ex + 4, ey, 8, 4.8, Fur.dark);
  }

  leg(30, 2.5, Fur.shade);
  leg(-34, .7, Fur.shade, back: true);
  pen.shape(_long, Fur.fur);
  c
    ..save()
    ..clipPath(_long)
    ..save()
    ..translate(-2, -52)
    ..rotate(-.05);
  pen.shape(
    _around(const Rect.fromLTWH(-90, -60, 190, 130), _box(0, 0, 64, 25)),
    Fur.shade,
  );
  c.restore();
  pen
    ..line(const [-52, -52, -20, -68, 34, -58], 5, Fur.cream)
    ..line(const [-54, -42, -18, -58, 38, -49], 5, Fur.cream)
    ..line(const [-52, -32, -16, -47, 34, -40], 5, Fur.cream);
  c.restore();
  leg(38, 3.3, Fur.fur);
  leg(-28, 1.5, Fur.fur, back: true);
  pen.oval(-32, -33, 19, 16.5, Fur.fur, .25 + math.sin(f + 1.5) * .18);
  c
    ..restore()
    ..save()
    ..translate(50, 34 + b * .6)
    ..scale(.8);
  if (o.scarf case (final cloth, final dark)) {
    // The ends fly behind him.
    final w = math.sin(f * 1.5) * 7, w2 = math.cos(f * 1.5 + .8) * 8;
    for (final (dy, colour, k) in [(9.0, dark, w2), (-1.0, cloth, w)]) {
      pen.shape(
        Path()
          ..moveTo(-30, -84 + dy)
          ..cubicTo(
            -48,
            -92 + dy + k * .4,
            -62,
            -78 + dy - k,
            -82,
            -86 + dy + k,
          )
          ..lineTo(-80, -72 + dy + k)
          ..cubicTo(-60, -64 + dy - k, -48, -76 + dy + k * .4, -28, -70 + dy)
          ..close(),
        colour,
      );
    }
    for (final (a, q) in const [
      (-42.0, -80.0),
      (-56.0, -79.0),
      (-70.0, -79.0),
    ]) {
      pen.oval(a, q + w * .3, 1.9, 1.9, Fur.cream);
    }
    c
      ..save()
      ..translate(-6, -74)
      ..rotate(.12);
    pen.oval(0, 0, 36, 12.5, cloth);
    for (final a in const [-26.0, -13.0, 0.0, 13.0]) {
      pen.oval(a, 4, 2, 2, Fur.cream);
    }
    c.restore();
  }
  _drawHead(pen, p, o);
  c.restore();
}

/// All of him, standing with his feet at the canvas's own 0,0. He is about 170
/// high without the tail; the caller scales.
///
/// [above] is how high he is over the ground, for his shadow; null has none.
/// [tapping] is the hand that knocks on something: x, y and the way it points.
void drawChiku(
  Canvas canvas,
  Pose p, {
  Dress dress = const Dress(scarf: Dress.rani),
  Float64List? lag,
  double turn = 0,
  double? above = 0,
  (double, double, double)? tapping,
}) {
  final pen = ChikuPen(canvas);
  final running = p[B.run] > .5;
  canvas.save();
  if (above != null && p[B.shadow] > 0) {
    final h = _in(1 - math.max(0, above) / 160, .25);
    pen.alpha = .16 * p[B.shadow] * h;
    pen.oval(
      running ? -6 : 6,
      above + 2,
      (running ? 72 : 50) * h,
      8 * h,
      Fur.ink,
    );
    pen.alpha = 1;
  }
  canvas
    ..rotate(turn)
    ..scale(p[B.sx], p[B.sy]);
  if (running) {
    _drawTail(pen, p, lag);
    _drawRun(pen, p, dress);
    canvas.restore();
    return;
  }
  final rolled = p[B.curl] > .55,
      hanging = p[B.hang] > .5,
      over = p[B.cover] > .5;
  if (!rolled) _drawTail(pen, p, lag);
  canvas
    ..save()
    ..skew(-p[B.lean] * .35, 0);
  if (!hanging) {
    pen
      ..oval(-24 + p[B.flx], -6 + p[B.fly], 18, 10, Fur.dark)
      ..oval(24 + p[B.frx], -6 + p[B.fry], 18, 10, Fur.dark);
  }
  canvas
    ..save()
    ..scale(1 + p[B.breath] * .03, 1 + p[B.breath] * .025);
  pen.shape(_body, Fur.fur);
  canvas
    ..save()
    ..clipPath(_body);
  pen
    ..shape(_bodyShade, Fur.shade)
    ..oval(-1, -28, 23.5, 30, Fur.cream)
    ..oval(2, -4, 20, 9, Fur.cream2);
  canvas
    ..restore()
    ..restore();
  dress.wear?.call(pen, p);
  for (final e in const [-1, 1]) {
    final fx = e < 0 ? p[B.flx] : p[B.frx], fy = e < 0 ? p[B.fly] : p[B.fry];
    if (hanging) {
      pen
        ..line([e * 17, -14, e * 21, -3, e * 20 + fx, 12 + fy], 15, Fur.fur)
        ..oval(e * 20 + fx * 1.15, 18 + fy, 13, 8.5, Fur.dark, fx * .03)
        ..oval(e * 20 + fx * 1.15, 17 + fy, 10.5, 6.2, Fur.paw, fx * .03);
    } else {
      pen.oval(e * 24 + fx, -5 + fy, 15, 7.5, Fur.paw);
      for (final k in const [-5, 1, 7]) {
        pen.line(
          [e * 24 + fx + k, -3 + fy, e * 24 + fx + k, fy],
          1.8,
          Fur.dark,
        );
      }
    }
  }
  if (!over) _drawArms(pen, p);
  if (tapping case (final x, final y, final way)) {
    for (final a in const [-.7, 0.0, .7]) {
      final (dx, dy) = (math.cos(way + a), math.sin(way + a));
      pen.line(
        [x + dx * 13, y + dy * 13, x + dx * 21, y + dy * 21],
        4,
        Fur.gold,
      );
    }
  }
  if (dress.scarf case final cloth?) _drawScarf(pen, p, cloth);
  if (!over && p[B.nut] < .5) dress.hold?.call(pen, p);
  canvas
    ..restore()
    ..save()
    ..translate(p[B.lean] * 36, 0);
  _drawHead(pen, p, dress);
  canvas.restore();
  if (over) _drawArms(pen, p);
  if (rolled) _drawTail(pen, p, lag);
  canvas.restore();
}
