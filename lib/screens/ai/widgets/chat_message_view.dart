import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/chat_message.dart';
import '../../../utils/date_formats.dart';
import 'chat_markdown.dart';
import 'chat_status.dart';
import 'chat_visuals.dart';
import 'nova_orb.dart';

/// One turn in the transcript.
///
/// Assistant answers render as a full-width document with a compact Nova header
/// so wide inventory tables remain crisp and scannable while every reply still
/// feels unmistakably like a companion assistant.
class ChatMessageView extends StatelessWidget {
  const ChatMessageView({
    super.key,
    required this.message,
    this.onRetry,
    this.onToggleSpeak,
    this.isSpeaking = false,
    this.trailing,
    this.streamingText,
    this.thinking,
    this.hideTables = false,
    this.hideVisualStep = false,
    this.hideBody = false,
  });

  final ChatMessage message;
  final VoidCallback? onRetry;
  final VoidCallback? onToggleSpeak;
  final bool isSpeaking;
  final Widget? trailing;
  final ValueListenable<String>? streamingText;

  /// The live steps, shown above the answer they lead to.
  final Widget? thinking;

  /// Set when a card in [trailing] shows the same rows as the answer's table.
  /// Copying still copies the table.
  final bool hideTables;

  /// Set when the backend's visual is not shown, so the trace does not claim a
  /// chart nobody can see.
  final bool hideVisualStep;

  /// Set when a card in [trailing] says everything the text does. The text is
  /// still what is copied and read aloud.
  final bool hideBody;

  @override
  Widget build(BuildContext context) {
    return message.isUser ? _user(context) : _assistant(context);
  }

  Widget _user(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        top: AppTheme.spacingLG,
        bottom: AppTheme.spacingXS,
        left: MediaQuery.sizeOf(context).width < 400 ? 32 : 56,
      ),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            gradient: AppTheme.primaryGrad(context),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(AppTheme.radiusLG),
              topRight: Radius.circular(AppTheme.radiusLG),
              bottomLeft: Radius.circular(AppTheme.radiusLG),
              bottomRight: Radius.circular(AppTheme.radiusXS),
            ),
            boxShadow: AppTheme.shadowFor(context, level: 1),
          ),
          child: SelectionArea(
            child: Text(
              message.text,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: AppTheme.onGradient,
                height: 1.45,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _assistant(BuildContext context) {
    if (message.hasFailed) return _failed(context);

    final sections = message.sections;
    final body = streamingText == null
        ? (sections != null && sections.length > 1
              ? _Sections(sections: sections)
              : ChatMarkdown(
                  text: hideTables ? withoutTables(message.text) : message.text,
                ))
        : ValueListenableBuilder<String>(
            valueListenable: streamingText!,
            builder: (context, value, _) => value.isEmpty
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChatMarkdown(text: value),
                      const _StreamingCursor(),
                    ],
                  ),
          );

    return Padding(
      padding: const EdgeInsets.only(
        top: AppTheme.spacingMD,
        bottom: AppTheme.spacingSM,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!message.isStreaming)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NovaOrb(
                    size: 18,
                    mood: isSpeaking ? NovaMood.speaking : NovaMood.idle,
                    showAura: false,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Nova',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ],
              ),
            ),
          if (!message.isStreaming &&
              message.trace != null &&
              message.trace!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ChatThoughtTrace(
                trace: [
                  for (final step in message.trace!)
                    if (!hideVisualStep || step['kind'] != 'visual') step,
                ],
                answeredBy: message.answeredBy,
                latencyMs: message.latencyMs,
              ),
            ),
          ?thinking,
          if (!hideBody) SelectionArea(child: body),
          if (trailing != null) ...[
            const SizedBox(height: AppTheme.spacingMD),
            trailing!,
          ],
          if (!message.isStreaming && message.evidence != null)
            ChatEvidenceLine(evidence: message.evidence!),
          if (!message.isStreaming && message.text.trim().isNotEmpty)
            _actions(context),
        ],
      ),
    );
  }

  Widget _actions(BuildContext context) {
    final speakColor = isSpeaking
        ? AppTheme.primaryText(context)
        : AppTheme.textTer(context);

    // Wrap so narrow 320px phones at 1.4-2.0x text scale never overflow.
    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingXS),
      child: Wrap(
        spacing: 4,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ChatCopyButton(text: message.text, label: 'Copy', dense: true),
          if (onToggleSpeak != null)
            Semantics(
              toggled: isSpeaking,
              child: TextButton.icon(
                onPressed: onToggleSpeak,
                icon: Icon(
                  isSpeaking
                      ? Icons.stop_circle_outlined
                      : Icons.volume_up_outlined,
                  size: 16,
                  color: speakColor,
                ),
                label: Text(
                  isSpeaking ? 'Stop' : 'Listen',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: speakColor,
                    fontWeight: isSpeaking ? FontWeight.w700 : null,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 44),
                ),
              ),
            ),
          if (onRetry != null)
            TextButton.icon(
              onPressed: onRetry,
              icon: Icon(
                Icons.refresh_rounded,
                size: 16,
                color: AppTheme.textTer(context),
              ),
              label: Text(
                'Try again',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: AppTheme.textTer(context),
                ),
              ),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                minimumSize: const Size(0, 44),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              AppDates.shortDay.format(message.createdAt),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppTheme.textTer(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _failed(BuildContext context) {
    final danger = AppTheme.danger(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingSM),
        child: Container(
          padding: const EdgeInsets.all(AppTheme.spacingLG),
          decoration: BoxDecoration(
            color: AppTheme.tint(context, danger),
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
            border: Border.all(color: danger.withValues(alpha: 0.32)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NovaOrb(size: 30, mood: NovaMood.oops, showAura: false),
              const SizedBox(width: AppTheme.spacingMD),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      message.text.isEmpty
                          ? "Couldn't reach the assistant."
                          : message.text,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    if (onRetry != null)
                      Padding(
                        padding: const EdgeInsets.only(top: AppTheme.spacingSM),
                        child: TextButton.icon(
                          onPressed: onRetry,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text('Try again'),
                          style: TextButton.styleFrom(
                            foregroundColor: AppTheme.isDark(context)
                                ? danger
                                : const Color(0xFF991B1B),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 44),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Several questions answered in one message, each with its own visual beside it.
class _Sections extends StatelessWidget {
  const _Sections({required this.sections});

  final List<Map<String, dynamic>> sections;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: AppTheme.spacingXL),
          Semantics(
            container: true,
            header: true,
            child: Text(
              sections[i]['title']?.toString() ?? '',
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: AppTheme.spacingSM),
          ..._section(sections[i]),
        ],
      ],
    );
  }

  List<Widget> _section(Map<String, dynamic> section) {
    final text = section['text']?.toString() ?? '';
    final visual = section['visual'];
    final replaced = visual is Map && visual['replaces_table'] == true;
    return [
      ChatMarkdown(text: replaced ? withoutTables(text) : text),
      if (visual is Map) ...[
        const SizedBox(height: AppTheme.spacingMD),
        ChatVisualCard(visual: Map<String, dynamic>.from(visual)),
      ],
    ];
  }
}

/// A blinking pill cursor marking where streaming text is arriving.
class _StreamingCursor extends StatefulWidget {
  const _StreamingCursor();

  @override
  State<_StreamingCursor> createState() => _StreamingCursorState();
}

class _StreamingCursorState extends State<_StreamingCursor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      if (_running) {
        _c.stop();
        _running = false;
      }
      _c.value = 1.0;
    } else if (!_running) {
      _c.repeat(reverse: true);
      _running = true;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: FadeTransition(
        opacity: _c.drive(Tween(begin: 0.25, end: 1.0)),
        child: Container(
          width: 7,
          height: 16,
          decoration: BoxDecoration(
            color: AppTheme.primary(context),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }
}
