import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../services/rag_api_service.dart';
import '../ask_ai_launcher.dart' show warmNova;
import 'hold_to_talk.dart';
import 'nova_orb.dart';

/// Callback invoked when the user presses and holds [NovaBotButton].
///
/// Ownership of [session] transfers to whoever listens to the hold, which
/// disposes it when done — so unmounting this button in the meantime never
/// causes a use-after-dispose error.
typedef NovaHoldLauncher = void Function(NovaHoldSession session);

/// Floating living Nova bot button.
///
/// **Tap** (or Enter/Space on keyboard) opens Ask AI chat.
/// **Press and hold** listens right away, until released (slide away to cancel).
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
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    // Whoever sees her may talk to her in a moment.
    unawaited(RagApiService.wake());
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
          child: HoldToOpenNova(
            onHold: widget.onHoldVoice,
            onTouch: warmNova,
            builder: (context, pressed, holding) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.lightImpact();
                widget.onTapChat();
              },
              child: AnimatedScale(
                // Gives under the finger at once, then springs up on the hold.
                scale: holding
                    ? 1.12
                    : pressed
                    ? 0.88
                    : 1.0,
                duration: reduce
                    ? Duration.zero
                    : Duration(milliseconds: holding ? 200 : 90),
                curve: holding ? Curves.easeOutBack : Curves.easeOut,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      constraints: BoxConstraints(
                        minWidth: isWide ? 46 : 62,
                        minHeight: isWide ? 46 : 62,
                      ),
                      padding: isWide
                          ? const EdgeInsets.fromLTRB(8, 6, 14, 6)
                          : const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        gradient: AppTheme.heroGrad(context),
                        shape: isWide ? BoxShape.rectangle : BoxShape.circle,
                        borderRadius: isWide ? radius : null,
                        border: Border.all(
                          // In the bar it has a rim of the bar's own colour,
                          // which lifts it off.
                          color: _focused
                              ? primary
                              : isWide
                              ? Colors.white.withValues(alpha: 0.22)
                              : AppTheme.card(context),
                          width: !isWide
                              ? 4
                              : _focused
                              ? 2.5
                              : 1,
                        ),
                        boxShadow: [
                          if (isWide) ...AppTheme.coloredShadow(primary),
                          if (holding)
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
                            size: isWide ? 30 : 46,
                            mood: holding ? NovaMood.listening : NovaMood.idle,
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
                        right: 0,
                        bottom: 0,
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            color: holding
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
                            size: 12,
                            color: holding ? onDanger : primary,
                          ),
                        ),
                      ),
                  ],
                ),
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
