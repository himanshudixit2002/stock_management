import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/desk.dart';
import '../../utils/dialogs.dart';

/// Asks before a form that somebody has typed in is left without saving.
///
/// Beside the menu every other page is one click away, and so is losing an order
/// of twenty lines. It is for the forms that do not ask by themselves, and only on
/// a computer. It goes by the keys: a form that was only looked at closes at once.
class TypedGuard extends StatefulWidget {
  const TypedGuard({super.key, required this.child});

  final Widget child;

  @override
  State<TypedGuard> createState() => _TypedGuardState();
}

class _TypedGuardState extends State<TypedGuard> {
  bool _typed = false;

  static final _notWriting = {
    LogicalKeyboardKey.tab,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.home,
    LogicalKeyboardKey.end,
    LogicalKeyboardKey.capsLock,
  };

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (!_typed &&
        event is KeyDownEvent &&
        !_notWriting.contains(event.logicalKey) &&
        !HardwareKeyboard.instance.isControlPressed &&
        !HardwareKeyboard.instance.isMetaPressed &&
        !HardwareKeyboard.instance.isAltPressed &&
        // Shift alone writes nothing.
        event.logicalKey.synonyms.isEmpty &&
        Desk.writingIn != null) {
      setState(() => _typed = true);
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final asks = _typed && Desk.hasMenu(context);
    return PopScope(
      canPop: !asks,
      onPopInvokedWithResult: (popped, _) async {
        if (popped || !asks) return;
        final leave = await confirmDiscardChanges(context, hasChanges: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: widget.child,
      ),
    );
  }
}
