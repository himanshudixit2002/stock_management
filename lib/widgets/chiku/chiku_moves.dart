import 'dart:math';

import 'chiku_pose.dart';

/// What he can do. Each move is his pose at the second `t` since it began; what a
/// move does not say stays as it is at rest.
enum Move {
  // Saying something without words.
  hello,
  yes,
  no,
  shrug,
  listen,
  think,
  aha,
  count,
  oops,
  clap,
  flip,
  dance,
  // Being touched.
  giggle,
  tickle,
  boop,
  pet,
  love,
  hug,
  tailhug,
  pout,
  held,
  fall,
  land,
  dizzy,
  eat,
  // His own small life.
  yawn,
  sleep,
  wake,
  start,
  stretch,
  sniff,
  itch,
  peek,
  hop,
}

enum Mood { calm, happy, wait, sleepy, sad, work }

const moods = <Mood, Want>{
  Mood.calm: {},
  Mood.happy: {B.smile: .95, B.wag: .6},
  Mood.wait: {B.smile: .8},
  Mood.sleepy: {B.open: .5, B.hy: 5, B.smile: .3},
  Mood.sad: {
    B.brow: -.9,
    B.smile: -.5,
    B.earL: .9,
    B.earR: .9,
    B.hy: 6,
    B.tail: .5,
    B.open: .85,
  },
  Mood.work: {B.pencil: 1, B.smile: .7},
};

/// One move: how long, how high he jumps in it, how he turns, and the pose.
class Clip {
  const Clip(this.pose, {this.seconds = double.infinity, this.high, this.turn});

  final double seconds;
  final Want Function(double t) pose;
  final double Function(double t)? high;
  final double Function(double t)? turn;
}

double _up(double t, double from, double to, double high) {
  if (t < from || t > to) return 0;
  final k = (t - from) / (to - from);
  return high * 4 * k * (1 - k);
}

double soft(double k) => k < .5 ? 2 * k * k : 1 - pow(-2 * k + 2, 2) / 2;

const _full = pi * 2;

final Map<Move, Clip> clips = {
  Move.hello: Clip(
    seconds: 2,
    (t) => {
      B.cover: 1,
      B.alx: -64 + sin(t * 15) * 11,
      B.aly: -122 - sin(t * 15).abs() * 4,
      B.arx: 16,
      B.ary: -38, //
      B.tilt: .12,
      B.smile: 1,
      B.mouth: .5,
      B.browUp: .5,
      B.tail: -.25,
      B.wag: 1,
    },
  ),
  Move.yes: Clip(
    seconds: 1,
    (t) => {B.pitch: sin(t * 13) * .7, B.smile: 1, B.browUp: .3},
  ),
  Move.no: Clip(
    seconds: 1.1,
    (t) => {B.yaw: sin(t * 14) * .6, B.smile: .05, B.brow: -.35},
  ),
  Move.shrug: Clip(
    seconds: 1.7,
    (t) => {
      B.alx: -54,
      B.aly: -74,
      B.arx: 54,
      B.ary: -74,
      B.hy: t < 1.2 ? 7 : 0,
      B.tilt: .18, //
      B.browUp: .9, B.brow: -.5, B.smile: -.1, B.lx: sin(t * 3) * .5,
    },
  ),
  Move.listen: Clip(
    (t) => {
      B.cover: 1,
      B.arx: 52,
      B.ary: -134,
      B.alx: -12,
      B.aly: -38,
      B.lean: .16,
      B.tilt: .15,
      B.earR: -.5,
      B.earL: -.25, //
      B.big: 1.06,
      B.browUp: .45,
      B.smile: .6,
      B.hy: sin(t * 3) * 1.4,
      B.wag: .5,
    },
  ),
  Move.think: Clip(
    (t) => {
      B.ask: 1,
      B.cover: 1,
      B.arx: 13 + sin(t * 5) * 1.5,
      B.ary: -86,
      B.alx: -6,
      B.aly: -52, //
      B.lx: .55 * sin(t * 1.1) + .2,
      B.ly: -.85,
      B.pitch: -.4,
      B.tilt: .12,
      B.brow: -.35,
      B.browUp: .45,
      B.smile: .05,
    },
  ),
  Move.aha: Clip(
    seconds: 1.15,
    high: (t) => _up(t, .1, .5, 46),
    (t) => {
      B.bang: t < .95 ? 1 : 0,
      B.big: 1.12,
      B.browUp: 1,
      B.mouth: .75,
      B.smile: 1, //
      B.cover: 1,
      B.alx: -52,
      B.aly: -156,
      B.arx: 22,
      B.ary: -44,
      B.sy: t < .1 ? .84 : (t < .5 ? 1.07 : 1),
    },
  ),
  Move.count: Clip(
    (t) => {
      B.arx: 36, B.ary: -116 - sin(t * 7).abs() * 7, B.alx: -14, B.aly: -40, //
      B.smile: .8,
      B.mouth: .25 * sin(t * 7).abs(),
      B.pitch: .12 * sin(t * 7),
      B.lx: .3,
    },
  ),
  Move.oops: Clip(
    seconds: 1.9,
    (t) => t < 1
        ? {
            B.cover: 1,
            B.alx: -23,
            B.aly: -118,
            B.arx: 23,
            B.ary: -118,
            B.smile: -.5,
            B.hy: 5,
            B.earL: .9,
            B.earR: .9,
            B.open: .1,
          }
        : {
            B.cover: 1,
            B.alx: -23,
            B.aly: -118,
            B.arx: 44,
            B.ary: -100,
            B.lx: .3,
            B.smile: .5,
            B.browUp: .6,
            B.brow: -.4,
          },
  ),
  Move.clap: Clip(seconds: 1.6, (t) {
    final a = sin(t * 13).abs();
    return {
      B.alx: -5 - 17 * a,
      B.aly: -74,
      B.arx: 5 + 17 * a,
      B.ary: -74,
      B.joy: 1,
      B.mouth: .6,
      B.smile: 1,
      B.hy: -a * 3,
      B.wag: 1,
    };
  }),
  Move.flip: Clip(
    seconds: 1.35,
    high: (t) => _up(t, .22, .92, 132),
    turn: (t) => t < .22 || t > .92 ? 0 : -_full * soft((t - .22) / .7),
    (t) => t < .22
        ? {
            B.sy: .74,
            B.sx: 1.17,
            B.browUp: .4,
            B.alx: -34,
            B.aly: -16,
            B.arx: 34,
            B.ary: -16,
          }
        : t < .92
        ? {
            B.joy: 1,
            B.mouth: .9,
            B.smile: 1,
            B.alx: -20,
            B.aly: -50,
            B.arx: 20,
            B.ary: -50,
            B.fly: -16,
            B.fry: -16,
            B.flx: 8,
            B.frx: -8,
          }
        : {
            B.sy: t < 1.02 ? .78 : 1,
            B.sx: t < 1.02 ? 1.14 : 1,
            B.joy: 1,
            B.smile: 1,
            B.mouth: .6, //
            B.cover: 1, B.alx: -68, B.aly: -122, B.arx: 68, B.ary: -122,
          },
  ),
  Move.dance: Clip(
    seconds: 3.2,
    high: (t) => sin(t * _full * 1.25).abs() * 13,
    turn: (t) => sin(t * _full * .625) * .1,
    (t) {
      final a = sin(t * _full * 1.25);
      return {
        B.cover: 1,
        B.alx: -66 - 6 * a,
        B.aly: -116 + 26 * a,
        B.arx: 66 - 6 * a,
        B.ary: -116 - 26 * a, //
        B.joy: 1,
        B.mouth: .65,
        B.smile: 1,
        B.tilt: sin(t * _full * .625) * .16,
        B.sy: 1 - a.abs() * .03, //
        B.fly: a > 0 ? -8 * a : 0, B.fry: a < 0 ? 8 * a : 0, B.wag: 1.5,
      };
    },
  ),
  Move.giggle: Clip(
    seconds: 1.1,
    (t) => {
      B.joy: 1,
      B.mouth: .45 + .2 * sin(t * 30),
      B.smile: 1,
      B.hy: sin(t * 30) * 2.4, //
      B.alx: -9,
      B.aly: -96,
      B.arx: 9,
      B.ary: -96,
      B.cover: 1,
      B.tilt: .08,
      B.blush: 1.1,
    },
  ),
  Move.tickle: Clip(
    seconds: 1.9,
    turn: (t) => sin(t * 9) * .16,
    (t) => {
      B.joy: 1, B.mouth: .95, B.smile: 1, B.hy: sin(t * 28) * 3, //
      B.alx: -22 + sin(t * 22) * 8,
      B.aly: -40,
      B.arx: 22 + sin(t * 20) * 8,
      B.ary: -44, //
      B.flx: sin(t * 24) * 8,
      B.fly: -9 - sin(t * 24) * 8,
      B.frx: sin(t * 24 + 2) * 8,
      B.fry: -9 + sin(t * 24) * 8, //
      B.blush: 1.2, B.wag: 1.4,
    },
  ),
  Move.boop: Clip(
    seconds: 1.7,
    (t) => t < .5
        ? {
            B.cross: 1,
            B.ly: .6,
            B.lx: 0,
            B.big: 1.08,
            B.browUp: .7,
            B.smile: .1,
            B.round: .35,
          }
        : t < .95
        ? {B.open: .05, B.brow: -.6, B.pitch: -.7, B.round: .5, B.hy: -5}
        : t < 1.15
        ? {
            B.open: .02,
            B.pitch: .9,
            B.hy: 9,
            B.mouth: .5,
            B.smile: .1,
            B.sy: .94,
            B.sx: 1.04,
          }
        : {
            B.smile: .9,
            B.browUp: .4,
            B.arx: 11,
            B.ary: -104,
            B.cover: 1,
            B.blush: 1,
          },
  ),
  Move.pet: Clip(
    (t) => {
      B.joy: 1,
      B.smile: 1,
      B.blush: 1.25,
      B.tilt: sin(t * 2.4) * .09,
      B.hy: 5,
      B.earL: .7,
      B.earR: .7, //
      B.sy: .965,
      B.sx: 1.02,
      B.wag: 1,
      B.alx: -14,
      B.aly: -40,
      B.arx: 14,
      B.ary: -40,
    },
  ),
  Move.love: Clip(
    seconds: 2.1,
    (t) => {
      B.love: 1,
      B.smile: 1,
      B.mouth: .35,
      B.alx: -9,
      B.aly: -64,
      B.arx: 9,
      B.ary: -64, //
      B.blush: 1.25, B.hy: sin(t * 7) * 3, B.wag: 1.2, B.big: 1.05,
    },
  ),
  Move.hug: Clip(
    seconds: 2.3,
    (t) => {
      B.joy: 1,
      B.smile: 1,
      B.blush: 1.3,
      B.alx: 22,
      B.aly: -58,
      B.arx: -20,
      B.ary: -54, //
      B.tilt: .14, B.sy: .97 + .02 * sin(t * 8), B.curl: .5, B.hy: 3,
    },
  ),
  Move.tailhug: Clip(
    seconds: 2.6,
    (t) => {
      B.curl: .86, B.alx: -8, B.aly: -44, B.arx: 26, B.ary: -50, //
      B.tilt: .12, B.joy: t > .5 ? 1 : 0, B.smile: .8, B.blush: 1,
    },
  ),
  Move.pout: Clip(
    seconds: 2.7,
    (t) => t < 1.75
        ? {
            B.brow: .9,
            B.smile: -.6,
            B.puff: .9,
            B.yaw: -.85,
            B.lx: -.8,
            B.ly: -.2, //
            B.alx: 8, B.aly: -50, B.arx: -6, B.ary: -46, B.tail: .5,
          }
        : t < 2.15
        ? {
            B.brow: .3,
            B.puff: .6,
            B.yaw: -.35,
            B.lx: .95,
            B.smile: 0,
            B.alx: 8,
            B.aly: -50,
            B.arx: -6,
            B.ary: -46,
          }
        : {B.smile: 1, B.joy: 1, B.blush: 1},
  ),
  Move.held: Clip(
    (t) => {
      B.hang: 1, B.big: 1.1, B.browUp: .6, B.smile: .5, B.mouth: .25, //
      B.alx: -30 + sin(t * 9) * 5,
      B.aly: -92,
      B.arx: 30 - sin(t * 9) * 5,
      B.ary: -92, //
      B.flx: sin(t * 11) * 8,
      B.fly: sin(t * 11) * 5,
      B.frx: sin(t * 11 + 2.6) * 8,
      B.fry: -sin(t * 11) * 5, //
      B.shadow: .4, B.tail: 1.5, B.earL: -.2, B.earR: -.2,
    },
  ),
  Move.fall: Clip(
    (t) => {
      B.hang: 1, B.big: 1.14, B.browUp: 1, B.mouth: .7, B.smile: .6, //
      B.alx: -58,
      B.aly: -116 + sin(t * 26) * 7,
      B.arx: 58,
      B.ary: -116 - sin(t * 26) * 7, //
      B.fluff: 1.35,
      B.tail: -.9,
      B.flx: -9 + sin(t * 20) * 3,
      B.frx: 9 + sin(t * 20) * 3,
      B.sy: 1.06,
    },
  ),
  Move.land: Clip(
    seconds: .75,
    (t) => t < .13
        ? {
            B.sy: .62,
            B.sx: 1.26,
            B.open: .1,
            B.smile: .3,
            B.alx: -44,
            B.aly: -14,
            B.arx: 44,
            B.ary: -14,
          }
        : t < .42
        ? {B.yaw: sin(t * 52) * .5, B.open: .03, B.smile: .6}
        : {B.joy: 1, B.smile: 1, B.browUp: .3},
  ),
  Move.dizzy: Clip(
    seconds: 1.7,
    turn: (t) => sin(t * 7) * .09,
    (t) => {
      B.dizzy: 1, B.round: .55, B.tilt: sin(t * 6) * .2, //
      B.alx: -42, B.aly: -36, B.arx: 42, B.ary: -36, B.tail: sin(t * 5) * .5,
    },
  ),
  Move.eat: Clip(
    seconds: 2.4,
    (t) => t < .35
        ? {
            B.nut: 1,
            B.alx: -8,
            B.aly: -60,
            B.arx: 10,
            B.ary: -60,
            B.ly: .7,
            B.big: 1.1,
            B.round: .2,
          }
        : t < 1.75
        ? {
            B.nut: t < 1.45 ? 1 : 0,
            B.cover: 1,
            B.alx: -8,
            B.aly: -83,
            B.arx: 10,
            B.ary: -83, //
            B.puff: .75 + .25 * sin(t * 24),
            B.joy: t > .7 ? 1 : 0,
            B.smile: .8,
            B.hy: sin(t * 24) * 1.2,
          }
        : {
            B.puff: .95,
            B.joy: 1,
            B.smile: 1,
            B.alx: -16,
            B.aly: -40,
            B.arx: 16,
            B.ary: -40,
          },
  ),
  Move.yawn: Clip(
    seconds: 2,
    (t) => t < 1.35
        ? {
            B.mouth: 0,
            B.round: 1,
            B.open: .06,
            B.pitch: -.55,
            B.hy: -4,
            B.alx: -50,
            B.aly: -108,
            B.arx: 9,
            B.ary: -92, //
            B.cover: 1, B.sy: 1.05, B.sx: .97, B.earL: .5, B.earR: .5,
          }
        : {B.open: .45, B.smile: .3, B.hy: 4},
  ),
  Move.sleep: Clip(
    (t) => {
      B.curl: 1,
      B.open: .02,
      B.hy: 26 + sin(t * 1.7) * 1.6,
      B.tilt: .1,
      B.smile: .35, //
      B.alx: -10,
      B.aly: -24,
      B.arx: 14,
      B.ary: -22,
      B.sy: .97 + .015 * sin(t * 1.7),
      B.earL: .6,
      B.earR: .6,
      B.blush: .9,
    },
  ),
  Move.wake: Clip(
    seconds: 1.5,
    (t) => t < .3
        ? {
            B.open: 1.1,
            B.big: 1.16,
            B.browUp: 1,
            B.round: .6,
            B.earL: -.3,
            B.earR: -.3,
            B.sy: 1.08,
          }
        : t < 1.05
        ? {
            B.open: .3,
            B.joy: 0,
            B.alx: -54,
            B.aly: -122,
            B.arx: 54,
            B.ary: -122,
            B.sy: 1.07,
            B.sx: .96,
            B.round: .45,
            B.pitch: -.3,
          }
        : {B.smile: 1, B.joy: 1},
  ),
  Move.start: Clip(
    seconds: .7,
    high: (t) => _up(t, 0, .28, 24),
    (t) => {
      B.big: 1.18,
      B.browUp: 1,
      B.brow: -.6,
      B.round: .9,
      B.alx: -46,
      B.aly: -86,
      B.arx: 46,
      B.ary: -86, //
      B.fluff: 1.25, B.earL: -.35, B.earR: -.35, B.bang: .5,
    },
  ),
  Move.stretch: Clip(
    seconds: 1.5,
    (t) => t < .95
        ? {
            B.alx: -34,
            B.aly: -146,
            B.arx: 34,
            B.ary: -146,
            B.sy: 1.1,
            B.sx: .94,
            B.open: .1,
            B.smile: .6,
            B.pitch: -.4, //
            B.fly: -3, B.fry: -3,
          }
        : {B.smile: .8},
  ),
  Move.sniff: Clip(
    seconds: 1.2,
    (t) => {
      B.pitch: -.35,
      B.yaw: .5,
      B.hy: sin(t * 26) * 1.8,
      B.lx: .6,
      B.smile: .4,
      B.earL: -.2,
      B.earR: -.2,
    },
  ),
  Move.itch: Clip(
    seconds: 1.3,
    (t) => {
      B.cover: 1, B.arx: 40 + sin(t * 34) * 3, B.ary: -140 + sin(t * 34) * 5, //
      B.tilt: .22, B.open: .4, B.smile: .7, B.earR: .3 + .2 * sin(t * 34),
    },
  ),
  Move.peek: Clip(
    seconds: 1.6,
    (t) => {B.tilt: .28, B.lean: .35, B.lx: .7, B.browUp: .7, B.smile: .9},
  ),
  Move.hop: Clip(
    seconds: .8,
    high: (t) => _up(t, .12, .6, 58),
    (t) => t < .12
        ? {B.sy: .82, B.sx: 1.12}
        : t < .6
        ? {
            B.sy: 1.08, B.sx: .95, B.joy: 1, B.mouth: .7, B.smile: 1, //
            B.cover: 1,
            B.alx: -66,
            B.aly: -122,
            B.arx: 66,
            B.ary: -122,
            B.fly: 3,
            B.fry: 3,
          }
        : {B.sy: .88, B.sx: 1.08, B.joy: 1, B.smile: 1},
  ),
};
