import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/shop_options.dart';
import '../../config/theme.dart';
import '../../services/home_look.dart';
import '../../services/nova_voice_service.dart';
import '../../services/nova_voices.dart';
import '../../services/rag_api_service.dart';
import '../../services/setup_chat_service.dart';
import '../../services/setup_guide.dart';
import '../../services/setup_talk.dart';
import '../../services/shop_settings.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/burst.dart';
import '../ai/actions/nova_open.dart';
import '../ai/widgets/nova_orb.dart';
import '../products/widgets/add_products_ways.dart';
import 'scenes/scene_kit.dart';
import 'setup_talk_controller.dart';
import 'widgets/answer_dock.dart';
import 'widgets/need_preview_sheet.dart';
import 'widgets/previews.dart';
import 'widgets/talk_box.dart';
import 'widgets/talk_turns.dart';
import 'widgets/unsent_line.dart';

/// Setup as a talk with Nova: one question at a time, each with a picture of
/// what it is about, and an answer that is saved the moment it is given.
class SetupChatScreen extends StatefulWidget {
  const SetupChatScreen({
    super.key,
    this.args = const SetupTalkArgs(),
    this.service,
    this.createVoice = NovaVoiceService.new,
  });

  final SetupTalkArgs args;

  /// Given in tests.
  final SetupChatService? service;
  final NovaVoiceService Function() createVoice;

  @override
  State<SetupChatScreen> createState() => _SetupChatScreenState();
}

class _SetupChatScreenState extends State<SetupChatScreen>
    with WidgetsBindingObserver {
  late SetupTalkController _talk = _open(
    SetupPart.values.asNameMap()[widget.args.part] ??
        // Somebody who came for one setting gets the rest of its part after.
        ShopOptions.byId(widget.args.optionId ?? '')?.part,
  );
  final _scroll = ScrollController();
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _list = GlobalKey<ListAnswersState>();
  NovaVoiceService? _voice;

  static const _aloudKey = 'setup_read_aloud';
  bool _aloud = false;

  /// What has been read. Not a number of lines: the bill moves along with the
  /// talk, and the next question would count as read already.
  final _told = <SetupTurn>{};
  int _seen = 0;

  /// The first line of what is new, so that it can be kept in view.
  final _newest = GlobalKey();

  SetupTalkController _open(SetupPart? part) => SetupTalkController(
    shop: () => ShopSettings.read(context),
    part: part,
    service: widget.service,
  )..addListener(_onTalk);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // A keyboard that opens takes half of the screen. What is being asked has to
    // stay in the other half.
    _focus.addListener(() {
      if (_focus.hasFocus && mounted) _follow();
    });
    // Reading aloud and understanding both need the server, which may sleep.
    unawaited(RagApiService.wake());
    final args = widget.args;
    _talk.start(first: ShopOptions.byId(args.optionId ?? ''));
    _refresh();
    if (args.say case final said? when said.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _send(said));
    }
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted || prefs.getBool(_aloudKey) != true) return;
      setState(() => _aloud = true);
      _speakNew();
    });
  }

  /// Something in the shop has changed, or this page is in front again: the first
  /// product may have been added on a page of its own.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!(ModalRoute.isCurrentOf(context) ?? true)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _talk.lookAgain();
    });
  }

  /// Back after a while: it may have been gone on with on another phone.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_talk.saving) _refresh();
  }

  void _refresh() => unawaited(
    ShopSettings.read(context).refresh().then((_) {
      if (mounted) _talk.catchUp();
    }),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _talk
      ..removeListener(_onTalk)
      ..dispose();
    _voice?.dispose();
    _scroll.dispose();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  NovaVoiceService _speaker() => _voice ??= widget.createVoice();

  void _onTalk() {
    if (!mounted) return;
    setState(() {});
    if (!_talk.saving && !_talk.thinking) _makeRoom();
    if (_talk.turns.length != _seen) {
      _seen = _talk.turns.length;
      _follow();
      _speakNew();
      final last = _talk.turns.lastOrNull;
      if (last is PartFinished && _talk.guide.nextPart == null) {
        showBurst(context);
      }
    }
  }

  /// Whether there are keys to type on. On a phone the keyboard is a part of the
  /// screen, and opens only when somebody asks for it.
  static bool get _hasKeys => switch (defaultTargetPlatform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    _ => false,
  };

  /// The box is ready for an answer that is typed. For one that is tapped, a
  /// keyboard on the screen makes room for the picture and the buttons.
  void _makeRoom() {
    final asking = _talk.asking;
    final typed =
        !_talk.hasOpenOffer &&
        (asking is TextOption ||
            asking is ListOption ||
            (asking == null && _talk.part == null));
    if (typed) {
      if (_hasKeys) _focus.requestFocus();
    } else if (!_hasKeys && _focus.hasFocus) {
      _focus.unfocus();
    }
  }

  /// Since the talk last moved to what is new.
  final _moved = Stopwatch();

  /// Brings what is new into view from its first line on: the open question,
  /// the reply to something else that was said, or the end of the part.
  void _follow() {
    _moved
      ..reset()
      ..start();
    _bringUp();
  }

  /// What is above may still be growing after that: the bill takes a moment to
  /// get its new lines, and would push the newest line out at the bottom.
  bool _onGrown(ScrollMetricsNotification notice) {
    if (notice.depth == 0 &&
        _moved.isRunning &&
        _moved.elapsedMilliseconds < 700) {
      _bringUp();
    }
    return false;
  }

  void _bringUp() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    var target = position.maxScrollExtent;
    final line = _newest.currentContext?.findRenderObject();
    final viewport = RenderAbstractViewport.maybeOf(line);
    // A card with a yes and a no is all there is to press: it is shown to its
    // end, whatever stands above it.
    if (line != null && viewport != null && !_talk.hasOpenOffer) {
      // Room for the line before it, so the talk is seen to go on. On a small
      // screen the picture needs that room more.
      final lead = position.viewportDimension < 340 ? 8 : 64;
      final start = viewport.getOffsetToReveal(line, 0).offset - lead;
      if (start < target) target = start.clamp(0, target);
    }
    if ((target - position.pixels).abs() < 1) return;
    if (reduceMotion(context)) {
      _scroll.jumpTo(target);
    } else {
      unawaited(
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 340),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  });

  // ---------------------------------------------------------------------------
  // Reading aloud, for those who would rather listen
  // ---------------------------------------------------------------------------

  Future<void> _toggleAloud() async {
    setState(() => _aloud = !_aloud);
    if (_aloud) {
      _toldWhyQuiet = false;
      _told.clear();
      _speakNew();
    } else {
      unawaited(_voice?.stopSpeaking());
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_aloudKey, _aloud);
  }

  void _speakNew() {
    if (!_aloud) return;
    final turns = _talk.turns;
    // From the last thing they said on: what came before is old.
    final from = turns.lastIndexWhere((t) => t is YouSaid) + 1;
    final lines = [
      for (final turn in turns.skip(from).where(_told.add))
        ...switch (turn) {
          NovaSays() => _lines([turn.text, turn.more], same: turn.same),
          NovaPlaced(:final option) => _lines([
            '${option.title} is on now. You find it here: '
                '${_talk.whereIs(option).said}.',
          ], same: true),
          // Somebody who listens has to hear that a yes is waited for.
          NovaOffers(:final made, :final changes) => [
            ..._lines([
              for (final (i, change) in changes.indexed)
                '${change.option.title}: ${made.describe(i)}.',
            ]),
            ..._lines(['Shall I change this?'], same: true),
          ],
          PartFinished(:final part) => _lines([
            '${part.title} is done.',
          ], same: true),
          _ => const <NovaSpeech>[],
        },
    ];
    if (lines.isNotEmpty) unawaited(_say(NovaSpeech.all(lines)));
    // The next question is there by the time this one is answered.
    if (_talk.upNext case final next?) {
      _speaker().getReady(_lines([next.ask, next.why], same: true));
    }
  }

  static List<NovaSpeech> _lines(List<String> texts, {bool same = false}) => [
    for (final text in texts)
      if (text.trim().isNotEmpty) NovaSpeech(text.trim(), 'en-IN', same: same),
  ];

  bool _toldWhyQuiet = false;

  Future<void> _say(NovaSpeech speech) async {
    await _speaker().speak(speech.text, speech: speech);
    if (!mounted || !_aloud || _toldWhyQuiet) return;
    // Once is enough: the questions are on the screen as well.
    if (_voice?.quiet case final quiet?) {
      _toldWhyQuiet = true;
      showInfoSnackBar(context, quiet.words);
    }
  }

  // ---------------------------------------------------------------------------
  // Doing
  // ---------------------------------------------------------------------------

  Future<void> _send(String text) async {
    unawaited(_voice?.stopSpeaking());
    final asking = _talk.asking;
    if (asking is ListOption && !_talk.hasOpenOffer) {
      // "Ok", "done", "all of them": as they are ticked now.
      if (SetupTalk.saysAsItIs(text)) {
        _list.currentState?.done();
        return;
      }
      final heard = SetupTalk(
        ShopSettings.read(context),
      ).hear(text, asking: asking);
      // Names join the ones to tick, so typing one does not lose the others.
      if (heard case HeardAnswer(value: final List names)) {
        _list.currentState?.addNames([for (final n in names) '$n']);
        _focus.requestFocus();
        return;
      }
    }
    final page = asking is PageOption ? asking : null;
    final before = _talk.turns.length;
    final wish = await _talk.hear(text);
    if (!mounted) return;
    if (_talk.takeNames() case final names when names.isNotEmpty) {
      _list.currentState?.addNames(names);
    }
    if (wish == TalkWish.leave) {
      _leave();
    } else if (wish == TalkWish.next) {
      final part = _talk.part;
      final next = part == null
          ? null
          : SetupGuide(ShopSettings.read(context)).after(part);
      if (next != null) _goTo(next);
    } else if (page != null &&
        _talk.asking?.id == page.id &&
        _talk.turns.length == before + 1 &&
        SetupTalk(ShopSettings.read(context)).hear(text, asking: page)
            is HeardAnswer) {
      await _openPage(page);
    }
  }

  Future<void> _openPage(PageOption option) async {
    final route = option.route;
    if (route == null) {
      await showAddProductsSheet(context);
    } else {
      await Navigator.pushNamed(context, route);
    }
    if (mounted) _talk.visited(option);
  }

  /// From a line at the end of a part. A page opens; anything else is asked
  /// again up here in the talk.
  void _change(ShopOption option) =>
      option is PageOption ? _openPage(option) : _talk.change(option);

  Future<void> _switch(SwitchOption option, bool on) async {
    if (!await _talk.flip(option, on) && mounted) {
      showErrorSnackBar(context, 'Not saved. Check your internet, try again.');
    }
  }

  void _look(NeedOption option) {
    final shop = ShopSettings.read(context);
    showNeedPreview(
      context,
      option.does,
      on: option.get(shop),
      shop: sceneShopOf(shop),
      needs: shop.needs.active,
      onChanged: (on) => _talk.flip(option, on),
    );
  }

  void _leave() {
    final navigator = Navigator.of(context);
    navigator.canPop()
        ? navigator.pop()
        : navigator.pushReplacementNamed(AppRoutes.setupGuide);
  }

  void _goTo(SetupPart part) {
    _talk
      ..removeListener(_onTalk)
      ..dispose();
    _seen = 0;
    _told.clear();
    _talk = _open(part);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _talk.start();
    setState(() {});
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final shop = ShopSettings.watch(context);
    final part = _talk.part;
    final guide = SetupGuide(shop);
    // There is room to watch Home grow with every yes.
    final wide = MediaQuery.sizeOf(context).width >= _wide;
    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        titleSpacing: Navigator.canPop(context) ? 0 : null,
        title: Text(part?.title ?? 'Change anything'),
        actions: [
          IconButton(
            tooltip: _aloud ? 'Stop reading aloud' : 'Read aloud',
            isSelected: _aloud,
            onPressed: _toggleAloud,
            icon: const Icon(Icons.volume_off_rounded),
            selectedIcon: Icon(
              Icons.volume_up_rounded,
              color: AppTheme.primary(context),
            ),
          ),
          const SizedBox(width: 4),
        ],
        bottom: part == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(18),
                // Over the talk, not over the picture beside it.
                child: Padding(
                  padding: EdgeInsets.only(right: wide ? _homeWidth : 0),
                  child: Align(
                    heightFactor: 1,
                    child: _PartProgress(guide.progressOf(part)),
                  ),
                ),
              ),
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: LayoutBuilder(
          builder: (context, box) {
            final talk = Column(
              children: [
                Expanded(child: _turns(context, shop)),
                // With a keyboard open on a small phone there is not room for
                // everything: the question stays in sight, the box to type in
                // too, and the answers scroll between them.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(
                      _boxHeight,
                      math.min(box.maxHeight * 0.7, box.maxHeight - 98),
                    ),
                  ),
                  child: _dock(context, shop, guide),
                ),
              ],
            );
            if (!wide) return talk;
            return Row(
              children: [
                Expanded(child: talk),
                Container(
                  width: _homeWidth,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.all(28),
                  // All of it, if need be a little smaller: laptops are low.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      children: [
                        Text(
                          'Your Home so far',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                        const SizedBox(height: 16),
                        HomePreview(
                          look: HomeLook.of(shop),
                          sells: shop.hasNeed('billing'),
                          shop: sceneShopOf(shop),
                          width: 250,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The box to type in, with the room around it.
  static const double _boxHeight = 116;
  static const double _wide = 1000;
  static const double _homeWidth = 340;

  Widget _turns(BuildContext context, ShopSettings shop) {
    final turns = _talk.turns;
    final asking = _talk.asking;
    final openQuestion = asking == null
        ? -1
        : turns.lastIndexWhere((t) => t is NovaSays && t.asks?.id == asking.id);
    final lastPicture = turns.lastIndexWhere((t) => t is NovaShows);
    final lastSaid = turns.lastIndexWhere((t) => t is YouSaid);
    final newest = turns.lastOrNull is PartFinished
        ? turns.length - 1
        // Something said after the question was asked, and what came of it.
        : lastSaid > openQuestion
        ? lastSaid
        : openQuestion;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onGrown,
      child: Scrollbar(
        controller: _scroll,
        // Not a lazy list: a question has to be found to be scrolled to, and a
        // talk is a few dozen lines.
        child: SingleChildScrollView(
          controller: _scroll,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(14, 16, 14, 20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, turn) in turns.indexed)
                    Padding(
                      key: i == newest ? _newest : null,
                      padding: EdgeInsets.only(
                        top: i == 0
                            ? 0
                            : turn is YouSaid || turns[i - 1] is YouSaid
                            ? 18
                            : 10,
                      ),
                      child: FadeSlideIn(
                        child: _turn(
                          context,
                          shop,
                          turn,
                          first: i == 0 || turns[i - 1] is YouSaid,
                          current: i == openQuestion,
                          playing: i == lastPicture,
                        ),
                      ),
                    ),
                  if (_talk.thinking)
                    const Padding(
                      padding: EdgeInsets.only(top: 18),
                      child: Row(
                        children: [
                          NovaOrb(size: 30, mood: NovaMood.thinking),
                          SizedBox(width: 10),
                          Text('Thinking…'),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _turn(
    BuildContext context,
    ShopSettings shop,
    SetupTurn turn, {
    required bool first,
    required bool current,
    required bool playing,
  }) {
    if (turn is YouSaid) {
      final about = turn.about;
      return Padding(
        padding: const EdgeInsets.only(left: 48),
        child: YourBubble(
          turn,
          onChange: about == null || about.id == _talk.asking?.id
              ? null
              : () => _change(about),
        ),
      );
    }
    final Widget body = switch (turn) {
      final NovaSays t => NovaBubble(t, current: current),
      // No bigger than on a phone: on a laptop it would push what is said about
      // it off the screen.
      NovaShows(:final option) => Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child:
              pictureOf(
                option,
                shop,
                // The one being talked about moves; the rest have been seen.
                play: playing ? ScenePlay.loop : ScenePlay.still,
              ) ??
              const SizedBox.shrink(),
        ),
      ),
      NovaHas(:final options) => HasAlready(options, onTap: _look),
      NovaPlaced(:final option) => PlacedCard(
        option: option,
        where: _talk.whereIs(option),
        onOpen: _opens(option),
      ),
      final NovaOffers t => OfferCard(
        offer: t,
        shop: shop,
        onYes: () => _talk.accept(t),
        onNo: () => _talk.refuse(t),
        onUndo: () => _talk.undo(t),
      ),
      PartFinished(:final part) => FinishedCard(
        part: part,
        shop: shop,
        onChange: _change,
        onSwitch: _switch,
        onLook: _look,
      ),
      YouSaid() => const SizedBox.shrink(),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 38,
          child: first && turn is! PartFinished
              ? const Align(
                  alignment: Alignment.topLeft,
                  child: NovaOrb(size: 30, showAura: false),
                )
              : null,
        ),
        Expanded(child: body),
      ],
    );
  }

  /// Opens the screen of something that was just turned on, if this person may.
  VoidCallback? _opens(NeedOption option) {
    final feature = FeatureMap.getById(option.guide.opens)!;
    final blocked = NovaOpen.blocked(
      NovaOpen.byId(feature.id)!,
      FeatureVisibility.read(context),
    );
    return blocked == null
        ? () => Navigator.pushNamed(context, feature.route)
        : null;
  }

  Widget _dock(BuildContext context, ShopSettings shop, SetupGuide guide) {
    // While a card waits, it is what the box is for, and not the question behind
    // it.
    final asking = _talk.hasOpenOffer ? null : _talk.asking;
    final part = _talk.part;
    final next = part == null ? null : guide.after(part);
    final waiting = _talk.waiting;
    // A card is waiting for its own yes or no. The buttons of the question
    // under it would only be mistaken for the answer.
    final Widget? top = _talk.hasOpenOffer
        ? null
        : asking != null
        ? AnswerDock(
            option: asking,
            shop: shop,
            busy: _talk.saving || _talk.thinking,
            listKey: _list,
            onAnswer: _talk.answer,
            onList: _talk.answerList,
            onNone: _talk.none,
            onSkip: _talk.skip,
            onOpen: _openPage,
            onType: _focus.requestFocus,
          )
        : part != null
        ? Row(
            spacing: 10,
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: _leave,
                  child: Text(
                    next == null && waiting == 0 ? 'Finish' : 'Stop here',
                  ),
                ),
              ),
              // A switch above has brought up more to ask in this part.
              if (waiting > 0)
                Expanded(
                  flex: 2,
                  child: ShimmerButton(
                    key: const Key('go-on'),
                    height: 50,
                    label: waiting == 1
                        ? '1 more question'
                        : '$waiting more questions',
                    onPressed: _talk.goOn,
                  ),
                )
              else if (next != null)
                Expanded(
                  flex: 2,
                  child: ShimmerButton.child(
                    key: const Key('next-part'),
                    height: 50,
                    onPressed: () => _goTo(next),
                    // Smaller rather than cut: it says where this goes.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text('Next: ${next.title}'),
                    ),
                  ),
                ),
            ],
          )
        : _talk.turns.length > 1
        ? null
        : Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final line in const [
                'GST 18%',
                'Turn on expiry dates',
                'What is job work?',
                'Make the words very big',
              ])
                ActionChip(label: Text(line), onPressed: () => _send(line)),
            ],
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        border: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  const UnsentLine(),
                  if (top != null)
                    Flexible(
                      // From the bottom up: that is where Save is.
                      child: SingleChildScrollView(reverse: true, child: top),
                    ),
                  TalkBox(
                    controller: _text,
                    focus: _focus,
                    asking: asking,
                    hint: asking is ListOption && asking.items(shop).isEmpty
                        ? 'Type a ${asking.one}'
                        : null,
                    busy: _talk.saving || _talk.thinking,
                    onSend: _send,
                    voice: _speaker,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// How much of the part is done, as one short bar for each question.
class _PartProgress extends StatelessWidget {
  const _PartProgress(this.progress);

  final SetupProgress progress;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${progress.done} of ${progress.total} done',
    child: Container(
      constraints: const BoxConstraints(maxWidth: 632),
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: Row(
        spacing: 4,
        children: [
          for (var i = 0; i < progress.total; i++)
            Expanded(
              child: AnimatedContainer(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 260),
                height: 4,
                decoration: BoxDecoration(
                  color: i < progress.done
                      ? AppTheme.primary(context)
                      : AppTheme.dividerStrongC(context),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
