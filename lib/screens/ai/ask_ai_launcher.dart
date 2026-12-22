import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../models/chat_message.dart';
import '../../services/nova_voice_service.dart';
import '../../services/rag_api_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/deferred_screen_loader.dart';
import 'ai_chat_screen.dart' deferred as ai_chat;
import 'nova_voice_sheet.dart' deferred as nova_voice;
import 'widgets/hold_to_talk.dart';
import 'widgets/nova_hold_overlay.dart';

export 'widgets/hold_to_talk.dart' show NovaHoldSession;

/// Opens the AI assistant in chat mode.
///
/// Uses [DeferredLibraryLoader] so the deferred `loadLibrary()` future is
/// cached once and route rebuilds (keyboard, orientation, theme) never unmount
/// or reset the active conversation.
Future<void> openAskAi(
  BuildContext context, {
  List<ChatMessage> initialMessages = const [],
  String? initialPrompt,
}) {
  HapticFeedback.lightImpact();
  return Navigator.push(
    context,
    PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) =>
          DeferredLibraryLoader(
            loadLibrary: ai_chat.loadLibrary,
            builder: (_) => ai_chat.AiChatScreen(
              initialMessages: initialMessages,
              initialPrompt: initialPrompt,
            ),
          ),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        if (reduceMotion(context)) return child;
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position:
                Tween<Offset>(
                  begin: const Offset(0, 0.05),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
            child: child,
          ),
        );
      },
    ),
  );
}

/// Opens Nova's voice assistant.
///
/// With [holdSession] it listens while the button is held and opens the sheet
/// with the question once it is let go. Without, the sheet opens listening.
Future<void> openNovaVoice(
  BuildContext context, {
  bool startListening = true,
  NovaHoldSession? holdSession,
  List<ChatMessage> seedMessages = const [],
  ValueChanged<List<ChatMessage>>? onOpenChat,
  NovaVoiceService? voiceService,
}) {
  // Both take a moment, and the user is about to spend one speaking.
  unawaited(RagApiService.warmUp());
  unawaited(nova_voice.loadLibrary());

  final navigator = Navigator.of(context);
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  Future<void> openSheet({
    String? question,
    NovaVoiceService? voice,
    List<String> alternatives = const [],
  }) => showModalBottomSheet<void>(
    context: navigator.context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(navigator.context),
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: const AnimationStyle(
      duration: kSlideTransitionDuration,
      curve: kSpringCurve,
    ),
    builder: (_) => DeferredLibraryLoader(
      loadLibrary: nova_voice.loadLibrary,
      builder: (_) => nova_voice.NovaVoiceSheet(
        startListening: startListening && question == null,
        question: question,
        alternatives: alternatives,
        voiceService: voice,
        disposeVoice: voice != null,
        seedMessages: seedMessages,
        onOpenChat:
            onOpenChat ??
            (turns) {
              if (!rootNavigator.mounted) return;
              openAskAi(rootNavigator.context, initialMessages: turns);
            },
      ),
    ),
  );

  if (holdSession == null) return openSheet(voice: voiceService);
  return showNovaHold(
    context,
    session: holdSession,
    voiceService: voiceService,
    onWords: (words, voice) {
      if (!navigator.mounted) return voice.dispose();
      unawaited(
        openSheet(
          question: words,
          voice: voice,
          alternatives: voice.alternatives,
        ),
      );
    },
  );
}
