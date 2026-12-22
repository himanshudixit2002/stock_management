import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/chat_message.dart';
import '../../../services/nova_voice_service.dart';

/// What Nova says for [message]: the answer itself, without its evidence.
///
/// Several questions in one message get the opening sentence of each answer.
String spokenAnswer(ChatMessage message) {
  final sections = message.sections;
  if (sections == null || sections.length < 2) {
    return NovaVoiceService.spokenSummary(message.text);
  }
  return [
    for (final section in sections.take(3))
      NovaVoiceService.spokenSummary(
        section['text']?.toString() ?? '',
        maxSentences: 1,
      ),
  ].where((said) => said.isNotEmpty).join(' ');
}

/// The sentence being spoken, brightening as the voice moves through it.
class SpokenAnswer extends StatelessWidget {
  const SpokenAnswer({super.key, required this.text, this.spoken});

  final String text;

  /// How far the voice has got, 0 to 1. Null when it is not being read out.
  final ValueListenable<double>? spoken;

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final bright = AppTheme.textPri(context);
    final waiting = AppTheme.textTer(context);
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(
      color: bright,
      fontWeight: FontWeight.w600,
      height: 1.4,
    );
    return ValueListenableBuilder<double>(
      valueListenable: spoken ?? const AlwaysStoppedAnimation(0),
      // Engines report where they are a few times a second, and some not at
      // all. The light glides between reports, and nothing is dimmed until
      // there is one.
      builder: (context, fraction, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: fraction),
        duration: still ? Duration.zero : const Duration(milliseconds: 260),
        builder: (context, at, _) => TweenAnimationBuilder<double>(
          tween: Tween(end: fraction > 0 && fraction < 1 ? 1 : 0),
          duration: still ? Duration.zero : const Duration(milliseconds: 320),
          builder: (context, dim, _) {
            final split = dim == 0
                ? text.length
                : _wordEnd((text.length * at).round());
            return Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: text.substring(0, split)),
                  TextSpan(
                    text: text.substring(split),
                    style: TextStyle(color: Color.lerp(bright, waiting, dim)),
                  ),
                ],
              ),
              textAlign: TextAlign.center,
              style: style,
            );
          },
        ),
      ),
    );
  }

  int _wordEnd(int at) {
    if (at >= text.length) return text.length;
    final space = text.indexOf(' ', at);
    return space == -1 ? text.length : space;
  }
}
