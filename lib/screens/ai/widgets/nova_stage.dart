import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import 'nova_orb.dart';
import 'nova_waveform.dart';

/// The panel Nova listens and answers on.
///
/// Holding a button and the voice sheet it leads to draw the same one, at the
/// same height, with her face in the same place. Letting go then only changes
/// what it says. It used to be a small panel that vanished, a larger one that
/// appeared somewhere else, and a face that climbed as the answer came in.
class NovaStage extends StatelessWidget {
  const NovaStage({
    super.key,
    this.header,
    required this.orb,
    required this.body,
    this.dock,
    this.alert = false,
  });

  /// One row, [headerHeight] tall.
  final Widget? header;
  final Widget orb;

  /// Scrolls when there is more than fits.
  final Widget body;
  final Widget? dock;

  /// Tints the edge, for "let go to cancel".
  final bool alert;

  static const headerHeight = 48.0;

  /// The dimming behind the panel. Both use it, so it does not flicker between.
  static const Color scrim = Colors.black54;

  static Size _screen(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    return media;
  }

  static double heightFor(BuildContext context) {
    // From the view, not the MediaQuery: a sheet has the status bar taken off
    // its one already, and the two would disagree by that much.
    final view = View.maybeOf(context);
    final bar = view == null
        ? 0.0
        : view.viewPadding.top / view.devicePixelRatio;
    final room = _screen(context).height - bar;
    return room < 620 ? room * 0.97 : math.min(room * 0.88, 780);
  }

  static double orbSize(BuildContext context) =>
      switch (_screen(context).height) {
        < 460 => 60,
        < 700 => 92,
        _ => 116,
      };

  @override
  Widget build(BuildContext context) {
    final dark = AppTheme.isDark(context);
    final edge = alert ? AppTheme.danger(context) : AppTheme.primary(context);
    return AnimatedContainer(
      duration: reduceMotion(context) ? Duration.zero : kPressDuration,
      height: heightFor(context),
      width: double.infinity,
      // The edge is what shows round the panel laid over it. A border on one
      // side of rounded corners leaves specks where it stops.
      padding: const EdgeInsets.only(top: 1.2),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          edge.withValues(alpha: alert ? 0.55 : (dark ? 0.30 : 0.22)),
          dark ? const Color(0xFF070C13) : const Color(0xFFF3F8FC),
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: dark
                ? const [
                    Color(0xFF070C13),
                    Color(0xFF0C1826),
                    Color(0xFF111827),
                  ]
                : const [
                    Color(0xFFF3F8FC),
                    Color(0xFFE7F3F9),
                    Color(0xFFECEBFA),
                  ],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(27)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.dividerStrongC(context),
                    borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(height: headerHeight, child: header),
                const SizedBox(height: 4),
                SizedBox(
                  height: orbSize(context) + 8,
                  child: Center(child: orb),
                ),
                const SizedBox(height: 6),
                Expanded(child: body),
                const SizedBox(height: 8),
                ?dock,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What Nova is doing, the sound of it, and the words so far.
class NovaStageStatus extends StatelessWidget {
  const NovaStageStatus({
    super.key,
    required this.label,
    this.caption = '',
    this.hint = '',
    this.live = false,
    this.alert = false,
    this.listening = false,
    this.speaking = false,
    this.soundLevel = 0,
  });

  /// Empty while there is nothing worth saying. Its place is kept.
  final String label;

  /// What was, or is being, said.
  final String caption;

  /// Shown until there is a caption.
  final String hint;

  /// The caption is still being spoken.
  final bool live;
  final bool alert;
  final bool listening;
  final bool speaking;
  final double soundLevel;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final fade = still ? Duration.zero : const Duration(milliseconds: 180);
    final danger = AppTheme.danger(context);
    final accent = AppTheme.primary(context);
    final text = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 32),
            child: AnimatedSwitcher(
              duration: fade,
              child: label.isEmpty
                  ? const SizedBox(key: ValueKey(''), height: 32)
                  : Container(
                      key: ValueKey(label),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppTheme.tint(
                          context,
                          alert
                              ? danger
                              : listening
                              ? accent
                              : AppTheme.violet(context),
                        ),
                        borderRadius: BorderRadius.circular(
                          AppTheme.radiusPill,
                        ),
                      ),
                      child: Text(
                        label,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: text.labelMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: alert && !AppTheme.isDark(context)
                              ? const Color(0xFF991B1B)
                              : alert
                              ? danger
                              : AppTheme.textPri(context),
                        ),
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 24,
          child: AnimatedOpacity(
            opacity: listening || speaking ? 1 : 0,
            duration: fade,
            child: listening || speaking
                ? NovaWaveform(
                    soundLevel: listening ? soundLevel.clamp(0.28, 1.0) : 0.65,
                    barCount: 15,
                    height: 22,
                    color: alert
                        ? danger
                        : speaking
                        ? AppTheme.success(context)
                        : accent,
                  )
                : null,
          ),
        ),
        const SizedBox(height: 8),
        AnimatedDefaultTextStyle(
          duration: fade,
          textAlign: TextAlign.center,
          style: caption.isEmpty
              ? text.bodyMedium!.copyWith(color: AppTheme.textSec(context))
              : live
              ? text.titleLarge!.copyWith(
                  color: AppTheme.textPri(context),
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                )
              : text.bodySmall!.copyWith(color: AppTheme.textSec(context)),
          child: Text(
            caption.isEmpty ? hint : caption,
            maxLines: live ? 6 : 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// [NovaOrb] sized for the stage.
class NovaStageOrb extends StatelessWidget {
  const NovaStageOrb({super.key, required this.mood, this.soundLevel = 0});

  final NovaMood mood;
  final double soundLevel;

  @override
  Widget build(BuildContext context) => NovaOrb(
    size: NovaStage.orbSize(context),
    mood: mood,
    soundLevel: soundLevel,
  );
}

bool _hindiWarmed = false;

/// Has the browser fetch its Hindi letters before they are needed. It does so on
/// first sight of one, and shows empty boxes until they arrive.
void warmHindiLetters() {
  if (!kIsWeb || _hindiWarmed) return;
  _hindiWarmed = true;
  TextPainter(
      text: const TextSpan(text: 'हिंदी में बोलिए, ज़्यादा क्या है? दूध ₹'),
      textDirection: TextDirection.ltr,
    )
    ..layout()
    ..dispose();
}
