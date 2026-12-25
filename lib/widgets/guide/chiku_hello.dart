import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../guide/guide.dart';
import '../chiku/chiku.dart';
import '../chiku/chiku_drawing.dart';
import 'guide_layer.dart' show Greeting;
import 'guide_say.dart';

/// His one hello, on the first day.
///
/// His round door stands large over the page. A parcel comes, two ears look out of
/// it, two eyes, and out he pops: whoever needs help can ask him. Then the door
/// flies to its place, so that everybody has seen where he lives. The app says
/// nothing else by itself.
class ChikuHello extends StatefulWidget {
  const ChikuHello({
    super.key,
    required this.tongue,
    required this.door,
    required this.onOver,
  });

  final GuideTongue tongue;

  /// Where his door is on the page. Null when it has none.
  final Rect? Function() door;

  /// `seen` when somebody touched it. Then it does not come again.
  final void Function({required bool seen}) onOver;

  static const hello = Say("Hello! I'm Chiku.", 'Namaste! Main Chiku hoon.');
  static const help = Say(
    'Need any help? Just ask me.',
    'Kuch bhi poochhna ho, mujhse poochhiye.',
  );
  static const okay = Say('Okay', 'Theek hai');

  @override
  State<ChikuHello> createState() => ChikuHelloState();
}

enum _Act { arrives, speaks, leaves }

class ChikuHelloState extends State<ChikuHello>
    with SingleTickerProviderStateMixin
    implements Greeting {
  /// He lives in a room of his own: his door is a circle of 100 around the middle.
  final Chiku _him = Chiku(at: const Offset(0, 50), size: .62, whims: false)
    ..onGround = false;
  late final Ticker _ticker = createTicker(_tick);
  final _stage = GlobalKey();
  final _place = GlobalKey();
  final _paper = <_Paper>[];
  final _dice = math.Random();

  Duration _last = Duration.zero;
  bool _still = false;
  _Act _act = _Act.arrives;
  double _t = 0;
  int _next = 0;

  /// 0 is nothing yet, 1 as large as it gets.
  double _grown = 0;

  /// The parcel: how far over the floor, how open, and how it shakes.
  double _high = 260, _falls = 0, _open = 0, _shakes = 0;
  bool _opens = false;

  /// How far he looks out of it.
  double _out = 0, _outTo = 0;
  double _rays = 0;

  /// Which of the three lines can be read, and the button after them.
  int _said = 0;

  /// On his way to the small door.
  double _flown = 0;
  Rect? _from, _to;
  bool _seen = false;

  /// So long he waits for somebody.
  static const _patience = 40.0;
  static const _pops = 3.2;

  late final List<(double, VoidCallback)> _cues = [
    (.35, () => _falls = 1),
    (1.05, () => _shakes = .45),
    (
      1.5,
      () {
        _high = 0;
        _falls = 0;
        _shakes = 0;
        _opens = true;
        _outTo = .42;
      },
    ),
    (1.95, () => _outTo = .74),
    (2.1, () => _him.look = const Offset(-300, -80)),
    (2.45, () => _him.look = const Offset(300, -80)),
    (2.8, () => _him.look = const Offset(0, 40)),
    (3.05, () => _outTo = .5),
    (_pops, _pop),
    (_pops + .3, () => _him.play(Move.hello)),
    (_pops + .5, () => setState(() => _said = 2)),
    (_pops + .95, () => setState(() => _said = 3)),
    (
      _pops + 1.3,
      () => setState(() {
        _said = 4;
        _act = _Act.speaks;
      }),
    ),
    (_pops + 4, () => _him.look = null),
    (_pops + 4.2, () => _him.whims = true),
    (_patience, () => _leave(seen: false)),
  ];

  void _pop() {
    unawaited(HapticFeedback.lightImpact());
    _outTo = 1;
    _him
      ..mood = Mood.happy
      ..look = const Offset(0, 60);
    for (var i = 0; i < 26; i++) {
      _paper.add(_Paper(_dice, i));
    }
    setState(() => _said = 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = reduceMotion(context);
    if (!_still) {
      if (!_ticker.isActive) _ticker.start();
      return;
    }
    // A picture of the moment he looks out and waves.
    _ticker.stop();
    if (_said == 4) return;
    _grown = _open = _out = _outTo = _rays = 1;
    _high = _falls = 0;
    _said = 4;
    _act = _Act.speaks;
    _him
      ..mood = Mood.happy
      ..look = const Offset(0, 60)
      ..play(Move.hello);
    for (var i = 0; i < 16; i++) {
      _him.step(.034);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _him.dispose();
    super.dispose();
  }

  void _tick(Duration now) {
    // On a slow phone he skips pictures, but is never slow himself.
    final seconds = math.min(.1, (now - _last).inMicroseconds / 1e6);
    _last = now;
    if (seconds <= 0) return;
    _t += seconds;
    if (_act != _Act.leaves) {
      while (_next < _cues.length && _t >= _cues[_next].$1) {
        _cues[_next++].$2();
      }
    }
    if (!mounted || _act == _Act.leaves && _flies(seconds)) return;
    _grown = math.min(1, _grown + seconds / .42);
    if (_falls > 0) {
      _falls += 2300 * seconds;
      _high -= _falls * seconds;
      if (_high <= 0) {
        _high = 0;
        // It bounces once.
        _falls = _falls > 420 ? -_falls * .26 : 0;
        unawaited(HapticFeedback.lightImpact());
      }
    } else if (_falls < 0) {
      _falls += 2300 * seconds;
      _high -= _falls * seconds;
      if (_falls == 0) _falls = .01;
    }
    if (_shakes > 0) _shakes -= seconds;
    if (_opens) _open = math.min(1, _open + seconds * 3.6);
    _out += (_outTo - _out) * math.min(1, seconds * 9);
    if (_said > 0) _rays = math.min(1, _rays + seconds * 2.4);
    _him.lift(high: -(1 - _out) * 118 * _him.size);
    for (final bit in _paper) {
      bit.t += seconds;
    }
    _paper.removeWhere((bit) => bit.t > 2.2);
    _him.step(seconds);
  }

  /// The large door becomes the small one. True when he has arrived.
  bool _flies(double seconds) {
    _to = widget.door() ?? _to;
    _flown = math.min(1, _flown + seconds / (_to == null ? .3 : .78));
    if (_flown < 1) return false;
    _ticker.stop();
    widget.onOver(seen: _seen);
    return true;
  }

  /// First he comes out of his parcel, so that the words are never missed. Then he
  /// goes.
  @override
  void touched() {
    switch (_act) {
      case _Act.arrives:
        _t = math.max(_t, _said > 0 ? _pops + 1.3 : _pops);
      case _Act.speaks:
        _leave(seen: true);
      case _Act.leaves:
        _flown = 1;
    }
  }

  void _leave({required bool seen}) {
    if (_act == _Act.leaves) return;
    _seen = seen;
    if (seen) unawaited(HapticFeedback.selectionClick());
    if (_still) return widget.onOver(seen: seen);
    _from = disc;
    _to = widget.door();
    _him
      ..stop()
      ..whims = false
      ..look = null;
    setState(() {
      _act = _Act.leaves;
      _said = 0;
    });
  }

  /// His round door as it is drawn now, on the whole screen.
  Rect? get disc {
    final k = Curves.easeInOutCubic.transform(_flown);
    if ((_from, _to) case (final from?, final to?)) {
      // A bend upwards, as something light flies.
      final middle = Offset.lerp(from.center, to.center, k)!;
      final bend = math.sin(k * math.pi) * -26;
      return Rect.fromCircle(
        center: middle.translate(0, bend),
        radius: from.width / 2 + (to.width - from.width) / 2 * k,
      );
    }
    final box = _place.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final at = box.localToGlobal(Offset.zero) & box.size;
    final large = math.min(150.0, at.shortestSide / 2);
    return Rect.fromCircle(
      center: at.center,
      radius: large * (.6 + .4 * Curves.easeOutCubic.transform(_grown)),
    );
  }

  double get _veil => Curves.easeOut.transform(_grown) * (1 - _flown);

  @override
  Widget build(BuildContext context) {
    final hindi = widget.tongue == GuideTongue.hindi;
    final other = hindi ? GuideTongue.english : GuideTongue.hindi;
    final words = [
      Text(
        ChikuHello.hello.of(widget.tongue),
        textAlign: TextAlign.center,
        style: AppTheme.display(29, color: Colors.white),
      ),
      Text(
        ChikuHello.help.of(widget.tongue),
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: 19,
          height: 1.35,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      Text(
        ChikuHello.help.of(other),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 17, height: 1.35, color: _cream),
      ),
    ];
    final talk = Semantics(
      container: true,
      liveRegion: true,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MergeSemantics(
            child: Column(
              children: [
                for (final (i, line) in words.indexed)
                  Padding(
                    padding: EdgeInsets.only(top: i == 1 ? 12 : i * 3),
                    child: _Comes(
                      isHere: _said > math.min(i + 1, 2),
                      child: line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          _Comes(
            isHere: _said > 3,
            child: FilledButton(
              autofocus: true,
              style: FilledButton.styleFrom(
                minimumSize: const Size(190, 52),
                backgroundColor: AppTheme.marigold,
                foregroundColor: AppTheme.toyInk,
              ),
              onPressed: touched,
              child: Text(ChikuHello.okay.of(widget.tongue)),
            ),
          ),
        ],
      ),
    );
    final place = SizedBox.expand(key: _place);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemBars(true),
      child: Material(
        type: MaterialType.transparency,
        child: FocusScope(
          autofocus: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: touched,
            child: Stack(
              key: _stage,
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _Stage(this)),
                  ),
                ),
                SafeArea(
                  child: LayoutBuilder(
                    builder: (context, room) => Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
                      child: room.maxHeight < 480
                          ? Row(
                              children: [
                                Expanded(child: place),
                                const SizedBox(width: 24),
                                Expanded(
                                  child: SingleChildScrollView(child: talk),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                const Spacer(),
                                Expanded(flex: 12, child: place),
                                const SizedBox(height: 26),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  child: talk,
                                ),
                                const Spacer(flex: 2),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _cream = Color(0xFFFFF3DF);
}

/// A line that rises to its place. A screen reader has it from the beginning.
class _Comes extends StatelessWidget {
  const _Comes({required this.isHere, required this.child});

  final bool isHere;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final time = reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 320);
    return AnimatedSlide(
      offset: isHere ? Offset.zero : const Offset(0, .3),
      duration: time,
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(
        opacity: isHere ? 1 : 0,
        duration: time,
        alwaysIncludeSemantics: true,
        child: child,
      ),
    );
  }
}

/// A piece of coloured paper.
class _Paper {
  _Paper(math.Random dice, int i)
    : x = (dice.nextDouble() - .5) * 60,
      vx = (dice.nextDouble() - .5) * 330,
      vy = -150 - dice.nextDouble() * 230,
      size = 3.4 + dice.nextDouble() * 2.6,
      turn = dice.nextDouble() * 6,
      colour = _colours[i % _colours.length];

  final double x, vx, vy, size, turn;
  final Color colour;
  double t = 0;

  static const _colours = [
    AppTheme.marigold,
    Fur.heart,
    AppTheme.leaf,
    Color(0xFF3FA9C9),
    Color(0xFF7A5BB5),
  ];

  void paint(Canvas canvas) {
    final paint = Paint()
      ..color = colour.withValues(alpha: (2.2 - t).clamp(0, .5) * 2);
    canvas
      ..save()
      // The air holds it back, so it sails more than it falls.
      ..translate(x + vx * t / (1 + t), -30 + vy * t / (1 + t) + 95 * t * t)
      ..rotate(turn + t * 3)
      ..scale(1, math.cos(turn + t * 7).abs())
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: size * 1.5,
            height: size * 2.2,
          ),
          const Radius.circular(1),
        ),
        paint,
      )
      ..restore();
  }
}

class _Stage extends CustomPainter {
  _Stage(this.at) : super(repaint: at._him);

  final ChikuHelloState at;

  static const _floor = 56.0, _wide = 104.0, _tall = 46.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = AppTheme.toyInk.withValues(alpha: .93 * at._veil),
    );
    final disc = at.disc;
    if (disc == null) return;
    final stage = at._stage.currentContext?.findRenderObject();
    final here = stage is RenderBox
        ? disc.shift(-stage.localToGlobal(Offset.zero))
        : disc;
    final k = Curves.easeInOutCubic.transform(at._flown);
    final fades = at._act == _Act.leaves && at._to == null;
    canvas
      ..save()
      ..translate(here.center.dx, here.center.dy)
      ..scale(here.width / 200);
    if (fades) {
      canvas.saveLayer(
        null,
        Paint()..color = Colors.white.withValues(alpha: 1 - at._flown),
      );
    }
    _door(canvas, k);
    if (fades) canvas.restore();
    for (final bit in at._paper) {
      bit.paint(canvas);
    }
    canvas.restore();
  }

  void _door(Canvas canvas, double k) {
    final pen = ChikuPen(canvas)
      // As `ChikuDoor` is drawn, only larger.
      ..oval(0, 3, 100, 100, const Color(0xFFB97B3D))
      ..oval(0, 0, 97, 97, const Color(0xFFE3B878))
      ..oval(0, 0, 86, 86, const Color(0xFFF6E3C4));
    canvas
      ..save()
      ..clipPath(
        Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 86)),
      );
    _sun(canvas, k);
    // The floor and the parcel stay behind when he flies home.
    final down = k * 150;
    canvas
      ..save()
      ..translate(0, down);
    pen
      ..block(-110, _floor, 220, 70, AppTheme.peacock)
      ..block(-110, _floor, 220, 6, const Color(0xFF1C7A8C));
    if (at._high < 240) _parcel(canvas, pen, isFront: false);
    canvas.restore();
    // In his small door only his face is seen, and that very large.
    final him = at._him
      ..size = .62 + (1.434 - .62) * k
      ..at = Offset(0, 50 + (182.7 - 50) * k);
    if (at._opens) {
      canvas
        ..save()
        // Under the parcel's edge its front is in front of him.
        ..clipRect(Rect.fromLTRB(-120, -200, 120, _floor - 8 + down * 2));
      him.paint(canvas);
      canvas.restore();
    }
    canvas
      ..save()
      ..translate(0, down);
    if (at._high < 240) _parcel(canvas, pen, isFront: true);
    canvas
      ..restore()
      ..restore();
  }

  /// Behind him, once he is out.
  void _sun(Canvas canvas, double k) {
    final wide = at._rays * (1 - k);
    if (wide <= 0) return;
    final paint = Paint()..color = const Color(0xFFFFF1D8);
    final far = 130 * Curves.easeOutCubic.transform(wide);
    canvas
      ..save()
      ..translate(0, -14)
      ..rotate(at._still ? .1 : at._t * .16);
    for (var i = 0; i < 10; i++) {
      canvas
        ..drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(far, -far * .16)
            ..lineTo(far, far * .16)
            ..close(),
          paint,
        )
        ..rotate(math.pi / 5);
    }
    canvas.restore();
  }

  void _parcel(Canvas canvas, ChikuPen pen, {required bool isFront}) {
    const w = _wide, h = _tall;
    final shake = at._shakes > 0 && !at._opens
        ? math.sin(at._t * 46) * .045
        : 0.0;
    canvas
      ..save()
      ..translate(0, _floor + 4 - at._high)
      ..rotate(shake);
    if (!isFront) {
      pen.block(-w / 2 + 3, -h, w - 6, h - 6, const Color(0xFF8A5A2B));
      canvas.restore();
      return;
    }
    pen
      ..block(-w / 2, -h, w, h, const Color(0xFFD9A15B), 5)
      ..block(-w / 2, -h * .24, w, h * .24, const Color(0xFFC98F4C), 3)
      ..block(-9, -h, 18, h, AppTheme.marigold)
      ..block(-9, -h * .24, 18, h * .24, const Color(0xFFE8961E))
      ..heart(0, -h * .53, 11, Fur.heart);
    for (final side in const [-1, 1]) {
      canvas
        ..save()
        ..translate(side * w / 2, -h)
        ..rotate(side * at._open * 2.3);
      pen.block(
        side > 0 ? -w / 2 : 0,
        -4,
        w / 2,
        6,
        const Color(0xFFE5B476),
        2,
      );
      canvas.restore();
    }
    // Two paws on the edge.
    final up = ((at._out - .5) * 4).clamp(0.0, 1.0);
    if (at._opens && up > 0 && at._him.move != Move.hello) {
      for (final side in const [-1, 1]) {
        final x = side * w * .3, y = -h - 1 + (1 - up) * 14;
        pen.oval(x, y, 7.6, 6.4, Fur.paw);
        for (final d in const [-2.8, .6, 4.0]) {
          pen.line([x + d - .6, y + 1, x + d - .6, y + 4], 1.4, Fur.dark);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Stage old) => old.at != at;
}

/// "Tap me here, any time." Beside his door, right after the hello.
class ChikuIsHere extends StatelessWidget {
  const ChikuIsHere({super.key, required this.door, required this.tongue});

  final Rect door;
  final GuideTongue tongue;

  static const words = Say(
    'Tap me here, any time.',
    'Yahan dabaiye, kabhi bhi.',
  );

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, room) => Stack(
        children: [
          Positioned.fromRect(
            rect: door.inflate(7),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: reduceMotion(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 2400),
              builder: (context, k, _) => DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.marigold, width: 3),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.marigold.withValues(
                        alpha: .3 * (1 - k) * (.5 - .5 * math.cos(k * 18.85)),
                      ),
                      spreadRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: CustomSingleChildLayout(
              delegate: SayPlace(
                target: door.inflate(7),
                pet: door,
                room: MediaQuery.paddingOf(
                  context,
                ).deflateRect(Offset.zero & room.biggest),
              ),
              child: GuideSay(text: words.of(tongue), target: door.inflate(7)),
            ),
          ),
        ],
      ),
    ),
  );
}
