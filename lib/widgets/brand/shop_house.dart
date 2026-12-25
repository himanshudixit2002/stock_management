import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../config/shop_rooms.dart';
import '../../config/theme.dart';
import 'toy_block.dart';
import 'toy_pen.dart';

/// The shop cut open like a doll's house: who may go into which room.
///
/// A room with the light on is theirs, a dark one is not, and one in half light
/// is theirs in parts. A tap switches the light. Nothing has to be read to know
/// whether somebody gets to the cupboard with the money.
class ShopHouse extends StatelessWidget {
  const ShopHouse({
    super.key,
    required this.rooms,
    required this.lightOf,
    this.onTap,
    this.name = '',
  });

  /// The rooms this shop has: a shop that repairs nothing has no bench.
  final List<ShopRoom> rooms;
  final RoomLight Function(ShopRoom room) lightOf;

  /// Null while nothing here can be changed.
  final ValueChanged<ShopRoom>? onTap;

  /// Whoever stands at the door.
  final String name;

  /// From the top. The cupboard is under the roof, where the owner keeps it, and
  /// goods and customers come in below.
  static const List<List<String>> _floors = [
    ['cupboard', 'eraser'],
    ['prices', 'khata', 'buying'],
    ['counter', 'godown', 'bench'],
  ];

  @override
  Widget build(BuildContext context) {
    final byId = {for (final room in rooms) room.id: room};
    final floors = [
      for (final floor in _floors) [for (final id in floor) ?byId[id]],
    ].where((floor) => floor.isNotEmpty).toList();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: LayoutBuilder(
          builder: (context, house) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AspectRatio(
                aspectRatio: 320 / 40,
                child: CustomPaint(painter: _RoofPainter()),
              ),
              Container(
                color: _beam,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                padding: const EdgeInsets.fromLTRB(5, 5, 5, 0),
                child: Column(
                  children: [
                    for (final (i, floor) in floors.indexed)
                      _floor(
                        floor,
                        width: house.maxWidth - 26,
                        ground: i == floors.length - 1,
                      ),
                  ],
                ),
              ),
              // The step in front of it.
              Container(
                height: 9,
                decoration: BoxDecoration(
                  color: AppTheme.marigoldDeep,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _floor(
    List<ShopRoom> floor, {
    required double width,
    required bool ground,
  }) {
    final each =
        (width - (ground ? _doorWidth + 5 : 0) - 5 * (floor.length - 1)) /
        floor.length;
    final letters = math.min(1.5, (each - 9) / _longestWord(floor));
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 5,
          children: [
            if (ground) _Door(name: name),
            for (final room in floor)
              Expanded(
                child: _Room(
                  room: room,
                  light: lightOf(room),
                  high: width > 390 ? 88 : 64,
                  letters: letters,
                  onTap: onTap == null ? null : () => onTap!(room),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const double _doorWidth = 46;
final TextStyle _nameStyle = AppTheme.display(13.5, height: 1.15);

/// How wide the longest word of any of [rooms] is, with letters as they are.
double _longestWord(List<ShopRoom> rooms) {
  var widest = 1.0;
  final painter = TextPainter(textDirection: TextDirection.ltr);
  for (final room in rooms) {
    for (final word in room.name.split(' ')) {
      painter
        ..text = TextSpan(text: word, style: _nameStyle)
        ..layout();
      widest = math.max(widest, painter.width);
    }
  }
  painter.dispose();
  return widest;
}

const Color _beam = AppTheme.marigoldFoot;
const Color _night = Color(0xFF0C3F4C);
const Color _nightLine = Color(0xFF1B5664);
const Color _wall = Color(0xFFFFEFCF);

class _Room extends StatefulWidget {
  const _Room({
    required this.room,
    required this.light,
    required this.high,
    required this.letters,
    this.onTap,
  });

  final ShopRoom room;
  final RoomLight light;

  /// How high its picture is.
  final double high;

  /// How much bigger its name may be, so that no word is cut in two.
  final double letters;
  final VoidCallback? onTap;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  bool _over = false;

  double get _bright => switch (widget.light) {
    RoomLight.on => 1,
    RoomLight.half => .56,
    RoomLight.off => 0,
  };

  @override
  Widget build(BuildContext context) {
    final room = widget.room;
    final letters = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: widget.letters);
    final words = switch (widget.light) {
      RoomLight.on => 'open',
      RoomLight.half => 'some things',
      RoomLight.off => 'closed',
    };
    return Semantics(
      button: widget.onTap != null,
      toggled: widget.onTap == null ? null : widget.light == RoomLight.on,
      label: '${room.name}: $words. ${room.line}.',
      excludeSemantics: true,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: widget.onTap == null
            ? MouseCursor.defer
            : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _over = widget.onTap != null),
        onExit: (_) => setState(() => _over = false),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: _bright),
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          builder: (context, bright, child) => Material(
            color: Color.lerp(_over ? _nightLine : _night, _wall, bright),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onTap == null
                  ? null
                  : () {
                      HapticFeedback.selectionClick();
                      widget.onTap!();
                    },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    // As high in a narrow room, so that a row stays a row.
                    SizedBox(
                      height: widget.high,
                      child: FittedBox(
                        child: SizedBox(
                          width: 120,
                          height: 84,
                          child: CustomPaint(
                            painter: RoomPainter(room.id, bright),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      room.name,
                      textAlign: TextAlign.center,
                      textScaler: letters,
                      style: _nameStyle.copyWith(
                        color: Color.lerp(
                          AppTheme.cream,
                          AppTheme.toyInk,
                          bright < .3 ? 0 : 1,
                        ),
                      ),
                    ),
                    if (widget.light == RoomLight.half)
                      Text(
                        'some things',
                        textAlign: TextAlign.center,
                        textScaler: letters,
                        style: const TextStyle(
                          fontSize: 11.5,
                          height: 1.25,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.toyInk,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The way in, with whoever holds the key.
class _Door extends StatelessWidget {
  const _Door({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _doorWidth,
    child: Stack(
      alignment: Alignment.bottomCenter,
      children: [
        const Positioned.fill(child: CustomPaint(painter: _DoorPainter())),
        if (name.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: LetterBlock(name, size: 32),
          ),
      ],
    ),
  );
}

class _DoorPainter extends CustomPainter {
  const _DoorPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    final pen = ToyPen(canvas)..rect(0, 0, w, h, AppTheme.peacockLit);
    // The shutter, rolled up to let them in.
    for (var y = 0.0; y < h * .3; y += 7) {
      pen
        ..rect(0, y, w, 7, AppTheme.creamShade)
        ..rect(0, y + 5, w, 2, const Color(0xFFCFBB90));
    }
    pen
      ..rect(0, h * .3, w, 4, AppTheme.marigoldDeep)
      ..rect(0, h - 5, w, 5, AppTheme.sceneFloor);
  }

  @override
  bool shouldRepaint(_DoorPainter old) => false;
}

/// Tiles, and a board in the middle.
class _RoofPainter extends CustomPainter {
  const _RoofPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320);
    final pen = ToyPen(canvas)
      ..path('M26 0h268l26 40H0z', AppTheme.rani)
      ..path('M0 34h320v6H0z', const Color(0xFFA9254A));
    for (var i = 0; i < 9; i++) {
      final top = 40 + i * 30.0;
      final foot = 16 + i * 36.0;
      pen.line('M$top 0L$foot 34', const Color(0xFFC02F52), 2);
    }
  }

  @override
  bool shouldRepaint(_RoofPainter old) => false;
}

/// The same house, so small that only its windows say something. Stands in the
/// list of people, where one house can be compared with the next.
class TinyHouse extends StatelessWidget {
  const TinyHouse({
    super.key,
    required this.rooms,
    required this.lightOf,
    this.scale = 1,
  });

  final List<ShopRoom> rooms;
  final RoomLight Function(ShopRoom room) lightOf;
  final double scale;

  static const Size size = Size(62, 52);

  @override
  Widget build(BuildContext context) {
    final byId = {for (final room in rooms) room.id: room};
    final lit = [
      for (final room in rooms)
        if (lightOf(room) == RoomLight.on) room.name,
    ];
    return Semantics(
      image: true,
      label: lit.isEmpty
          ? 'No room is open'
          : lit.length == rooms.length
          ? 'Every room is open'
          : 'Open: ${lit.join(', ')}',
      child: CustomPaint(
        size: size * scale,
        painter: _TinyHousePainter([
          for (final floor in ShopHouse._floors)
            [
              for (final id in floor)
                if (byId[id] case final room?) lightOf(room),
            ],
        ]),
      ),
    );
  }
}

class _TinyHousePainter extends CustomPainter {
  const _TinyHousePainter(this.floors);

  final List<List<RoomLight>> floors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 62);
    final pen = ToyPen(canvas)
      ..path('M7 0h48l7 11H0z', AppTheme.rani)
      ..rect(3, 11, 56, 39, _beam)
      ..rect(0, 49, 62, 3, AppTheme.marigoldDeep, 1.5);
    final shown = floors.where((floor) => floor.isNotEmpty).toList();
    final height = (39 - 2.0 * (shown.length + 1)) / shown.length;
    for (final (row, floor) in shown.indexed) {
      final width = (56 - 2.0 * (floor.length + 1)) / floor.length;
      for (final (at, light) in floor.indexed) {
        pen.rect(
          5 + at * (width + 2),
          13 + row * (height + 2),
          width,
          height,
          switch (light) {
            RoomLight.on => _wall,
            RoomLight.half => Color.lerp(_night, _wall, .5)!,
            RoomLight.off => _night,
          },
          1,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TinyHousePainter old) =>
      old.floors.length != floors.length ||
      old.floors.indexed.any((f) {
        final (i, lights) = f;
        return lights.length != floors[i].length ||
            lights.indexed.any((l) => l.$2 != floors[i][l.$1]);
      });
}

/// One room by itself, for the picture of a job.
class RoomPicture extends StatelessWidget {
  const RoomPicture(this.id, {super.key, this.width = 120, this.bright = 1});

  /// The id of a [ShopRoom], or 'looks' for a pair of glasses.
  final String id;
  final double width;
  final double bright;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(width, width * 84 / 120),
      painter: RoomPainter(id, bright),
    ),
  );
}

/// What stands in a room, on a floor 120 wide and 84 deep down.
class RoomPainter extends CustomPainter {
  const RoomPainter(this.id, this.bright);

  final String id;

  /// 1 with the light on. In the dark one still sees what it is.
  final double bright;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    final pen = _RoomPen(ToyPen(canvas), bright);
    switch (id) {
      case 'counter':
        _counter(pen);
      case 'godown':
        _godown(pen);
      case 'prices':
        _prices(pen);
      case 'khata':
        _khata(pen);
      case 'buying':
        _buying(pen);
      case 'cupboard':
        _cupboard(pen);
      case 'eraser':
        _eraser(pen);
      case 'bench':
        _bench(pen);
      case 'looks':
        _glasses(pen);
    }
  }

  /// The table, the cash box with a note looking out, and a bill.
  static void _counter(_RoomPen p) => p
    ..rect(24, 12, 24, 14, const Color(0xFF9ADCC0), 1)
    ..dot(36, 19, 3.5, AppTheme.leaf)
    ..rect(14, 20, 44, 22, AppTheme.leaf, 4)
    ..rect(24, 25, 24, 4, AppTheme.toyInk, 2)
    ..path('M72 6h24v32l-4-3-4 3-4-3-4 3-4-3-4 3z', const Color(0xFFFFFFFF))
    ..line('M77 13h14M77 19h14M77 25h8', const Color(0xFF9DB4BA), 2)
    ..rect(66, 32, 38, 10, AppTheme.rani, 3)
    ..rect(4, 42, 112, 10, AppTheme.marigoldDeep, 3)
    ..rect(9, 52, 102, 32, AppTheme.peacockLit)
    ..line('M35 56v24M60 56v24M85 56v24', AppTheme.peacock, 2.5);

  /// Two shelves with cartons, and a sack.
  static void _godown(_RoomPen p) => p
    ..rect(20, 12, 28, 24, AppTheme.marigold, 3)
    ..rect(30, 12, 8, 24, AppTheme.marigoldDeep)
    ..rect(52, 20, 18, 16, AppTheme.rani, 3)
    ..rect(74, 8, 28, 28, AppTheme.sky, 3)
    ..rect(84, 8, 8, 10, const Color(0xFFFFFFFF))
    ..rect(18, 50, 36, 26, AppTheme.marigoldDeep, 3)
    ..rect(31, 50, 9, 26, const Color(0xFFC96206))
    ..path(
      'M64 52c4 3 28 3 32 0l2 3c5 7 6 14 5 21H57c-1-7 0-14 5-21z',
      const Color(0xFFE2C48A),
    )
    ..line('M66 56c6 3 22 3 28 0', AppTheme.rani, 3)
    ..rect(8, 36, 104, 6, AppTheme.peacockLit)
    ..rect(8, 76, 104, 6, AppTheme.peacockLit)
    ..rect(4, 4, 7, 80, AppTheme.toyInk, 3)
    ..rect(109, 4, 7, 80, AppTheme.toyInk, 3);

  /// Three tags on a string, with the sign of the rupee.
  static void _prices(_RoomPen p) {
    p.line('M2 14C34 26 86 26 118 14', AppTheme.marigoldFoot, 3);
    for (final (x, y, color) in const [
      (8.0, 24.0, AppTheme.rani),
      (45.0, 29.0, AppTheme.leaf),
      (82.0, 24.0, AppTheme.marigoldDeep),
    ]) {
      p
        ..line('M${x + 15} ${y - 5}v8', AppTheme.marigoldFoot, 2)
        ..path(
          'M$x ${y + 11}l9-10h12l9 10v31a4 4 0 0 1-4 4H${x + 4}'
          'a4 4 0 0 1-4-4z',
          color,
        )
        ..dot(x + 15, y + 8, 2.6, _wall)
        ..line(
          'M${x + 9} ${y + 18}h13M${x + 9} ${y + 24}h13'
          'M${x + 9} ${y + 18}h3c8 0 8 12 0 12h-3l10 10',
          AppTheme.cream,
          2.6,
        );
    }
  }

  /// The red book, open, with ruled lines.
  static void _khata(_RoomPen p) => p
    ..rect(8, 24, 104, 54, AppTheme.rani, 6)
    ..path('M14 28c15-5 32-4 46 3v44c-14-6-31-7-46-3z', AppTheme.cream)
    ..path('M106 28c-15-5-32-4-46 3v44c14-6 31-7 46-3z', AppTheme.cream)
    ..line('M60 31v44', AppTheme.creamShade, 2.5)
    ..line(
      'M21 40c10-2 20-2 32 2M21 49c10-2 20-2 32 2M21 58c10-2 20-2 32 2',
      AppTheme.sky,
      2.4,
    )
    ..line('M99 40c-10-2-20-2-32 2M99 49c-10-2-20-2-32 2', AppTheme.sky, 2.4)
    ..line('M99 58c-6-1-11-1-16-.5', AppTheme.rani, 3)
    ..path('M86 20l22-16 6 8-22 16-10 3z', AppTheme.marigold)
    ..path('M82 31l4-11 6 8z', AppTheme.toyInk);

  /// The tempo that brings the goods.
  static void _buying(_RoomPen p) => p
    ..rect(22, 14, 22, 16, AppTheme.rani, 2)
    ..rect(47, 8, 20, 22, AppTheme.leaf, 2)
    ..rect(10, 28, 64, 36, AppTheme.marigold, 4)
    ..line('M26 32v28M42 32v28M58 32v28', AppTheme.marigoldDeep, 2.5)
    ..path('M74 32h15c11 0 19 13 19 24v8H74z', AppTheme.peacockLit)
    ..path('M80 38h8c7 0 11 6 13 12H80z', const Color(0xFFD9F1F7))
    ..rect(8, 62, 102, 6, AppTheme.toyInk, 3)
    ..dot(30, 70, 11, AppTheme.toyInk)
    ..dot(30, 70, 4.5, AppTheme.cream)
    ..dot(88, 70, 11, AppTheme.toyInk)
    ..dot(88, 70, 4.5, AppTheme.cream);

  /// The steel cupboard. Its doors stand open when the light is on.
  static void _cupboard(_RoomPen p) {
    const steel = Color(0xFF7DA7B4);
    const steelFoot = Color(0xFF5D8593);
    p
      ..rect(28, 2, 64, 80, steelFoot, 4)
      ..rect(28, 2, 64, 76, steel, 4)
      ..rect(33, 8, 54, 64, AppTheme.toyInk)
      ..rect(33, 38, 54, 4, steelFoot);
    // Coins above, and a paper that goes up below.
    for (final (x, count) in const [(44.0, 3), (58.0, 5), (73.0, 4)]) {
      for (var i = 0; i < count; i++) {
        p.oval(x, 35.0 - i * 4, 6.5, 2.8, AppTheme.marigoldDeep);
        p.oval(x, 34.0 - i * 4, 6.5, 2.8, AppTheme.marigold);
      }
    }
    p
      ..rect(40, 46, 40, 26, AppTheme.cream, 2)
      ..rect(45, 62, 6, 7, AppTheme.sky)
      ..rect(54, 57, 6, 12, AppTheme.leaf)
      ..rect(63, 51, 6, 18, AppTheme.rani);
    final shut = 27.0 * (1 - p.bright);
    if (shut > 1) {
      p
        ..rect(33, 8, shut, 64, steel)
        ..rect(87 - shut, 8, shut, 64, steel);
      if (shut > 20) {
        p
          ..line('M60 10v60', steelFoot, 2)
          ..rect(53, 34, 14, 12, AppTheme.marigold, 3)
          ..line('M56 34v-4a4 4 0 0 1 8 0v4', AppTheme.marigoldDeep, 3);
      }
    }
    final open = 13 * p.bright;
    if (open > 1) {
      p
        ..path('M28 8l${-open} 5v62l$open-3z', steel)
        ..path('M92 8l$open 5v62l${-open}-3z', steel);
    }
  }

  /// A bill with a line rubbed out.
  static void _eraser(_RoomPen p) => p
    ..rect(16, 8, 62, 72, AppTheme.creamShade, 4)
    ..rect(16, 6, 62, 71, const Color(0xFFFFFFFF), 4)
    ..line('M25 19h42M25 30h42M25 63h26', const Color(0xFF9DB4BA), 3.4)
    ..line('M25 41h10M25 52h7', const Color(0xFF9DB4BA), 3.4)
    ..line('M42 41h26M40 52h18', const Color(0xFFE6ECEE), 3.4)
    ..path('M56 47l32-18 15 25-32 18z', AppTheme.sky)
    ..path('M56 47l12-7 15 25-12 7z', AppTheme.rani)
    ..dot(48, 60, 2, AppTheme.rani)
    ..dot(55, 68, 1.6, AppTheme.rani)
    ..dot(42, 69, 1.4, AppTheme.rani);

  /// A radio on the bench, open for the spanner.
  static void _bench(_RoomPen p) => p
    ..rect(14, 26, 50, 30, AppTheme.rani, 5)
    ..line('M24 26L44 10', AppTheme.toyInk, 3)
    ..dot(29, 41, 9, AppTheme.cream)
    ..dot(29, 41, 4, AppTheme.toyInk)
    ..rect(44, 34, 14, 5, AppTheme.cream, 2)
    ..rect(44, 44, 14, 5, AppTheme.cream, 2)
    ..line('M78 52l18-26', AppTheme.peacockLit, 8)
    ..path(
      'M90 22a11 11 0 0 1 16-10l-8 7 5 7 9-5a11 11 0 0 1-16 9z',
      AppTheme.peacockLit,
    )
    ..rect(4, 56, 112, 9, AppTheme.marigoldDeep, 3)
    ..rect(14, 65, 10, 19, AppTheme.marigoldFoot)
    ..rect(96, 65, 10, 19, AppTheme.marigoldFoot);

  static void _glasses(_RoomPen p) => p
    ..dot(36, 48, 21, AppTheme.toyInk)
    ..dot(84, 48, 21, AppTheme.toyInk)
    ..dot(36, 48, 15, const Color(0xFFD9F1F7))
    ..dot(84, 48, 15, const Color(0xFFD9F1F7))
    ..line('M55 44c3-5 7-5 10 0', AppTheme.toyInk, 5)
    ..line('M16 42L6 30M104 42l10-12', AppTheme.toyInk, 5)
    ..line('M29 46a9 9 0 0 1 8-7M77 46a9 9 0 0 1 8-7', _white, 3);

  static const _white = Color(0xFFFFFFFF);

  @override
  bool shouldRepaint(RoomPainter old) => old.id != id || old.bright != bright;
}

/// A [ToyPen] in a room with more or less light.
class _RoomPen {
  const _RoomPen(this._pen, this.bright);

  final ToyPen _pen;
  final double bright;

  Color _seen(Color color) {
    // In the dark all things have nearly one colour, only lighter or not.
    final grey = Color.lerp(
      _night,
      const Color(0xFF3F7785),
      math.min(1, .25 + color.computeLuminance() * .9),
    )!;
    return Color.lerp(grey, color, bright)!;
  }

  void path(String d, Color color) => _pen.path(d, _seen(color));
  void line(String d, Color color, double width) =>
      _pen.line(d, _seen(color), width);
  void rect(
    double x,
    double y,
    double w,
    double h,
    Color color, [
    double r = 0,
  ]) => _pen.rect(x, y, w, h, _seen(color), r);
  void dot(double x, double y, double r, Color color) =>
      _pen.dot(x, y, r, _seen(color));
  void oval(double x, double y, double rx, double ry, Color color) =>
      _pen.oval(x, y, rx, ry, _seen(color));
}
