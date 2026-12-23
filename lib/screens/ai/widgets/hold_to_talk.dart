import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// How long a press has to last to become a hold.
///
/// The platform default is half a second, which swallowed the first word of
/// every question. This is still comfortably longer than a tap.
const Duration kHoldToTalkDelay = Duration(milliseconds: 220);

/// Press, speak, let go. Every microphone in Nova behaves the same way: slide
/// the finger away before letting go to call it off.
class HoldToTalk extends StatefulWidget {
  const HoldToTalk({
    super.key,
    required this.child,
    this.onPressed,
    this.onHoldStart,
    this.onCancelChanged,
    this.onHoldEnd,
  });

  final Widget child;

  /// The finger touched down (true) or is gone again (false), hold or not.
  final ValueChanged<bool>? onPressed;

  /// Null turns holding off and leaves taps to [child].
  final VoidCallback? onHoldStart;

  /// The finger moved into, or back out of, the "let go to cancel" distance.
  final ValueChanged<bool>? onCancelChanged;

  /// The finger was lifted. True when that calls the question off.
  final ValueChanged<bool>? onHoldEnd;

  static const _cancelDistance = 64.0;

  @override
  State<HoldToTalk> createState() => _HoldToTalkState();
}

class _HoldToTalkState extends State<HoldToTalk> {
  bool _holding = false;
  bool _cancelling = false;

  void _start(LongPressStartDetails _) {
    _holding = true;
    _cancelling = false;
    HapticFeedback.mediumImpact();
    widget.onHoldStart?.call();
  }

  void _move(LongPressMoveUpdateDetails details) {
    final moved = details.offsetFromOrigin;
    final cancelling =
        moved.dx.abs() > HoldToTalk._cancelDistance ||
        moved.dy < -HoldToTalk._cancelDistance;
    if (!_holding || cancelling == _cancelling) return;
    _cancelling = cancelling;
    HapticFeedback.selectionClick();
    widget.onCancelChanged?.call(cancelling);
  }

  void _end({required bool cancelled}) {
    if (!_holding) return;
    _holding = false;
    HapticFeedback.lightImpact();
    widget.onHoldEnd?.call(cancelled);
  }

  @override
  void dispose() {
    // The button went away under the finger, so its release will never arrive.
    // Reported after this frame: listeners may not rebuild during a dispose.
    final end = widget.onHoldEnd;
    if (_holding && end != null) scheduleMicrotask(() => end(true));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onHoldStart == null && !_holding) return widget.child;
    final pressed = widget.onPressed;
    final detector = RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: kHoldToTalkDelay),
              (recognizer) => recognizer
                ..onLongPressStart = _start
                ..onLongPressMoveUpdate = _move
                ..onLongPressEnd = ((_) => _end(cancelled: _cancelling))
                ..onLongPressCancel = (() => _end(cancelled: true)),
            ),
      },
      child: widget.child,
    );
    if (pressed == null) return detector;
    return Listener(
      onPointerDown: (_) => pressed(true),
      onPointerUp: (_) => pressed(false),
      onPointerCancel: (_) => pressed(false),
      child: detector,
    );
  }
}

/// The finger on a launcher button, as seen by whatever is listening.
class NovaHoldSession {
  final ValueNotifier<bool> _holdActive = ValueNotifier(true);
  final ValueNotifier<bool> _cancelOnRelease = ValueNotifier(false);
  bool _disposed = false;

  ValueListenable<bool> get holdActive => _holdActive;
  ValueListenable<bool> get cancelOnRelease => _cancelOnRelease;

  void setCancel(bool value) {
    if (_disposed) return;
    _cancelOnRelease.value = value;
  }

  void release() {
    if (_disposed) return;
    _holdActive.value = false;
  }

  void cancel() {
    if (_disposed) return;
    _cancelOnRelease.value = true;
    _holdActive.value = false;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _holdActive.dispose();
    _cancelOnRelease.dispose();
  }
}

/// [HoldToTalk] for a button that opens Nova: each hold is a [NovaHoldSession],
/// owned from then on by whoever [onHold] hands it to.
class HoldToOpenNova extends StatefulWidget {
  const HoldToOpenNova({
    super.key,
    required this.onHold,
    required this.builder,
    this.onTouch,
  });

  /// The finger is down, and may turn out to be holding. Whatever takes a
  /// moment to get ready can start now.
  final VoidCallback? onTouch;

  final ValueChanged<NovaHoldSession> onHold;

  /// [pressed] from the first touch, [holding] once it has become a hold.
  final Widget Function(BuildContext context, bool pressed, bool holding)
  builder;

  @override
  State<HoldToOpenNova> createState() => _HoldToOpenNovaState();
}

class _HoldToOpenNovaState extends State<HoldToOpenNova> {
  NovaHoldSession? _session;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return HoldToTalk(
      onPressed: (down) {
        if (!mounted) return;
        if (down) widget.onTouch?.call();
        setState(() => _pressed = down);
      },
      onHoldStart: () {
        final session = NovaHoldSession();
        setState(() => _session = session);
        widget.onHold(session);
      },
      onCancelChanged: (cancelling) => _session?.setCancel(cancelling),
      onHoldEnd: (cancelled) {
        final session = _session;
        _session = null;
        if (mounted) setState(() {});
        cancelled ? session?.cancel() : session?.release();
      },
      child: widget.builder(context, _pressed, _session != null),
    );
  }
}
