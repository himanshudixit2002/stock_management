import 'dart:math' as math;
import 'dart:ui';

import '../widgets/chiku/chiku.dart';

/// Where Chiku sits, how he gets there, and where his words stand. Nothing here
/// draws, so every screen size can be tried in a moment.

/// [x] between [least] and [most], and [least] when there is no room between them.
double _keep(double x, double least, double most) =>
    math.max(least, math.min(x, most));

/// From his feet to the tips of his ears, when he is drawn with [size].
double tallOf(double size) => 208 * size;

/// How far he goes to the side without his tail, and how far his tail goes, as a
/// part of how tall he is.
const _body = .3, _tail = .76;

/// What he covers when he stands at [at], [tall] high from his feet to the tips of
/// his ears. [facing] 1 has his tail on the right.
Rect petAt(Offset at, double tall, {required double facing}) {
  final body = tall * _body, tail = tall * _tail;
  return Rect.fromLTRB(
    at.dx - (facing > 0 ? body : tail),
    at.dy - tall,
    at.dx + (facing > 0 ? tail : body),
    at.dy,
  );
}

/// Where his feet are when he shows [target], and whether he sits on it.
///
/// On its upper edge, away from its words, when there is room for him over it.
/// Else beside it, and when there is no room there either, under it.
({Offset at, bool sit}) seatFor(Rect target, Rect room, double tall) {
  final body = tall * _body, tail = tall * _tail;
  // His tail is on the right when he sits. It may not be cut off.
  double inside(double x) => _keep(x, room.left + body, room.right - tail);
  if (target.top - tall >= room.top) {
    final small = target.width < tall * 1.3;
    final x = small ? target.center.dx : target.right - body - 6;
    return (at: Offset(inside(x), target.top), sit: true);
  }
  final level = _keep(target.bottom - 4, room.top + tall, room.bottom);
  // Beside it his tail is on the far side of it.
  if (target.left - tail - 6 >= room.left) {
    return (at: Offset(target.left - body - 6, level), sit: false);
  }
  if (target.right + tail + 6 <= room.right) {
    return (at: Offset(target.right + body + 6, level), sit: false);
  }
  final under = target.bottom + tall + 4;
  return (
    at: Offset(inside(target.right - body), math.min(room.bottom, under)),
    sit: false,
  );
}

/// Along the edges of the page, and never over the middle of it.
List<Leg> wayTo(Offset from, Offset to, Rect room, {bool sit = false}) {
  if ((to - from).distance < 260) return [Leg(to, Gait.hop, sit: sit)];
  final wide = room.width > 700;
  final right =
      wide ||
      room.right - math.min(from.dx, to.dx) <=
          math.max(from.dx, to.dx) - room.left;
  final wall = right ? room.right : room.left, inward = right ? -46.0 : 46.0;
  final top = room.top + math.min(90, room.height / 3);
  final level = _keep(to.dy + 24, top, room.bottom - 30);
  return [
    if ((wall - from.dx).abs() > 200) ...[
      Leg(
        Offset(
          (from.dx + (right ? 90 : -90)).clamp(room.left, room.right),
          room.bottom,
        ),
        Gait.hop,
        top: 40,
      ),
      Leg(Offset(wall + inward, room.bottom), Gait.run),
      Leg(Offset(wall, room.bottom - 60), Gait.hop, top: 30),
    ] else
      Leg(
        Offset(wall, (from.dy + 50).clamp(room.top + 60, room.bottom)),
        Gait.hop,
        top: 30,
      ),
    Leg(Offset(wall, level), Gait.climb, leftWall: !right),
    Leg(to, Gait.hop, sit: sit),
  ];
}

/// So fast that nobody waits for him: about two seconds for the longest way.
double speedFor(Offset from, List<Leg> way, Rect room) {
  var at = from, ground = 0.0, hops = 0.0;
  for (final leg in way) {
    final far = (leg.to - at).distance;
    leg.how == Gait.hop ? hops += (far / 430).clamp(.36, .72) : ground += far;
    at = leg.to;
  }
  final left = math.max(.35, 2.1 - hops);
  return math.max(room.width > 700 ? 1250.0 : 420.0, ground / left);
}

/// Where his words stand: under what he shows, or over it, and never on it or on
/// him. [tail] is where the little point under or over them comes out.
///
/// With [over] they stand over it when they can: under a box to write in the app
/// opens a list of what it [found], which stays free as well. So does what else can
/// be pressed, [others], when there is a place for that near by.
({Rect box, double tail, bool above}) placeSay({
  required Rect target,
  required Size say,
  required Rect pet,
  required Rect room,
  bool over = false,
  Rect? found,
  List<Rect> others = const [],
}) {
  const gap = 14.0, edge = 8.0;
  final farLeft = room.left + edge;
  final farRight = math.max(farLeft, room.right - edge - say.width);
  final left = _keep(target.center.dx - say.width / 2, farLeft, farRight);
  Rect at(double x, double top) => Rect.fromLTWH(x, top, say.width, say.height);
  double point(Rect box) =>
      _keep(target.center.dx, box.left + 16, box.right - 16);
  bool fits(Rect box) =>
      box.top >= room.top &&
      box.bottom <= room.bottom &&
      box.left >= room.left + edge - .01 &&
      box.right <= room.right - edge + .01 &&
      !box.overlaps(target) &&
      !box.overlaps(pet) &&
      !(found?.overlaps(box) ?? false);

  final under = [
    at(left, target.bottom + gap),
    // Under him, when he stands there.
    at(left, pet.bottom + gap),
  ];
  final above = [
    at(left, target.top - gap - say.height),
    // Beside him on the upper edge: to the left of him, and to the right.
    at(pet.left - 4 - say.width, target.top - gap - say.height),
    at(pet.right + 4, target.top - gap - say.height),
    // Over his head.
    at(left, pet.top - 4 - say.height),
  ];
  final places = [
    if (!over) ...under,
    ...above,
    at(farLeft, pet.top - 4 - say.height),
    ...under,
    at(farLeft, target.bottom + gap),
    at(farRight, target.bottom + gap),
    if (found != null) ...[
      at(left, found.top - gap - say.height),
      at(left, found.bottom + gap),
      // Beside the box, under him.
      at(farLeft, pet.bottom + gap),
      at(farRight, pet.bottom + gap),
    ],
  ];
  // A list as long as the page: his words lie on its lower end. It can be scrolled,
  // and he cannot. Where he stands himself, they are over his head.
  Rect? low;
  if (target.height > room.height * .55) {
    low = at(left, room.bottom - gap - say.height);
    if (low.overlaps(pet)) {
      low = at(left, math.max(room.top, pet.top - 4 - say.height));
    }
  }
  final box =
      _leastInTheWay(
        places.where(fits).toList(),
        [
          for (final it in others) ...[
            at(left, it.top - gap / 2 - say.height),
            at(left, it.bottom + gap / 2),
          ],
        ].where(fits),
        target,
        others,
        writes: over,
      ) ??
      low ??
      // Nowhere is room for all three. The thing itself stays free: whichever side
      // of it is larger, and over him if it has to be.
      at(
        left,
        room.bottom - target.bottom >= target.top - room.top
            ? math.min(target.bottom + gap, room.bottom - say.height)
            : math.max(room.top, target.top - gap - say.height),
      );
  return (box: box, tail: point(box), above: box.center.dy < target.center.dy);
}

/// The first of [near] that covers nothing of [others] and is close to [target]. Else
/// the cheapest of all: what is covered costs, and so does every step away. While
/// somebody [writes] in one box, the others matter less.
Rect? _leastInTheWay(
  List<Rect> near,
  Iterable<Rect> further,
  Rect target,
  List<Rect> others, {
  required bool writes,
}) {
  final first = near.firstOrNull;
  if (first == null || others.isEmpty) return first;
  double covers(Rect box) => others.fold(0, (sum, it) {
    final both = it.intersect(box);
    return both.width <= 0 || both.height <= 0
        ? sum
        : sum + both.width * both.height;
  });
  double away(Rect box) =>
      math.max(0, math.max(target.top - box.bottom, box.top - target.bottom)) +
      math.max(0, math.max(target.left - box.right, box.left - target.right));
  double cost(Rect box) => covers(box) * (writes ? .35 : 1) + away(box) * 90;

  for (final box in near) {
    if (covers(box) < 1 && away(box) < 140) return box;
  }
  return [...near, ...further].reduce((a, b) => cost(b) < cost(a) ? b : a);
}
