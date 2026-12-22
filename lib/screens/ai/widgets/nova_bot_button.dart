import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../ask_ai_launcher.dart';
import 'nova_orb.dart';

/// Callback invoked when the user presses and holds [NovaBotButton].
///
/// Ownership of [session] transfers to the voice modal route, which disposes it
/// when closed — so unmounting this button while the sheet is open never causes
/// a use-after-dispose error.
typedef NovaHoldLauncher = void Function(NovaHoldSession session);

/// Floating living Nova bot button.
///
/// **Tap** (or Enter/Space on keyboard) opens Ask AI chat.
/// **Press and hold** launches Nova Voice Mode right away and keeps listening
/// until released (slide left/up to cancel).
class NovaBotButton extends StatefulWidget {
  const NovaBotButton({
    super.key,
    required this.isWide,
    required this.onTapChat,
    required this.onHoldVoice,
  });

  final bool isWide;
  final VoidCallback onTapChat;
  final NovaHoldLauncher onHoldVoice;

  @override
  State<NovaBotButton> createState() => _NovaBotButtonState();
}

class _NovaBotButtonState extends State<NovaBotButton> {
  static const _cancelDistance = 64.0;

  NovaHoldSession? _activeSession;
  bool _holding = false;
  bool _focused = false;

  @override
  void dispose() {
    // Detach without disposing: the open modal route owns disposal.
    _activeSession = null;
    super.dispose();
  }

  void _handleHoldStart(LongPressStartDetails _) {
    HapticFeedback.mediumImpact();
    final session = NovaHoldSession();
    _activeSession = session;
    setState(() => _holding = true);
    widget.onHoldVoice(session);
  }

  void _handleHoldMove(LongPressMoveUpdateDetails details) {
    final session = _activeSession;
    if (session == null) return;
    final cancelNow =
        details.offsetFromOrigin.dx < -_cancelDistance ||
        details.offsetFromOrigin.dy < -_cancelDistance;
    if (cancelNow != session.cancelOnRelease.value) {
      HapticFeedback.selectionClick();
      session.setCancel(cancelNow);
    }
  }

  void _handleHoldEnd(LongPressEndDetails _) {
    final session = _activeSession;
    _activeSession = null;
    if (_holding) setState(() => _holding = false);
    session?.release();
  }

  void _handleHoldCancel() {
    final session = _activeSession;
    _activeSession = null;
    if (_holding) setState(() => _holding = false);
    session?.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final dark = AppTheme.isDark(context);
    final isWide = widget.isWide;
    final primary = AppTheme.primary(context);
    final radius = BorderRadius.circular(isWide ? 24 : 28);
    final onDanger = dark ? const Color(0xFF0B0F14) : Colors.white;

    final button = Semantics(
      button: true,
      label: 'Ask Nova AI. Tap for chat, hold to speak.',
      child: Tooltip(
        message: 'Tap to chat · Hold to speak',
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                HapticFeedback.lightImpact();
                widget.onTapChat();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.lightImpact();
              widget.onTapChat();
            },
            onLongPressStart: _handleHoldStart,
            onLongPressMoveUpdate: _handleHoldMove,
            onLongPressEnd: _handleHoldEnd,
            onLongPressCancel: _handleHoldCancel,
            child: AnimatedScale(
              scale: _holding ? 1.1 : 1.0,
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    constraints: const BoxConstraints(
                      minWidth: 46,
                      minHeight: 46,
                    ),
                    padding: isWide
                        ? const EdgeInsets.fromLTRB(8, 6, 14, 6)
                        : const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      gradient: AppTheme.heroGrad(context),
                      shape: isWide ? BoxShape.rectangle : BoxShape.circle,
                      borderRadius: isWide ? radius : null,
                      border: Border.all(
                        color: _focused
                            ? primary
                            : Colors.white.withValues(alpha: 0.22),
                        width: _focused ? 2.5 : 1.0,
                      ),
                      boxShadow: [
                        ...AppTheme.coloredShadow(primary),
                        if (_holding)
                          BoxShadow(
                            color: AppTheme.violet(
                              context,
                            ).withValues(alpha: 0.45),
                            blurRadius: 20,
                            spreadRadius: 2,
                          ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        NovaOrb(
                          size: isWide ? 30 : 32,
                          mood: _holding ? NovaMood.listening : NovaMood.idle,
                          showAura: false,
                        ),
                        if (isWide) ...[
                          const SizedBox(width: 9),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Ask Nova',
                                style: TextStyle(
                                  color: AppTheme.onPrimary(context),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                'Hold to talk',
                                style: TextStyle(
                                  color: AppTheme.onGradientMuted,
                                  fontWeight: FontWeight.w500,
                                  fontSize: 10.5,
                                  height: 1.15,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.mic_rounded,
                            size: 16,
                            color: AppTheme.onGradientMuted,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (!isWide)
                    Positioned(
                      right: -1,
                      bottom: -1,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: _holding
                              ? AppTheme.danger(context)
                              : AppTheme.card(context),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: primary.withValues(alpha: 0.55),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          Icons.mic_rounded,
                          size: 10,
                          color: _holding ? onDanger : primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (reduce) return button;
    return button.animate().scale(
      begin: const Offset(0.92, 0.92),
      end: const Offset(1, 1),
      delay: 80.ms,
      duration: 220.ms,
      curve: Curves.easeOutQuart,
    );
  }
}
