import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/chat_message.dart';
import '../../models/nova_step.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../services/nova_voice_service.dart';
import '../../services/nova_voices.dart';
import '../../services/rag_api_service.dart';
import '../../services/voice/voice_piece.dart';
import 'actions/nova_action_launcher.dart';
import 'actions/nova_actions.dart';
import 'actions/nova_open.dart';
import 'actions/nova_settings.dart';
import 'actions/nova_yes_no.dart';
import 'widgets/chat_action_card.dart';
import 'widgets/chat_markdown.dart';
import 'widgets/chat_payload_cards.dart';
import 'widgets/chat_visuals.dart';
import 'widgets/hold_to_talk.dart';
import 'widgets/nova_orb.dart';
import 'widgets/nova_stage.dart';
import 'widgets/spoken_answer.dart';

typedef VoiceAskStream =
    Stream<Map<String, dynamic>> Function(
      String question, {
      String context,
      List<Map<String, String>> history,
      String? actionId,
    });

/// Full-focus conversational voice stage for Nova.
///
/// Supports both **hold-to-talk** and **tap-to-talk** on the orb and the dock
/// mic, streams answers from the RAG backend, and hands off cleanly into
/// [AiChatScreen].
///
/// Whatever is said goes the same way as in the chat, so nothing is changed
/// before a card was shown and answered.
///
/// An answer is one or two sentences, shown and spoken word for word the same,
/// with its table or chart below. The full text is for the chat.
class NovaVoiceSheet extends StatefulWidget {
  const NovaVoiceSheet({
    super.key,
    this.startListening = true,
    this.question,
    this.hearing,
    this.onDrawn,
    this.onOpenChat,
    this.voiceService,
    this.disposeVoice = false,
    this.askStream,
    this.contextBuilder,
    this.seedMessages = const [],
  });

  final bool startListening;

  /// Already asked. Answered on opening.
  final String? question;

  /// A question said while holding a button elsewhere, whose last words may
  /// still be on their way through [voiceService]. Empty if nothing was heard.
  final Future<String>? hearing;

  /// Called once the sheet is on screen.
  final VoidCallback? onDrawn;
  final ValueChanged<List<ChatMessage>>? onOpenChat;
  final NovaVoiceService? voiceService;

  /// Whether [voiceService] was handed over along with the question.
  final bool disposeVoice;
  final VoiceAskStream? askStream;
  final Future<String> Function(BuildContext context)? contextBuilder;
  final List<ChatMessage> seedMessages;

  @override
  State<NovaVoiceSheet> createState() => _NovaVoiceSheetState();
}

class _NovaVoiceSheetState extends State<NovaVoiceSheet> {
  late final NovaVoiceService _voice;
  final List<ChatMessage> _turns = [];

  StreamSubscription<Map<String, dynamic>>? _sub;
  Completer<void>? _activeCompleter;
  int _generationId = 0;

  String _streamingAnswer = '';
  String _statusLine = '';
  String? _lastTranscript;
  String? _errorText;
  bool _isThinking = false;
  bool _autoSpeak = true;
  bool _holding = false;
  bool _isCancelling = false;

  /// Let go, and waiting for the last words to come through.
  bool _finishing = false;
  bool _celebrating = false;
  Timer? _happyTimer;

  /// The answer is taking long enough to say what it is waiting for. Before
  /// that, a line about reading the stock would only flash by.
  bool _slow = false;
  Timer? _slowTimer;
  Timer? _errorTimer;

  /// Two seconds without a sound, and people start to talk again. So she says
  /// once that she is looking. Never "hmm": it makes a helper sound less clever.
  Timer? _bridgeTimer;
  static const _bridgeAfter = Duration(seconds: 2);
  static const _lookingInHindi = NovaSpeech(
    'देख रही हूँ।',
    'hi-IN',
    same: true,
  );
  static const _looking = NovaSpeech('Let me look.', 'en-IN', same: true);

  /// Counts answers, so each arrives once however it is delivered.
  int _shown = 0;
  bool _answering = false;
  final ScrollController _scroll = ScrollController();

  /// Nova has asked something: once she has said it, the mic opens by itself.
  bool _awaitingReply = false;
  bool _openedByNova = false;
  Timer? _replyTimer;

  bool _prevListening = false;
  bool _prevPreparing = false;
  bool _prevSpeaking = false;
  bool _prevAudible = false;
  String? _prevVoiceError;

  /// Something is wrong, as opposed to merely not heard.
  bool get _alarming =>
      _isCancelling ||
      _errorText != null ||
      (_voice.error != null && _voice.error != NovaVoiceService.nothingHeard);

  NovaMood get _orbMood {
    if (_alarming) return NovaMood.oops;
    if (_voice.isListening) return NovaMood.listening;
    if (_isThinking || _finishing) return NovaMood.thinking;
    if (_voice.isAudible) return NovaMood.speaking;
    if (_celebrating) return NovaMood.happy;
    return NovaMood.idle;
  }

  String get _stateLabel {
    if (_isCancelling) return 'Let go to cancel';
    if (_voice.isListening) {
      return _holding ? 'Listening · let go to send' : 'Listening…';
    }
    if (_voice.isPreparing) return 'Opening the mic…';
    if (_finishing) return 'Got it';
    if (_isThinking) {
      if (!_slow) return 'Got it';
      return _statusLine.isNotEmpty ? _statusLine : 'Thinking…';
    }
    if (_voice.isAudible) return 'Speaking · tap to stop';
    if (_voice.isSpeaking) return '';
    if (_errorText != null) return _errorText!;
    if (_voice.error != null) return _voice.error!;
    if (_autoSpeak && _voice.quiet != null) return _voice.quiet!.words;
    // The breath between her question and the mic opening for the reply.
    if (_replyTimer?.isActive ?? false) return '';
    return 'Hold anywhere to talk';
  }

  /// How much of the last answer still shows while the next is on its way.
  ///
  /// It stays when the reply is about it, because that is what is being
  /// answered. Otherwise it goes: an old answer under a new question reads as
  /// the answer to it.
  double get _answerOpacity {
    if (!_busy) return 1;
    final last = _latestAssistant;
    final about =
        last != null &&
        (last.expectsReply ||
            (last.pendingAction != null && !last.isActionExecuted) ||
            (last.clarificationOptions ?? const []).isNotEmpty);
    if (_isThinking || _finishing) return about ? 0.4 : 0;
    final words = _voice.liveTranscript;
    if (!about) return words.isEmpty ? 0.3 : 0;
    // More than a word that is neither yes nor no is a new subject.
    final reply =
        !words.trim().contains(' ') || novaSaidYes(words) || novaSaidNo(words);
    return reply ? 1 : 0.3;
  }

  /// A new question is being asked or worked out.
  bool get _busy =>
      _isThinking || _finishing || _voice.isListening || _voice.isPreparing;

  ChatMessage? get _latestAssistant {
    for (var i = _turns.length - 1; i >= 0; i--) {
      if (!_turns[i].isUser) return _turns[i];
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _turns.addAll(widget.seedMessages);
    _voice = widget.voiceService ?? NovaVoiceService();
    _prevListening = _voice.isListening;
    _prevSpeaking = _voice.isSpeaking;
    _prevVoiceError = _voice.error;
    _voice.addListener(_onVoiceChanged);
    _finishing = widget.hearing != null;
    // So that it is there when the answer is not.
    _voice.getReady(const [_looking, _lookingInHindi]);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onDrawn?.call();
      final asked = widget.question;
      final hearing = widget.hearing;
      if (hearing != null) {
        unawaited(_takeQuestion(hearing));
      } else if (asked != null) {
        unawaited(_submitQuery(asked));
      } else if (widget.startListening) {
        unawaited(_beginListening(hold: false));
      } else {
        unawaited(_voice.prepare());
      }
    });
  }

  /// The rest of a question that was held elsewhere.
  Future<void> _takeQuestion(Future<String> hearing) async {
    var captured = '';
    try {
      captured = (await hearing).trim();
    } catch (_) {
      // Nothing came of it; the voice service has said why.
    }
    if (!mounted) return;
    setState(() => _finishing = false);
    _forgetError();
    if (captured.isNotEmpty) {
      await _submitQuery(captured, alternatives: _voice.alternatives);
    }
  }

  @override
  void dispose() {
    _generationId++;
    _completeActive();
    _slowTimer?.cancel();
    _bridgeTimer?.cancel();
    _errorTimer?.cancel();
    _scroll.dispose();
    _happyTimer?.cancel();
    _replyTimer?.cancel();
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _sub = null;
    _voice.removeListener(_onVoiceChanged);
    if (widget.voiceService == null || widget.disposeVoice) {
      _voice.dispose();
    } else {
      unawaited(_voice.stopAll());
    }
    super.dispose();
  }

  void _completeActive() {
    final c = _activeCompleter;
    _activeCompleter = null;
    if (c != null && !c.isCompleted) c.complete();
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    final stateChanged =
        _voice.isListening != _prevListening ||
        _voice.isPreparing != _prevPreparing ||
        _voice.isSpeaking != _prevSpeaking ||
        _voice.isAudible != _prevAudible ||
        _voice.error != _prevVoiceError;
    final finishedSpeaking = _prevSpeaking && !_voice.isSpeaking;
    if (_voice.error != _prevVoiceError) _forgetError();
    _prevAudible = _voice.isAudible;
    _prevListening = _voice.isListening;
    _prevPreparing = _voice.isPreparing;
    _prevSpeaking = _voice.isSpeaking;
    _prevVoiceError = _voice.error;
    if (stateChanged) setState(() {});
    if (finishedSpeaking && _awaitingReply) _openForReply();
  }

  /// "Didn't catch that" is news for a moment, not a state to be stuck in.
  void _forgetError() {
    _errorTimer?.cancel();
    if (_voice.error != NovaVoiceService.nothingHeard) return;
    _errorTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !_busy) _voice.clearError();
    });
  }

  /// Listens for the answer to what Nova just asked, as a person would.
  ///
  /// It may only have been "let me look" that is over, with the question still
  /// to come. So the reply is waited for until the mic is really open.
  void _openForReply() {
    _replyTimer?.cancel();
    // Whoever is on a call is talking to somebody else.
    if (_voice.quiet == VoiceQuiet.call) return;
    // At once: half of all people answer within a tenth of a second, and a quick
    // "haan" was lost. Her voice is really over by now, not only sent.
    _replyTimer = Timer(const Duration(milliseconds: 40), () {
      if (!mounted || _busy || _voice.isSpeaking) return;
      unawaited(_beginListening(hold: false, openedByNova: true));
    });
  }

  Future<void> _beginListening({
    required bool hold,
    bool openedByNova = false,
  }) async {
    _awaitingReply = false;
    _openedByNova = openedByNova;
    final card = _latestAssistant;
    final waits = card?.pendingAction != null && !card!.isActionExecuted;
    _voice
      ..careful = waits
      ..wholeAnswer = openedByNova && !waits
          ? (words) => novaSaidYes(words) || novaSaidNo(words)
          : null;
    _replyTimer?.cancel();
    _happyTimer?.cancel();
    _celebrating = false;
    _errorText = null;
    _isCancelling = false;
    _voice.clearError();
    if (_isThinking) _stopGeneration();
    if (!hold && !openedByNova && !_voice.isListening) {
      HapticFeedback.mediumImpact();
    }
    if (widget.askStream == null) unawaited(RagApiService.warmUp());
    setState(() {});
    await _voice.startListening(
      hold: hold,
      onFinalResult: hold ? null : () => unawaited(_finishListeningAndSend()),
    );
  }

  Future<void> _finishListeningAndSend() async {
    if (_finishing || !mounted) return;
    setState(() => _finishing = true);
    final captured = (await _voice.stopListening()).trim();
    if (!mounted) return;
    setState(() => _finishing = false);
    if (captured.isNotEmpty) {
      await _submitQuery(captured, alternatives: _voice.alternatives);
    } else if (_openedByNova) {
      // They chose not to answer. That is not a mistake to point out.
      _voice.clearError();
    }
    // Otherwise the voice service has already said that nothing was heard.
  }

  void _onHoldStart() {
    _holding = true;
    unawaited(_beginListening(hold: true));
  }

  void _onHoldEnd(bool cancelled) {
    _holding = false;
    if (!mounted) return;
    // The permission prompt takes the finger away before the mic is open.
    if (cancelled || _voice.isAskingPermission) {
      unawaited(_voice.cancelListening());
      setState(() => _isCancelling = false);
    } else {
      unawaited(_finishListeningAndSend());
    }
  }

  Future<String> _buildContext() async {
    try {
      final override = widget.contextBuilder;
      if (override != null) return await override(context);
      final products = context.read<ProductProvider>();
      if (!products.isAnalyticsLoaded) {
        // Never hold a spoken question back for totals the backend has.
        unawaited(products.loadAnalytics());
        return '';
      }
      final sales = context.read<SalesOrderProvider>();
      final purchases = context.read<PurchaseOrderProvider>();
      return 'INVENTORY STATS: Total Products: ${products.totalProducts} | '
          'Low Stock Alerts: ${products.lowStockCount} | '
          'Out of Stock: ${products.outOfStockCount} | '
          'Pending Sales Orders: ${sales.orders.where((o) => o.status.name == 'confirmed').length} | '
          'Pending Purchase Orders: ${purchases.orders.where((o) => o.status.name == 'sent').length}';
    } catch (_) {
      return '';
    }
  }

  List<Map<String, String>> _historyPayload() {
    final blankRuns = RegExp(r'\n{3,}');
    final prior = _turns.length > 1
        ? NovaSettings.toSend(
            _turns.take(_turns.length - 1).where((m) => !m.hasFailed),
          )
        : const <ChatMessage>[];
    final recent = prior.length > 12 ? prior.sublist(prior.length - 12) : prior;
    final payload = <Map<String, String>>[];
    for (final m in recent) {
      var content = m.text
          .replaceAll(NovaVoiceService.machineTagsPattern, '')
          .replaceAll(NovaVoiceService.tableRowPattern, '');
      content = content.replaceAll(blankRuns, '\n\n').trim();
      if (content.isEmpty) continue;
      if (content.length > 600) {
        content = '${content.substring(0, 600).trimRight()}...';
      }
      payload.add({'role': m.isUser ? 'user' : 'model', 'content': content});
    }
    return payload;
  }

  void _announce(String message) {
    if (!mounted) return;
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(view, message, TextDirection.ltr),
    );
  }

  /// Says [reply] aloud. Where she is not to speak, or cannot, it is for the
  /// screen reader somebody may have. Never both: that would be two voices.
  Future<void> _tell(ChatMessage reply, {String? words}) async {
    final said = words ?? spokenAnswer(reply);
    if (_autoSpeak) {
      await _voice.speak(said, messageId: reply.id, speech: reply.speech);
      if (!mounted || _voice.quiet == null) return;
    }
    _announce(said.replaceAll('*', ''));
  }

  /// Opens a screen, or settles a card the app runs, without the server.
  bool _handleHere(String said) {
    final screens = NovaOpen.match(said);
    if (screens != null && screens.length == 1) {
      final page = screens.single;
      _report(
        openedNovaScreen(openNovaScreen(context, page), page),
        said: said,
      );
      return true;
    }
    // Not while she waits for an answer about something else.
    if (NovaSettings.isFree(_latestAssistant)) {
      if (NovaSettings.cardFor(context, said) case final change?) {
        _offer(change, said: said);
        return true;
      }
    }
    final card = _latestAssistant;
    if (card?.pendingAction?['runs'] != 'app' || card!.isActionExecuted) {
      return false;
    }
    if (novaSaidYes(said)) {
      unawaited(_carryOut(card));
      return true;
    }
    if (novaSaidNo(said)) {
      _dropCard(card);
      return true;
    }
    return false;
  }

  /// The language the talk is in: of what was [said], or of her last answer when
  /// it was only a tap, or a word that could be either.
  bool _inHindi([String? said]) => answersInHindi(
    said,
    before:
        _latestAssistant?.speech?.lang == 'hi-IN' ||
        isHindi(_lastTranscript ?? ''),
  );

  void _settle(ChatMessage card) {
    final at = _turns.indexWhere((m) => m.id == card.id);
    if (at != -1) _turns[at] = card.copyWith(isActionExecuted: true);
  }

  void _dropCard(ChatMessage card) {
    setState(() => _settle(card));
    unawaited(RagApiService.actionDone().then(_goOn));
    _report(novaDropped);
  }

  /// The card for the other thing that was asked for in the same breath.
  void _goOn(RagResponse? next) {
    if (next == null || !mounted || _isThinking) return;
    final reply = next.toMessage();
    setState(() {
      _shown++;
      _turns.add(reply);
      _awaitingReply = reply.expectsReply;
    });
    unawaited(_tell(reply));
  }

  Future<void> _carryOut(ChatMessage card) async {
    if (_isThinking) return;
    unawaited(_voice.stopSpeaking());
    setState(() {
      _isThinking = true;
      _statusLine = card.pendingAction!['title']?.toString() ?? '';
    });
    final outcome = await carryOutNovaAction(context, card.pendingAction!);
    if (!mounted) return;
    setState(() {
      _isThinking = false;
      _statusLine = '';
      if (!outcome.changedNothing) _settle(card);
    });
    _report(outcome);
    _goOn(outcome.next);
  }

  /// Shows a card the app made itself, and asks about it aloud.
  void _offer(Map<String, dynamic> action, {required String said}) {
    final card = NovaSettings.offer(action, hindi: _inHindi(said));
    setState(() {
      _errorText = null;
      _lastTranscript = said;
      _turns
        ..add(ChatMessage(text: said, role: ChatRole.user))
        ..add(card);
      _shown++;
    });
    unawaited(_tell(card, words: card.speech!.text));
  }

  void _report(NovaOutcome outcome, {String? said}) {
    final hindi = _inHindi(said);
    final reply = ChatMessage(
      text: outcome.text(hindi: hindi),
      role: ChatRole.assistant,
      responseKind: 'executed',
      speech: outcome.speech(hindi: hindi),
    );
    setState(() {
      _errorText = null;
      if (said != null) {
        _lastTranscript = said;
        _turns.add(ChatMessage(text: said, role: ChatRole.user));
      }
      _shown++;
      _turns.add(reply);
    });
    if (outcome.ok) _triggerHappyMoment();
    if (outcome.next == null) {
      unawaited(_tell(reply, words: reply.text));
    } else {
      // What comes next is the thing to answer, so that is what she says.
      _announce(reply.text.replaceAll('*', ''));
    }
  }

  Future<void> _submitQuery(
    String text, {
    String? actionId,
    List<String> alternatives = const [],
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || _isThinking) return;
    _awaitingReply = false;
    _replyTimer?.cancel();
    // Answered with a tap while she was still asking.
    unawaited(_voice.stopSpeaking());
    if (actionId == null && _handleHere(trimmed)) return;

    final gen = ++_generationId;
    _completeActive();

    HapticFeedback.lightImpact();
    _answering = false;
    _slow = false;
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted && _isThinking) setState(() => _slow = true);
    });
    _bridgeTimer?.cancel();
    final look = _inHindi(trimmed) ? _lookingInHindi : _looking;
    _bridgeTimer = Timer(_bridgeAfter, () {
      if (!mounted || !_isThinking || !_autoSpeak || _answering) return;
      unawaited(_voice.bridge(look));
    });
    if (_scroll.hasClients && _scroll.offset > 0) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: kSlideTransitionDuration,
          curve: kEntranceCurve,
        ),
      );
    }
    setState(() {
      _lastTranscript = trimmed;
      _errorText = null;
      _streamingAnswer = '';
      _statusLine = '';
      _isThinking = true;
      _turns.add(ChatMessage(text: trimmed, role: ChatRole.user));
    });

    final history = _historyPayload();
    final ctx = await _buildContext();
    if (!mounted || gen != _generationId) return;

    final buffer = StringBuffer();
    RagResponse? finalResponse;
    var sawDone = false;
    var sawSteps = false;

    final stream = widget.askStream != null
        ? widget.askStream!(
            trimmed,
            context: ctx,
            history: history,
            actionId: actionId,
          )
        : RagApiService.askQuestionStream(
            trimmed,
            context: ctx,
            history: history,
            actionId: actionId,
            alternatives: alternatives,
            spoken: _autoSpeak,
          );

    final completer = Completer<void>();
    _activeCompleter = completer;
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _sub = stream.listen(
      (event) {
        if (!mounted || gen != _generationId) return;
        switch (event['type']) {
          case 'step':
            final step = NovaStep.fromJson(event);
            if (step != null) {
              sawSteps = true;
              setState(
                () => _statusLine = [step.label, ?step.detail].join(' · '),
              );
            }
          case 'status':
            final rawMsg = event['message'];
            final msg = rawMsg is String ? rawMsg.trim() : null;
            if (msg != null && msg.isNotEmpty && !sawSteps) {
              setState(() => _statusLine = msg);
            }
          case 'delta':
            final chunk = event['content'];
            buffer.write(chunk is String ? chunk : '');
            setState(() {
              _streamingAnswer = buffer.toString();
              _arrive();
            });
          case 'reset':
            buffer.clear();
            setState(() => _streamingAnswer = '');
          case 'done':
            sawDone = true;
            final rawRes = event['response'];
            finalResponse = rawRes is RagResponse ? rawRes : null;
            // The answer is here. How long the server takes to hang up after
            // it is not something to wait for.
            if (!completer.isCompleted) completer.complete();
        }
      },
      onError: (_) {
        if (!completer.isCompleted) completer.complete();
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
      cancelOnError: true,
    );

    await completer.future;
    if (!mounted || gen != _generationId) return;
    _activeCompleter = null;

    final res = finalResponse;
    final streamed = buffer.toString().trim();

    if (res != null) {
      final reply = res.toMessage(
        steps: _statusLine.trim().isEmpty
            ? null
            : [
                {'step': _statusLine.trim(), 'kind': 'status'},
              ],
      );
      setState(() {
        if (!res.failed) _resolvePreviousPreviews();
        _arrive();
        _turns.add(reply);
        _isThinking = false;
        _streamingAnswer = '';
        _statusLine = '';
        _errorText = res.failed ? res.text : null;
      });
      if (!res.failed) {
        _triggerHappyMoment();
        _awaitingReply = _autoSpeak && reply.expectsReply;
        unawaited(_tell(reply));
        if ((res.executedActions ?? const []).isNotEmpty) {
          _refreshAnalytics();
        }
      } else {
        _announce(res.text);
      }
      return;
    }

    if (sawDone && streamed.isNotEmpty) {
      final reply = ChatMessage(text: streamed, role: ChatRole.assistant);
      setState(() {
        _arrive();
        _turns.add(reply);
        _isThinking = false;
        _streamingAnswer = '';
      });
      _triggerHappyMoment();
      unawaited(_tell(reply));
    } else {
      const msg = "Couldn't reach Nova. Tap the orb to speak again.";
      setState(() {
        _isThinking = false;
        _streamingAnswer = '';
        _errorText = msg;
      });
      _announce(msg);
    }
  }

  /// The first of the current answer. What follows of it joins in place.
  void _arrive() {
    if (_answering) return;
    _answering = true;
    _shown++;
  }

  void _resolvePreviousPreviews() {
    for (var i = 0; i < _turns.length; i++) {
      if (_turns[i].pendingAction != null && !_turns[i].isActionExecuted) {
        _turns[i] = _turns[i].copyWith(isActionExecuted: true);
      }
    }
  }

  void _refreshAnalytics() {
    try {
      unawaited(context.read<ProductProvider>().loadAnalytics(force: true));
    } catch (_) {
      // No provider in isolated tests.
    }
  }

  void _triggerHappyMoment() {
    _happyTimer?.cancel();
    setState(() => _celebrating = true);
    _happyTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _celebrating = false);
    });
  }

  void _stopGeneration() {
    _generationId++;
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _sub = null;
    _completeActive();
    setState(() {
      _isThinking = false;
      _streamingAnswer = '';
      _statusLine = '';
    });
  }

  void _handleOrbTap() {
    if (_voice.isListening) {
      unawaited(_finishListeningAndSend());
    } else if (_voice.isSpeaking) {
      _awaitingReply = false;
      unawaited(_voice.stopSpeaking());
    } else if (_isThinking) {
      _stopGeneration();
    } else {
      unawaited(_beginListening(hold: false));
    }
  }

  void _openInChat() {
    HapticFeedback.selectionClick();
    final snapshot = List<ChatMessage>.from(_turns);
    final cb = widget.onOpenChat;
    Navigator.of(context).pop();
    cb?.call(snapshot);
  }

  Widget _holdable(Widget child) => HoldToTalk(
    onHoldStart: _onHoldStart,
    onCancelChanged: (cancelling) => setState(() => _isCancelling = cancelling),
    onHoldEnd: _onHoldEnd,
    child: child,
  );

  /// What backs the sentence up: a chart, or the answer's own table.
  Widget? _evidenceFor(ChatMessage m) {
    if (m.visual != null) return ChatVisualCard(visual: m.visual!);
    if (m.pendingAction != null) return null;
    final tables = onlyTables(m.text);
    return tables.isEmpty ? null : ChatMarkdown(text: tables);
  }

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);

    return NovaStage(
      alert: _isCancelling,
      header: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Semantics(
                container: true,
                header: true,
                child: Text(
                  'Nova',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          _EarToggle(onChanged: () => setState(() {})),
          IconButton(
            tooltip: 'Close voice assistant',
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      orb: ListenableBuilder(
        listenable: Listenable.merge([_voice, _voice.mouth]),
        builder: (context, _) => Semantics(
          button: true,
          label: _stateLabel.isEmpty ? 'Tap to stop' : _stateLabel,
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            child: _holdable(
              InkWell(
                customBorder: const CircleBorder(),
                onTap: _handleOrbTap,
                child: NovaStageOrb(
                  mood: _orbMood,
                  soundLevel: _voice.soundLevel,
                  mouth: _voice.isAudible ? _voice.mouth.value : null,
                ),
              ),
            ),
          ),
        ),
      ),
      // Held anywhere on it, the panel listens. After holding a round button in
      // the corner nobody should have to look for another one.
      body: _holdable(
        SingleChildScrollView(
          controller: _scroll,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: double.infinity),
            child: Column(
              children: [
                ListenableBuilder(
                  listenable: Listenable.merge([_voice, _voice.mouth]),
                  builder: (context, _) => _status(context),
                ),
                ListenableBuilder(
                  listenable: _voice,
                  // Built once per change of answer, not per word that is heard.
                  child: _Arriving(
                    key: ValueKey(_shown),
                    child: _answer(context),
                  ),
                  builder: (context, answer) {
                    final opacity = _streamingAnswer.isNotEmpty
                        ? 1.0
                        : _answerOpacity;
                    return IgnorePointer(
                      ignoring: _busy && opacity < 1,
                      child: AnimatedOpacity(
                        opacity: opacity,
                        duration: still
                            ? Duration.zero
                            : kSlideTransitionDuration,
                        child: answer,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      dock: _dock(context),
    );
  }

  Widget _status(BuildContext context) {
    final live = _voice.isListening || _voice.isPreparing || _finishing;
    final caption = live ? _voice.liveTranscript : (_lastTranscript ?? '');
    final fresh = _latestAssistant == null && _streamingAnswer.isEmpty;
    return NovaStageStatus(
      label: _stateLabel,
      caption: caption,
      live: live,
      alert: _alarming,
      listening: _voice.isListening,
      speaking: _voice.isAudible,
      soundLevel: _voice.isAudible ? _voice.mouth.value : _voice.soundLevel,
      hint: fresh && !_isThinking
          ? 'Boliye: “Kya khatam ho raha hai?” ya “20 Maggi add karo”'
          : '',
    );
  }

  /// The answer, as it is being written or as it stands.
  Widget _answer(BuildContext context) {
    if (_streamingAnswer.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SpokenAnswer(
          text: NovaVoiceService.spokenSummary(_streamingAnswer),
        ),
      );
    }
    final latest = _latestAssistant;
    if (latest == null) return _busy ? const SizedBox.shrink() : _starters();
    final options = latest.clarificationOptions ?? const [];
    final action = latest.isActionExecuted ? null : latest.pendingAction;
    final evidence = latest.hasFailed ? null : _evidenceFor(latest);
    void decide(bool confirmed) => _submitQuery(
      confirmed ? 'confirm' : 'cancel',
      actionId: action?['action_id']?.toString(),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 12),
        if (latest.hasFailed)
          Text(
            latest.text,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: AppTheme.danger(context)),
          )
        else
          ListenableBuilder(
            listenable: _voice,
            builder: (context, _) => SpokenAnswer(
              text: spokenAnswer(latest),
              spoken: _voice.speakingMessageId == latest.id
                  ? _voice.spokenFraction
                  : null,
            ),
          ),
        if (evidence != null) ...[const SizedBox(height: 14), evidence],
        if (action != null) ...[
          const SizedBox(height: 14),
          if (action['tool'] == '__bulk__')
            ChatBulkConfirmCard(
              action: action,
              busy: _isThinking,
              onDecision: decide,
            )
          else if (ChatActionCard.fits(action))
            ChatActionCard(
              action: action,
              busy: _isThinking,
              onDecision: (confirmed) {
                if (action['runs'] != 'app') return decide(confirmed);
                confirmed ? unawaited(_carryOut(latest)) : _dropCard(latest);
              },
            )
          else
            ChatConfirmCard(
              action: action,
              busy: _isThinking,
              onDecision: decide,
            ),
        ] else if (latest.pendingAction == null) ...[
          if (options.isNotEmpty) ...[
            const SizedBox(height: 14),
            ChatClarificationChips(
              options: options,
              onSelected: (option) => _submitQuery(
                (option['barcode'] ?? option['name'] ?? '').toString(),
              ),
            ),
          ] else if (latest.expectsReply) ...[
            const SizedBox(height: 14),
            _YesNo(hindi: latest.speech?.lang == 'hi-IN', onSaid: _submitQuery),
          ] else if ((latest.suggestions ?? const []).isNotEmpty) ...[
            const SizedBox(height: 14),
            ChatFollowUpChips(
              suggestions: latest.suggestions!.take(2).toList(),
              onSelected: _submitQuery,
            ),
          ],
        ],
        // Under what there is to press, so that a yes stays where it was.
        if (!latest.hasFailed) _hearAgain(latest),
        const SizedBox(height: 8),
      ],
    );
  }

  /// People who read little hear an answer two or three times before they are
  /// sure of the number in it.
  Widget _hearAgain(ChatMessage reply) {
    return ListenableBuilder(
      listenable: _voice,
      // Its place is kept, but there is nothing to press or to read out.
      builder: (context, _) => Visibility(
        visible: !_voice.isSpeaking && !_busy,
        maintainSize: true,
        maintainAnimation: true,
        maintainState: true,
        child: TextButton.icon(
          key: const Key('nova-hear-again'),
          style: TextButton.styleFrom(
            minimumSize: const Size(96, 44),
            foregroundColor: AppTheme.textSec(context),
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            // Heard for a second time, the question needs an answer again.
            _awaitingReply = reply.expectsReply && !reply.isActionExecuted;
            unawaited(
              _voice.speak(
                spokenAnswer(reply),
                messageId: reply.id,
                speech: reply.speech,
              ),
            );
          },
          icon: const Icon(Icons.replay_rounded, size: 18),
          label: const Text('Hear again'),
        ),
      ),
    );
  }

  /// Something to tap for anyone who does not know what to say yet.
  Widget _starters() {
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: ChatClarificationChips(
        options: const [
          {'name': 'Kya khatam ho raha hai?'},
          {'name': 'Kis se paisa lena hai?'},
          {'name': 'Sabse zyada kya bikta hai?'},
        ],
        onSelected: (option) => _submitQuery(option['name'] as String),
      ),
    );
  }

  Widget _dock(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _DockIconButton(
            icon: _autoSpeak
                ? Icons.volume_up_rounded
                : Icons.volume_off_rounded,
            label: _autoSpeak ? 'Voice on' : 'Muted',
            active: _autoSpeak,
            toggled: _autoSpeak,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _autoSpeak = !_autoSpeak);
              if (!_autoSpeak) {
                _awaitingReply = false;
                unawaited(_voice.stopSpeaking());
              }
            },
          ),
        ),
        const SizedBox(width: 8),
        // As wide as it gets, so its neighbours stay put when it grows.
        SizedBox.square(
          dimension: 76,
          child: Center(
            child: _holdable(
              _VoiceDockMic(
                isListening: _voice.isListening,
                isThinking: _isThinking && _slow,
                onTap: _handleOrbTap,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _DockIconButton(
            icon: Icons.chat_bubble_outline_rounded,
            label: 'Open chat',
            onTap: _openInChat,
          ),
        ),
      ],
    );
  }
}

/// Fades and lifts an answer into place, sentence, card and buttons together.
class _Arriving extends StatelessWidget {
  const _Arriving({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: kEntranceDuration,
      curve: kEntranceCurve,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, kEntranceSlideOffset * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// Tapping an answer to what Nova offered, for a shop too loud to talk in.
class _YesNo extends StatelessWidget {
  const _YesNo({required this.hindi, required this.onSaid});

  final bool hindi;
  final ValueChanged<String> onSaid;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 8,
      children: [
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
          onPressed: () => onSaid(hindi ? 'haan' : 'yes'),
          child: Text(hindi ? 'Haan, karo' : 'Yes please'),
        ),
        TextButton(
          style: TextButton.styleFrom(minimumSize: const Size(96, 48)),
          onPressed: () => onSaid(hindi ? 'nahi' : 'no'),
          child: Text(hindi ? 'Abhi nahi' : 'Not now'),
        ),
      ],
    );
  }
}

/// Which language the mic listens for: "हिं" follows an Indian accent best.
class _EarToggle extends StatelessWidget {
  const _EarToggle({required this.onChanged});

  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final ear = NovaEar.current;
    final other = ear == NovaEar.hindi ? NovaEar.english : NovaEar.hindi;
    return Tooltip(
      message:
          'Mic: ${ear == NovaEar.hindi ? 'Hindi and Hinglish' : 'English'}',
      child: TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          foregroundColor: AppTheme.primaryText(context),
        ),
        onPressed: () {
          HapticFeedback.selectionClick();
          unawaited(NovaEar.choose(other));
          onChanged();
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.mic_none_rounded, size: 16),
            const SizedBox(width: 4),
            Text(
              ear.badge,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _VoiceDockMic extends StatelessWidget {
  const _VoiceDockMic({
    required this.isListening,
    required this.isThinking,
    required this.onTap,
  });

  final bool isListening;
  final bool isThinking;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final label = isListening
        ? 'Stop listening and send'
        : isThinking
        ? 'Stop'
        : 'Talk to Nova. Tap or hold to speak.';
    return Semantics(
      button: true,
      toggled: isListening,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: AnimatedContainer(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              width: isListening ? 74 : 64,
              height: isListening ? 74 : 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isListening ? AppTheme.rani : AppTheme.marigold,
              ),
              child: AnimatedSwitcher(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                child: Icon(
                  key: ValueKey((isListening, isThinking)),
                  isListening || isThinking
                      ? Icons.stop_rounded
                      : Icons.mic_rounded,
                  color: isListening ? AppTheme.cream : AppTheme.toyInk,
                  size: 30,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockIconButton extends StatelessWidget {
  const _DockIconButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.toggled,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final fg = active
        ? AppTheme.primaryText(context)
        : AppTheme.textSec(context);
    return Semantics(
      button: true,
      toggled: toggled,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: active
                      ? AppTheme.tint(context, AppTheme.primary(context))
                      : AppTheme.card(context),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active
                        ? AppTheme.primary(context).withValues(alpha: 0.45)
                        : AppTheme.dividerC(context),
                  ),
                ),
                child: Icon(icon, color: fg, size: 22),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
