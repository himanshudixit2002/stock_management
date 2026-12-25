import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/shop_scan_words.dart';
import '../../../config/theme.dart';
import '../../../services/nova_voice_service.dart';

/// The conversation, written down as it happens: what was asked, and the words
/// as they are heard. In a noisy shop the eyes catch what the ears miss.
class ScanTalkPanel extends StatelessWidget {
  const ScanTalkPanel({
    super.key,
    required this.voice,
    required this.words,
    required this.asked,
    required this.heard,
    required this.isHearing,
  });

  final NovaVoiceService voice;
  final ShopScanWords words;
  final String asked;

  /// The last thing understood, until something new is being said.
  final String heard;
  final bool isHearing;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: voice,
    builder: (context, _) {
      final live = isHearing ? voice.liveTranscript.trim() : '';
      final said = live.isNotEmpty ? live : heard;
      final still = reduceMotion(context);
      return Container(
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: AppTheme.primaryTint(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              // She says it. A screen reader does so only where she cannot:
              // that would be two voices, and the mic would hear the second.
              liveRegion: voice.quiet != null,
              child: Text(
                asked,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.35,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                AnimatedScale(
                  scale: isHearing && !still ? 1 + voice.soundLevel * 0.35 : 1,
                  duration: const Duration(milliseconds: 90),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isHearing
                          ? AppTheme.primary(context)
                          : AppTheme.surface(context),
                    ),
                    child: Icon(
                      isHearing ? Icons.mic_rounded : Icons.volume_up_rounded,
                      size: 20,
                      color: isHearing
                          ? AppTheme.onPrimary(context)
                          : AppTheme.primaryText(context),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    said.isNotEmpty
                        ? '“$said”'
                        : isHearing
                        ? words.listening
                        : '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: live.isNotEmpty
                          ? AppTheme.textPri(context)
                          : AppTheme.textSec(context),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              words.canSay,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ],
        ),
      );
    },
  );
}
