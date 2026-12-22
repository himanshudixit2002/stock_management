import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/chat_message.dart';
import '../../models/nova_step.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/purchase_order_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../services/ai_agent_service.dart';
import '../../services/nova_voice_service.dart';
import '../../services/nova_voices.dart';
import '../../services/rag_api_service.dart';
import 'actions/nova_action_launcher.dart';
import 'actions/nova_actions.dart';
import 'actions/nova_open.dart';
import 'actions/nova_yes_no.dart';
import 'widgets/chat_action_card.dart';
import 'widgets/chat_markdown.dart';
import 'widgets/chat_payload_cards.dart';
import 'widgets/chat_visuals.dart';
import 'widgets/hold_to_talk.dart';
import 'widgets/nova_orb.dart';
import 'widgets/nova_waveform.dart';
import 'widgets/spoken_answer.dart';

typedef VoiceAskStream =
    Stream<Map<String, dynamic>> Function(
      String question, {
      String context,
      List<Map<String, String>> history,
      String? actionId,
    });

typedef QuickVoiceCommandHandler =
    Future<Map<String, dynamic>?> Function(String speechText);

/// Full-focus conversational voice stage for Nova.
///
/// Supports both **hold-to-talk** and **tap-to-talk** on the orb and the dock
/// mic, streams answers from the RAG backend (or executes direct stock commands
/// in permission-gated Quick Cmd mode), and hands off cleanly into
/// [AiChatScreen].
///
/// An answer is one or two sentences, shown and spoken word for word the same,
/// with its table or chart below. The full text is for the chat.
class NovaVoiceSheet extends StatefulWidget {
  const NovaVoiceSheet({
    super.key,
    this.startListening = true,
    this.question,
    this.alternatives = const [],
    this.onOpenChat,
    this.voiceService,
    this.disposeVoice = false,
    this.askStream,
    this.quickCommandHandler,
    this.contextBuilder,
    this.canUseQuickCommand,
    this.seedMessages = const [],
  });

  final bool startListening;

  /// Already asked, by holding a button elsewhere. Answered on opening.
  final String? question;

  /// The recogniser's other guesses at [question].
  final List<String> alternatives;
  final ValueChanged<List<ChatMessage>>? onOpenChat;
  final NovaVoiceService? voiceService;

  /// Whether [voiceService] was handed over along with the question.
  final bool disposeVoice;
  final VoiceAskStream? askStream;
  final QuickVoiceCommandHandler? quickCommandHandler;
  final Future<String> Function(BuildContext context)? contextBuilder;
  final bool? canUseQuickCommand;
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
  bool _quickCmdMode = false;
  bool _holding = false;
  bool _isCancelling = false;

  /// Let go, and waiting for the last words to come through.
  bool _finishing = false;
  bool _celebrating = false;
  Timer? _happyTimer;

  /// Nova has asked something: once she has said it, the mic opens by itself.
  bool _awaitingReply = false;
  bool _openedByNova = false;
  Timer? _replyTimer;

  bool _prevListening = false;
  bool _prevPreparing = false;
  bool _prevSpeaking = false;
  String? _prevVoiceError;

  bool _resolveQuickCmdAllowed({bool listen = false}) {
    final override = widget.canUseQuickCommand;
    if (override != null) return override;
    try {
      if (listen) {
        return context.select<AuthProvider, bool>(
          (a) =>
              a.currentUser?.hasPermission(AppPermissions.adjustStock) ?? false,
        );
      }
      final user = context.read<AuthProvider>().currentUser;
      return user?.hasPermission(AppPermissions.adjustStock) ?? false;
    } catch (_) {
      return false;
    }
  }

  NovaMood get _orbMood {
    if (_isCancelling || _errorText != null || _voice.error != null) {
      return NovaMood.oops;
    }
    if (_voice.isListening) return NovaMood.listening;
    if (_isThinking || _finishing) return NovaMood.thinking;
    if (_voice.isSpeaking) return NovaMood.speaking;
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
    if (_isThinking) return _statusLine.isNotEmpty ? _statusLine : 'Thinking…';
    if (_voice.isSpeaking) return 'Speaking · tap to stop';
    if (_errorText != null) return _errorText!;
    if (_voice.error != null) return _voice.error!;
    if (_quickCmdMode) return 'Quick Cmd · say add, deduct, or audit';
    return 'Hold or tap to talk';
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

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final asked = widget.question;
      if (asked != null) {
        unawaited(_submitQuery(asked, alternatives: widget.alternatives));
      } else if (widget.startListening) {
        unawaited(_beginListening(hold: false));
      } else {
        unawaited(_voice.prepare());
      }
    });
  }

  @override
  void dispose() {
    _generationId++;
    _completeActive();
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
        _voice.error != _prevVoiceError;
    final finishedSpeaking = _prevSpeaking && !_voice.isSpeaking;
    _prevListening = _voice.isListening;
    _prevPreparing = _voice.isPreparing;
    _prevSpeaking = _voice.isSpeaking;
    _prevVoiceError = _voice.error;
    if (stateChanged) setState(() {});
    if (finishedSpeaking && _awaitingReply) _openForReply();
  }

  /// Listens for the answer to what Nova just asked, as a person would.
  void _openForReply() {
    _awaitingReply = false;
    _replyTimer?.cancel();
    // A breath, so the tail of her own voice is not the first thing heard.
    _replyTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted || _busy || _voice.isSpeaking || _quickCmdMode) return;
      unawaited(_beginListening(hold: false, openedByNova: true));
    });
  }

  Future<void> _beginListening({
    required bool hold,
    bool openedByNova = false,
  }) async {
    _awaitingReply = false;
    _openedByNova = openedByNova;
    _voice.wholeAnswer = openedByNova && _latestAssistant?.pendingAction == null
        ? (words) => novaSaidYes(words) || novaSaidNo(words)
        : null;
    _replyTimer?.cancel();
    _happyTimer?.cancel();
    _celebrating = false;
    _errorText = null;
    _isCancelling = false;
    _voice.clearError();
    if (_isThinking) _stopGeneration();
    if (!hold && !openedByNova) HapticFeedback.mediumImpact();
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
        ? _turns.take(_turns.length - 1).where((m) => !m.hasFailed).toList()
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

  /// Opens a screen, or settles a card the app runs, without the server.
  bool _handleHere(String said) {
    final screens = NovaOpen.match(said);
    if (screens != null && screens.length == 1) {
      _report(NovaOutcome(openNovaScreen(context, screens.single)), said: said);
      return true;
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

  void _settle(ChatMessage card) {
    final at = _turns.indexWhere((m) => m.id == card.id);
    if (at != -1) _turns[at] = card.copyWith(isActionExecuted: true);
  }

  void _dropCard(ChatMessage card) {
    setState(() => _settle(card));
    unawaited(RagApiService.actionDone());
    _report(const NovaOutcome('Cancelled. Nothing was changed.'));
  }

  Future<void> _carryOut(ChatMessage card) async {
    if (_isThinking) return;
    setState(() {
      _isThinking = true;
      _statusLine = card.pendingAction!['title']?.toString() ?? '';
    });
    final outcome = await carryOutNovaAction(context, card.pendingAction!);
    if (!mounted) return;
    setState(() {
      _isThinking = false;
      _statusLine = '';
      if (outcome.ok || outcome.wroteSome) _settle(card);
    });
    _report(outcome);
  }

  void _report(NovaOutcome outcome, {String? said}) {
    final reply = ChatMessage(
      text: outcome.message,
      role: ChatRole.assistant,
      responseKind: 'executed',
    );
    setState(() {
      _errorText = null;
      if (said != null) {
        _lastTranscript = said;
        _turns.add(ChatMessage(text: said, role: ChatRole.user));
      }
      _turns.add(reply);
    });
    if (outcome.ok) _triggerHappyMoment();
    _announce(outcome.message.replaceAll('*', ''));
    if (_autoSpeak) {
      unawaited(_voice.speak(outcome.message, messageId: reply.id));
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
    if (!_quickCmdMode && actionId == null && _handleHere(trimmed)) return;

    final gen = ++_generationId;
    _completeActive();

    final useQuickCmd =
        _quickCmdMode && actionId == null && _resolveQuickCmdAllowed();
    if (_quickCmdMode && !useQuickCmd && actionId == null) {
      setState(() => _quickCmdMode = false);
    }

    HapticFeedback.lightImpact();
    setState(() {
      _lastTranscript = trimmed;
      _errorText = null;
      _streamingAnswer = '';
      _statusLine = '';
      _isThinking = true;
      _turns.add(ChatMessage(text: trimmed, role: ChatRole.user));
    });

    if (useQuickCmd) {
      await _runQuickCommand(trimmed, gen);
      return;
    }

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
            setState(() => _streamingAnswer = buffer.toString());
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
      final reply = ChatMessage(
        text: res.text,
        role: ChatRole.assistant,
        status: res.failed ? ChatStatus.failed : ChatStatus.complete,
        actionPayload: res.actionPayload,
        statsPayload: res.statsPayload,
        itemsPayload: res.items,
        clarificationOptions: res.clarificationOptions,
        pendingAction: res.pendingAction,
        responseKind: res.responseKind,
        answeredBy: res.answeredBy,
        suggestions: res.suggestions,
        nudge: res.nudge,
        visual: res.visual,
        trace: (res.trace != null && res.trace!.isNotEmpty)
            ? res.trace
            : (_statusLine.trim().isNotEmpty
                  ? [
                      {'step': _statusLine.trim(), 'kind': 'status'},
                    ]
                  : null),
        sections: res.sections,
        evidence: res.evidence,
        actions: res.actions,
        latencyMs: res.latencyMs,
        intent: res.intent,
        speech: res.speech,
        expectsReply: res.expectsReply,
      );
      setState(() {
        if (!res.failed) _resolvePreviousPreviews();
        _turns.add(reply);
        _isThinking = false;
        _streamingAnswer = '';
        _statusLine = '';
        _errorText = res.failed ? res.text : null;
      });
      if (!res.failed) {
        _triggerHappyMoment();
        if (_autoSpeak) {
          _awaitingReply = reply.expectsReply;
          unawaited(
            _voice.speak(
              spokenAnswer(reply),
              messageId: reply.id,
              speech: reply.speech,
            ),
          );
        } else {
          _announce(spokenAnswer(reply));
        }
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
        _turns.add(reply);
        _isThinking = false;
        _streamingAnswer = '';
      });
      _triggerHappyMoment();
      if (_autoSpeak) {
        unawaited(_voice.speak(streamed, messageId: reply.id));
      } else {
        _announce(spokenAnswer(reply));
      }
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

  Future<void> _runQuickCommand(String spoken, int gen) async {
    Map<String, dynamic>? result;
    try {
      final handler =
          widget.quickCommandHandler ?? AiAgentService.processVoiceCommand;
      result = await handler(spoken);
    } catch (e) {
      debugPrint('NovaVoiceSheet: quick command failed: $e');
      result = null;
    }
    if (!mounted || gen != _generationId) return;

    final text =
        result?['audio_response_text']?.toString() ??
        'Could not reach the stock command service. Try again or switch to Ask AI.';
    final ok = result?['status'] == 'success';
    final reply = ChatMessage(
      text: text,
      role: ChatRole.assistant,
      status: ok ? ChatStatus.complete : ChatStatus.failed,
      responseKind: ok ? 'executed' : 'error',
    );
    setState(() {
      _turns.add(reply);
      _isThinking = false;
      _statusLine = '';
      _errorText = ok ? null : text;
    });
    if (ok) {
      _triggerHappyMoment();
      _refreshAnalytics();
    }
    _announce(text);
    if (_autoSpeak) unawaited(_voice.speak(text, messageId: reply.id));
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
    final dark = AppTheme.isDark(context);
    final reduce = reduceMotion(context);
    final showQuickToggle = _resolveQuickCmdAllowed(listen: true);
    if (!showQuickToggle && _quickCmdMode) {
      _quickCmdMode = false;
    }

    final latest = _latestAssistant;
    final accent = AppTheme.primary(context);
    final danger = AppTheme.danger(context);
    final screenH = MediaQuery.sizeOf(context).height;
    final orbSize = screenH < 640 ? 96.0 : 132.0;

    final bgColors = dark
        ? [
            const Color(0xFF070C13),
            const Color(0xFF0C1826),
            const Color(0xFF111827),
          ]
        : [
            const Color(0xFFF3F8FC),
            const Color(0xFFE7F3F9),
            const Color(0xFFECEBFA),
          ];

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: bgColors,
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(
          top: BorderSide(
            color: _isCancelling
                ? danger.withValues(alpha: 0.45)
                : accent.withValues(alpha: dark ? 0.30 : 0.22),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Grab handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.dividerStrongC(context),
                  borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                ),
              ),
              const SizedBox(height: 10),
              // Scrollable stage content so short screens & 2x font never overflow.
              Flexible(
                child: SingleChildScrollView(
                  child: AnimatedSize(
                    // The sheet grows with the answer instead of jumping to it.
                    duration: reduce ? Duration.zero : kSlideTransitionDuration,
                    curve: kEntranceCurve,
                    alignment: Alignment.topCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  'Nova Voice',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                            _EarToggle(onChanged: () => setState(() {})),
                            IconButton(
                              tooltip: 'Close voice assistant',
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              onPressed: () => Navigator.of(context).maybePop(),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                        if (showQuickToggle) ...[
                          const SizedBox(height: 2),
                          _ModeTogglePill(
                            quickCmd: _quickCmdMode,
                            onChanged: (v) {
                              HapticFeedback.selectionClick();
                              setState(() => _quickCmdMode = v);
                            },
                          ),
                        ],
                        if (_quickCmdMode)
                          Padding(
                            padding: const EdgeInsets.only(top: 6, bottom: 2),
                            child: Text(
                              'Instant stock action — executes add, deduct, or audit directly',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: AppTheme.warning(context),
                                    fontWeight: FontWeight.w500,
                                  ),
                            ),
                          ),
                        const SizedBox(height: 8),
                        // Reactive orb + waveform + live caption (avoids rebuilding whole sheet).
                        ListenableBuilder(
                          listenable: _voice,
                          builder: (context, _) {
                            final live =
                                _voice.isListening ||
                                _voice.isPreparing ||
                                _finishing;
                            final caption = live
                                ? _voice.liveTranscript
                                : _lastTranscript;
                            final errorActive =
                                _isCancelling ||
                                _errorText != null ||
                                _voice.error != null;

                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Semantics(
                                  button: true,
                                  label: _stateLabel,
                                  child: Material(
                                    color: Colors.transparent,
                                    shape: const CircleBorder(),
                                    child: _holdable(
                                      InkWell(
                                        customBorder: const CircleBorder(),
                                        onTap: _handleOrbTap,
                                        child: Padding(
                                          padding: const EdgeInsets.all(4),
                                          child: NovaOrb(
                                            size: orbSize,
                                            mood: _orbMood,
                                            soundLevel: _voice.soundLevel,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Semantics(
                                  liveRegion: true,
                                  child: AnimatedContainer(
                                    duration: reduce
                                        ? Duration.zero
                                        : const Duration(milliseconds: 220),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _isCancelling
                                          ? danger.withValues(alpha: 0.16)
                                          : AppTheme.tint(
                                              context,
                                              _voice.isListening
                                                  ? accent
                                                  : AppTheme.violet(context),
                                            ),
                                      borderRadius: BorderRadius.circular(
                                        AppTheme.radiusPill,
                                      ),
                                    ),
                                    child: Text(
                                      _stateLabel,
                                      maxLines: 4,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                            color: errorActive
                                                ? (dark
                                                      ? danger
                                                      : const Color(0xFF991B1B))
                                                : AppTheme.textPri(context),
                                          ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                SizedBox(
                                  height: 24,
                                  child:
                                      (_voice.isListening || _voice.isSpeaking)
                                      ? NovaWaveform(
                                          active: true,
                                          soundLevel: _voice.isListening
                                              ? _voice.soundLevel.clamp(
                                                  0.28,
                                                  1.0,
                                                )
                                              : 0.65,
                                          barCount: 15,
                                          height: 22,
                                          color: _isCancelling
                                              ? danger
                                              : _voice.isSpeaking
                                              ? AppTheme.success(context)
                                              : accent,
                                        )
                                      : const SizedBox.shrink(),
                                ),
                                const SizedBox(height: 8),
                                if (caption != null && caption.isNotEmpty)
                                  // Large while it is being said, then out of the
                                  // way of the answer.
                                  AnimatedDefaultTextStyle(
                                    duration: reduce
                                        ? Duration.zero
                                        : kSlideTransitionDuration,
                                    style: live
                                        ? Theme.of(
                                            context,
                                          ).textTheme.titleMedium!.copyWith(
                                            color: AppTheme.textPri(context),
                                          )
                                        : Theme.of(
                                            context,
                                          ).textTheme.bodySmall!.copyWith(
                                            color: AppTheme.textSec(context),
                                          ),
                                    child: Text(
                                      live ? caption : '“$caption”',
                                      textAlign: TextAlign.center,
                                    ),
                                  )
                                else if (latest == null &&
                                    _streamingAnswer.isEmpty)
                                  Text(
                                    _quickCmdMode
                                        ? 'Try: “Add 20 units of Fresh Apples” or “Deduct 5 milk damaged”'
                                        : 'Boliye: “Kya khatam ho raha hai?” ya “20 Maggi add karo”',
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: AppTheme.textSec(context),
                                        ),
                                  ),
                              ],
                            );
                          },
                        ),
                        if (_streamingAnswer.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SpokenAnswer(
                            text: NovaVoiceService.spokenSummary(
                              _streamingAnswer,
                            ),
                          ),
                        ] else if (latest != null)
                          // The last answer stays where it is, out of focus,
                          // until there is a new one: taking it away made the
                          // sheet fold up and spring open on every question.
                          AnimatedOpacity(
                            opacity: _busy ? 0.35 : 1,
                            duration: reduce
                                ? Duration.zero
                                : kSlideTransitionDuration,
                            child: IgnorePointer(
                              ignoring: _busy,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const SizedBox(height: 10),
                                  if (latest.hasFailed)
                                    Text(
                                      latest.text,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(color: danger),
                                    )
                                  else if (!ChatActionCard.fits(
                                    latest.pendingAction,
                                  ))
                                    SpokenAnswer(
                                      key: ValueKey(latest.id),
                                      text: spokenAnswer(latest),
                                      spoken:
                                          _voice.speakingMessageId == latest.id
                                          ? _voice.spokenFraction
                                          : null,
                                    ),
                                  if (!latest.hasFailed)
                                    if (_evidenceFor(latest)
                                        case final evidence?) ...[
                                      const SizedBox(height: 14),
                                      evidence,
                                    ],
                                  if (latest.pendingAction == null &&
                                      latest.expectsReply &&
                                      (latest.clarificationOptions ?? const [])
                                          .isEmpty) ...[
                                    const SizedBox(height: 14),
                                    _YesNo(
                                      hindi: latest.speech?.lang == 'hi-IN',
                                      onSaid: _submitQuery,
                                    ),
                                  ] else if (latest.pendingAction == null &&
                                      (latest.suggestions ?? const [])
                                          .isNotEmpty) ...[
                                    const SizedBox(height: 14),
                                    ChatFollowUpChips(
                                      suggestions: latest.suggestions!
                                          .take(2)
                                          .toList(),
                                      onSelected: _submitQuery,
                                    ),
                                  ],
                                  if (latest.clarificationOptions
                                      case final options?
                                      when options.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    ChatClarificationChips(
                                      options: options,
                                      onSelected: (option) => _submitQuery(
                                        (option['barcode'] ??
                                                option['name'] ??
                                                '')
                                            .toString(),
                                      ),
                                    ),
                                  ],
                                  if (latest.pendingAction != null &&
                                      !latest.isActionExecuted) ...[
                                    const SizedBox(height: 10),
                                    if (latest.pendingAction!['tool'] ==
                                        '__bulk__')
                                      ChatBulkConfirmCard(
                                        action: latest.pendingAction!,
                                        busy: _isThinking,
                                        onDecision: (confirmed) => _submitQuery(
                                          confirmed ? 'confirm' : 'cancel',
                                          actionId: latest
                                              .pendingAction!['action_id']
                                              ?.toString(),
                                        ),
                                      )
                                    else if (ChatActionCard.fits(
                                      latest.pendingAction,
                                    ))
                                      ChatActionCard(
                                        action: latest.pendingAction!,
                                        busy: _isThinking,
                                        onDecision: (confirmed) {
                                          if (latest.pendingAction!['runs'] ==
                                              'app') {
                                            confirmed
                                                ? unawaited(_carryOut(latest))
                                                : _dropCard(latest);
                                            return;
                                          }
                                          _submitQuery(
                                            confirmed ? 'confirm' : 'cancel',
                                            actionId: latest
                                                .pendingAction!['action_id']
                                                ?.toString(),
                                          );
                                        },
                                      )
                                    else
                                      ChatConfirmCard(
                                        action: latest.pendingAction!,
                                        busy: _isThinking,
                                        onDecision: (confirmed) => _submitQuery(
                                          confirmed ? 'confirm' : 'cancel',
                                          actionId: latest
                                              .pendingAction!['action_id']
                                              ?.toString(),
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              // Bottom playful control dock (Expanded sides never overflow at 320px/1.4x)
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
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
                  _holdable(
                    _VoiceDockMic(
                      isListening: _voice.isListening,
                      isThinking: _isThinking || _finishing,
                      onTap: _handleOrbTap,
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
              ),
            ],
          ),
        ),
      ),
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
    final accent = AppTheme.primary(context);
    final label = isListening
        ? 'Stop listening and send'
        : isThinking
        ? 'Stop generating'
        : 'Talk to Nova. Tap or hold to speak.';
    final grad = isListening
        ? const LinearGradient(
            colors: [Color(0xFFDC2626), Color(0xFFEF4444)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          )
        : AppTheme.primaryGrad(context);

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
              width: isListening ? 72 : 64,
              height: isListening ? 72 : 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: grad,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.25),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (isListening ? const Color(0xFFEF4444) : accent)
                        .withValues(alpha: 0.42),
                    blurRadius: isListening ? 22 : 14,
                    spreadRadius: isListening ? 3 : 0,
                  ),
                ],
              ),
              child: Icon(
                isListening
                    ? Icons.stop_rounded
                    : isThinking
                    ? Icons.hourglass_top_rounded
                    : Icons.mic_rounded,
                color: Colors.white,
                size: 30,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ModeTogglePill extends StatelessWidget {
  const _ModeTogglePill({required this.quickCmd, required this.onChanged});

  final bool quickCmd;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);
    final warning = AppTheme.warning(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.well(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        border: Border.all(color: AppTheme.dividerC(context)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Choice(
              label: 'Ask AI',
              selected: !quickCmd,
              color: accent,
              selectedText: Theme.of(context).colorScheme.onPrimary,
              onTap: () => onChanged(false),
            ),
            const SizedBox(width: 2),
            _Choice(
              label: 'Quick Cmd',
              selected: quickCmd,
              color: warning,
              selectedText: AppTheme.onWarning(context),
              onTap: () => onChanged(true),
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.selected,
    required this.color,
    required this.selectedText,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final Color selectedText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(AppTheme.radiusPill),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppTheme.radiusPill),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 38, minWidth: 72),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(
              label,
              maxLines: 1,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: selected ? selectedText : AppTheme.textSec(context),
                fontWeight: FontWeight.w700,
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
