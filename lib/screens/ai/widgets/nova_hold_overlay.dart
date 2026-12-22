import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../services/nova_voice_service.dart';
import '../../../utils/responsive.dart';
import 'hold_to_talk.dart';
import 'nova_orb.dart';
import 'nova_waveform.dart';

/// Listens for as long as a Nova button is held, and shows that it is.
///
/// Drawn as an overlay, not a route: the Navigator cancels every finger on the
/// screen when a route is pushed. Opening the voice sheet on hold therefore let
/// go of the button on the user's behalf, and the sheet closed itself again.
///
/// Letting go hands the words to [onWords] together with the voice engine that
/// heard them, which the receiver then owns. Completes once it is off screen.
Future<void> showNovaHold(
  BuildContext context, {
  required NovaHoldSession session,
  required void Function(String words, NovaVoiceService voice) onWords,
  NovaVoiceService? voiceService,
}) {
  final closed = Completer<void>();
  final voice = voiceService ?? NovaVoiceService();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _NovaHoldOverlay(
      session: session,
      voice: voice,
      onWords: onWords,
      onClosed: () {
        entry.remove();
        entry.dispose();
        session.dispose();
        closed.complete();
      },
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(entry);
  return closed.future;
}

enum _Phase { listening, finishing, message }

class _NovaHoldOverlay extends StatefulWidget {
  const _NovaHoldOverlay({
    required this.session,
    required this.voice,
    required this.onWords,
    required this.onClosed,
  });

  final NovaHoldSession session;
  final NovaVoiceService voice;
  final void Function(String words, NovaVoiceService voice) onWords;
  final VoidCallback onClosed;

  @override
  State<_NovaHoldOverlay> createState() => _NovaHoldOverlayState();
}

class _NovaHoldOverlayState extends State<_NovaHoldOverlay>
    with SingleTickerProviderStateMixin {
  NovaVoiceService get _voice => widget.voice;
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 140),
  );

  _Phase _phase = _Phase.listening;
  String _message = '';
  bool _handedOver = false;
  bool _closing = false;
  Timer? _messageTimer;

  bool get _cancelling =>
      _phase == _Phase.listening &&
      widget.session.cancelOnRelease.value &&
      (widget.session.holdActive.value || _closing);

  @override
  void initState() {
    super.initState();
    widget.session.holdActive.addListener(_onRelease);
    widget.session.cancelOnRelease.addListener(_rebuild);
    unawaited(_listen());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_closing) return;
    reduceMotion(context) ? _reveal.value = 1 : _reveal.forward();
  }

  @override
  void dispose() {
    _messageTimer?.cancel();
    _reveal.dispose();
    if (!_handedOver) _voice.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _listen() async {
    final started = await _voice.startListening(hold: true);
    if (!mounted || _phase != _Phase.listening) return;
    if (!started) {
      if (_voice.error != null) _say(_voice.error!);
      return;
    }
    // The permission prompt took the finger off the button before the mic was
    // open. Nothing went wrong, so say what to do rather than vanish.
    if (!widget.session.holdActive.value) {
      unawaited(_voice.cancelListening());
      _say('Mic is ready. Hold and speak.');
    }
  }

  Future<void> _onRelease() async {
    if (widget.session.holdActive.value || _phase != _Phase.listening) return;
    if (_voice.isAskingPermission) return;
    if (widget.session.cancelOnRelease.value) {
      unawaited(_voice.cancelListening());
      return _close();
    }
    setState(() => _phase = _Phase.finishing);
    final words = await _voice.stopListening();
    if (!mounted) return;
    if (words.isEmpty) {
      return _say(_voice.error ?? NovaVoiceService.nothingHeard);
    }
    _handedOver = true;
    widget.onWords(words, _voice);
    await _close();
  }

  void _say(String message) {
    setState(() {
      _phase = _Phase.message;
      _message = message;
    });
    _messageTimer = Timer(const Duration(milliseconds: 2200), _close);
  }

  Future<void> _close() async {
    if (_closing || !mounted) return;
    _closing = true;
    _messageTimer?.cancel();
    if (!reduceMotion(context)) await _reveal.reverse();
    if (mounted) widget.onClosed();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _reveal, curve: kEntranceCurve);
    final panel = SlideTransition(
      position: Tween(
        begin: const Offset(0, 0.12),
        end: Offset.zero,
      ).animate(curve),
      child: ListenableBuilder(
        listenable: _voice,
        builder: (context, _) => _panel(context),
      ),
    );
    return FadeTransition(
      opacity: curve,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _phase == _Phase.message ? _close : null,
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.5),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints:
                  Responsive.sheetConstraints(context) ??
                  const BoxConstraints(),
              child: panel,
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final dark = AppTheme.isDark(context);
    final danger = AppTheme.danger(context);
    final heard = _voice.liveTranscript;
    final failed = _phase == _Phase.message;
    final accent = _cancelling || failed ? danger : AppTheme.primary(context);

    final (label, hint) = switch (_phase) {
      _ when _cancelling => ('Let go to cancel', 'Slide back to keep talking'),
      _Phase.listening when _voice.isListening => (
        'Listening…',
        'Let go to send · slide away to cancel',
      ),
      _Phase.listening => ('Opening the mic…', 'Keep holding'),
      _Phase.finishing => ('Got it', ''),
      _Phase.message => (_message, ''),
    };

    return Material(
      color: AppTheme.surface(context),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          border: Border(
            top: BorderSide(color: accent.withValues(alpha: dark ? 0.4 : 0.28)),
          ),
        ),
        // Clear of the finger, which is on a button near the bottom edge.
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 88),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                NovaOrb(
                  size: 104,
                  mood: _cancelling || failed
                      ? NovaMood.oops
                      : _phase == _Phase.finishing
                      ? NovaMood.thinking
                      : NovaMood.listening,
                  soundLevel: _voice.soundLevel,
                ),
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: _cancelling ? danger : AppTheme.textPri(context),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 24,
                  child: _phase == _Phase.listening && _voice.isListening
                      ? NovaWaveform(
                          soundLevel: _voice.soundLevel.clamp(0.28, 1.0),
                          barCount: 15,
                          height: 22,
                          color: accent,
                        )
                      : null,
                ),
                const SizedBox(height: 10),
                // Room for two lines from the start, so the panel does not jump
                // when the first words arrive.
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Text(
                    heard.isNotEmpty && !failed ? heard : hint,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: heard.isNotEmpty && !failed
                        ? Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppTheme.textPri(context),
                          )
                        : Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppTheme.textSec(context),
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
