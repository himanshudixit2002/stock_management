import 'dart:typed_data';

/// The numbers that make Chiku. Everything he can do is a change of these, so a
/// new move is a few numbers and never a new picture.
enum B {
  // Body and head.
  lean,
  breath,
  hx,
  hy,
  yaw,
  pitch,
  tilt,
  sx,
  sy,
  shadow,
  // Eyes. `open` 0 is shut; `lx` and `ly` are where he looks.
  open,
  wink,
  lx,
  ly,
  cross,
  joy,
  big,
  love,
  dizzy,
  wet,
  brow,
  browUp,
  // The rest of the face.
  smile,
  mouth,
  round,
  teeth,
  puff,
  blush,
  earL,
  earR,
  // Tail: swing, wag, rolled up, as a question mark, as an exclamation mark.
  tail,
  wag,
  curl,
  ask,
  bang,
  fluff,
  beat,
  // Hands from the ground in his middle, feet lifted from their place.
  alx,
  aly,
  arx,
  ary,
  flx,
  fly,
  frx,
  fry,
  // On four legs, or legs over an edge.
  run,
  phase,
  hang,
  swing,
  // What he holds. `cover` puts his arms in front of his face.
  nut,
  pencil,
  cover,
}

typedef Want = Map<B, double>;

class Pose {
  Pose() {
    rest();
  }

  static const Want _rest = {
    B.sx: 1, B.sy: 1, B.shadow: 1, B.open: 1, B.big: 1, B.smile: .55, //
    B.teeth: 1, B.blush: .75, B.fluff: 1, //
    B.alx: -17, B.aly: -36, B.arx: 17, B.ary: -36,
  };

  final Float64List _v = Float64List(B.values.length);

  double operator [](B b) => _v[b.index];
  void operator []=(B b, double x) => _v[b.index] = x;

  Iterable<double> get all => _v;

  void rest() {
    _v.fillRange(0, _v.length, 0);
    add(_rest);
  }

  void add(Want want) => want.forEach((b, x) => _v[b.index] = x);
}
