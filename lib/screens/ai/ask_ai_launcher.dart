import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/motion.dart';
import '../../models/chat_message.dart';
import '../../utils/responsive.dart';
import '../../widgets/deferred_screen_loader.dart';
import 'ai_chat_screen.dart' deferred as ai_chat;
import 'nova_voice_sheet.dart' deferred as nova_voice;

/// Route-owned hold-to-talk signal shared between a press-and-hold launcher
/// button and the modal [NovaVoiceSheet].
///
/// Owned by the modal route (disposed inside `openNovaVoice().whenComplete(...)`)
/// rather than the launcher button, so hiding or unmounting the FAB while the
/// voice sheet is open can never trigger a `ValueNotifier used after dispose`
/// error.
class NovaHoldSession {
  NovaHoldSession()
    : _holdActive = ValueNotifier(true),
      _cancelOnRelease = ValueNotifier(false);

  final ValueNotifier<bool> _holdActive;
  final ValueNotifier<bool> _cancelOnRelease;
  bool _disposed = false;

  ValueListenable<bool> get holdActive => _holdActive;
  ValueListenable<bool> get cancelOnRelease => _cancelOnRelease;

  void setCancel(bool value) {
    if (_disposed || _cancelOnRelease.value == value) return;
    _cancelOnRelease.value = value;
  }

  void release() {
    if (_disposed || !_holdActive.value) return;
    _holdActive.value = false;
  }

  void cancel() {
    if (_disposed) return;
    _cancelOnRelease.value = true;
    _holdActive.value = false;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _holdActive.dispose();
    _cancelOnRelease.dispose();
  }
}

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
                  CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
                ),
            child: child,
          ),
        );
      },
    ),
  );
}

/// Opens Nova's full-focus voice assistant overlay.
///
/// When triggered by holding a launcher button, pass [holdSession]; this helper
/// owns disposal when the modal route finishes so the sheet outlives the button
/// safely.
Future<void> openNovaVoice(
  BuildContext context, {
  bool startListening = true,
  NovaHoldSession? holdSession,
  List<ChatMessage> seedMessages = const [],
  ValueChanged<List<ChatMessage>>? onOpenChat,
}) {
  final rootNavigator = Navigator.of(context, rootNavigator: true);
  final future = showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (_) => DeferredLibraryLoader(
      loadLibrary: nova_voice.loadLibrary,
      builder: (_) => nova_voice.NovaVoiceSheet(
        startListening: startListening,
        holdActive: holdSession?.holdActive,
        cancelOnRelease: holdSession?.cancelOnRelease,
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
  if (holdSession != null) {
    future.whenComplete(holdSession.dispose);
  }
  return future;
}
