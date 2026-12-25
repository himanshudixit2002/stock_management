import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../models/chat_message.dart';
import '../../services/nova_voice_service.dart';
import '../../services/rag_api_service.dart';
import '../../utils/responsive.dart';
import '../../widgets/deferred_screen_loader.dart';
import '../../widgets/desk/desk_nav.dart';
import 'ai_chat_screen.dart' deferred as ai_chat;
import 'nova_voice_sheet.dart' deferred as nova_voice;
import 'widgets/hold_to_talk.dart';
import 'widgets/nova_hold_overlay.dart';
import 'widgets/nova_stage.dart';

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
  Widget chat(BuildContext _) => DeferredLibraryLoader(
    loadLibrary: ai_chat.loadLibrary,
    builder: (_) => ai_chat.AiChatScreen(
      initialMessages: initialMessages,
      initialPrompt: initialPrompt,
    ),
  );
  // On a computer she sits beside the page, and one can work on and ask.
  final desk = DeskNav.instance;
  if (desk.hasRoomForNova) {
    desk.showNova(
      chat,
      fresh: initialMessages.isNotEmpty || initialPrompt != null,
    );
    return Future.value();
  }
  return Navigator.push(
    context,
    PageRouteBuilder(
      pageBuilder: (context, animation, secondaryAnimation) => chat(context),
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

bool _sheetLoaded = false;

Future<void> _loadSheet() async {
  if (_sheetLoaded) return;
  await nova_voice.loadLibrary();
  _sheetLoaded = true;
}

/// Gets everything a question will need on its way: the shop's data, the voice
/// sheet's code, and Hindi letters. Free to call again.
void warmNova() {
  unawaited(RagApiService.warmUp());
  unawaited(_loadSheet().catchError((_) {}));
  warmHindiLetters();
}

/// Opens Nova's voice assistant.
///
/// With [holdSession] it listens while the button is held, and the sheet takes
/// over the moment it is let go. Without, the sheet opens listening.
Future<void> openNovaVoice(
  BuildContext context, {
  bool startListening = true,
  NovaHoldSession? holdSession,
  List<ChatMessage> seedMessages = const [],
  ValueChanged<List<ChatMessage>>? onOpenChat,
  NovaVoiceService? voiceService,
}) {
  warmNova();

  final navigator = Navigator.of(context);
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  Future<void> openSheet({
    NovaHeld? held,
    VoidCallback? onDrawn,
  }) => showModalBottomSheet<void>(
    context: navigator.context,
    barrierColor: NovaStage.scrim,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(navigator.context),
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: AnimationStyle(
      // After a hold it is already on screen, as far as anyone can tell.
      duration: held == null ? kSheetDuration : Duration.zero,
      curve: kSpringCurve,
      reverseDuration: kSlideTransitionDuration,
    ),
    builder: (_) {
      Widget sheet(BuildContext _) => nova_voice.NovaVoiceSheet(
        startListening: held == null ? startListening : held.words == null,
        hearing: held?.words,
        voiceService: held?.voice ?? voiceService,
        disposeVoice: held != null,
        onDrawn: onDrawn,
        seedMessages: seedMessages,
        onOpenChat:
            onOpenChat ??
            (turns) {
              if (!rootNavigator.mounted) return;
              openAskAi(rootNavigator.context, initialMessages: turns);
            },
      );
      // The loader shows a placeholder for a frame even with nothing to load.
      return _sheetLoaded
          ? Builder(builder: sheet)
          : DeferredLibraryLoader(loadLibrary: _loadSheet, builder: sheet);
    },
  );

  if (holdSession == null) return openSheet();
  return showNovaHold(
    context,
    session: holdSession,
    voiceService: voiceService,
    onHeld: (held) async {
      try {
        // Loaded while they were speaking, nearly always. Waiting here keeps
        // the stage up instead of flashing a placeholder.
        await _loadSheet().timeout(const Duration(seconds: 6));
      } catch (_) {
        // The sheet's own loader explains, and offers another try.
      }
      if (!navigator.mounted) return held.voice.dispose();
      final drawn = Completer<void>();
      void done() {
        if (!drawn.isCompleted) drawn.complete();
      }

      unawaited(openSheet(held: held, onDrawn: done).whenComplete(done));
      await drawn.future.timeout(
        const Duration(milliseconds: 900),
        onTimeout: () {},
      );
    },
  );
}
