import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../services/nova_voice_service.dart';
import '../../../utils/responsive.dart';
import 'hold_to_talk.dart';
import 'nova_orb.dart';
import 'nova_stage.dart';

/// What came of a hold, for the voice sheet to go on with.
class NovaHeld {
  const NovaHeld(this.voice, {this.words});

  /// The engine that listened. Whoever receives this owns it from then on.
  final NovaVoiceService voice;

  /// The question, its last words perhaps still on their way. Null when the
  /// button was let go before anything was said, and the mic should stay open.
  final Future<String>? words;
}

/// Opens the sheet for [held] and completes once it has been drawn.
typedef NovaHandOver = Future<void> Function(NovaHeld held);

/// A press shorter than this, with nothing said, was meant as a tap.
const Duration _kMeantAsTap = Duration(milliseconds: 650);

/// Listens for as long as a Nova button is held, and shows that it is.
///
/// Drawn as an overlay, not a route: the Navigator cancels every finger on the
/// screen when a route is pushed. Opening the voice sheet on hold therefore let
/// go of the button on the user's behalf, and the sheet closed itself again.
///
/// It is the same [NovaStage] as the sheet. Letting go puts the sheet
/// underneath and fades this away, so nothing is seen to move. Completes once
/// it is off screen.
Future<void> showNovaHold(
  BuildContext context, {
  required NovaHoldSession session,
  required NovaHandOver onHeld,
  NovaVoiceService? voiceService,
}) {
  final closed = Completer<void>();
  final voice = voiceService ?? NovaVoiceService();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _NovaHoldOverlay(
      session: session,
      voice: voice,
      onHeld: onHeld,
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

class _NovaHoldOverlay extends StatefulWidget {
  const _NovaHoldOverlay({
    required this.session,
    required this.voice,
    required this.onHeld,
    required this.onClosed,
  });

  final NovaHoldSession session;
  final NovaVoiceService voice;
  final NovaHandOver onHeld;
  final VoidCallback onClosed;

  @override
  State<_NovaHoldOverlay> createState() => _NovaHoldOverlayState();
}

class _NovaHoldOverlayState extends State<_NovaHoldOverlay>
    with SingleTickerProviderStateMixin {
  NovaVoiceService get _voice => widget.voice;
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 160),
  );
  bool _meantAsHold = false;
  late final Timer _tapTimer = Timer(_kMeantAsTap, () {
    _meantAsHold = true;
    _rebuild();
  });

  /// Let go, with the sheet on its way.
  bool _handedOver = false;
  bool _closing = false;

  bool get _cancelling =>
      !_handedOver &&
      widget.session.cancelOnRelease.value &&
      (widget.session.holdActive.value || _closing);

  @override
  void initState() {
    super.initState();
    widget.session.holdActive.addListener(_onRelease);
    widget.session.cancelOnRelease.addListener(_rebuild);
    _tapTimer;
    unawaited(_listen());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_closing || _handedOver) return;
    reduceMotion(context) ? _reveal.value = 1 : _reveal.forward();
  }

  @override
  void dispose() {
    _tapTimer.cancel();
    _reveal.dispose();
    if (!_handedOver) _voice.dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _listen() async {
    final started = await _voice.startListening(hold: true);
    if (!mounted || _handedOver || _closing) return;
    if (!started) {
      // The sheet says what is wrong, and has a mic to try again with.
      if (_voice.error != null) await _handOver(Future.value(''));
      return;
    }
    // The permission prompt took the finger off the button before the mic was
    // open. It is now, so go on without the finger.
    if (!widget.session.holdActive.value) await _handOver(null);
  }

  Future<void> _onRelease() async {
    if (widget.session.holdActive.value || _handedOver || _closing) return;
    if (_voice.isAskingPermission) return;
    if (widget.session.cancelOnRelease.value) {
      unawaited(_voice.cancelListening());
      return _close();
    }
    if (!_meantAsHold && _voice.liveTranscript.isEmpty) return _handOver(null);
    return _handOver(_voice.stopListening());
  }

  Future<void> _handOver(Future<String>? words) async {
    if (_handedOver || !mounted) return;
    // The sheet dims the screen from here on.
    setState(() => _handedOver = true);
    await widget.onHeld(NovaHeld(_voice, words: words));
    await _close();
  }

  Future<void> _close() async {
    if (_closing || !mounted) return;
    setState(() => _closing = true);
    if (!reduceMotion(context)) await _reveal.reverse();
    if (mounted) widget.onClosed();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _reveal, curve: kEntranceCurve);
    Widget panel = ConstrainedBox(
      constraints:
          Responsive.sheetConstraints(context) ?? const BoxConstraints(),
      child: Material(
        type: MaterialType.transparency,
        child: ListenableBuilder(
          listenable: _voice,
          builder: (context, _) => _stage(context),
        ),
      ),
    );
    if (!_handedOver) {
      panel = SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(curve),
        child: panel,
      );
    }
    return FadeTransition(
      opacity: curve,
      child: AbsorbPointer(
        absorbing: !_closing,
        child: IgnorePointer(
          ignoring: _closing,
          child: ColoredBox(
            color: _handedOver ? Colors.transparent : NovaStage.scrim,
            child: Align(alignment: Alignment.bottomCenter, child: panel),
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context) {
    final heard = _voice.liveTranscript;
    final listening = _voice.isListening && !_handedOver;
    final (label, hint) = switch (null) {
      _ when _cancelling => ('Let go to cancel', 'Slide back to keep talking'),
      _ when _handedOver => (heard.isEmpty ? '' : 'Got it', ''),
      _ when listening => (
        'Listening…',
        'Boliye, main sun rahi hoon.\nLet go to send, slide away to cancel.',
      ),
      // Mostly over before it can be read; worth saying when it is not.
      _ => (_meantAsHold ? 'Opening the mic…' : '', 'Keep holding'),
    };
    return NovaStage(
      alert: _cancelling,
      orb: NovaStageOrb(
        mood: _cancelling
            ? NovaMood.oops
            : _handedOver
            ? NovaMood.thinking
            : NovaMood.listening,
        soundLevel: _voice.soundLevel,
      ),
      body: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: NovaStageStatus(
          label: label,
          caption: heard,
          hint: hint,
          live: true,
          alert: _cancelling,
          listening: listening,
          soundLevel: _voice.soundLevel,
        ),
      ),
    );
  }
}
