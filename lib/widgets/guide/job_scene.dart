import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../guide/guide.dart';
import '../brand/toy_pen.dart';
import '../brand/toys.dart';
import '../chiku/chiku.dart';

/// A job as a moving picture with Chiku in it, and the three sentences that go
/// along with it.
class JobPicture {
  const JobPicture(this.lines, this.make);

  final List<Say> lines;
  final JobPlay Function(JobWords words) make;
}

/// What is written in a picture, in the language he speaks and for this shop.
class JobWords {
  const JobWords({
    required this.inStock,
    required this.shop,
    required this.symbol,
  });

  /// "in stock".
  final String inStock;

  /// The name over the door, for a bill.
  final String shop;

  /// "₹".
  final String symbol;
}

/// Plays a [JobPicture] once, and rests on its last picture.
class JobScene extends StatefulWidget {
  const JobScene({
    super.key,
    required this.picture,
    required this.words,
    required this.dress,
    required this.onLine,
    required this.onEnd,
  });

  final JobPicture picture;
  final JobWords words;
  final Dress dress;

  /// Which of the three sentences it is at.
  final ValueChanged<int> onLine;
  final VoidCallback onEnd;

  static const Size size = Size(320, 190);

  @override
  State<JobScene> createState() => _JobSceneState();
}

class _JobSceneState extends State<JobScene>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final JobPlay _play = widget.picture.make(widget.words)
    ..him.dress = widget.dress;
  Duration _last = Duration.zero;
  bool _begun = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    if (reduceMotion(context)) {
      _play.last();
      for (var i = 0; i < 30; i++) {
        _play.him.step(.034);
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onLine(2);
        widget.onEnd();
      });
      return;
    }
    _ticker.start();
    unawaited(
      _play
          .run((line) {
            if (mounted) widget.onLine(line);
          })
          .then((_) {
            if (mounted) widget.onEnd();
          }),
    );
  }

  void _tick(Duration now) {
    final seconds = (now - _last).inMicroseconds / 1e6;
    _last = now;
    if (seconds > 0) _play.step(math.min(.1, seconds));
  }

  @override
  void dispose() {
    _ticker.dispose();
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      child: ColoredBox(
        color: AppTheme.peacock,
        child: AspectRatio(
          aspectRatio: JobScene.size.aspectRatio,
          child: RepaintBoundary(child: CustomPaint(painter: _Scene(_play))),
        ),
      ),
    ),
  );
}

class _Scene extends CustomPainter {
  _Scene(this.play) : super(repaint: play);

  final JobPlay play;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / JobScene.size.width);
    final pen = JobPen(canvas)
      ..rect(0, JobPlay.floor, 320, 30, AppTheme.sceneFloor);
    play.draw(pen);
  }

  @override
  bool shouldRepaint(_Scene old) => old.play != play;
}

/// What happens in a picture. Everything lies on a stage of 320 by 190.
abstract class JobPlay extends ChangeNotifier {
  /// He stands at [x]. With [toRight] what he looks at is on his right, and his
  /// tail out of the way on the left.
  JobPlay(this.words, {required double x, bool toRight = false})
    : him = Chiku(at: Offset(x, floor), size: .42, whims: false)
        ..flip = toRight ? -1 : 1;

  static const floor = 160.0;

  final JobWords words;
  final Chiku him;

  /// Seconds since it began.
  double t = 0;
  bool _gone = false;
  final List<(double, Completer<void>)> _waiting = [];
  final List<JobMotion> _motions = [];

  /// From [from] to wherever it is sent, as something light moves.
  JobMotion motion(double from, {double speed = 9}) {
    final motion = JobMotion(from, speed);
    _motions.add(motion);
    return motion;
  }

  Future<void> after(double seconds) {
    final done = Completer<void>();
    _waiting.add((t + seconds, done));
    return done.future;
  }

  /// Along the floor. Never comes back when the picture has been closed.
  Future<void> goes(double x, {Gait how = Gait.run, double? top}) async {
    await him.go([Leg(Offset(x, floor), how, top: top)], speed: 330);
    if (_gone) await Completer<void>().future;
  }

  @mustCallSuper
  void step(double seconds) {
    t += seconds;
    for (final motion in _motions) {
      motion._step(seconds);
    }
    him.step(seconds);
    for (final wait in [..._waiting]) {
      if (t < wait.$1) continue;
      _waiting.remove(wait);
      wait.$2.complete();
    }
    notifyListeners();
  }

  /// From the first picture to the last. [line] tells which sentence it is at.
  Future<void> run(ValueChanged<int> line);

  /// The last picture, for somebody who has turned movement off.
  void last();

  void draw(JobPen pen);

  @override
  void dispose() {
    _gone = true;
    him
      ..halt()
      ..dispose();
    super.dispose();
  }
}

/// A number on its way.
class JobMotion {
  JobMotion(this.now, this._speed) : to = now;

  double now, to;
  final double _speed;

  void _step(double seconds) =>
      now += (to - now) * math.min(1, seconds * _speed);

  /// At once, for the last picture.
  void set(double x) => now = to = x;
}

/// Draws what the pictures have in common.
class JobPen extends ToyPen {
  JobPen(super.canvas);

  static const _floor = JobPlay.floor;

  /// Where the packs stand on the shelf: three below, two on the board.
  static const places = [
    (230.0, _floor),
    (257.0, _floor),
    (284.0, _floor),
    (230.0, 100.0),
    (257.0, 100.0),
  ];

  /// Two posts and two boards, with [packs] on them.
  void shelf(int packs) {
    rect(224, 62, 5, _floor - 62, AppTheme.creamShade);
    rect(309, 62, 5, _floor - 62, AppTheme.creamShade);
    rect(220, 100, 98, 6, AppTheme.cream);
    rect(220, _floor, 98, 6, AppTheme.cream);
    for (final (x, y) in places.take(packs)) {
      toy('chai', x, y, .28);
    }
  }

  /// [name] stands with its left lower corner at [x], [bottom].
  void toy(String name, double x, double bottom, double scale) {
    final toy = toys[name]!;
    canvas
      ..save()
      ..translate(x, bottom - toy.height * scale)
      ..scale(scale);
    toy.draw(this);
    canvas.restore();
  }

  /// A pack in his hands.
  void carried(Chiku him) => toy(
    'chai',
    him.at.dx - 11 + him.flip * 13,
    him.at.dy - (him.walking ? 34 : 66),
    .26,
  );

  /// The board with how many there are. [pop] is 1 when it has just changed.
  void number(
    int number,
    String under, {
    Color color = AppTheme.toyInk,
    double pop = 0,
    double x = 268,
  }) {
    canvas
      ..save()
      ..translate(x, 31)
      ..scale(1 + pop * .22);
    rect(-43, -23, 86, 46, Colors.white, 12);
    words(
      '$number',
      const Offset(0, -19),
      AppTheme.display(25, height: 1, color: color),
    );
    words(under, const Offset(0, 8), small);
    canvas.restore();
  }

  static const small = TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontSize: 10,
    height: 1,
    color: AppTheme.textTertiary,
  );

  /// One line, with its middle or its left end at [at]. Too long, it is made to fit
  /// in [most].
  void words(
    String text,
    Offset at,
    TextStyle style, {
    bool fromLeft = false,
    double most = double.infinity,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final fit = math.min(1.0, most / math.max(1, painter.width));
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..scale(fit);
    painter
      ..paint(canvas, Offset(fromLeft ? 0 : -painter.width / 2, 0))
      ..dispose();
    canvas.restore();
  }

  /// The name at the top of a bill, in two lines when it is long.
  void title(String text, Offset top, double wide, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: AppTheme.display(12.5, height: 1.05, color: color),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '…',
    )..layout(minWidth: wide, maxWidth: wide);
    painter
      ..paint(canvas, top.translate(-wide / 2, 0))
      ..dispose();
  }

  /// A tick in a round field, as large as [grown] says.
  void tick(double x, double y, double grown) {
    if (grown <= .01) return;
    canvas
      ..save()
      ..translate(x, y)
      ..scale(grown);
    dot(0, 0, 11, AppTheme.leaf);
    line('M-5 0l4 4 7-8', Colors.white, 3);
    canvas.restore();
  }
}
