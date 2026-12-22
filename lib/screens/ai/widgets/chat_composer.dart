import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import 'nova_waveform.dart';

/// The message composer for Nova — supports multiline typing, bill scanning,
/// tap-to-dictate, and hold-to-talk push-to-send with slide-to-cancel.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    required this.onStop,
    required this.isGenerating,
    this.onMicPressed,
    this.onMicHoldStart,
    this.onMicHoldCancelChanged,
    this.onMicHoldEnd,
    this.isListening = false,
    this.isHoldRecording = false,
    this.isCancellingHold = false,
    this.soundLevel = 0,
    this.liveTranscript = '',
    this.onScanBill,
  });

  final TextEditingController controller;
  final ValueChanged<String> onSend;
  final VoidCallback onStop;
  final bool isGenerating;
  final VoidCallback? onMicPressed;
  final VoidCallback? onMicHoldStart;
  final ValueChanged<bool>? onMicHoldCancelChanged;
  final ValueChanged<bool>? onMicHoldEnd;
  final bool isListening;
  final bool isHoldRecording;
  final bool isCancellingHold;
  final double soundLevel;
  final String liveTranscript;
  final VoidCallback? onScanBill;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  final FocusNode _focus = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _focus.addListener(_onFocusChanged);
  }

  @override
  void didUpdateWidget(ChatComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});
  void _onFocusChanged() => setState(() => _focused = _focus.hasFocus);

  bool get _canSend =>
      !widget.isGenerating && widget.controller.text.trim().isNotEmpty;

  void _send() {
    if (!_canSend) return;
    widget.onSend(widget.controller.text.trim());
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        widget.isGenerating) {
      widget.onStop();
      return KeyEventResult.handled;
    }
    final desktop =
        kIsWeb ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux;
    if (!desktop || event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey != LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    // Never hijack Enter while Hindi/Hinglish/CJK IME composition is active.
    if (!widget.controller.value.composing.isCollapsed) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    _send();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.primary(context);
    final danger = AppTheme.danger(context);
    final reduce = reduceMotion(context);
    final narrow = MediaQuery.sizeOf(context).width < 360;

    final borderColor = widget.isCancellingHold
        ? danger
        : (widget.isListening || widget.isHoldRecording || _focused)
            ? accent
            : AppTheme.dividerC(context);

    final hint = widget.isListening
        ? 'Listening… speak now'
        : narrow
            ? 'Ask Nova…'
            : 'Ask or hold mic to talk…';

    return AnimatedContainer(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusXL),
        border: Border.all(
          color: borderColor,
          width: (widget.isListening || _focused) ? 1.8 : 1.0,
        ),
        boxShadow: (widget.isListening || widget.isHoldRecording)
            ? [
                BoxShadow(
                  color: (widget.isCancellingHold ? danger : accent)
                      .withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ]
            : AppTheme.shadowFor(context),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!widget.isHoldRecording && widget.onScanBill != null)
            IconButton(
              tooltip: 'Scan Supplier Bill',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: widget.isGenerating ? null : widget.onScanBill,
              icon: Icon(
                Icons.document_scanner_outlined,
                size: 21,
                color: AppTheme.textTer(context),
              ),
            ),
          if (widget.onMicPressed != null || widget.onMicHoldStart != null)
            _HoldMicButton(
              isListening: widget.isListening,
              isHoldRecording: widget.isHoldRecording,
              isCancelling: widget.isCancellingHold,
              disabled: widget.isGenerating,
              onTap: widget.onMicPressed,
              onHoldStart: widget.onMicHoldStart,
              onHoldCancelChanged: widget.onMicHoldCancelChanged,
              onHoldEnd: widget.onMicHoldEnd,
            ),
          Expanded(
            child: widget.isHoldRecording
                ? _HoldStatusStrip(
                    soundLevel: widget.soundLevel,
                    liveTranscript: widget.liveTranscript,
                    cancelling: widget.isCancellingHold,
                  )
                : Semantics(
                    label: 'Message to Nova',
                    child: Focus(
                      onKeyEvent: _onKey,
                      child: TextField(
                        controller: widget.controller,
                        focusNode: _focus,
                        minLines: 1,
                        maxLines: 6,
                        textInputAction: TextInputAction.newline,
                        keyboardType: TextInputType.multiline,
                        style: Theme.of(context).textTheme.bodyLarge,
                        decoration: InputDecoration(
                          hintText: hint,
                          hintStyle: Theme.of(context).textTheme.bodyLarge
                              ?.copyWith(color: AppTheme.textTer(context)),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: AppTheme.spacingSM,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
          const SizedBox(width: AppTheme.spacingXS),
          widget.isGenerating
              ? _RoundButton(
                  tooltip: 'Stop generating',
                  icon: Icons.stop_rounded,
                  background: AppTheme.inputFill(context),
                  foreground: AppTheme.textPri(context),
                  onPressed: widget.onStop,
                )
              : _RoundButton(
                  tooltip: 'Send',
                  icon: Icons.arrow_upward_rounded,
                  background: _canSend
                      ? accent
                      : AppTheme.dividerStrongC(context),
                  foreground: _canSend
                      ? Theme.of(context).colorScheme.onPrimary
                      : AppTheme.textTer(context),
                  onPressed: _canSend ? _send : null,
                ),
        ],
      ),
    );
  }
}

class _HoldMicButton extends StatefulWidget {
  const _HoldMicButton({
    required this.isListening,
    required this.isHoldRecording,
    required this.isCancelling,
    required this.disabled,
    this.onTap,
    this.onHoldStart,
    this.onHoldCancelChanged,
    this.onHoldEnd,
  });

  final bool isListening;
  final bool isHoldRecording;
  final bool isCancelling;
  final bool disabled;
  final VoidCallback? onTap;
  final VoidCallback? onHoldStart;
  final ValueChanged<bool>? onHoldCancelChanged;
  final ValueChanged<bool>? onHoldEnd;

  @override
  State<_HoldMicButton> createState() => _HoldMicButtonState();
}

class _HoldMicButtonState extends State<_HoldMicButton> {
  static const _cancelDistance = 56.0;
  bool _cancelling = false;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final dark = AppTheme.isDark(context);
    final danger = AppTheme.danger(context);
    final onDanger = dark ? const Color(0xFF0B0F14) : Colors.white;
    final active = widget.isListening || widget.isHoldRecording;
    final bg = widget.isCancelling
        ? danger
        : active
            ? AppTheme.tint(context, danger)
            : Colors.transparent;
    final fg = widget.isCancelling
        ? onDanger
        : active
            ? danger
            : AppTheme.textTer(context);
    final label = widget.disabled
        ? 'Microphone unavailable while generating'
        : widget.isListening
            ? 'Stop listening'
            : 'Tap or hold to speak';

    return Semantics(
      button: true,
      enabled: !widget.disabled,
      toggled: active,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPressStart: widget.disabled || widget.onHoldStart == null
                ? null
                : (_) {
                    _cancelling = false;
                    HapticFeedback.mediumImpact();
                    widget.onHoldStart!();
                  },
            onLongPressMoveUpdate: widget.onHoldStart == null
                ? null
                : (details) {
                    final cancelNow =
                        details.offsetFromOrigin.dx > _cancelDistance ||
                        details.offsetFromOrigin.dy < -_cancelDistance;
                    if (cancelNow != _cancelling) {
                      _cancelling = cancelNow;
                      widget.onHoldCancelChanged?.call(cancelNow);
                    }
                  },
            onLongPressEnd: widget.onHoldEnd == null
                ? null
                : (_) {
                    final cancel = _cancelling;
                    _cancelling = false;
                    widget.onHoldEnd!(cancel);
                  },
            onLongPressCancel: widget.onHoldEnd == null
                ? null
                : () {
                    _cancelling = false;
                    widget.onHoldEnd!(true);
                  },
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: widget.disabled ? null : widget.onTap,
              child: AnimatedContainer(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
                child: Icon(
                  widget.isCancelling
                      ? Icons.delete_outline_rounded
                      : active
                          ? Icons.mic_rounded
                          : Icons.mic_none_rounded,
                  size: active ? 22 : 21,
                  color: fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HoldStatusStrip extends StatelessWidget {
  const _HoldStatusStrip({
    required this.soundLevel,
    required this.liveTranscript,
    required this.cancelling,
  });

  final double soundLevel;
  final String liveTranscript;
  final bool cancelling;

  @override
  Widget build(BuildContext context) {
    final accent = cancelling
        ? AppTheme.danger(context)
        : AppTheme.primary(context);
    final label = cancelling
        ? 'Release to cancel'
        : liveTranscript.isNotEmpty
            ? liveTranscript
            : 'Release to send · slide right to cancel';

    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            NovaWaveform(
              active: !cancelling,
              soundLevel: soundLevel.clamp(0.28, 1.0),
              barCount: 7,
              height: 20,
              barWidth: 2.8,
              spacing: 2.8,
              color: accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: cancelling
                      ? AppTheme.danger(context)
                      : AppTheme.textPri(context),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.tooltip,
    required this.icon,
    required this.background,
    required this.foreground,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: background,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 20, color: foreground),
          ),
        ),
      ),
    );
  }
}
