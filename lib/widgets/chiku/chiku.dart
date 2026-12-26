import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'chiku_drawing.dart';
import 'chiku_moves.dart';
import 'chiku_pose.dart';

export 'chiku_drawing.dart' show Dress;
export 'chiku_moves.dart' show Mood, Move;

enum Gait { run, climb, hop }

/// One stretch of his way, to [to].
class Leg {
  const Leg(
    this.to,
    this.how, {
    this.top,
    this.leftWall = false,
    this.sit = false,
  });

  final Offset to;
  final Gait how;

  /// How high a hop goes; by itself it follows the distance.
  final double? top;
  final bool leftWall;

  /// He sits down here with his legs over the edge.
  final bool sit;
}

enum Bit { heart, z, note, star, paper, crumb, dust }

class _Bit {
  _Bit(
    this.kind,
    this.x,
    this.y,
    this.vx,
    this.vy,
    this.g,
    this.life,
    this.turn,
    this.spin,
    this.size,
    this.colour,
  );
  final Bit kind;
  double x, y, vx, vy, turn, t = 0;
  final double g, life, spin, size;
  final Color colour;
}

class _Way {
  _Way(this.legs, this.speed);
  final List<Leg> legs;
  final double speed;
  final done = Completer<bool>();
  Offset? from;
  double t = 0, seconds = 0, top = 0, beat = 0;
  bool running = false, sit = false;
}

/// Chiku himself: where he is, what he does, and how he comes to the next pose.
/// Springs pull every number, so nothing jumps and a move can be broken off.
class Chiku extends ChangeNotifier {
  Chiku({
    this.at = Offset.zero,
    this.size = 1,
    this.whims = true,
    this.dress = const Dress(scarf: Dress.rani),
    double Function()? chance,
  }) : _chance = chance ?? math.Random().nextDouble {
    _whimIn = _any(3, 6);
    _was = at;
  }

  /// His feet, on the page.
  Offset at;

  /// 1 is about 170 high without the tail.
  double size;

  /// Small things he does by himself while he waits.
  bool whims;
  Dress dress;
  Mood mood = Mood.calm;

  /// What his eyes follow, and what he shows with his hand.
  Offset? look, point;

  /// Sitting on an edge with his legs down.
  bool sitting = false;

  /// In his round door only his face moves, and only now and then.
  bool still = false;
  bool onGround = true;
  double flip = 1, turned = 0;

  final double Function() _chance;
  final Pose pose = Pose(), _want = Pose();
  final Float64List _speed = Float64List(B.values.length);
  final Float64List _lag = Float64List(7 * 4);
  final List<_Bit> _bits = [];
  (double, double, double)? _tapping;

  Move? _move;
  double _moveT = 0;
  void Function()? _then;
  _Way? _way;
  double _t = 0, _high = 0, _lift = 0, _spin = 0;
  double _blinkIn = 1.4, _blink = -1, _glanceIn = .8;
  late double _whimIn;
  Offset _glance = Offset.zero;
  late Offset _was;
  double _vx = 0, _vy = 0;

  Move? get move => _move;

  /// Seconds he has lived, for what moves along with him.
  double get time => _t;
  bool get walking => _way != null;
  Offset get head => at + Offset(flip * pose[B.hx] * size, -_high - 116 * size);
  double _any(double a, double b) => a + _chance() * (b - a);

  void play(Move move, [void Function()? then]) {
    _move = move;
    _moveT = 0;
    _then = then;
    notifyListeners();
  }

  void stop([Move? only]) {
    if (only == null || _move == only) _move = null;
    notifyListeners();
  }

  /// Along edges and from block to block. False when he was called away.
  Future<bool> go(List<Leg> legs, {double speed = 300}) {
    halt();
    _move = null;
    final way = _way = _Way([...legs], speed);
    notifyListeners();
    return way.done.future;
  }

  /// At the end of his way at once, for somebody in a hurry.
  void arrive() {
    final way = _way;
    if (way == null || way.legs.isEmpty) return;
    at = way.legs.last.to;
    way
      ..sit = way.legs.last.sit
      ..legs.clear();
    _lift = 0;
    _spin = 0;
  }

  void halt() {
    final way = _way;
    _way = null;
    if (way == null) return;
    _spin = 0;
    _lift = 0;
    way.done.complete(false);
  }

  void lift({double high = 0, double spin = 0}) {
    _lift = high;
    _spin = spin;
  }

  // ---------------------------------------------------------------- time

  static const _hard = {
    B.joy,
    B.love,
    B.dizzy,
    B.cover,
    B.nut,
    B.pencil,
    B.run,
    B.hang,
    B.phase,
    B.beat,
    B.teeth,
  };
  static const _springs = <B, (double, double)>{
    B.open: (1500, 72),
    B.lx: (520, 40),
    B.ly: (520, 40),
    B.wink: (1300, 66),
    B.mouth: (620, 38),
    B.round: (620, 38), //
    B.tilt: (150, 15),
    B.alx: (300, 24),
    B.aly: (300, 24),
    B.arx: (300, 24),
    B.ary: (300, 24), //
    B.flx: (420, 24),
    B.fly: (420, 24),
    B.frx: (420, 24),
    B.fry: (420, 24),
    B.ask: (150, 19),
    B.bang: (230, 20), //
    B.curl: (90, 17),
    B.hy: (210, 19),
    B.hx: (190, 19),
    B.sx: (420, 20),
    B.sy: (420, 20), //
    B.earL: (260, 15), B.earR: (260, 15), B.tail: (70, 9), B.lean: (150, 18),
  };
  static const _watching = {
    Move.pet,
    Move.eat,
    Move.held,
    Move.hello,
    Move.listen,
    Move.count,
    Move.clap,
  };

  /// Moves him on. A late picture is caught up in small steps, so on a slow phone
  /// he skips pictures but never moves in slow motion.
  void step(double seconds) {
    for (var left = math.min(.3, seconds); left > .0005; left -= .034) {
      _step(math.min(left, .034));
    }
    notifyListeners();
  }

  void _step(double dt) {
    _t += dt;
    _walk(dt);
    final g = _want
      ..rest()
      ..add(moods[mood]!);
    var high = 0.0, turn = 0.0;
    var turning = false;
    if (_move case final now?) {
      final clip = clips[now]!, before = _moveT;
      _moveT += dt;
      g.add(clip.pose(_moveT));
      high = clip.high?.call(_moveT) ?? 0;
      turning = clip.turn != null;
      turn = clip.turn?.call(_moveT) ?? 0;
      _throwBits(now, before, _moveT);
      if (_moveT >= clip.seconds) {
        _move = null;
        final then = _then;
        _then = null;
        then?.call();
      }
    }
    final idle = _move == null && _way == null;
    if (sitting && _way == null) {
      final k = _t * 3.1;
      g
        ..[B.hang] = 1
        ..[B.flx] = math.sin(k) * 5
        ..[B.frx] = math.sin(k + 1.1) * 5
        ..[B.fly] = -math.sin(k).abs() * 2
        ..[B.fry] = -math.sin(k + 1.1).abs() * 2;
      if (_move == null && point == null) {
        g.add(const {B.alx: -30, B.aly: -7, B.arx: 30, B.ary: -7});
      }
    }
    _tapping = null;
    if (point case final it? when idle) _show(it, g);
    _see(dt, g, idle);
    _blinkIn -= dt;
    if (_blinkIn < 0) {
      _blink = 0;
      _blinkIn = still ? _any(3, 7) : (_chance() < .2 ? .32 : _any(1.8, 5.2));
    }
    if (_blink >= 0) {
      _blink += dt;
      _blink < .11 ? g[B.open] = .02 : _blink = -1;
    }
    if (idle && point == null && whims && mood != Mood.sad) {
      _whimIn -= dt;
      if (_whimIn < 0) {
        _whimIn = _any(4, 9);
        const his = [
          Move.sniff,
          Move.itch,
          Move.tailhug,
          Move.stretch,
          Move.peek,
          Move.yes,
        ];
        play(his[_any(0, sitting ? 1.99 : 5.99).floor()]);
      }
    }
    pose[B.beat] += dt * (4 + g[B.wag] * 7);
    g[B.beat] = pose[B.beat];
    if (!still) {
      g[B.tail] += math.sin(_t * 1.15) * .16;
      g[B.breath] = math.sin(_t * (_move == Move.sleep ? 1.7 : 2.7));
    }
    if (_way case final way?) {
      if (!way.running && _move == null) {
        g.add(const {
          B.cover: 1,
          B.alx: -52,
          B.aly: -104,
          B.arx: 52,
          B.ary: -112,
          B.flx: -5,
          B.frx: 5,
          B.fly: 5,
          B.fry: 2, //
          B.smile: 1,
          B.mouth: .4,
          B.browUp: .4,
          B.earL: .35,
          B.earR: .35,
          B.sy: 1.06,
        });
      }
      g[B.run] = way.running ? 1 : 0;
      g[B.phase] = pose[B.phase] + dt * way.beat;
    }
    for (final b in B.values) {
      if (b == B.swing) continue;
      if (_hard.contains(b)) {
        pose[b] = g[b];
        continue;
      }
      final (pull, brake) = _springs[b] ?? (190, 20);
      var v = _speed[b.index], x = pose[b];
      for (var n = 0; n < 4; n++) {
        v += (pull * (g[b] - x) - brake * v) * dt / 4;
        x += v * dt / 4;
      }
      pose[b] = x;
      _speed[b.index] = v;
    }
    _high = high + _lift;
    turned = turning
        ? _spin + turn
        : turned + (_spin - turned) * math.min(1, dt * 14);
    _trail(dt);
    for (final b in _bits) {
      b
        ..t += dt
        ..x += b.vx * dt
        ..y += b.vy * dt
        ..vy += b.g * dt
        ..turn += b.spin * dt;
    }
    _bits.removeWhere((b) => b.t >= b.life);
  }

  /// He reaches for it and knocks with his paw.
  void _show(Offset it, Pose g) {
    final from = at + Offset(0, -_high - 64 * size);
    final way = math.atan2(it.dy - from.dy, (it.dx - from.dx) * flip);
    final knock = math.max(0.0, math.sin(_t * 6.5)), far = 50 + 14 * knock;
    final ahead = math.cos(way) >= 0;
    g
      ..[ahead ? B.arx : B.alx] = (ahead ? 25 : -25) + math.cos(way) * far
      ..[ahead ? B.ary : B.aly] = -64 + math.sin(way) * far
      ..[B.lean] = (math.cos(way) * .2).clamp(-.2, .2);
    if (knock > .75) {
      _tapping = (
        pose[ahead ? B.arx : B.alx],
        pose[ahead ? B.ary : B.aly],
        way,
      );
    }
  }

  void _see(double dt, Pose g, bool idle) {
    if (look case final it? when _move == null || _watching.contains(_move)) {
      final h = head,
          dx = (it.dx - h.dx) * flip / size,
          dy = (it.dy - h.dy) / size;
      g
        ..[B.lx] = (dx / 95).clamp(-1, 1)
        ..[B.ly] = (dy / 95).clamp(-1, 1)
        ..[B.yaw] = (dx / 330).clamp(-.75, .75)
        ..[B.pitch] = (dy / 330).clamp(-.7, .7);
    } else if (idle) {
      _glanceIn -= dt;
      if (_glanceIn < 0) {
        _glanceIn = still ? _any(6, 14) : _any(1, 3.4);
        _glance = _chance() < .45
            ? Offset.zero
            : Offset(_any(-.9, .9), _any(-.5, .45));
      }
      g
        ..[B.lx] = _glance.dx
        ..[B.ly] = _glance.dy
        ..[B.yaw] = _glance.dx * .4
        ..[B.pitch] = _glance.dy * .3;
    }
  }

  /// The tail comes after him, the tip last.
  void _trail(double dt) {
    final now = at.translate(0, -_high);
    final vx = (now.dx - _was.dx) / dt, vy = (now.dy - _was.dy) / dt;
    final ax = ((vx - _vx) / dt).clamp(-9000, 9000),
        ay = ((vy - _vy) / dt).clamp(-9000, 9000);
    _was = now;
    _vx = vx;
    _vy = vy;
    for (var i = 0; i < 7; i++) {
      final o = i * 4,
          f = math.pow(i / 6, 1.4).toDouble(),
          k = 130 - 60 * f,
          most = 58 * f + .01;
      for (var n = 0; n < 3; n++) {
        _lag[o + 2] +=
            (-k * _lag[o] - 9.5 * _lag[o + 2] - ax * flip * f * .9) * dt / 3;
        _lag[o + 3] +=
            (-k * _lag[o + 1] - 9.5 * _lag[o + 3] - ay * f * .75) * dt / 3;
        _lag[o] = (_lag[o] + _lag[o + 2] * dt / 3).clamp(-most, most);
        _lag[o + 1] = (_lag[o + 1] + _lag[o + 3] * dt / 3).clamp(-most, most);
      }
    }
    final sway = still ? 0.0 : math.sin(_t * 2) * .04;
    pose[B.swing] +=
        ((-vx * flip / 500).clamp(-.8, .8) + sway - pose[B.swing]) *
        math.min(1, dt * 7);
  }

  void _walk(double dt) {
    final way = _way;
    if (way == null) return;
    if (way.legs.isEmpty) {
      _way = null;
      _spin = 0;
      _lift = 0;
      sitting = way.sit;
      way.done.complete(true);
      return;
    }
    final leg = way.legs.first;
    if (way.from == null) {
      way
        ..from = at
        ..t = 0;
      final d = leg.to - at, far = d.distance;
      if (leg.how == Gait.hop) {
        way
          ..running = false
          ..beat = 0
          ..seconds = (far / 430).clamp(.36, .72)
          ..top = leg.top ?? (far * .32).clamp(26, 90);
      } else {
        way
          ..running = true
          ..seconds = math.max(.12, far / way.speed)
          ..beat = math.min(24, way.speed / 13);
      }
      if (leg.how == Gait.climb) {
        flip = (d.dy > 0) == leg.leftWall ? 1 : -1;
        _spin = leg.leftWall ? math.pi / 2 : -math.pi / 2;
      } else {
        // His tail stays behind him, running and jumping.
        if (d.dx.abs() > 3) flip = (d.dx > 0) == way.running ? 1 : -1;
        _spin = 0;
      }
      sitting = false;
    }
    way.t += dt;
    final k = math.min(1.0, way.t / way.seconds);
    at = Offset.lerp(way.from, leg.to, k)!;
    _lift = leg.how == Gait.hop ? way.top * 4 * k * (1 - k) : 0;
    if (leg.how == Gait.hop && _move == null) {
      pose[B.sy] += ((k < .15 ? .86 : 1.07) - pose[B.sy]) * .3;
    }
    if (k < 1) return;
    _lift = 0;
    if (leg.how == Gait.hop) {
      pose
        ..[B.sy] = .8
        ..[B.sx] = 1.12;
      scatter(Bit.dust, 2, 0, -2);
    }
    way
      ..legs.removeAt(0)
      ..from = null;
    if (leg.how == Gait.run &&
        (way.legs.isEmpty || way.legs.first.how != Gait.run)) {
      flip = -flip;
    }
    if (way.legs.isEmpty) way.sit = leg.sit;
  }

  // ---------------------------------------------------------------- hearts and stars

  void _throwBits(Move move, double from, double to) {
    bool at(double s) => from < s && to >= s;
    bool every(double s) => (to / s).floor() != (from / s).floor();
    switch (move) {
      case Move.pet when every(.55):
        scatter(Bit.heart, 1, 0, -168);
      case Move.love || Move.hug when every(.4):
        scatter(Bit.heart, 1, 0, -160);
      case Move.flip when at(.95):
        scatter(Bit.paper, 14, 0, -120);
      case Move.aha when at(.15):
        scatter(Bit.star, 5, 20, -160);
      case Move.sleep when every(1.6):
        scatter(Bit.z, 1, 34, -128);
      case Move.dance when every(.4):
        scatter(Bit.note, 1, 0, -170);
      case Move.eat when every(.18) && to > .5 && to < 1.5:
        scatter(Bit.crumb, 1, 0, -88);
      case Move.land when at(.02):
        scatter(Bit.dust, 2, -30, -4);
        scatter(Bit.dust, 2, 30, -4);
      case Move.boop when at(1):
        scatter(Bit.crumb, 3, 0, -100);
      case Move.clap when every(.5):
        scatter(Bit.star, 1, 0, -150);
      default:
    }
  }

  static const _colours = [
    Fur.gold,
    Fur.heart,
    Color(0xFF1F9D6B),
    Color(0xFF3FA9C9),
    Color(0xFF7A5BB5),
  ];

  void scatter(Bit kind, int count, double dx, double dy) {
    if (still && kind != Bit.heart) return;
    for (var i = 0; i < count; i++) {
      final x = at.dx + (dx + _any(-26, 26)) * size,
          y = at.dy - _high + (dy + _any(-16, 16)) * size;
      final (vx, vy, g) = switch (kind) {
        Bit.paper => (_any(-190, 190), _any(-330, -150), 420.0),
        Bit.dust => ((dx < 0 ? -1 : 1) * _any(30, 80), _any(-26, -6), 0.0),
        Bit.z => (_any(-46, 46), -26.0, -10.0),
        Bit.heart || Bit.note => (_any(-46, 46), _any(-120, -60), -10.0),
        _ => (_any(-46, 46), _any(-120, -60), 260.0),
      };
      final life = switch (kind) {
        Bit.z => 2.2,
        Bit.dust => .5,
        _ => _any(.8, 1.3),
      };
      _bits.add(
        _Bit(
          kind,
          x,
          y,
          vx,
          vy,
          g,
          life,
          _any(-.5, .5),
          _any(-4, 4),
          _any(.75, 1.25) * size,
          _colours[i % 5],
        ),
      );
    }
  }

  // ---------------------------------------------------------------- the picture

  void paint(Canvas canvas) {
    canvas
      ..save()
      ..translate(at.dx, at.dy - _high)
      ..scale(flip * size, size);
    final climbing = _way != null && _spin != 0;
    drawChiku(
      canvas,
      pose,
      dress: dress,
      lag: _lag,
      turn: turned * flip,
      above: sitting || climbing || !onGround ? null : _high / size,
      tapping: _tapping,
    );
    canvas.restore();
    for (final b in _bits) {
      _paintBit(canvas, b);
    }
  }

  void _paintBit(Canvas canvas, _Bit b) {
    final k = b.t / b.life;
    final pen = ChikuPen(canvas)
      ..alpha = (k < .15 ? k / .15 : 1 - math.max(0, (k - .6) / .4)).toDouble();
    canvas
      ..save()
      ..translate(b.x, b.y);
    switch (b.kind) {
      case Bit.heart:
        pen.heart(0, 0, 11 * b.size, Fur.heart);
      case Bit.z:
        final s = (9 + 9 * k) * size.clamp(.6, 1.4);
        pen.stroke(
          Path()
            ..moveTo(0, -s)
            ..lineTo(s * .8, -s)
            ..lineTo(0, 0)
            ..lineTo(s * .8, 0),
          s * .24,
          const Color(0xFF5D7F88),
        );
      case Bit.note:
        final s = b.size;
        pen
          ..oval(0, 0, 5 * s, 3.8 * s, b.colour, -.35)
          ..line([4.4 * s, -1 * s, 4.4 * s, -17 * s], 2 * s, b.colour)
          ..line(
            [4.4 * s, -17 * s, 10 * s, -14 * s, 10 * s, -9 * s],
            2.2 * s,
            b.colour,
          );
      case Bit.star:
        canvas.rotate(b.turn);
        final star = Path();
        for (var i = 0; i < 8; i++) {
          final r = (i.isOdd ? 3.2 : 10) * b.size, a = i * math.pi / 4;
          i == 0
              ? star.moveTo(r, 0)
              : star.lineTo(math.cos(a) * r, math.sin(a) * r);
        }
        pen.shape(star..close(), Fur.gold);
      case Bit.paper:
        canvas.rotate(b.turn);
        pen.block(
          -4 * b.size,
          -6 * b.size,
          8 * b.size,
          12 * b.size * math.cos(b.t * 7).abs(),
          b.colour,
        );
      case Bit.crumb:
        pen.oval(0, 0, 2.6 * b.size, 2.2 * b.size, Fur.nut2);
      case Bit.dust:
        pen.oval(
          0,
          0,
          6 * b.size * (1 + k),
          4.5 * b.size * (1 + k),
          const Color(0x52789696),
        );
    }
    canvas.restore();
  }

  // ---------------------------------------------------------------- rest

  /// Nothing moves: the next picture would be the same as this one.
  bool get resting {
    if (!still ||
        _move != null ||
        _way != null ||
        point != null ||
        _bits.isNotEmpty ||
        _blink >= 0) {
      return false;
    }
    for (final b in B.values) {
      if (b == B.beat || b == B.swing) continue;
      if (_speed[b.index].abs() > .01 || (pose[b] - _want[b]).abs() > .003) {
        return false;
      }
    }
    for (var i = 0; i < _lag.length; i++) {
      if (_lag[i].abs() > .3) return false;
    }
    return pose[B.swing].abs() < .01;
  }

  /// After so many seconds he blinks or looks elsewhere.
  double get restsFor =>
      math.max(.05, math.min(_blinkIn, look == null ? _glanceIn : _blinkIn));

  /// Time that went by without a picture.
  void slept(double seconds) {
    _blinkIn -= seconds;
    _glanceIn -= seconds;
    _t += seconds;
  }
}
