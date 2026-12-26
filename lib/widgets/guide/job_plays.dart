import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../guide/guide.dart';
import '../brand/toy_pen.dart';
import '../brand/toy_tempo.dart';
import '../chiku/chiku.dart';
import 'job_scene.dart';

/// The moving pictures of the everyday jobs, by topic. The other pages have the
/// ones of the setup talk.
final Map<String, JobPicture> jobPictures = {
  'stockIn': JobPicture(const [
    Say('Goods come to the shop.', 'Dukaan mein maal aata hai.'),
    Say(
      'You tell the app what came, and how many.',
      'Aap app ko batate hain: kya aaya, kitna aaya.',
    ),
    Say('The number goes up by itself.', 'Ginti apne aap badh jaati hai.'),
  ], _GoodsIn.new),
  'stockOut': JobPicture(const [
    Say('Something goes without a bill.', 'Kuch bina bill ke jaata hai.'),
    Say(
      'You say what, how many and why.',
      'Aap batate hain: kya, kitna aur kyun.',
    ),
    Say('The number goes down by itself.', 'Ginti apne aap ghat jaati hai.'),
  ], _GoodsOut.new),
  'adjust': JobPicture(const [
    Say('The app says 8. Are there 8?', 'App mein 8 hai. Sach mein 8 hain?'),
    Say('You count, and type your number.', 'Aap ginte hain, aur likhte hain.'),
    Say('Now the app is right again.', 'Ab app phir se sahi hai.'),
  ], _Counted.new),
  'returns': JobPicture(const [
    Say('A customer brings it back.', 'Grahak ise wapas laata hai.'),
    Say('It is good? Back on the shelf.', 'Sahi hai? Wapas shelf par.'),
    Say(
      'The app writes down what they get back.',
      'App likh leta hai, unhe kitna wapas milega.',
    ),
  ], _BroughtBack.new),
  for (final id in const ['addProduct', 'firstProducts'])
    id: JobPicture(const [
      Say('You give it a name and a price.', 'Aap naam aur daam dete hain.'),
      Say('You say how many there are.', 'Aap batate hain, abhi kitne hain.'),
      Say('Now you can sell it.', 'Ab aap ise bech sakte hain.'),
    ], _NewThing.new),
  'userManagement': JobPicture(const [
    Say('You give your helper a key.', 'Aap helper ko chaabi dete hain.'),
    Say('You choose what it opens.', 'Kya khulega, aap chunte hain.'),
    Say('What you earn stays shut.', 'Aapki kamai band rehti hai.'),
  ], _Key.new),
  'billing.businessProfile': JobPicture(const [
    Say('This is your bill.', 'Yeh aapka bill hai.'),
    Say('You write your shop name once.', 'Dukaan ka naam ek baar likhiye.'),
    Say('Now it is on every bill.', 'Ab yeh har bill par hai.'),
  ], (words) => _Paper(words, _OnPaper.name)),
  'billing.taxId': JobPicture(const [
    Say('This is your bill.', 'Yeh aapka bill hai.'),
    Say('You write your GST number once.', 'GST number ek baar likhiye.'),
    Say('Now it is on every bill.', 'Ab yeh har bill par hai.'),
  ], (words) => _Paper(words, _OnPaper.taxId)),
  'billing.upi': JobPicture(const [
    Say('You write your UPI ID once.', 'UPI ID ek baar likhiye.'),
    Say('Every bill gets a QR.', 'Har bill par QR aa jaata hai.'),
    Say(
      'They scan it, and you are paid.',
      'Woh scan karte hain, paisa aata hai.',
    ),
  ], (words) => _Paper(words, _OnPaper.qr)),
  'billAddress': JobPicture(const [
    Say('This is your bill.', 'Yeh aapka bill hai.'),
    Say('You write your address once.', 'Pata ek baar likhiye.'),
    Say('Now it is on every bill.', 'Ab yeh har bill par hai.'),
  ], (words) => _Paper(words, _OnPaper.address)),
  'billPhone': JobPicture(const [
    Say('This is your bill.', 'Yeh aapka bill hai.'),
    Say('You write your number once.', 'Number ek baar likhiye.'),
    Say('Now it is on every bill.', 'Ab yeh har bill par hai.'),
  ], (words) => _Paper(words, _OnPaper.phone)),
  'takeMoney': JobPicture(const [
    Say('Somebody owes you money.', 'Kisi par aapka paisa baaki hai.'),
    Say('They give you some of it.', 'Woh kuch paisa de dete hain.'),
    Say(
      'What they owe goes down by itself.',
      'Unka baaki apne aap kam ho jaata hai.',
    ),
  ], _Money.new),
  'paySupplier': JobPicture(const [
    Say(
      'You still have to pay a supplier.',
      'Supplier ko abhi paisa dena hai.',
    ),
    Say(
      'You pay, and write down how much.',
      'Aap dete hain, aur likhte hain kitna.',
    ),
    Say(
      'What you owe goes down by itself.',
      'Aapka baaki apne aap kam ho jaata hai.',
    ),
  ], (words) => _Money(words, comes: false)),
  'askMoney': JobPicture(const [
    Say('Some people have not paid yet.', 'Kuch logon ne paisa nahi diya.'),
    Say('One tap, and the message is written.', 'Ek tap, aur message taiyaar.'),
    Say(
      'Each of them gets it on WhatsApp.',
      'Sabko WhatsApp par mil jaata hai.',
    ),
  ], _Asked.new),
  'giveBack': JobPicture(const [
    Say('Something is broken or too old.', 'Kuch toota hai, ya purana hai.'),
    Say('You put it aside for their van.', 'Aap use alag rakh dete hain.'),
    Say('The van takes it back.', 'Unki gaadi use wapas le jaati hai.'),
  ], _GoodsBack.new),
  'takeKeyBack': JobPicture(const [
    Say(
      'Somebody does not work here any more.',
      'Koi ab yahan kaam nahi karta.',
    ),
    Say('You take their key back.', 'Aap unki chaabi wapas lete hain.'),
    Say('Every door is shut for them.', 'Unke liye har darwaza band.'),
  ], (words) => _Key(words, back: true)),
};

/// The tempo brings boxes, he carries them to the shelf, and the number goes up.
class _GoodsIn extends JobPlay {
  _GoodsIn(super.words) : super(x: 152);

  int _boxes = 3, _onShelf = 0, _number = 28;
  bool _carries = false;
  late final _pop = motion(0, speed: 4);

  double get _van =>
      -150 + 154 * Curves.easeOutCubic.transform(math.min(1, t / 1.4));

  @override
  Future<void> run(ValueChanged<int> line) async {
    await after(1.3);
    him.play(Move.hop);
    await after(.7);
    line(1);
    for (final now in const [35, 42, 48]) {
      await goes(142);
      _boxes--;
      _carries = true;
      await goes(206);
      _carries = false;
      _onShelf++;
      _number = now;
      _pop.now = 1;
    }
    line(2);
    await goes(182, how: Gait.hop, top: 16);
    him.play(Move.flip);
    await after(1.9);
  }

  @override
  void last() {
    t = 9;
    _boxes = 0;
    _onShelf = 3;
    _number = 48;
    him.at = const Offset(182, JobPlay.floor);
  }

  @override
  void draw(JobPen pen) {
    pen
      ..shelf(2 + _onShelf)
      ..number(
        _number,
        words.inStock,
        color: _number > 28 ? AppTheme.successColor : AppTheme.toyInk,
        pop: _pop.now,
      );
    pen.canvas
      ..save()
      ..translate(_van, JobPlay.floor + 1 - toyTempo.height * .8)
      ..scale(.8);
    paintTempo(ToyPen(pen.canvas), load: _boxes);
    pen.canvas.restore();
    him.paint(pen.canvas);
    if (_carries) pen.carried(him);
  }
}

/// Two packs go into a bag, for the house, and the number goes down.
class _GoodsOut extends JobPlay {
  _GoodsOut(super.words) : super(x: 182);

  int _onShelf = 5, _inBag = 0, _number = 28;
  bool _carries = false;
  late final _pop = motion(0, speed: 4), _note = motion(0, speed: 7);

  @override
  Future<void> run(ValueChanged<int> line) async {
    await after(.8);
    for (var i = 0; i < 2; i++) {
      await goes(206);
      _onShelf--;
      _carries = true;
      await goes(84);
      _carries = false;
      _inBag++;
    }
    line(1);
    him.flip = 1;
    _note.to = 1;
    him.play(Move.think);
    await after(2.3);
    line(2);
    _number = 26;
    _pop.now = 1;
    await goes(150, how: Gait.hop, top: 22);
    him.play(Move.yes);
    await after(1.5);
  }

  @override
  void last() {
    _onShelf = 3;
    _inBag = 2;
    _number = 26;
    _note.set(1);
    him.at = const Offset(150, JobPlay.floor);
  }

  @override
  void draw(JobPen pen) {
    pen
      ..shelf(_onShelf)
      ..number(
        _number,
        words.inStock,
        color: _number < 28 ? AppTheme.warningColor : AppTheme.toyInk,
        pop: _pop.now,
      );
    for (var i = 0; i < _inBag; i++) {
      pen.toy('chai', 24 + i * 17, 121, .24);
    }
    pen.toy('bag', 16, JobPlay.floor, .62);
    // What, how many, and for whom: a note as large as it has grown.
    final k = _note.now;
    if (k > .02) {
      pen.canvas
        ..save()
        ..translate(100, 40)
        ..scale(k);
      pen
        ..rect(-46, -27, 92, 54, AppTheme.cream, 9)
        ..words(
          '2 ×',
          const Offset(-15, -11),
          AppTheme.display(19, height: 1, color: AppTheme.toyInk),
        )
        ..toy('chai', 9, 17, .28);
      pen.canvas.restore();
      pen.toy('bag', 134, 62, .2);
    }
    him.paint(pen.canvas);
    if (_carries) pen.carried(him);
  }
}

/// The board says eight, five are there. He counts them one by one.
class _Counted extends JobPlay {
  _Counted(super.words) : super(x: 56, toRight: true);

  static const _xs = [92.0, 124.0, 156.0, 188.0, 220.0];
  int _counted = 0, _number = 8;
  late final _pop = motion(0, speed: 4), _tick = motion(0, speed: 8);
  late final _over = [for (final _ in _xs) motion(0, speed: 12)];

  @override
  Future<void> run(ValueChanged<int> line) async {
    him.look = const Offset(268, 31);
    await after(1.5);
    line(1);
    him.look = null;
    for (final (i, x) in _xs.indexed) {
      him.point = Offset(x + 12, 112);
      _counted = i + 1;
      _over[i].to = 1;
      him.play(Move.count);
      await after(.6);
    }
    him
      ..point = null
      ..stop();
    await after(.5);
    line(2);
    _number = 5;
    _pop.now = 1;
    _tick.to = 1;
    him.play(Move.clap);
    await after(1.8);
  }

  @override
  void last() {
    _counted = _number = 5;
    _tick.set(1);
    for (final over in _over) {
      over.set(1);
    }
  }

  @override
  void draw(JobPen pen) {
    // One long board for all of them.
    pen
      ..rect(84, 130, 168, 7, AppTheme.cream)
      ..rect(92, 137, 6, 23, AppTheme.creamShade)
      ..rect(238, 137, 6, 23, AppTheme.creamShade)
      ..number(
        _number,
        words.inStock,
        color: _number == 5 ? AppTheme.successColor : AppTheme.dangerColor,
        pop: _pop.now,
      )
      ..tick(306, 12, _tick.now);
    for (final (i, x) in _xs.indexed) {
      pen.toy('chai', x, 130, .28);
      final k = _over[i].now;
      if (i >= _counted || k < .02) continue;
      pen.canvas
        ..save()
        ..translate(x + 12, 82)
        ..scale(k);
      pen
        ..dot(0, 0, 10, AppTheme.marigold)
        ..words(
          '${i + 1}',
          const Offset(0, -7),
          AppTheme.display(13, height: 1, color: AppTheme.toyInk),
        );
      pen.canvas.restore();
    }
    him.paint(pen.canvas);
  }
}

/// It comes back in a bag, goes on the shelf, and a coin goes the other way.
class _BroughtBack extends JobPlay {
  _BroughtBack(super.words) : super(x: 170);

  int _onShelf = 4, _number = 28;
  bool _inBag = true, _carries = false;
  late final _bag = motion(-80, speed: 5), _pop = motion(0, speed: 4);
  late final _coin = motion(0, speed: 3.4), _tick = motion(0, speed: 8);

  @override
  Future<void> run(ValueChanged<int> line) async {
    _bag.to = 18;
    await after(1.4);
    him.play(Move.hello);
    await after(1);
    line(1);
    await goes(92);
    _inBag = false;
    _carries = true;
    await goes(206);
    _carries = false;
    _onShelf++;
    _number = 29;
    _pop.now = 1;
    line(2);
    _coin.to = 1;
    await goes(178, how: Gait.hop, top: 14);
    him.flip = -1;
    await after(1.1);
    _tick.to = 1;
    him.play(Move.yes);
    await after(1.3);
  }

  @override
  void last() {
    _onShelf = 5;
    _number = 29;
    _inBag = false;
    _bag.set(18);
    _coin.set(1);
    _tick.set(1);
    him.at = const Offset(178, JobPlay.floor);
  }

  @override
  void draw(JobPen pen) {
    pen
      ..shelf(_onShelf)
      ..number(
        _number,
        words.inStock,
        color: _number > 28 ? AppTheme.successColor : AppTheme.toyInk,
        pop: _pop.now,
      );
    if (_inBag) pen.toy('chai', _bag.now + 15, 121, .28);
    pen.toy('bag', _bag.now, JobPlay.floor, .66);
    him.paint(pen.canvas);
    if (_carries) pen.carried(him);
    final k = _coin.now;
    if (k > .01) {
      // In a bow, from the shelf to the bag.
      final x = 196 - 148 * k, y = 92 - math.sin(k * math.pi) * 52 + k * 10;
      pen
        ..dot(x, y + 1.6, 14, AppTheme.marigoldFoot)
        ..dot(x, y, 14, AppTheme.marigold)
        ..words(
          words.symbol,
          Offset(x, y - 9),
          AppTheme.display(16, height: 1, color: AppTheme.toyInk),
          most: 22,
        );
    }
    pen.tick(70, 88, _tick.now);
  }
}

/// A pack without a name gets a tag, the shelf fills, and it can be sold.
class _NewThing extends JobPlay {
  _NewThing(super.words) : super(x: 78, toRight: true);

  int _onShelf = 0, _number = 0;
  bool _carries = false, _stands = true;
  late final _tag = motion(0, speed: 6), _pop = motion(0, speed: 4);
  late final _tick = motion(0, speed: 8);

  /// 0 is over the pack, 1 is up in the list.
  late final _listed = motion(0, speed: 5);

  @override
  Future<void> run(ValueChanged<int> line) async {
    him.look = const Offset(158, 110);
    him.play(Move.think);
    await after(1.3);
    _tag.to = 1;
    him.play(Move.aha);
    await after(1.6);
    him.look = null;
    line(1);
    await goes(134);
    _stands = false;
    _carries = true;
    _listed.to = 1;
    await goes(206);
    _carries = false;
    for (final now in const [4, 9, 14, 19, 24]) {
      _onShelf++;
      _number = now;
      _pop.now = .7;
      await after(.2);
    }
    await after(.3);
    line(2);
    _tick.to = 1;
    await goes(176, how: Gait.hop, top: 16);
    him.play(Move.dance);
    await after(1.7);
  }

  @override
  void last() {
    _onShelf = 5;
    _number = 24;
    _stands = false;
    _tag.set(1);
    _listed.set(1);
    _tick.set(1);
    him.at = const Offset(176, JobPlay.floor);
  }

  @override
  void draw(JobPen pen) {
    pen
      ..shelf(_onShelf)
      ..number(
        _number,
        words.inStock,
        color: _number > 0 ? AppTheme.successColor : AppTheme.toyInk,
        pop: _pop.now,
      )
      ..tick(306, 12, _tick.now);
    if (_stands) pen.toy('chai', 139, JobPlay.floor, .4);
    him.paint(pen.canvas);
    if (_carries) pen.carried(him);
    final k = _tag.now;
    if (k < .5 && _stands) {
      pen.words(
        '?',
        Offset(156, 80 - k * 10),
        AppTheme.display(
          26,
          height: 1,
          color: AppTheme.marigold.withValues(alpha: 1 - k * 2),
        ),
      );
    }
    if (k <= .02) return;
    // The tag flies onto the pack. When that is on the shelf it stays in the list.
    final up = _listed.now;
    final x = -60 + 218 * k - 88 * up, y = 40 + 46 * k - 52 * up;
    pen.canvas
      ..save()
      ..translate(x, y)
      ..rotate((1 - k) * -.5);
    pen
      ..rect(-52, -20, 104, 40, AppTheme.cream, 9)
      ..dot(-42, 0, 3.4, AppTheme.peacock)
      ..words(
        'Masala Chai',
        const Offset(-32, -13),
        JobPen.small.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: AppTheme.toyInk,
        ),
        fromLeft: true,
      )
      ..words(
        '${words.symbol}20',
        const Offset(-32, 3),
        AppTheme.display(13, height: 1, color: AppTheme.successColor),
        fromLeft: true,
      );
    pen.canvas.restore();
  }
}

/// Three doors. The key opens two, and the one with the money stays shut. Or it is
/// taken [back], and all of them are shut.
class _Key extends JobPlay {
  _Key(super.words, {this.back = false}) : super(x: 74, toRight: true) {
    if (!back) return;
    _open[0].set(1);
    _open[1].set(1);
  }

  final bool back;

  /// The key is in his hand at 1, and still away at 0.
  late final _has = motion(back ? 0 : 1, speed: 4);

  /// Selling, the goods, and what is earned.
  static const _doors = [(134.0, 'bag'), (196.0, 'cartons'), (258.0, '')];
  late final _open = [for (final _ in _doors) motion(0, speed: 7)];
  late final _shake = motion(0, speed: 3);

  @override
  Future<void> run(ValueChanged<int> line) =>
      back ? _takesBack(line) : _gives(line);

  Future<void> _takesBack(ValueChanged<int> line) async {
    him
      ..look = const Offset(170, 100)
      ..play(Move.think);
    await after(1.7);
    line(1);
    him.look = null;
    _has.to = 1;
    him.play(Move.aha);
    await after(1.2);
    for (final i in const [0, 1]) {
      await goes(_doors[i].$1 - 22, how: Gait.hop, top: 26);
      _open[i].to = 0;
      him.play(Move.yes);
      await after(.8);
    }
    line(2);
    await goes(74, how: Gait.hop, top: 44);
    him.flip = -1;
    him.play(Move.clap);
    await after(1.6);
  }

  Future<void> _gives(ValueChanged<int> line) async {
    him.play(Move.hello);
    await after(1.5);
    line(1);
    for (var i = 0; i < 2; i++) {
      await goes(_doors[i].$1 - 22, how: Gait.hop, top: 26);
      _open[i].to = 1;
      him.play(Move.yes);
      await after(.95);
    }
    await goes(_doors[2].$1 - 22, how: Gait.hop, top: 26);
    _shake.now = 1;
    line(2);
    him.play(Move.no);
    await after(1.2);
    // Out of the light, so that one sees what is open.
    await goes(74, how: Gait.hop, top: 44);
    him.flip = -1;
    him.play(Move.clap);
    await after(1.6);
  }

  @override
  void last() {
    _has.set(1);
    _open[0].set(back ? 0 : 1);
    _open[1].set(back ? 0 : 1);
  }

  @override
  void draw(JobPen pen) {
    for (final (i, (x, toy)) in _doors.indexed) {
      const w = 50.0, top = 46.0, h = JobPlay.floor - top;
      final k = _open[i].now;
      final by = i == 2 ? math.sin(t * 44) * 2.4 * _shake.now : 0.0;
      pen
        // The room behind it, with the light on.
        ..rect(x - 4, top - 6, w + 8, h + 6, AppTheme.creamShade, 9)
        ..rect(x, top, w, h, AppTheme.cream, 5);
      if (toy.isNotEmpty) pen.toy(toy, x + 9, JobPlay.floor, .3);
      // The door swings open: it gets narrow.
      final wide = w * (1 - k * .8);
      if (wide > 1) {
        pen
          ..rect(x + by, top, wide, h, AppTheme.peacockLit, 5)
          ..rect(
            x + by + wide * .14,
            top + 9,
            wide * .72,
            h * .36,
            AppTheme.sceneBand,
            4,
          )
          ..dot(
            x + by + wide * .84,
            top + h * .56,
            math.max(.8, 3 * (1 - k)),
            AppTheme.marigold,
          );
      }
      if (i == 2) {
        // What is in there: a coin on the door, and the lock.
        pen
          ..dot(x + 25 + by, top + 29, 13, AppTheme.marigold)
          ..words(
            words.symbol,
            Offset(x + 25 + by, top + 20),
            AppTheme.display(16, height: 1, color: AppTheme.toyInk),
            most: 20,
          )
          ..rect(x + 13 + by, top + 68, 24, 19, AppTheme.rani, 4);
        pen.canvas
          ..save()
          ..translate(x + 18 + by, top + 68);
        pen.line('M0 0v-6a7 7 0 0 1 14 0v6', AppTheme.cream, 4);
        pen.canvas.restore();
      }
      pen.tick(x + 25, 27, k);
    }
    him.paint(pen.canvas);
    // The key, in his hand. Or on its way there, from somebody who has left.
    final hand = Offset(him.at.dx + him.flip * 15, him.at.dy - 40);
    final away = 1 - _has.now;
    pen.canvas
      ..save()
      ..translate(hand.dx - 100 * away, hand.dy - math.sin(away * math.pi) * 40)
      ..rotate(him.flip * -.35 + math.sin(t * 5) * .08);
    pen
      ..rect(-2, -2.4, 26, 4.8, AppTheme.marigold, 2)
      ..rect(14, 0, 4, 8, AppTheme.marigold, 1)
      ..rect(20, 0, 4, 6, AppTheme.marigold, 1)
      ..dot(-6, 0, 8, AppTheme.marigold)
      ..dot(-6, 0, 3, AppTheme.peacock);
    pen.canvas.restore();
  }
}

/// A banknote with its middle at [x], [y].
void _note(JobPen pen, double x, double y, String symbol) => pen
  ..rect(x - 19, y - 11, 38, 22, AppTheme.leaf, 4)
  ..rect(x - 16, y - 8, 32, 16, AppTheme.cream, 3)
  ..words(
    symbol,
    Offset(x, y - 7),
    AppTheme.display(14, height: 1, color: AppTheme.leaf),
    most: 18,
  );

/// A page of the khata. Money comes, or goes, and what is left to pay gets less.
class _Money extends JobPlay {
  _Money(super.words, {this.comes = true}) : super(x: 128, toRight: true);

  /// To the shop. Otherwise the shop pays.
  final bool comes;

  late final _way = motion(0, speed: 2.6), _written = motion(0, speed: 7);
  late final _rest = motion(0, speed: 7), _tick = motion(0, speed: 8);

  @override
  Future<void> run(ValueChanged<int> line) async {
    him
      ..look = const Offset(245, 60)
      ..play(Move.think);
    await after(1.7);
    line(1);
    him.look = null;
    _way.to = 1;
    him.play(Move.yes);
    await after(1.5);
    him
      ..mood = Mood.work
      ..point = const Offset(226, 92);
    _written.to = 1;
    await after(1.1);
    him
      ..mood = Mood.happy
      ..point = null;
    line(2);
    _rest.to = 1;
    _tick.to = 1;
    him.play(Move.clap);
    await after(1.9);
  }

  @override
  void last() {
    for (final it in [_way, _written, _rest, _tick]) {
      it.set(1);
    }
    him.mood = Mood.happy;
  }

  @override
  void draw(JobPen pen) {
    // The red book, and its open page.
    pen
      ..rect(182, 16, 126, 144, AppTheme.rani, 8)
      ..rect(190, 22, 112, 132, AppTheme.cream, 4);
    for (var i = 0; i < 3; i++) {
      pen.rect(200, 56 + i * 32, 92, 1.4, AppTheme.creamShade);
    }
    final symbol = words.symbol;
    void sum(String text, double y, double size, Color color, double grown) {
      if (grown <= .02) return;
      pen.canvas
        ..save()
        ..translate(246, y + size / 2)
        ..scale(grown);
      pen.words(
        text,
        Offset(0, -size / 2),
        AppTheme.display(size, height: 1, color: color),
        most: 92,
      );
      pen.canvas.restore();
    }

    sum('${symbol}500', 32, 20, AppTheme.dangerColor, 1);
    sum('- ${symbol}300', 65, 18, AppTheme.successColor, _written.now);
    if (_rest.now > .02) {
      pen.rect(246 - 26 * _rest.now, 41, 52 * _rest.now, 2.4, AppTheme.toyInk);
    }
    sum('${symbol}200', 96, 24, AppTheme.toyInk, _rest.now);
    pen
      ..tick(300, 24, _tick.now)
      ..toy(comes ? 'bag' : 'cartons', 14, JobPlay.floor, .6);
    him.paint(pen.canvas);
    final k = comes ? _way.now : 1 - _way.now;
    // From them into the book, or the other way round, in a bow over his head.
    if (_way.now > .01 && _way.now < .985) {
      _note(
        pen,
        46 + 170 * k,
        104 - math.sin(k * math.pi) * 62 - 24 * k,
        symbol,
      );
    }
  }
}

/// A message goes to one after the other, and each of them has got it.
class _Asked extends JobPlay {
  _Asked(super.words) : super(x: 70, toRight: true);

  static const _people = [
    ('A', 40.0, AppTheme.marigold),
    ('G', 88.0, AppTheme.leaf),
    ('S', 136.0, AppTheme.rani),
  ];
  late final _went = [for (final _ in _people) motion(0, speed: 3.6)];
  late final _got = [for (final _ in _people) motion(0, speed: 8)];
  late final _typed = motion(0, speed: 6);

  @override
  Future<void> run(ValueChanged<int> line) async {
    him
      ..look = const Offset(260, 88)
      ..play(Move.think);
    await after(1.7);
    line(1);
    him
      ..look = null
      ..point = const Offset(130, 112);
    _typed.to = 1;
    him.play(Move.yes);
    await after(1.5);
    him.point = null;
    line(2);
    for (final (i, went) in _went.indexed) {
      went.to = 1;
      await after(.7);
      _got[i].to = 1;
    }
    him.play(Move.clap);
    await after(1.8);
  }

  @override
  void last() {
    for (final it in [..._went, ..._got, _typed]) {
      it.set(1);
    }
  }

  @override
  void draw(JobPen pen) {
    // His phone, with the message in it.
    pen
      ..rect(110, 78, 52, 82, AppTheme.toyInk, 9)
      ..rect(115, 85, 42, 66, AppTheme.sky, 5);
    if (_typed.now > .02) {
      pen.canvas
        ..save()
        ..translate(120, 96)
        ..scale(_typed.now);
      _bubble(pen, 0, 0);
      pen.canvas.restore();
    }
    for (final (i, (letter, y, color)) in _people.indexed) {
      pen
        ..rect(246, y - 20, 40, 40, color, 10)
        ..words(
          letter,
          Offset(266, y - 11),
          AppTheme.display(20, height: 1, color: AppTheme.cream),
        )
        ..tick(290, y - 16, _got[i].now);
      final k = _went[i].now;
      if (k > .01 && k < .97) {
        _bubble(
          pen,
          120 + 110 * k,
          96 + (y - 100) * k - math.sin(k * math.pi) * 18,
        );
      }
    }
    him.paint(pen.canvas);
  }

  /// What is written in it, as two lines and the sign for money.
  void _bubble(JobPen pen, double x, double y) => pen
    ..rect(x, y, 32, 24, Colors.white, 6)
    ..rect(x + 5, y + 6, 13, 3, AppTheme.sceneQuiet, 1.5)
    ..rect(x + 5, y + 13, 10, 3, AppTheme.sceneQuiet, 1.5)
    ..words(
      words.symbol,
      Offset(x + 24, y + 5),
      AppTheme.display(13, height: 1, color: AppTheme.leaf),
      most: 12,
    );
}

/// Two broken packs go into a box, and their van fetches it.
class _GoodsBack extends JobPlay {
  _GoodsBack(super.words) : super(x: 172, toRight: true);

  int _onShelf = 5, _inBox = 0, _number = 28;
  bool _carries = false, _boxStands = true;
  late final _van = motion(-150, speed: 3.4), _pop = motion(0, speed: 4);

  @override
  Future<void> run(ValueChanged<int> line) async {
    him
      ..look = const Offset(262, 90)
      ..play(Move.shrug);
    await after(1.7);
    line(1);
    him.look = null;
    for (var i = 0; i < 2; i++) {
      await goes(206);
      _onShelf--;
      _carries = true;
      await goes(162);
      _carries = false;
      _inBox++;
      _number--;
      _pop.now = 1;
      await after(.25);
    }
    line(2);
    _van.to = 2;
    await after(1.4);
    _boxStands = false;
    him.play(Move.hello);
    await after(.8);
    _van.to = -170;
    await after(1.7);
  }

  @override
  void last() {
    _onShelf = 3;
    _number = 26;
    _boxStands = false;
    him.at = const Offset(180, JobPlay.floor);
    // It is still there, so that one sees where the box went.
    _van.set(2);
  }

  @override
  void draw(JobPen pen) {
    pen
      ..shelf(_onShelf)
      ..number(
        _number,
        words.inStock,
        color: _number < 28 ? AppTheme.warningColor : AppTheme.toyInk,
        pop: _pop.now,
      );
    // What is wrong with them: a mark on the two on the board.
    for (final (x, y) in JobPen.places.take(_onShelf).skip(3)) {
      pen
        ..dot(x + 12, y - 16, 9, AppTheme.dangerColor)
        ..words(
          '!',
          Offset(x + 12, y - 23),
          AppTheme.display(14, height: 1, color: AppTheme.cream),
        );
    }
    pen.canvas
      ..save()
      ..translate(_van.now, JobPlay.floor + 1 - toyTempo.height * .8)
      ..scale(.8);
    paintTempo(ToyPen(pen.canvas), load: _boxStands ? 0 : 1);
    pen.canvas.restore();
    if (_boxStands) {
      for (var i = 0; i < _inBox; i++) {
        pen.toy('chai', 122 + i * 15, JobPlay.floor - 22, .22);
      }
      pen.toy('box', 116, JobPlay.floor, .46);
    }
    him.paint(pen.canvas);
    if (_carries) pen.carried(him);
  }
}

enum _OnPaper { name, address, phone, taxId, qr }

/// A bill as it comes out of the printer. He writes on it, once.
class _Paper extends JobPlay {
  _Paper(super.words, this._what)
    : super(x: _what == _OnPaper.qr ? 92 : 118, toRight: true);

  final _OnPaper _what;

  /// The phone of the customer needs room beside it.
  double get _left => _what == _OnPaper.qr ? 144 : 172;
  int _letters = 0;
  late final _tick = motion(0, speed: 8), _qr = motion(0, speed: 5);
  late final _paid = motion(0, speed: 7);

  String get _text => switch (_what) {
    _OnPaper.name => words.shop,
    _OnPaper.address => 'Main Bazaar, Indore',
    _OnPaper.phone => 'Phone 98765 43210',
    _OnPaper.taxId => 'GSTIN 27ABCDE1234F1Z5',
    _OnPaper.qr => 'myshop@upi',
  };

  @override
  Future<void> run(ValueChanged<int> line) async {
    final written = Offset(_left + 14, _what == _OnPaper.qr ? 140 : 40);
    him
      ..look = written
      ..play(Move.hello);
    await after(1.4);
    if (_what != _OnPaper.qr) line(1);
    him
      ..stop()
      ..mood = Mood.work
      ..point = written;
    for (var i = 1; i <= _text.length; i++) {
      _letters = i;
      await after(1.5 / _text.length);
    }
    him
      ..mood = Mood.happy
      ..point = null
      ..look = null;
    await after(.4);
    if (_what == _OnPaper.qr) {
      line(1);
      _qr.to = 1;
      him.play(Move.aha);
      await after(1.7);
      line(2);
      _paid.to = 1;
      await after(.5);
    } else {
      line(2);
    }
    _tick.to = 1;
    him.play(Move.clap);
    await after(1.9);
  }

  @override
  void last() {
    _letters = _text.length;
    _tick.set(1);
    _qr.set(1);
    _paid.set(1);
    him.mood = Mood.happy;
  }

  @override
  void draw(JobPen pen) {
    const wide = 118.0, top = 14.0;
    final left = _left;
    pen.rect(left, top, wide, 150, Colors.white, 6);
    final middle = left + wide / 2;
    final typed = _text.substring(0, _letters);
    // What was there before, and what is being written now.
    if (_what == _OnPaper.name) {
      if (_letters == 0) {
        pen.rect(left + 22, top + 13, wide - 44, 13, AppTheme.sceneQuiet, 4);
      }
      pen.title(typed, Offset(middle, top + 9), wide - 16, AppTheme.peacock);
    } else {
      pen.title(
        words.shop,
        Offset(middle, top + 7),
        wide - 16,
        AppTheme.peacock,
      );
    }
    if (_what != _OnPaper.name && _what != _OnPaper.qr) {
      pen.words(
        typed,
        Offset(middle, top + 36),
        JobPen.small.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: AppTheme.rani,
        ),
        most: wide - 14,
      );
    }
    // The lines of the bill.
    for (var i = 0; i < 3; i++) {
      pen
        ..rect(left + 12, top + 52 + i * 12, 50, 6, AppTheme.sceneQuiet, 3)
        ..rect(left + 82, top + 52 + i * 12, 24, 6, AppTheme.sceneQuiet, 3);
    }
    pen
      ..rect(left + 12, top + 89, wide - 24, 1.6, AppTheme.dividerStrong)
      ..rect(left + 70, top + 95, 36, 8, AppTheme.peacock, 3);
    if (_what == _OnPaper.qr) {
      pen.words(
        typed,
        Offset(left + 12, top + 126),
        JobPen.small.copyWith(
          fontWeight: FontWeight.w700,
          color: AppTheme.rani,
        ),
        fromLeft: true,
        most: 52,
      );
      _drawQr(pen, left + 71, top + 108, _qr.now);
      if (_paid.now > .02) {
        // The phone of the customer looks at it.
        pen.canvas
          ..save()
          ..translate(left + wide + 14 + 70 * (1 - _paid.now), top + 80);
        pen
          ..rect(-6, 0, 40, 68, AppTheme.toyInk, 8)
          ..rect(-2, 5, 32, 58, AppTheme.sky, 5)
          ..tick(14, 34, _tick.now);
        pen.canvas.restore();
      }
    } else {
      pen.tick(left + wide - 2, top + 4, _tick.now);
    }
    him.paint(pen.canvas);
  }

  /// Square by square, as it grows.
  static void _drawQr(JobPen pen, double x, double y, double grown) {
    const side = 9, one = 4.0;
    final many = (side * side * grown).round();
    for (var i = 0; i < many; i++) {
      final row = i ~/ side, column = i % side;
      // Rings in three corners, and a pattern between them.
      int from(int r, int c) => math.max((row - r).abs(), (column - c).abs());
      final near = [
        from(1, 1),
        from(1, side - 2),
        from(side - 2, 1),
      ].reduce(math.min);
      final isDark = near <= 1
          ? near == 1
          : near > 2 && (row * 7 + column * 5 + row * column) % 3 != 1;
      if (isDark) {
        pen.rect(x + column * one, y + row * one, one, one, AppTheme.toyInk);
      }
    }
  }
}
