import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../config/need_guides.dart';
import '../../config/shop_options.dart';
import '../../services/home_look.dart';
import '../../services/setup_chat_service.dart';
import '../../services/setting_changes.dart';
import '../../services/setup_guide.dart';
import '../../services/setup_talk.dart';
import '../../services/shop_settings.dart';
import '../../services/unsent_changes.dart';
import '../ai/actions/nova_yes_no.dart';

/// One thing in the talk, from top to bottom.
sealed class SetupTurn {}

/// Nova says something. With [asks] it is the question about that setting.
class NovaSays extends SetupTurn {
  NovaSays(
    this.text, {
    this.more = '',
    this.asks,
    this.wrong = false,
    bool same = false,
  }) : same = same || asks != null;

  final String text;

  /// A quieter line under it: why it matters.
  final String more;
  final ShopOption? asks;

  /// The same words in every shop, so her voice for them is made only once.
  final bool same;

  /// Something did not work.
  final bool wrong;
}

/// The moving picture of a setting.
class NovaShows extends SetupTurn {
  NovaShows(this.option);
  final ShopOption option;
}

/// What the shop has already in this part, to tap and look at.
class NovaHas extends SetupTurn {
  NovaHas(this.options);
  final List<NeedOption> options;
}

/// Something was turned on, and this is where it is.
class NovaPlaced extends SetupTurn {
  NovaPlaced(this.option);
  final NeedOption option;
}

/// An answer, or anything else somebody typed or said. With [about] it can be
/// changed.
class YouSaid extends SetupTurn {
  YouSaid(this.text, {this.about, this.at});
  final String text;
  ShopOption? about;

  /// The question that was open when it was said, whether it was an answer to it
  /// or not.
  final ShopOption? at;
}

enum OfferState { open, saving, done, refused, undone }

/// What somebody wants of the page by what they said: to leave it, or to go on
/// to the next part.
enum TalkWish { none, leave, next }

/// Changes nobody was asked about, shown before they are made.
class NovaOffers extends SetupTurn {
  NovaOffers(this.made, {this.already = const [], this.missed = const []});

  final SettingChanges made;

  /// Asked for as well, and so already.
  final List<SetupChange> already;

  /// Asked for as well, and not understood.
  final List<String> missed;

  /// [missed], said to them.
  static String notGot(List<String> missed) => missed.isEmpty
      ? ''
      : 'I did not get "${missed.join('" and "')}". Please say it another way.';
  OfferState state = OfferState.open;

  List<SetupChange> get changes => made.changes;
}

/// The end of a part: what was chosen, and where to go from here.
class PartFinished extends SetupTurn {
  PartFinished(this.part);
  final SetupPart part;
}

/// Runs the setup talk: what is asked, what an answer does, and what is said
/// back.
///
/// The app leads. It knows every question and saves every answer itself, so the
/// talk works with no internet to the assistant and can never claim something
/// that did not happen. The assistant is only asked what somebody's own words
/// mean, when the phone cannot tell.
class SetupTalkController extends ChangeNotifier {
  SetupTalkController({
    required this.shop,
    required this.part,
    SetupChatService? service,
  }) : _service = service ?? SetupChatService(),
       _ownsService = service == null;

  /// The settings as they are at this moment.
  final ShopSettings Function() shop;

  /// The part being talked through, or null to just listen.
  final SetupPart? part;
  final SetupChatService _service;
  final bool _ownsService;

  final List<SetupTurn> turns = [];

  ShopOption? _asking;
  ShopOption? get asking => _asking;

  /// An answer is being saved; another tap must not save it twice.
  bool _saving = false;
  bool get saving => _saving;

  /// The assistant is being asked.
  bool _thinking = false;
  bool get thinking => _thinking;

  /// Left for later in this sitting.
  final Set<String> _passed = {};
  bool _gone = false;

  SetupGuide get guide => SetupGuide(shop());

  static const Map<SetupPart, String> _openings = {
    SetupPart.shop: 'First, your shop. This is what customers see on a bill.',
    SetupPart.selling: 'Let us set up how you sell.',
    SetupPart.bills: 'Now your bills. Watch the bill change as you answer.',
    SetupPart.stock: 'Now your products, and how you keep them.',
    SetupPart.buying: 'How you buy, and what you make or repair.',
    SetupPart.money: 'What do you want to know about your money?',
    SetupPart.phone: 'A few things only for the phone or computer you use now.',
    SetupPart.helpers: 'Now the people who work with you.',
    SetupPart.products: 'Last thing: your products.',
  };

  /// The shop's settings were read again. What was answered on another phone is
  /// not asked here once more, as long as nobody has said anything yet.
  void catchUp() {
    final asking = _asking;
    if (_gone || asking == null || _first != null || !guide.isSettled(asking)) {
      return;
    }
    if (turns.any((t) => t is YouSaid)) return;
    turns.clear();
    start();
  }

  ShopOption? _first;

  /// Opens the talk, at [first] when somebody came for that.
  void start({ShopOption? first}) {
    _first = first;
    final part = this.part;
    if (part == null) {
      _say(
        NovaSays(
          'Tell me what you want to change, or ask what something is.',
          more: 'I show you first. Nothing changes before you say yes.',
          same: true,
        ),
      );
      return;
    }
    final have = [
      for (final o in guide.asksIn(part).whereType<NeedOption>())
        if (o.get(shop())) o,
    ];
    if (first != null) {
      _ask(first);
      return;
    }
    turns.add(NovaSays(_openings[part]!, same: true));
    if (have.isNotEmpty) turns.add(NovaHas(have));
    _next();
  }

  // ---------------------------------------------------------------------------
  // Asking
  // ---------------------------------------------------------------------------

  void _next() {
    final part = this.part;
    if (part == null) {
      _asking = null;
      notifyListeners();
      return;
    }
    final option = guide.nextIn(part, passed: _passed);
    if (option == null) {
      _asking = null;
      // The list at the end is one list, too: it comes along.
      turns.removeWhere((t) => t is PartFinished);
      _say(PartFinished(part));
    } else {
      _ask(option);
    }
  }

  /// What comes after the open question, as far as that can be known before it
  /// is answered.
  ShopOption? get upNext {
    final part = this.part, asking = _asking;
    if (part == null || asking == null) return null;
    return guide.nextIn(part, passed: {..._passed, asking.id});
  }

  /// How many questions of this part are open, with none of them being asked:
  /// something switched on in the list at the end has brought them up.
  int get waiting {
    final part = this.part;
    if (part == null || _asking != null) return 0;
    final now = guide;
    return now
        .asksIn(part)
        .where((o) => !now.isSettled(o) && !_passed.contains(o.id))
        .length;
  }

  /// Goes on with those.
  void goOn() {
    if (_saving || waiting == 0) return;
    _next();
  }

  void _ask(ShopOption option) {
    _asking = option;
    turns.add(NovaSays(option.ask, more: option.why, asks: option));
    if (option.picture != OptionPicture.none || option is NeedOption) {
      _show(option);
    }
    notifyListeners();
  }

  /// The bill is one bill: it moves along with the talk rather than being
  /// there once for every question about it.
  void _show(ShopOption option) {
    if (option.picture == OptionPicture.bill) {
      turns.removeWhere(
        (t) => t is NovaShows && t.option.picture == OptionPicture.bill,
      );
    }
    turns.add(NovaShows(option));
  }

  void _say(SetupTurn turn) {
    turns.add(turn);
    notifyListeners();
  }

  /// Goes back to [option], from an answer above or a row at the end.
  void change(ShopOption option) {
    if (_saving) return;
    _passed.remove(option.id);
    _ask(option);
  }

  void skip() {
    final option = _asking;
    if (option == null || _saving) return;
    _passed.add(option.id);
    turns.add(YouSaid('Later', about: option));
    _next();
  }

  /// They have none of it. As good an answer as any, and not asked again.
  Future<void> none() async {
    final option = _asking;
    if (option == null || option.none.isEmpty || _saving) return;
    turns.add(YouSaid(option.none, about: option));
    await _hasNone(option);
  }

  Future<void> _hasNone(ShopOption option) async {
    if (option.noneTurnsOff case final need?) {
      turns.add(NovaSays('Only a shop with a GST number may charge GST.'));
      _offer([SetupChange(ShopOptions.byId(need)!, false)]);
      return;
    }
    if (option is TextOption && option.value(shop()) != null) {
      // There was one. Now there is not.
      await _save(option, '');
      return;
    }
    _settled([option.id]);
    _next();
  }

  // ---------------------------------------------------------------------------
  // Answering
  // ---------------------------------------------------------------------------

  /// Waits for [save], but not for the internet: with none the answer is kept
  /// here and the talk goes on.
  Future<bool> _keep(ShopOption option, Future<bool> save) =>
      UnsentChanges.instance.keep(save, refused: () => _refused(option));

  /// One that was kept for the internet was not taken after all.
  void _refused(ShopOption option) {
    if (_gone) return;
    unawaited(shop().settings.forgetGuideAnswered([option.id]));
    // Above a card that waits, not between it and its yes.
    turns.insert(
      hasOpenOffer ? turns.length - 1 : turns.length,
      NovaSays(
        '"${option.title}" did not save. It is as it was before.',
        wrong: true,
      ),
    );
    notifyListeners();
  }

  /// Saves [value] as the answer to the open question.
  Future<void> answer(Object value) async {
    final option = _asking;
    if (option == null || _saving) return;
    turns.add(
      YouSaid(
        option is SwitchOption
            ? (value == true ? option.yes : option.no)
            : option.say(value, shop()),
        about: option,
      ),
    );
    await _save(option, value);
  }

  /// Saves a list as it was left: [add] put on it, [remove] taken off.
  Future<void> answerList(List<String> add, List<String> remove) async {
    final option = _asking;
    if (option is! ListOption || _saving) return;
    final after = [
      for (final name in option.items(shop()))
        if (!remove.contains(name)) name,
      ...add,
    ];
    turns.add(
      YouSaid(
        after.isEmpty ? 'None' : option.say(after, shop()),
        about: option,
      ),
    );
    _busy(true);
    final kept = <String>[];
    for (final name in remove) {
      if (!await _keep(option, option.remove(shop(), name))) kept.add(name);
      if (_gone) return;
    }
    if (kept.isNotEmpty) {
      turns.add(
        NovaSays(
          '${kept.join(', ')} stayed on the list.',
          more: 'Something may still be using it.',
          wrong: true,
        ),
      );
    }
    await _save(option, add);
  }

  Future<void> _save(
    ShopOption option,
    Object value, {
    bool sayBack = false,
  }) async {
    _busy(true);
    final now = shop();
    // Saying again what is already so needs no internet.
    final ok =
        SetupTalk.isAlready(option, value, now) ||
        await _keep(option, option.save(now, value));
    if (_gone) return;
    _saving = false;
    if (!ok) {
      _say(
        NovaSays(
          'That did not save. Check your internet and try again.',
          wrong: true,
        ),
      );
      return;
    }
    _settled([option.id]);
    if (option is NeedOption && value == true) {
      _turnedOn(option);
    } else if (sayBack) {
      turns.add(_saidBack('${option.title}: ${option.say(value, shop())}.'));
    }
    _next();
  }

  static NovaSays _saidBack(String understood) => NovaSays(
    understood,
    more: 'Not right? Tap the pencil next to your words.',
  );

  /// Flips a switch in the list at the end, or on a picture that was opened.
  /// False when it did not save.
  Future<bool> flip(SwitchOption option, bool on) async {
    final ok = await _keep(option, option.save(shop(), on));
    if (!ok || _gone) return ok;
    _settled([option.id]);
    if (option is NeedOption && on) _reopen(option);
    notifyListeners();
    return true;
  }

  /// Says where [option] is, and opens again what it makes incomplete.
  void _turnedOn(NeedOption option) {
    turns.add(NovaPlaced(option));
    _reopen(option);
  }

  void _reopen(NeedOption option) {
    final again = guide.reopenedBy(option);
    if (again.isEmpty) return;
    unawaited(
      shop().settings.forgetGuideAnswered([for (final o in again) o.id]),
    );
    _passed.removeAll([for (final o in again) o.id]);
  }

  /// A page that was opened, with nothing to show for it yet.
  PageOption? _lookedAt;

  /// Something came of it after all: typing in a product has a page of its own,
  /// that opens when the list of ways to add them has closed.
  void lookAgain() {
    final option = _lookedAt;
    if (option == null || _asking?.id != option.id || _saving) return;
    if (!option.isOpenStill!(shop())) visited(option);
  }

  /// The page of [option] was opened and left again.
  void visited(PageOption option) {
    if (option.isOpenStill?.call(shop()) ?? false) {
      // Nothing came of it. The question is still the same.
      _lookedAt = option;
      notifyListeners();
      return;
    }
    _lookedAt = null;
    _settled([option.id]);
    if (_asking?.id == option.id) {
      turns.add(YouSaid(option.button, about: option));
      _next();
    }
  }

  void _settled(Iterable<String> ids) =>
      unawaited(shop().settings.markGuideAnswered(ids));

  void _busy(bool on) {
    _saving = on;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Listening
  // ---------------------------------------------------------------------------

  /// The card that waits for a yes or a no. It is always the last thing there is.
  NovaOffers? get _waitingCard => switch (turns.lastOrNull) {
    final NovaOffers card when card.state == OfferState.open => card,
    _ => null,
  };

  /// Takes a line somebody typed or said.
  Future<TalkWish> hear(String text) async {
    final said = text.trim();
    if (said.isEmpty || _saving || _thinking) return TalkWish.none;
    // A card is waiting for a yes or a no, and this is it. It used to be taken
    // for the answer to the question behind the card: a shop was called "yes".
    if (_waitingCard case final card?) {
      final yes = novaSaidYes(said) || SetupTalk.saysChangeIt(said);
      if (yes || novaSaidNo(said) || SetupTalk.saysLater(said)) {
        turns.add(YouSaid(said));
        yes ? await accept(card) : refuse(card);
        return TalkWish.none;
      }
    }
    final asking = _asking;
    final mine = YouSaid(said, at: asking);
    turns.add(mine);

    switch (SetupTalk(shop()).hear(said, asking: asking)) {
      case HeardAnswer(:final value):
        mine.about = asking;
        if (asking is PageOption) {
          notifyListeners();
          return TalkWish.none;
        }
        if (!asking!.canGoBack && !SetupTalk.isAlready(asking, value, shop())) {
          // One slip of a finger here would stay for good.
          _offer([SetupChange(asking, value)]);
        } else {
          await _save(asking, value);
        }
      case HeardWrong(:final problem):
        _say(NovaSays(problem, wrong: true));
      case HeardChanges(:final changes, :final missed):
        _offer(changes, missed: missed);
      case HeardAbout(:final options):
        _explain(options);
      case HeardNone():
        mine.about = asking;
        await _hasNone(asking!);
      case HeardSkip():
        if (asking == null) {
          if (waiting == 0) {
            notifyListeners();
            return TalkWish.next;
          }
          _next();
        } else {
          _passed.add(asking.id);
          mine.about = asking;
          _next();
        }
      case HeardStop():
        notifyListeners();
        return TalkWish.leave;
      case HeardGuess(:final guess):
        await _askAssistant(said, asking, mine, guess: guess);
      case HeardNothing():
        await _askAssistant(said, asking, mine);
    }
    return TalkWish.none;
  }

  /// Asks what [said] means. With no assistant to ask, [guess] is what the phone
  /// made of it: to be shown, not done.
  Future<void> _askAssistant(
    String said,
    ShopOption? asking,
    YouSaid mine, {
    SetupHeard? guess,
  }) async {
    _thinking = true;
    notifyListeners();
    final reply = await _service.ask(
      said,
      shop: shop(),
      asking: asking,
      history: _history(),
    );
    if (_gone) return;
    _thinking = false;
    if (reply == null) {
      switch (guess) {
        case HeardChanges(:final changes, :final missed):
          _offer(changes, missed: missed);
        case HeardAnswer(:final List value) when asking is ListOption:
          _tick(value);
        case HeardAnswer(:final value) when asking != null:
          // Nothing changes when it is like that already.
          SetupTalk.isAlready(asking, value, shop())
              ? await _understood(mine, asking, value)
              : _offer([SetupChange(asking, value)]);
        case HeardWrong(:final problem):
          _say(NovaSays(problem, wrong: true));
        default:
          _say(
            NovaSays(
              'I did not get that.',
              same: true,
              more: asking == null
                  ? 'Try "GST 18%", "turn on expiry dates" or "what is job '
                        'work?".'
                  : 'Tap an answer below, or say it another way.',
            ),
          );
      }
      return;
    }
    if (reply.problem.isNotEmpty) {
      turns.add(NovaSays(reply.problem, wrong: true));
    } else if (reply.text.isNotEmpty) {
      turns.add(NovaSays(reply.text));
    }
    for (final option in reply.show) {
      // The one in question has its picture up there already.
      if (option.id == asking?.id) continue;
      if (option.picture != OptionPicture.none || option is NeedOption) {
        _show(option);
      }
    }
    final answer = _asking?.id == asking?.id ? reply.answer : null;
    final now = shop();
    if (reply.none &&
        asking != null &&
        _asking?.id == asking.id &&
        // What is there already is not taken away on a hint.
        asking.value(now) == null) {
      mine.about = asking;
      if (asking.noneTurnsOff == null) {
        turns.add(_saidBack('${asking.title}: ${asking.noneShown}.'));
      }
      await _hasNone(asking);
      return;
    }
    final wishes = [
      for (final wish in [...reply.changes, ...reply.maybe])
        // "It is like that already" only when there is nothing else to say.
        if ((reply.text.isEmpty && answer == null) ||
            !SetupTalk.isAlready(wish.option, wish.value, now))
          wish,
    ];
    if (asking is PageOption && answer != null) {
      if (answer == true) {
        turns.add(NovaSays('Then tap "${asking.button}" below.'));
      } else if (asking.none.isNotEmpty) {
        mine.about = asking;
        await _hasNone(asking);
      }
    } else if (answer != null && asking != null) {
      if (!asking.canGoBack || (asking is ListOption && wishes.isNotEmpty)) {
        wishes.add(SetupChange(asking, answer));
      } else if (asking is ListOption && answer is List) {
        _tick(answer);
        return;
      } else {
        await _understood(mine, asking, answer);
        if (_gone) return;
      }
    } else if (wishes.isEmpty && reply.problem.isEmpty) {
      _backTo(asking);
    }
    // The card comes last, below the next question: a yes is for the card.
    wishes.isEmpty ? notifyListeners() : _offer(wishes);
  }

  /// Takes [value] for the answer in [mine]. It was not said in so many words, so
  /// it is said back, and can be changed.
  Future<void> _understood(YouSaid mine, ShopOption asking, Object value) {
    mine.about = asking;
    return _save(asking, value, sayBack: true);
  }

  /// Names out of a longer line, for the list on the screen to tick. They are
  /// saved with the others there, once somebody has looked.
  List<String> _names = const [];

  /// Those, once.
  List<String> takeNames() {
    final names = _names;
    _names = const [];
    return names;
  }

  void _tick(List<Object?> names) {
    _names = [for (final name in names) '$name'];
    _say(
      NovaSays(
        'I ticked these below: ${_names.join(', ')}.',
        more: 'Is that right? Then press Save.',
      ),
    );
  }

  /// The last few lines, for the assistant.
  ///
  /// Without the answers the phone has read by itself, and without a try at a
  /// typed one that went wrong: a UPI ID, a phone number or an address is nobody's
  /// business but the shop's, and the assistant can do without them.
  List<({bool mine, String text})> _history() {
    final lines = [
      for (final (i, turn) in turns.indexed)
        if (turn case NovaSays(:final text))
          (mine: false, text: text)
        else if (turn case YouSaid(
          :final text,
          about: null,
          :final at,
        ) when at is! TextOption && !_wasPrivate(i))
          (mine: true, text: text),
    ];
    // The last one is what is being asked now.
    final before = lines.take(lines.length - 1).toList();
    return before.length <= 6 ? before : before.sublist(before.length - 6);
  }

  /// Whether the line at [i] led to a card about something private.
  bool _wasPrivate(int i) => switch (turns.elementAtOrNull(i + 1)) {
    NovaOffers(:final changes) => changes.any((c) => c.option.isPrivate),
    _ => false,
  };

  void _explain(List<ShopOption> options) {
    final now = shop();
    for (final option in options) {
      final set = option.shown(now);
      turns.add(
        NovaSays(
          option is NeedOption
              ? option.guide.what
              : '${option.title}. ${option.why}'.trim(),
          more: option is NeedOption || set.isEmpty ? '' : 'Now: $set',
        ),
      );
      if (option.picture != OptionPicture.none || option is NeedOption) {
        _show(option);
      }
    }
    // Something that is off can be had right here.
    final off = [
      for (final option in options.whereType<NeedOption>())
        if (!option.get(now) && option.id != _asking?.id && option.fits(now))
          SetupChange(option, true),
    ];
    if (off.isNotEmpty) {
      _offer(off);
    } else {
      _backTo(_asking);
      notifyListeners();
    }
  }

  /// The open question once more, short, after something else came in between.
  void _backTo(ShopOption? asking) {
    if (asking == null) return;
    turns.add(NovaSays(asking.ask, asks: asking));
  }

  // ---------------------------------------------------------------------------
  // Changes that were not the answer
  // ---------------------------------------------------------------------------

  void _offer(List<SetupChange> asked, {List<String> missed = const []}) {
    final now = shop();
    // With what comes along or goes away, wherever the wish came from: nothing
    // changes that is not on the card.
    final changes = SetupTalk(now).withNeeds(asked);
    final fresh = [
      for (final change in changes)
        if (!SetupTalk.isAlready(change.option, change.value, now)) change,
    ];
    if (fresh.isEmpty) {
      turns.add(
        NovaSays(
          'It is like that already.',
          more: [
            for (final c in changes)
              '${c.option.title}: ${c.option.shown(now)}',
            if (missed.isNotEmpty) NovaOffers.notGot(missed),
          ].join('\n'),
        ),
      );
      _backTo(_asking);
      notifyListeners();
      return;
    }
    _say(
      NovaOffers(
        SettingChanges(shop, fresh, refused: _refused),
        already: [
          for (final change in changes)
            if (!fresh.contains(change)) change,
        ],
        missed: missed,
      ),
    );
  }

  /// Whether a change waits for a yes or a no, or is being saved after a yes.
  bool get hasOpenOffer =>
      _waitingCard != null ||
      turns.any((t) => t is NovaOffers && t.state == OfferState.saving);

  Future<void> accept(NovaOffers offer) async {
    if (offer.state != OfferState.open || _saving) return;
    offer.state = OfferState.saving;
    _busy(true);
    final ok = await offer.made.make();
    if (_gone) return;
    _saving = false;
    if (!ok) {
      offer.state = OfferState.open;
      // The card comes along to the end, with the button to try again.
      turns
        ..remove(offer)
        ..add(
          NovaSays(
            'That did not save. Check your internet and try again.',
            wrong: true,
          ),
        )
        ..add(offer);
      notifyListeners();
      return;
    }
    offer.state = OfferState.done;
    for (final change in offer.changes) {
      if (change.option case final NeedOption need when change.value == true) {
        _turnedOn(need);
      }
    }
    _afterOffer();
  }

  void refuse(NovaOffers offer) {
    if (offer.state != OfferState.open || _saving) return;
    offer.state = OfferState.refused;
    _afterOffer();
  }

  /// Back to the question that was open, unless the card has answered it. When
  /// none was, on to those the change has brought up: with GST there is a rate.
  void _afterOffer() {
    final asking = _asking;
    if (asking == null) {
      waiting > 0 ? _next() : notifyListeners();
    } else if (guide.isSettled(asking) || !asking.applies(shop())) {
      _next();
    } else {
      _backTo(asking);
      notifyListeners();
    }
  }

  Future<void> undo(NovaOffers offer) async {
    if (offer.state != OfferState.done || _saving) return;
    _busy(true);
    final ok = await offer.made.undo();
    if (_gone) return;
    _saving = false;
    if (!ok) {
      _say(NovaSays('I could not put that back. Try again.', wrong: true));
      return;
    }
    offer.state = OfferState.undone;
    final now = shop();
    for (final option in offer.made.stays) {
      turns.add(
        NovaSays(
          '${option.title} stays ${option.shown(now)}.',
          more: option.canGoBack
              ? ''
              : 'A number that may be used already must not come again.',
        ),
      );
    }
    // A question the change had brought up may be gone with it.
    if (_asking case final asking? when !asking.applies(now)) {
      _next();
    } else {
      notifyListeners();
    }
  }

  /// Where a screen that was just turned on is.
  WhereItIs whereIs(NeedOption option) =>
      WhereItIs.of(option.guide.opens, onHome: HomeLook.of(shop()).ids);

  @override
  void dispose() {
    _gone = true;
    if (_ownsService) _service.dispose();
    super.dispose();
  }
}
