import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../guide/choices.dart';
import '../../guide/guide.dart';
import '../../guide/guide_book.dart';
import '../../guide/guide_words.dart' show smallTalk;
import '../../guide/understanding.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../screens/ai/ask_ai_launcher.dart' show openAskAi;
import '../../screens/help/help_screen.dart' show showFeedbackSheet;
import '../../screens/setup/widgets/talk_box.dart';
import '../../services/nova_voice_service.dart';
import '../chiku/chiku.dart';
import '../show_sheet.dart';
import 'guide_layer.dart';
import 'new_names_sheet.dart';

/// "What happened?" The person says it, writes it, or taps one of six choices.
///
/// Answers with the topic he shall go to. Null when there is nothing to walk to.
Future<Topic?> askChiku(
  BuildContext context,
  GuideLayerState layer, {
  Topic? page,
  Topic? about,
  NovaVoiceService Function()? voice,
}) => showSheet<Topic>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 520),
  backgroundColor: AppTheme.surface(context),
  builder: (_) => AskChiku(
    layer: layer,
    page: page,
    about: about,
    voice: voice ?? NovaVoiceService.new,
  ),
);

class AskChiku extends StatefulWidget {
  const AskChiku({
    super.key,
    required this.layer,
    this.page,
    this.about,
    required this.voice,
  });

  final GuideLayerState layer;

  /// The page that is open, for "What is this?".
  final Topic? page;

  /// A question of his that was tapped somewhere else.
  final Topic? about;
  final NovaVoiceService Function() voice;

  @override
  State<AskChiku> createState() => _AskChikuState();
}

/// What he has to say about it.
sealed class _Reply {
  const _Reply();
}

class _Thinks extends _Reply {
  const _Thinks();
}

/// He goes there in a moment.
class _Goes extends _Reply {
  const _Goes(this.topic);
  final Topic topic;
}

/// "Is it one of these?" [nova] when it may be a question for her.
class _Asks extends _Reply {
  const _Asks(this.topics, this.wants);
  final List<Topic> topics;
  final Wants wants;
}

class _Answers extends _Reply {
  const _Answers(this.topic);
  final Topic topic;
}

/// A page that stays shut, and what there is instead.
class _Cannot extends _Reply {
  const _Cannot(this.topic, this.why);
  final Topic topic;
  final WhyNot why;
}

class _AskChikuState extends State<AskChiku> {
  static const _title = Say('What happened?', 'Kya hua?');
  static const _hint = Say('Speak or write', 'Boliye ya likhiye');
  static const _choose = Say('Or choose', 'Ya chuniye');
  static const _hm = Say('Hmm… let me think.', 'Hmm… sochne dijiye.');
  static const _come = Say(
    '{it}! Come, I show you.',
    '{it}! Chaliye, dikhata hoon.',
  );
  static const _notThat = Say('No, something else', 'Nahi, kuch aur');
  static const _which = Say('Is it one of these?', 'In mein se kaunsa?');
  static const _none = Say('None of these', 'Inmein se koi nahi');
  static const _unknown = Say(
    'I do not know this one. I do not guess.',
    'Yeh mujhe nahi pata. Main andaza nahi lagata.',
  );
  static const _forNova = Say(
    'Nova knows your numbers. Ask her.',
    'Ginti Nova ko pata hai. Unse poochhiye.',
  );
  static const _orLook = Say('Or look here yourself:', 'Ya khud dekhiye:');
  static const _novaDoes = Say(
    'Nova can do it for you. Or I show you how.',
    'Nova yeh kar degi. Ya main dikhata hoon.',
  );
  static const _askNova = Say('Ask Nova', 'Nova se poochhiye');
  static const _write = Say('Write to us', 'Humein likhiye');
  static const _showSwitch = Say('Show me', 'Dikhaiye');
  static const _okay = Say('Okay', 'Theek hai');
  static const _allNames = Say('Show all the names', 'Sab naam dikhaiye');

  final _edge = GlobalKey();
  final _boxAt = GlobalKey();
  final _box = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  _Reply? _reply;
  String _said = '';

  /// Rises with each question, so that an older one gives up.
  int _asked = 0;

  /// His ear, from the first tap on the microphone. It closes with the sheet.
  NovaVoiceService? _ear;
  NovaVoiceService _listen() => _ear ??= widget.voice();
  late Timer _warming;

  Chiku get _him => widget.layer.him;
  GuideTongue get _language => widget.layer.tongue.value;

  @override
  void initState() {
    super.initState();
    _box.addListener(_onWriting);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(widget.layer.sitOn(_edge));
      if (widget.about case final topic?) {
        _choose1(topic, tapped: true);
      } else if (widget.layer.isDesk) {
        // On a phone the keyboard would lie over the choices.
        _focus.requestFocus();
      }
    });
    // Ready before the first question, and after the sheet has come up.
    _warming = Timer(const Duration(milliseconds: 700), () {
      _warming = Timer.periodic(const Duration(milliseconds: 12), (often) {
        if (!Understanding.getReady()) often.cancel();
      });
    });
  }

  @override
  void dispose() {
    _warming.cancel();
    _ear?.dispose();
    _box.dispose();
    _focus.dispose();
    _scroll.dispose();
    widget.layer.leave(_edge);
    super.dispose();
  }

  /// A paw at his ear, and his eyes on the words.
  void _onWriting() {
    final writes = _box.text.trim().isNotEmpty;
    if (writes && _him.move != Move.listen) _him.play(Move.listen);
    if (!writes && _him.move == Move.listen) _him.stop(Move.listen);
    if (writes && _reply != null && _reply is! _Thinks) {
      _asked++;
      setState(() => _reply = null);
    }
    // It grows with what is written, and the arrow stands at its lower end.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = _boxAt.currentContext;
      if (box == null || !box.mounted) return;
      Scrollable.ensureVisible(
        box,
        alignment: 1,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  Future<void> _ask(String said) async {
    final mine = ++_asked;
    // The keyboard goes, so that the answer has room.
    if (!widget.layer.isDesk) _focus.unfocus();
    // He answers in the language he is asked in.
    if (Understanding.tongueOf(said) case final spoken?) {
      widget.layer.speak(spoken);
    }
    setState(() {
      _said = said.trim();
      _reply = const _Thinks();
    });
    _him.play(Move.think);
    if (!reduceMotion(context)) {
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      if (!mounted || mine != _asked) return;
    }
    final got = Understanding.of(said, names: _names ??= _namesHere());
    // Nova may do what he may not. Then he asks which it shall be.
    final hers = got.wants != Wants.way && _hasNova;
    if (got.topics.isEmpty) {
      _him.play(hers ? Move.yes : Move.shrug);
      return _say(_Asks(const [], hers ? got.wants : Wants.way));
    }
    if (got.sure && !hers) return _choose1(got.topics.first);
    _him.play(Move.peek);
    _say(_Asks(got.topics, hers ? got.wants : Wants.way));
  }

  /// Who buys, who brings, and what is sold here. It never leaves the phone.
  ShopNames? _names;
  ShopNames _namesHere() => ShopNames(
    customers: [
      for (final one
          in context.read<CustomerProvider?>()?.customers ?? const [])
        one.name,
    ],
    suppliers: [
      for (final one in context.read<VendorProvider?>()?.vendors ?? const [])
        one.name,
    ],
    goods: [
      for (final one
          in context.read<ProductProvider?>()?.analyticsProducts ?? const [])
        one.name,
    ],
  );

  bool get _hasNova {
    final vis = FeatureVisibility.read(context);
    return vis.allowsId('aiAssistant') && vis.has(AppPermissions.viewReports);
  }

  void _say(_Reply reply) {
    setState(() => _reply = reply);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// It is this one.
  void _choose1(Topic topic, {bool tapped = false}) {
    _asked++;
    // A choice was tapped: nobody has said anything.
    if (tapped) _said = '';
    // On a computer one goes on typing.
    if (!widget.layer.isDesk) _focus.unfocus();
    if (!topic.isPage) {
      _him.play(switch (topic.id) {
        'answer.hello' => Move.hello,
        'answer.fine' => Move.eat,
        'answer.thanks' => Move.love,
        _ => Move.yes,
      });
      return _say(_Answers(topic));
    }
    final why = GuideBook.whyNot(topic, FeatureVisibility.read(context));
    if (why != null) {
      _him.play(Move.shrug);
      return _say(_Cannot(topic, why));
    }
    unawaited(_goTo(topic));
  }

  /// He says where before he goes, so that there is time for "No".
  Future<void> _goTo(Topic topic) async {
    final mine = ++_asked;
    _him.play(Move.aha);
    _say(_Goes(topic));
    await Future<void>.delayed(
      Duration(milliseconds: reduceMotion(context) ? 900 : 1500),
    );
    if (!mounted || mine != _asked) return;
    // It is closed already and only slides away. What lies under it is not his.
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;
    Navigator.pop(context, topic);
  }

  void _over() {
    _asked++;
    _him.stop();
    setState(() => _reply = null);
    // On a phone the keyboard would lie over the choices.
    if (widget.layer.isDesk) _focus.requestFocus();
  }

  void _toNova() {
    final navigator = Navigator.of(context)..pop();
    unawaited(openAskAi(navigator.context, initialPrompt: _said));
  }

  void _toNames() {
    final navigator = Navigator.of(context)..pop();
    unawaited(showNewNames(navigator.context));
  }

  void _toUs() {
    final navigator = Navigator.of(context)..pop();
    unawaited(showFeedbackSheet(navigator.context, wish: _said));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.layer.tongue,
    builder: (context, language, _) => Container(
      key: _edge,
      // He sits on its upper edge, so it never fills the screen.
      constraints: BoxConstraints(
        maxHeight: widget.layer.roomForSheet(context),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _head(context),
              const SizedBox(height: 10),
              TalkBox(
                key: _boxAt,
                controller: _box,
                focus: _focus,
                asking: null,
                busy: _reply is _Thinks,
                onSend: _ask,
                voice: _listen,
                hint: _hint.of(language),
              ),
              const SizedBox(height: 14),
              if (reduceMotion(context))
                _below(context)
              else
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.topCenter,
                  curve: Curves.easeOutCubic,
                  child: _below(context),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _head(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            _title.of(_language),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Close',
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.close_rounded),
      ),
    ],
  );

  /// As high as the choices are, so that he is not carried up and down with every
  /// answer.
  Widget _below(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 200),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_reply != null && _said.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 40, bottom: 8),
            child: Text(
              _said,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 14.5,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        _answer(context),
      ],
    ),
  );

  Widget _answer(BuildContext context) => switch (_reply) {
    null => _choices(context),
    _Thinks() => _Said(_hm.of(_language)),
    _Goes(:final topic) => _Said(
      _come.of(_language),
      it: topic.called(_language),
      children: [_Link(_notThat.of(_language), onTap: _over)],
    ),
    _Asks(:final topics, :final wants) => _asks(topics, wants),
    _Answers(:final topic) when smallTalk.contains(topic.id) => _Said(
      topic.answer.map((line) => line.of(_language)).join('\n'),
      children: [_choices(context)],
    ),
    _Answers(:final topic) => _Said(
      topic.answer.map((line) => line.of(_language)).join('\n'),
      children: [
        if (topic.id == 'answer.names')
          _Main(_allNames.of(_language), onTap: _toNames)
        else
          _Main(_okay.of(_language), onTap: () => Navigator.pop(context)),
        _Link(_notThat.of(_language), onTap: _over),
        Align(child: _Tongues(widget.layer)),
      ],
    ),
    _Cannot(:final topic, :final why) => _Said(
      '{it}: ${why.say.of(_language)}',
      it: topic.called(_language),
      children: [
        if (why.instead case final instead?)
          _Main(
            _showSwitch.of(_language),
            onTap: () => Navigator.pop(context, instead),
          ),
        _Link(_notThat.of(_language), onTap: _over),
      ],
    ),
  };

  Widget _asks(List<Topic> topics, Wants wants) {
    final nova = wants != Wants.way;
    final cards = [
      for (final topic in topics)
        _Card(topic, _language, onTap: () => _choose1(topic)),
    ];
    final said = switch (wants) {
      Wants.tell => _forNova,
      Wants.doIt => _novaDoes,
      Wants.way => topics.isEmpty ? _unknown : _which,
    };
    return _Said(
      said.of(_language),
      children: [
        if (nova) _Main(_askNova.of(_language), onTap: _toNova),
        if (nova && wants == Wants.tell && cards.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _orLook.of(_language),
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
          ),
        ...cards,
        if (topics.isEmpty && !nova && _hasNova)
          _Main(_askNova.of(_language), onTap: _toNova),
        if (topics.isEmpty) _Link(_write.of(_language), onTap: _toUs),
        _Link((topics.isEmpty ? _notThat : _none).of(_language), onTap: _over),
      ],
    );
  }

  Widget _choices(BuildContext context) {
    final choices = Choices.now(
      FeatureVisibility.watch(context),
      empty: context.select<ProductProvider, bool>((p) => p.totalProducts < 5),
      knewOldNames: context.select<ProductProvider, bool>(
        (p) => p.allProducts.any((x) => looksForOldNames(x.createdAt)),
      ),
      namedOnBills: context.select<BillingSettingsProvider, bool>(
        (b) => b.settings.businessName.trim().isNotEmpty,
      ),
      hasBills: context.select<BillingProvider, bool>(
        (b) => b.invoices.isNotEmpty,
      ),
      page: widget.page,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _choose.of(_language),
                style: TextStyle(
                  fontSize: 14,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
            _Tongues(widget.layer),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < choices.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  for (final choice in choices.skip(i).take(2))
                    Expanded(
                      child: _Tile(
                        choice.say.of(_language),
                        onTap: () => _choose1(choice.topic, tapped: true),
                      ),
                    ),
                  if (i + 1 == choices.length) const Spacer(),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// English or Hindi, whenever he is there.
class _Tongues extends StatelessWidget {
  const _Tongues(this.layer);

  final GuideLayerState layer;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: AppTheme.well(context),
      borderRadius: BorderRadius.circular(12),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (tongue, name) in const [
          (GuideTongue.english, 'English'),
          (GuideTongue.hindi, 'Hindi'),
        ])
          Semantics(
            button: true,
            selected: layer.tongue.value == tongue,
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => layer.speak(tongue),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: layer.tongue.value == tongue
                      ? AppTheme.card(context)
                      : null,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Text(
                  name,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: layer.tongue.value == tongue
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// What he says, and under it what can be done about it.
class _Said extends StatelessWidget {
  const _Said(this.text, {this.it = '', this.children = const []});

  final String text;
  final String it;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final parts = text.split('{it}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: AppTheme.primaryTint(context),
              borderRadius: BorderRadius.circular(AppTheme.radiusLG),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  for (final (i, part) in parts.indexed) ...[
                    if (i > 0)
                      TextSpan(
                        text: it,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    TextSpan(text: part),
                  ],
                ],
              ),
              style: TextStyle(
                fontSize: 17,
                height: 1.4,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ),
        ...children,
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.text, {required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.dividerStrongC(context)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w500,
            color: AppTheme.textPri(context),
          ),
        ),
      ),
    ),
  );
}

/// One of the places it could be: its name, and what it is for.
class _Card extends StatelessWidget {
  const _Card(this.topic, this.language, {required this.onTap});

  final Topic topic;
  final GuideTongue language;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final about = (topic.isPage ? topic.what : topic.answer.first).of(language);
    return Material(
      color: AppTheme.card(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        side: BorderSide(color: AppTheme.dividerStrongC(context)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                topic.called(language),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                about,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Main extends StatelessWidget {
  const _Main(this.text, {required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FilledButton(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 50),
      backgroundColor: AppTheme.marigold,
      foregroundColor: AppTheme.toyInk,
    ),
    onPressed: onTap,
    child: Text(text),
  );
}

class _Link extends StatelessWidget {
  const _Link(this.text, {required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
    onPressed: onTap,
    child: Text(text),
  );
}
