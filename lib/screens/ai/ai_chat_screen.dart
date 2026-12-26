import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/feature_map.dart';
import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../models/chat_message.dart';
import '../../models/company_plan_model.dart';
import '../../models/nova_step.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/nova_voice_service.dart';
import '../../services/nova_voices.dart';
import '../../services/rag_api_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../bills/bill_scan_flow.dart';
import 'actions/nova_action_launcher.dart';
import 'actions/nova_actions.dart';
import 'actions/nova_open.dart';
import 'actions/nova_settings.dart';
import 'actions/nova_yes_no.dart';
import 'ask_ai_launcher.dart';
import 'nova_step_feed.dart';
import 'widgets/chat_action_card.dart';
import 'widgets/chat_composer.dart';
import 'widgets/chat_empty_state.dart';
import 'widgets/chat_markdown.dart';
import 'widgets/chat_message_view.dart';
import 'widgets/chat_payload_cards.dart';
import 'widgets/chat_status.dart';
import 'widgets/chat_visuals.dart';
import 'widgets/nova_orb.dart';
import 'widgets/spoken_answer.dart';

/// Ask AI — Nova chat & voice assistant.
///
/// Streams tokens into [_streamingText] so only the live turn rebuilds, uses
/// [_generationId] to cancel stale awaits across Stop/Clear/Send/Dispose,
/// surfaces real failures with Retry, and integrates hold-to-talk voice input
/// plus per-message TTS playback.
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({
    super.key,
    this.askStream,
    this.contextBuilder,
    this.voiceService,
    this.initialMessages = const [],
    this.initialPrompt,
    this.carryOut = carryOutNovaAction,
    this.openScreen = openNovaScreen,
  });

  /// Carries out a card the app runs itself.
  final Future<NovaOutcome> Function(
    BuildContext context,
    Map<String, dynamic> action,
  )
  carryOut;

  /// Opens a screen by name and says what happened.
  final String Function(BuildContext context, NovaScreen screen) openScreen;

  final AskStream? askStream;
  final Future<String> Function(BuildContext context)? contextBuilder;
  final NovaVoiceService? voiceService;
  final List<ChatMessage> initialMessages;
  final String? initialPrompt;

  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

/// Signature of [RagApiService.askQuestionStream].
typedef AskStream =
    Stream<Map<String, dynamic>> Function(
      String question, {
      String context,
      List<Map<String, String>> history,
    });

class _LastSendMeta {
  const _LastSendMeta({
    required this.query,
    this.actionId,
    this.previewMessageId,
    this.previewDecision,
    this.fromVoice = false,
  });

  final String query;
  final String? actionId;
  final String? previewMessageId;
  final bool? previewDecision;
  final bool fromVoice;
}

class _AiChatScreenState extends State<AiChatScreen> {
  final List<ChatMessage> _messages = [];
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<String> _streamingText = ValueNotifier('');

  late final NovaVoiceService _voice;
  late final bool _ownsVoice;

  StreamSubscription<Map<String, dynamic>>? _subscription;
  Completer<void>? _activeCompleter;
  int _generationId = 0;

  bool _isGenerating = false;
  bool _lastSentByVoice = false;
  bool _isHoldRecording = false;
  bool _holdCancelling = false;
  bool _celebrating = false;
  Timer? _happyTimer;

  // Cached voice flags so 60Hz sound-level ticks never rebuild the transcript.
  bool _prevListening = false;
  bool _prevSpeaking = false;
  String? _prevVoiceError;

  /// The live turn's steps. Its own listenable, so a step arriving rebuilds the
  /// thinking panel and not the whole transcript.
  final NovaStepFeed _steps = NovaStepFeed();
  _LastSendMeta? _lastSend;
  final Map<String, bool> _resolvedDecisions = {};

  /// The card being carried out, by message id.
  String? _runningCard;

  /// How to put back what a message reported, while this screen is open.
  final Map<String, Future<NovaOutcome> Function()> _undo = {};
  bool _atBottom = true;

  /// The question being answered. Its answer is read from the top, so the view
  /// follows the reply down only until this reaches the top of the screen.
  final GlobalKey _askedKey = GlobalKey();
  String? _askedId;

  /// Cleared the moment the reader scrolls for themselves.
  bool _following = false;

  NovaMood get _headerMood {
    if (_voice.isListening) return NovaMood.listening;
    if (_isGenerating) return NovaMood.thinking;
    if (_voice.isSpeaking) return NovaMood.speaking;
    if (_celebrating) return NovaMood.happy;
    if (_messages.isNotEmpty && _messages.last.hasFailed) return NovaMood.oops;
    return NovaMood.idle;
  }

  String _headerSubtitleFor(double width) {
    if (_voice.isListening) return 'Listening…';
    if (_isGenerating) return 'Checking live stock…';
    if (_voice.isSpeaking) return 'Speaking aloud…';
    return width < 400
        ? 'Your shop helper'
        : 'Your shop helper. She sees your live stock';
  }

  @override
  void initState() {
    super.initState();
    _ownsVoice = widget.voiceService == null;
    _voice = widget.voiceService ?? NovaVoiceService();
    _prevListening = _voice.isListening;
    _prevSpeaking = _voice.isSpeaking;
    _prevVoiceError = _voice.error;
    _voice.addListener(_onVoiceChanged);

    if (widget.initialMessages.isNotEmpty) {
      _messages.addAll(widget.initialMessages);
    }

    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.initialMessages.isEmpty) {
        _loadHistory();
      } else {
        _saveHistory();
        _scrollToBottom(force: true);
      }
      unawaited(_voice.prepare());
      if (widget.askStream == null) unawaited(RagApiService.warmUp());
      final prompt = widget.initialPrompt?.trim();
      if (prompt != null && prompt.isNotEmpty && mounted) {
        unawaited(_send(prompt));
      }
    });
  }

  @override
  void dispose() {
    _generationId++;
    _completeActive();
    _happyTimer?.cancel();
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _subscription = null;
    _voice.removeListener(_onVoiceChanged);
    if (_ownsVoice) {
      _voice.dispose();
    } else {
      unawaited(_voice.stopAll());
    }
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _controller.dispose();
    _streamingText.dispose();
    _steps.dispose();
    super.dispose();
  }

  void _completeActive() {
    final completer = _activeCompleter;
    _activeCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    if (!_isHoldRecording &&
        _voice.isListening &&
        _voice.liveTranscript.isNotEmpty) {
      final text = _voice.liveTranscript;
      _controller
        ..text = text
        ..selection = TextSelection.collapsed(offset: text.length);
    }
    final stateChanged =
        _voice.isListening != _prevListening ||
        _voice.isSpeaking != _prevSpeaking ||
        _voice.error != _prevVoiceError;
    _prevListening = _voice.isListening;
    _prevSpeaking = _voice.isSpeaking;
    _prevVoiceError = _voice.error;
    if (stateChanged) setState(() {});
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final atBottom =
        _scroll.position.pixels >= _scroll.position.maxScrollExtent - 80;
    if (atBottom != _atBottom) setState(() => _atBottom = atBottom);
  }

  void _scrollToBottom({bool force = false}) {
    if (!force && !_atBottom) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// Keeps the live answer in view without running past its beginning.
  ///
  /// Jumping to the end of each reply used to land below the first sentence,
  /// which is the one that answers the question.
  void _followAnswer({bool animate = false}) {
    if (!_following) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_following || !_scroll.hasClients) return;
      final asked = _askedKey.currentContext?.findRenderObject();
      final viewport = RenderAbstractViewport.maybeOf(asked);
      if (asked == null || viewport == null) return;
      final target = math.min(
        viewport.getOffsetToReveal(asked, 0).offset,
        _scroll.position.maxScrollExtent,
      );
      if ((target - _scroll.position.pixels).abs() < 1) return;
      if (animate && !reduceMotion(context)) {
        unawaited(
          _scroll.animateTo(
            target,
            duration: kEntranceDuration,
            curve: kEntranceCurve,
          ),
        );
      } else {
        _scroll.jumpTo(target);
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Voice actions (tap dictation + hold push-to-talk + full voice sheet)
  // ---------------------------------------------------------------------------

  Future<void> _toggleDictation() async {
    if (_isGenerating) return;
    HapticFeedback.lightImpact();
    if (_voice.isListening) {
      final words = (await _voice.stopListening()).trim();
      if (!mounted) return;
      if (words.isNotEmpty) {
        _controller
          ..text = words
          ..selection = TextSelection.collapsed(offset: words.length);
      }
      return;
    }
    await _voice.startListening(
      onFinalResult: () {
        if (!mounted || _isHoldRecording) return;
        final words = _voice.liveTranscript.trim();
        if (words.isNotEmpty) {
          _controller
            ..text = words
            ..selection = TextSelection.collapsed(offset: words.length);
        }
      },
    );
  }

  Future<void> _startHoldToTalk() async {
    if (_isGenerating) return;
    setState(() {
      _isHoldRecording = true;
      _holdCancelling = false;
    });
    if (widget.askStream == null) unawaited(RagApiService.warmUp());
    await _voice.startListening(hold: true);
  }

  Future<void> _endHoldToTalk({required bool cancel}) async {
    if (!_isHoldRecording || !mounted) return;
    setState(() => _holdCancelling = false);
    var words = '';
    // The permission prompt takes the finger away before the mic is open.
    if (cancel || _voice.isAskingPermission) {
      await _voice.cancelListening();
    } else {
      words = (await _voice.stopListening()).trim();
    }
    if (!mounted) return;
    setState(() => _isHoldRecording = false);
    if (words.isNotEmpty) {
      await _send(words, fromVoice: true, alternatives: _voice.alternatives);
    }
  }

  void _updateHoldCancel(bool cancelling) {
    if (_holdCancelling == cancelling) return;
    HapticFeedback.selectionClick();
    setState(() => _holdCancelling = cancelling);
  }

  Future<void> _toggleSpeak(ChatMessage message) async {
    if (_voice.isSpeaking && _voice.speakingMessageId == message.id) {
      await _voice.stopSpeaking();
      return;
    }
    await _voice.speak(
      spokenAnswer(message),
      messageId: message.id,
      speech: message.speech,
    );
    if (!mounted) return;
    if (_voice.quiet case final quiet?) showInfoSnackBar(context, quiet.words);
  }

  Future<void> _openVoiceStage() async {
    await _voice.stopAll();
    if (!mounted) return;
    await openNovaVoice(
      context,
      startListening: true,
      seedMessages: List<ChatMessage>.from(_messages),
      onOpenChat: (updatedTurns) {
        if (!mounted) return;
        setState(() {
          _messages
            ..clear()
            ..addAll(updatedTurns);
        });
        unawaited(_saveHistory());
        _scrollToBottom(force: true);
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Persistence
  // ---------------------------------------------------------------------------

  String? get _historyKey {
    try {
      final uid = context.read<AuthProvider>().currentUser?.uid;
      return uid == null ? null : 'chat_history_$uid';
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveHistory() async {
    final key = _historyKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        key,
        _messages.map((m) => jsonEncode(m.toJson())).toList(),
      );
    } catch (_) {
      // History is a convenience; losing it must not interrupt the chat.
    }
  }

  Future<void> _loadHistory() async {
    final key = _historyKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(key);
      if (stored == null || stored.isEmpty) return;
      final restored = <ChatMessage>[];
      for (final row in stored) {
        try {
          restored.add(
            ChatMessage.fromJson(jsonDecode(row) as Map<String, dynamic>),
          );
        } catch (_) {
          // Skip one unreadable record rather than losing the transcript.
        }
      }
      if (!mounted || restored.isEmpty) return;
      setState(() => _messages.addAll(restored));
      _scrollToBottom(force: true);
    } catch (_) {
      // As above.
    }
  }

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  Future<String> _buildContext() async {
    try {
      final override = widget.contextBuilder;
      if (override != null) return await override(context);
      final products = context.read<ProductProvider>();
      if (!products.isAnalyticsLoaded) {
        // The backend reads live stock itself. Holding the question back for
        // these totals only delayed the first answer of every session.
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
    } catch (e) {
      debugPrint('Ask AI: context build failed: $e');
      return '';
    }
  }

  List<Map<String, String>> _historyPayload() {
    final blankRuns = RegExp(r'\n{3,}');
    // Everything before the question just asked, which is the last user turn.
    final asked = _messages.lastIndexWhere((m) => m.isUser);
    final source = NovaSettings.toSend(
      _messages.take(asked < 0 ? 0 : asked).where((m) => !m.hasFailed),
    );

    final recent = source.length > 12
        ? source.skip(source.length - 12).toList()
        : source.toList();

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

  void _resolveOpenPreviews() {
    for (var i = 0; i < _messages.length; i++) {
      final m = _messages[i];
      if (m.pendingAction != null && !m.isActionExecuted) {
        _messages[i] = m.copyWith(isActionExecuted: true);
      }
    }
  }

  (String messageId, String? actionId)? _livePreviewTarget() {
    for (var i = _messages.length - 1; i >= 0; i--) {
      final m = _messages[i];
      if (m.pendingAction != null && !m.isActionExecuted) {
        return (m.id, m.pendingAction!['action_id']?.toString());
      }
    }
    return null;
  }

  void _editPreview(Map<String, dynamic> action) {
    final name = action['product_name']?.toString() ?? 'that product';
    final args = action['args'];
    String draft = 'make it ';
    if (args is Map) {
      final delta = args['qty_change'];
      if (delta is num && delta != 0) {
        draft = '${delta > 0 ? 'add' : 'remove'} ${delta.abs()} units of $name';
      } else if (args['reorder_qty'] is num) {
        draft = 'order ${args['reorder_qty']} units of $name';
      } else if (args['actual_stock'] is num) {
        draft = 'set $name to ${args['actual_stock']} units';
      }
    }
    _controller
      ..text = draft
      ..selection = TextSelection.collapsed(offset: draft.length);
  }

  void _triggerHappy() {
    _happyTimer?.cancel();
    _celebrating = true;
    _happyTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _celebrating = false);
    });
  }

  void _announce(String message) {
    if (!mounted) return;
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(view, message, TextDirection.ltr),
    );
  }

  static bool _runsHere(ChatMessage m) => m.pendingAction?['runs'] == 'app';

  /// A turn the app answers by itself.
  void _addLocalTurn(String question, ChatMessage reply) {
    _controller.clear();
    final asked = ChatMessage(text: question, role: ChatRole.user);
    setState(() {
      _askedId = asked.id;
      _following = true;
      _messages
        ..add(asked)
        ..add(reply);
    });
    _followAnswer();
    unawaited(_saveHistory());
    unawaited(_tell(reply, reply.text.replaceAll('*', '')));
  }

  /// The language the talk is in: of what was [said], or of her last answer when
  /// it was only a tap, or a word that could be either.
  bool _inHindi([String? said]) => answersInHindi(
    said,
    before:
        _messages.where((m) => !m.isUser).lastOrNull?.speech?.lang == 'hi-IN' ||
        isHindi(_messages.where((m) => m.isUser).lastOrNull?.text ?? ''),
  );

  /// Something the app did or asks by itself, as Nova says it.
  ChatMessage _saying(
    NovaOutcome outcome, {
    required bool hindi,
    String? kind,
    List<Map<String, dynamic>>? options,
  }) => ChatMessage(
    text: outcome.text(hindi: hindi),
    role: ChatRole.assistant,
    responseKind: kind,
    clarificationOptions: options,
    speech: outcome.speech(hindi: hindi),
  );

  /// Opens a screen, or settles a card, when that is all [question] asks for.
  ///
  /// The app knows its own screens and its own open card, so neither needs a
  /// round trip, and opening a screen works with no connection at all.
  bool _handleHere(String question) {
    final screens = NovaOpen.match(question);
    if (screens != null && screens.isNotEmpty) {
      final one = screens.length == 1 ? screens.single : null;
      final reply = _saying(
        one == null
            ? novaWhichPage
            : openedNovaScreen(widget.openScreen(context, one), one),
        hindi: _inHindi(question),
        options: one != null
            ? null
            : [
                for (final s in screens.take(4)) {'name': 'Open ${s.label}'},
              ],
      );
      _addLocalTurn(question, reply);
      return true;
    }

    final yes = novaSaidYes(question);
    final no = novaSaidNo(question);
    if (!yes && !no) {
      final last = _messages.reversed
          .where((m) => m.role == ChatRole.assistant)
          .firstOrNull;
      // An answer to what Nova has just asked, or about the card she is showing:
      // "phone number is 98765 43210" is the customer's then, not the shop's.
      final card = NovaSettings.isFree(last)
          ? NovaSettings.cardFor(context, question)
          : null;
      if (card == null) return false;
      _resolveOpenPreviews();
      _addLocalTurn(
        question,
        NovaSettings.offer(card, hindi: _inHindi(question)),
      );
      return true;
    }
    final live = _messages.reversed
        .where((m) => m.pendingAction != null && !m.isActionExecuted)
        .firstOrNull;
    if (live == null || !_runsHere(live)) return false;
    // "Accha" to an answer that came after the card is not about the card. The
    // server asks once more.
    if (novaSaidMaybe(question) && _messages.last != live) return false;
    _controller.clear();
    yes ? unawaited(_carryOut(live)) : _dropCard(live);
    return true;
  }

  void _settleCard(ChatMessage card, {required bool confirmed}) {
    final at = _messages.indexWhere((m) => m.id == card.id);
    if (at != -1) _messages[at] = card.copyWith(isActionExecuted: true);
    _resolvedDecisions[card.id] = confirmed;
  }

  void _dropCard(ChatMessage card) {
    setState(() => _settleCard(card, confirmed: false));
    unawaited(_saveHistory());
    unawaited(RagApiService.actionDone().then(_goOn));
  }

  /// Whoever asked aloud hears [reply] from Nova. For everybody else, and where
  /// she cannot speak, [news] is for the screen reader they may have. Never both:
  /// that would be two voices.
  Future<void> _tell(ChatMessage reply, String news) async {
    if (_lastSentByVoice && reply.text.trim().isNotEmpty) {
      await _voice.speak(
        spokenAnswer(reply),
        messageId: reply.id,
        speech: reply.speech,
      );
      if (!mounted || _voice.quiet == null) return;
    }
    _announce(news);
  }

  /// The card for the other thing that was asked for in the same breath.
  void _goOn(RagResponse? next) {
    if (next == null || !mounted || _isGenerating) return;
    final reply = next.toMessage();
    setState(() => _messages.add(reply));
    _scrollToBottom(force: true);
    unawaited(_saveHistory());
    unawaited(_tell(reply, 'Nova replied.'));
  }

  Future<void> _carryOut(ChatMessage card) async {
    if (_runningCard != null) return;
    setState(() => _runningCard = card.id);
    final outcome = await widget.carryOut(context, card.pendingAction!);
    if (!mounted) return;
    setState(() {
      _runningCard = null;
      if (!outcome.changedNothing) _settleCard(card, confirmed: true);
    });
    _report(outcome);
    _goOn(outcome.next);
  }

  Future<void> _undoFrom(ChatMessage message) async {
    final undo = _undo.remove(message.id);
    if (undo == null) return;
    setState(() => _runningCard = message.id);
    final outcome = await undoNovaAction(context, undo);
    if (!mounted) return;
    setState(() => _runningCard = null);
    _report(outcome);
  }

  void _report(NovaOutcome outcome) {
    final reply = _saying(outcome, hindi: _inHindi(), kind: 'executed');
    setState(() {
      _messages.add(reply);
      if (outcome.undo != null) _undo[reply.id] = outcome.undo!;
    });
    if (outcome.ok) _triggerHappy();
    _scrollToBottom(force: true);
    unawaited(_saveHistory());
    final news = reply.text.replaceAll('*', '');
    if (outcome.next == null) {
      unawaited(_tell(reply, news));
    } else {
      // What comes next is the thing to answer, so that is what she says.
      _announce(news);
    }
  }

  Future<void> _send(
    String text, {
    String? actionId,
    String? previewMessageId,
    bool? previewDecision,
    bool fromVoice = false,
    List<String> alternatives = const [],
  }) async {
    final question = text.trim();
    if (question.isEmpty || _isGenerating || _runningCard != null) return;
    _lastSentByVoice = fromVoice;
    if (previewMessageId == null && _handleHere(question)) return;

    final gen = ++_generationId;
    _completeActive();

    HapticFeedback.lightImpact();
    unawaited(_voice.stopSpeaking());
    _voice.clearError();
    _controller.clear();

    final isConfirmWord = novaSaidYes(question);
    final isCancelWord = novaSaidNo(question);
    final inferredTarget = (isConfirmWord || isCancelWord)
        ? _livePreviewTarget()
        : null;
    final targetPreviewId = previewMessageId ?? inferredTarget?.$1;
    final resolvedDecision =
        previewDecision ??
        (isConfirmWord ? true : (isCancelWord ? false : null));
    final confirmId = actionId ?? inferredTarget?.$2;

    // To the end of what is there now, before the reply can add to it: an answer
    // that arrives within the same frame would otherwise be jumped straight past.
    if (_scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
    // On screen from the first frame, so there is never a gap with nothing in it.
    final placeholder = ChatMessage(
      text: '',
      role: ChatRole.assistant,
      status: ChatStatus.streaming,
    );
    setState(() {
      _lastSend = _LastSendMeta(
        query: question,
        actionId: confirmId,
        previewMessageId: targetPreviewId,
        previewDecision: resolvedDecision,
        fromVoice: fromVoice,
      );
      final asked = ChatMessage(text: question, role: ChatRole.user);
      _askedId = asked.id;
      _following = true;
      _messages
        ..add(asked)
        ..add(placeholder);
      _isGenerating = true;
      _celebrating = false;
    });
    _steps
      ..clear()
      // Someone who asked aloud is waiting to hear the answer, not reading.
      ..instant = fromVoice || reduceMotion(context);
    _streamingText.value = '';
    _followAnswer();
    unawaited(_saveHistory());

    final history = _historyPayload();
    final contextText = await _buildContext();
    if (!mounted || gen != _generationId) return;

    final buffer = StringBuffer();
    RagResponse? finalResponse;
    var sawDone = false;

    // Not awaited: cancelling a finished async* generator returns a future
    // that never completes, which would block every subsequent send.
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _subscription = null;

    final completer = Completer<void>();
    _activeCompleter = completer;

    final Stream<Map<String, dynamic>> stream;
    if (widget.askStream != null) {
      stream = widget.askStream!(
        question,
        context: contextText,
        history: history,
      );
    } else {
      stream = RagApiService.askQuestionStream(
        question,
        context: contextText,
        history: history,
        actionId: confirmId,
        alternatives: alternatives,
        spoken: fromVoice,
      );
    }
    _subscription = stream.listen(
      (event) {
        if (gen != _generationId) return;
        switch (event['type']) {
          case 'step':
            final step = NovaStep.fromJson(event);
            if (step != null) _steps.add(step);
            _followAnswer();
          case 'status':
            final rawMsg = event['message'];
            final msg = rawMsg is String ? rawMsg.trim() : '';
            if (msg.isNotEmpty) _steps.addStatus(msg);
          case 'delta':
            final chunk = event['content'];
            buffer.write(chunk is String ? chunk : '');
            if (_steps.isSettled) {
              _streamingText.value = buffer.toString();
              _followAnswer();
            } else {
              unawaited(
                _steps.settled.then((_) {
                  if (!mounted || gen != _generationId) return;
                  _streamingText.value = buffer.toString();
                  _followAnswer();
                }),
              );
            }
          case 'reset':
            buffer.clear();
            _streamingText.value = '';
          case 'done':
            sawDone = true;
            final rawRes = event['response'];
            finalResponse = rawRes is RagResponse ? rawRes : null;
            // The answer is complete; how long the server takes to close the
            // connection after it is not something to wait for.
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
    await _steps.settled;
    if (!mounted || gen != _generationId) return;
    _activeCompleter = null;

    final response = finalResponse;
    final streamed = buffer.toString().trim();
    ChatMessage? completedReply;

    setState(() {
      final index = _messages.indexWhere((m) => m.id == placeholder.id);
      if (index != -1) {
        if (response != null) {
          if (!response.failed &&
              targetPreviewId != null &&
              resolvedDecision != null) {
            final previewIdx = _messages.indexWhere(
              (m) => m.id == targetPreviewId,
            );
            if (previewIdx != -1) {
              _messages[previewIdx] = _messages[previewIdx].copyWith(
                isActionExecuted: true,
              );
              _resolvedDecisions[targetPreviewId] = resolvedDecision;
            }
          }
          if (!response.failed && response.pendingAction != null) {
            _resolveOpenPreviews();
          }
          completedReply = response.toMessage(
            waiting: placeholder,
            steps: _steps.steps.isEmpty
                ? null
                : [for (final s in _steps.steps) s.toJson()],
          );
          _messages[index] = completedReply!;
          if (!response.failed) _triggerHappy();
        } else if (sawDone && streamed.isNotEmpty) {
          completedReply = placeholder.copyWith(
            text: streamed,
            status: ChatStatus.complete,
          );
          _messages[index] = completedReply!;
          _triggerHappy();
        } else {
          _messages[index] = placeholder.copyWith(
            text: "Couldn't reach the assistant.",
            status: ChatStatus.failed,
          );
        }
      }
      _isGenerating = false;
    });

    _steps.clear();
    _streamingText.value = '';
    // A preview ends in the buttons that decide it, so those come into view.
    if (completedReply?.pendingAction != null && _following) {
      _scrollToBottom(force: true);
    } else {
      _followAnswer(animate: true);
    }
    unawaited(_saveHistory());

    if (completedReply != null && !completedReply!.hasFailed) {
      unawaited(_tell(completedReply!, 'Nova replied.'));
    } else {
      _announce("Couldn't reach Nova.");
    }

    final executed = response?.executedActions ?? const [];
    if (executed.isNotEmpty && mounted) {
      unawaited(context.read<ProductProvider>().loadAnalytics(force: true));
    }
  }

  void _stop() {
    _generationId++;
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _subscription = null;
    _completeActive();
    final partial = _streamingText.value.trim();
    setState(() {
      final index = _messages.lastIndexWhere((m) => m.isStreaming);
      if (index != -1) {
        _messages[index] = partial.isEmpty
            ? _messages[index].copyWith(
                text: 'Stopped.',
                status: ChatStatus.complete,
              )
            : _messages[index].copyWith(
                text: partial,
                status: ChatStatus.complete,
              );
      }
      _isGenerating = false;
    });
    _steps.clear();
    _streamingText.value = '';
    unawaited(_saveHistory());
  }

  Future<void> _retry() async {
    final last = _lastSend;
    if (last == null || _isGenerating) return;
    setState(() {
      if (_messages.isNotEmpty && !_messages.last.isUser) {
        _messages.removeLast();
      }
      if (_messages.isNotEmpty && _messages.last.isUser) {
        _messages.removeLast();
      }
    });
    await _send(
      last.query,
      actionId: last.actionId,
      previewMessageId: last.previewMessageId,
      previewDecision: last.previewDecision,
      fromVoice: last.fromVoice,
    );
  }

  Future<void> _clear() async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Clear this conversation?',
      message: 'The whole transcript is deleted. You cannot undo this.',
      confirmLabel: 'Clear',
    );
    if (!confirmed || !mounted) return;
    _generationId++;
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _subscription = null;
    _completeActive();
    unawaited(_voice.stopAll());
    setState(() {
      _messages.clear();
      _resolvedDecisions.clear();
      _undo.clear();
      _isGenerating = false;
      _lastSend = null;
    });
    _steps.clear();
    _streamingText.value = '';
    final key = _historyKey;
    if (key != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(key);
    }
    unawaited(RagApiService.clearCache());
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  bool _isMultipart(ChatMessage m) => (m.sections?.length ?? 0) > 1;

  /// Rows worth a card each: something is out or low, so there is a stock-in to
  /// offer. Otherwise the answer's own table is the better way to read them.
  bool _showsItemCards(ChatMessage m) {
    final items = m.itemsPayload;
    if (items == null || items.isEmpty || _isMultipart(m)) return false;
    if (!hasMarkdownTable(m.text)) return true;
    return items.every((item) {
      final stock = item['stock'];
      final minimum = item['threshold'];
      return stock is num && minimum is num && stock <= minimum;
    });
  }

  /// With several questions each visual sits in its own section. A chart of
  /// stock against minimum earns its place once the cards, which show the same
  /// gauge one by one, no longer all fit.
  bool _showsVisual(ChatMessage m) =>
      m.visual != null &&
      !_isMultipart(m) &&
      !(_showsItemCards(m) &&
          m.visual!['type'] == 'bar_chart' &&
          m.itemsPayload!.length <= ChatItemListCard.collapsed);

  /// The offered next steps this person can actually take.
  List<Map<String, dynamic>> _stepsFor(ChatMessage m) {
    final offered = m.actions ?? const <Map<String, dynamic>>[];
    if (offered.isEmpty || m.pendingAction != null) return const [];
    return [
      for (final step in offered)
        if (step['open'] == null || _canOpen(step['open'].toString())) step,
    ];
  }

  bool _canOpen(String id) {
    final screen = NovaOpen.byId(id);
    if (screen == null) return false;
    try {
      return NovaOpen.blocked(screen, FeatureVisibility.read(context)) == null;
    } catch (_) {
      return false;
    }
  }

  Widget? _trailingFor(ChatMessage m) {
    final isBulk = m.pendingAction?['tool'] == '__bulk__';

    final cards = <Widget>[
      if (_showsVisual(m)) ChatVisualCard(visual: m.visual!),
      if (!isBulk && _showsItemCards(m))
        ChatItemListCard(items: m.itemsPayload!, kind: m.responseKind),
      if (m.pendingAction != null)
        if (isBulk)
          ChatBulkConfirmCard(
            action: m.pendingAction!,
            enabled: !m.isActionExecuted,
            busy: _isGenerating,
            decision: _resolvedDecisions[m.id],
            onDecision: (confirmed) => _send(
              confirmed ? 'confirm' : 'cancel',
              actionId: m.pendingAction!['action_id']?.toString(),
              previewMessageId: m.id,
              previewDecision: confirmed,
            ),
          )
        else if (ChatActionCard.fits(m.pendingAction))
          ChatActionCard(
            action: m.pendingAction!,
            enabled: !m.isActionExecuted,
            busy: _isGenerating || _runningCard != null,
            running: _runningCard == m.id,
            decision: _resolvedDecisions[m.id],
            onEdit: (_runsHere(m) || m.isActionExecuted || _isGenerating)
                ? null
                : () => _editPreview(m.pendingAction!),
            onDecision: (confirmed) {
              if (_runsHere(m)) {
                confirmed ? unawaited(_carryOut(m)) : _dropCard(m);
                return;
              }
              _send(
                confirmed ? 'confirm' : 'cancel',
                actionId: m.pendingAction!['action_id']?.toString(),
                previewMessageId: m.id,
                previewDecision: confirmed,
              );
            },
          )
        else
          ChatConfirmCard(
            action: m.pendingAction!,
            enabled: !m.isActionExecuted,
            busy: _isGenerating,
            decision: _resolvedDecisions[m.id],
            onEdit: (m.isActionExecuted || _isGenerating)
                ? null
                : () => _editPreview(m.pendingAction!),
            onDecision: (confirmed) => _send(
              confirmed ? 'confirm' : 'cancel',
              actionId: m.pendingAction!['action_id']?.toString(),
              previewMessageId: m.id,
              previewDecision: confirmed,
            ),
          ),
      if (m.clarificationOptions != null && m.clarificationOptions!.isNotEmpty)
        ChatClarificationChips(
          options: m.clarificationOptions!,
          onSelected: (option) => _send(
            option['barcode']?.toString() ?? option['name']?.toString() ?? '',
          ),
        ),
      if (_undo.containsKey(m.id))
        TextButton.icon(
          onPressed: _runningCard != null ? null : () => _undoFrom(m),
          icon: const Icon(Icons.undo_rounded, size: 18),
          label: const Text('Undo'),
          style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
        ),
      if (m.id == _messages.last.id && !m.isStreaming)
        if (_stepsFor(m) case final steps when steps.isNotEmpty)
          ChatNextSteps(
            steps: steps,
            onSelected: (step) {
              final screen = NovaOpen.byId(step['open']?.toString() ?? '');
              if (screen != null) {
                widget.openScreen(context, screen);
              } else {
                _send(step['prompt'].toString());
              }
            },
          ),
      if (_messages.isNotEmpty &&
          m.id == _messages.last.id &&
          !m.isStreaming &&
          m.pendingAction == null &&
          m.suggestions != null &&
          m.suggestions!.isNotEmpty)
        ChatFollowUpChips(
          suggestions: m.suggestions!,
          onSelected: (prompt) => _send(prompt),
        ),
    ];
    if (cards.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(height: AppTheme.spacingMD),
          cards[i],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Each photo of a bill costs money, so a plan can be without them.
    final readsBills = FeatureMap.isInPlan(
      FeatureMap.billPhotos,
      context.watch<SettingsProvider?>()?.plan ?? const CompanyPlan(),
    );
    final screenW = MediaQuery.sizeOf(context).width;
    final narrow = Responsive.isMobile(context);
    final compactBar = screenW < 380;
    final pad = narrow ? 12.0 : Responsive.horizontalPadding(context);

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        titleSpacing: 4,
        leading: switch (PaneScope.maybeOf(context)) {
          // Beside a page of a computer.
          final beside? => IconButton(
            tooltip: 'Close',
            onPressed: beside.close,
            icon: const Icon(Icons.close_rounded),
          ),
          null => null,
        },
        title: Row(
          children: [
            NovaOrb(size: 30, mood: _headerMood, showAura: false),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Nova',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    _headerSubtitleFor(screenW),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: _voice.isListening
                          ? AppTheme.primaryText(context)
                          : AppTheme.textTer(context),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Voice mode',
            onPressed: _openVoiceStage,
            icon: Icon(
              Icons.graphic_eq_rounded,
              color: AppTheme.primary(context),
            ),
          ),
          if (_messages.isNotEmpty && compactBar)
            PopupMenuButton<String>(
              tooltip: 'More options',
              onSelected: (v) async {
                if (v == 'copy') {
                  final dump = _messages
                      .map((m) => '${m.isUser ? 'You' : 'Nova'}: ${m.text}')
                      .join('\n\n');
                  await Clipboard.setData(ClipboardData(text: dump));
                  _announce('Conversation copied.');
                } else if (v == 'clear') {
                  await _clear();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'copy', child: Text('Copy conversation')),
                PopupMenuItem(
                  value: 'clear',
                  child: Text('Clear conversation'),
                ),
              ],
            )
          else if (_messages.isNotEmpty) ...[
            ChatCopyButton(
              text: _messages
                  .map((m) => '${m.isUser ? 'You' : 'Nova'}: ${m.text}')
                  .join('\n\n'),
            ),
            IconButton(
              tooltip: 'Clear conversation',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _clear,
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: screenW >= 960 ? 860 : 760),
            child: Column(
              children: [
                if (_voice.error != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad, 6, pad, 0),
                    child: _VoiceErrorBanner(
                      message: _voice.error!,
                      onDismiss: _voice.clearError,
                    ),
                  ),
                Expanded(
                  child: Stack(
                    children: [
                      if (_messages.isEmpty)
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          child: ChatEmptyState(
                            name: RagApiService.firstName,
                            onPick: _send,
                            onOpenVoice: _openVoiceStage,
                          ),
                        )
                      else
                        NotificationListener<UserScrollNotification>(
                          onNotification: (n) {
                            if (n.direction != ScrollDirection.idle) {
                              _following = false;
                            }
                            return false;
                          },
                          child: ListView.builder(
                            controller: _scroll,
                            padding: EdgeInsets.fromLTRB(pad, 8, pad, 16),
                            itemCount: _messages.length,
                            itemBuilder: (context, i) {
                              final m = _messages[i];
                              final isLast = i == _messages.length - 1;
                              final isSpeakingThis =
                                  _voice.isSpeaking &&
                                  _voice.speakingMessageId == m.id;
                              return ChatMessageView(
                                key: m.id == _askedId
                                    ? _askedKey
                                    : ValueKey(m.id),
                                message: m,
                                streamingText: m.isStreaming
                                    ? _streamingText
                                    : null,
                                thinking: m.isStreaming
                                    ? ListenableBuilder(
                                        listenable: Listenable.merge([
                                          _steps,
                                          _streamingText,
                                        ]),
                                        builder: (context, _) =>
                                            ChatStatusIndicator(
                                              steps: _steps.steps,
                                              answering: _streamingText
                                                  .value
                                                  .isNotEmpty,
                                            ),
                                      )
                                    : null,
                                hideBody: ChatActionCard.fits(m.pendingAction),
                                hideVisualStep:
                                    !_isMultipart(m) && !_showsVisual(m),
                                hideTables:
                                    m.visual?['replaces_table'] == true ||
                                    _showsItemCards(m),
                                trailing: _trailingFor(m),
                                isSpeaking: isSpeakingThis,
                                onToggleSpeak:
                                    m.isUser || m.hasFailed || m.isStreaming
                                    ? null
                                    : () => _toggleSpeak(m),
                                onRetry: m.hasFailed && isLast ? _retry : null,
                              );
                            },
                          ),
                        ),
                      if (!_atBottom && _messages.isNotEmpty)
                        Positioned(
                          right: pad,
                          bottom: 8,
                          child: _ScrollToBottomButton(
                            onPressed: () => _scrollToBottom(force: true),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(pad, 4, pad, 10),
                  child: ListenableBuilder(
                    listenable: _voice,
                    builder: (context, _) => ChatComposer(
                      controller: _controller,
                      onSend: _send,
                      onStop: _stop,
                      isGenerating: _isGenerating,
                      isListening: _voice.isListening,
                      isHoldRecording: _isHoldRecording,
                      isCancellingHold: _holdCancelling,
                      soundLevel: _voice.soundLevel,
                      liveTranscript: _voice.liveTranscript,
                      onMicPressed: _toggleDictation,
                      onMicHoldStart: _startHoldToTalk,
                      onMicHoldCancelChanged: _updateHoldCancel,
                      onMicHoldEnd: (cancel) => _endHoldToTalk(cancel: cancel),
                      onScanBill: readsBills
                          ? () => BillScanFlow.start(context)
                          : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VoiceErrorBanner extends StatelessWidget {
  const _VoiceErrorBanner({required this.message, required this.onDismiss});

  final String message;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final warning = AppTheme.warning(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          color: AppTheme.tint(context, warning),
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: Border.all(color: warning.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: [
            Icon(Icons.mic_off_rounded, size: 18, color: warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss voice error',
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              iconSize: 18,
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScrollToBottomButton extends StatelessWidget {
  const _ScrollToBottomButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Scroll to bottom',
      child: Tooltip(
        message: 'Scroll to bottom',
        excludeFromSemantics: true,
        child: Material(
          color: AppTheme.surface(context),
          shape: CircleBorder(
            side: BorderSide(color: AppTheme.dividerC(context)),
          ),
          elevation: AppTheme.isDark(context) ? 0 : 2,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                Icons.arrow_downward_rounded,
                size: 20,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
