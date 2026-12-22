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
    final style = Theme.of(context).textTheme.titleMedium?.copyWith(
      color: AppTheme.textPri(context),
      fontWeight: FontWeight.w600,
      height: 1.4,
    );
    final progress = spoken;
    final line = progress == null
        ? Text(text, textAlign: TextAlign.center, style: style)
        : ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (context, fraction, _) {
              // Not every engine reports where it is. Until this one does,
              // nothing is dimmed.
              final split = fraction == 0
                  ? text.length
                  : _wordEnd((text.length * fraction).round());
              return Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: text.substring(0, split)),
                    TextSpan(
                      text: text.substring(split),
                      style: TextStyle(color: AppTheme.textTer(context)),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
                style: style,
              );
            },
          );
    if (reduceMotion(context)) return line;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: kSlideTransitionDuration,
      curve: kEntranceCurve,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, kEntranceSlideOffset * (1 - t)),
          child: child,
        ),
      ),
      child: line,
    );
  }

  int _wordEnd(int at) {
    if (at >= text.length) return text.length;
    final space = text.indexOf(' ', at);
    return space == -1 ? text.length : space;
  }
}
