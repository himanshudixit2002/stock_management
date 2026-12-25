import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/motion.dart';
import '../config/theme.dart';
import '../widgets/animations.dart';
import 'desk.dart';

/// Rounded corner radius shared by all app dialogs (Playful Professional spec).
const double _kDialogRadius = 20;

/// Presents [builder] as a modal dialog with the app's playful entrance:
/// a spring scale + fade ([kSpringCurve]) and, on web, a backdrop blur that
/// fades in with the dialog. Honors reduce-motion (instant, no blur churn).
///
/// This is an internal presentation helper only — callers keep using the
/// public [showConfirmDialog] / [showAddNameDialog] APIs, whose return types
/// and awaited results are unchanged.
Future<T?> _showAppDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final reduce = reduceMotion(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: reduce
        ? Duration.zero
        : const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, _) => builder(ctx),
    transitionBuilder: (ctx, animation, _, child) {
      if (reduce) return child;
      final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      final scale = CurvedAnimation(
        parent: animation,
        curve: kSpringCurve,
        reverseCurve: Curves.easeIn,
      );
      Widget result = FadeTransition(
        opacity: fade,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(scale),
          child: child,
        ),
      );
      // No animated BackdropFilter on web. Ramping the blur sigma with the
      // transition meant re-blurring the entire page behind the dialog on
      // every frame of the open/close animation — the worst case for
      // CanvasKit, and the thing that made dialogs feel like they stuttered
      // open. The fade + scale carries the transition on its own.
      return result;
    },
  );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  IconData icon = Icons.warning_amber_rounded,
  Color iconColor = AppTheme.dangerColor,
  Color? confirmColor,
}) async {
  final result = await _showAppDialog<bool>(
    context,
    builder: (ctx) {
      // Red only for what cannot be undone. A yes used to be painted in the
      // colour of the icon, so there were orange, blue and purple ones.
      final destroys = (confirmColor ?? iconColor) == AppTheme.dangerColor;
      final scheme = Theme.of(ctx).colorScheme;
      return AlertDialog(
        scrollable: true,
        constraints: const BoxConstraints(maxWidth: 440),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_kDialogRadius),
          side: BorderSide(color: AppTheme.dividerC(ctx)),
        ),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedIconBadge(icon: icon, color: iconColor, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  title,
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
        content: Text(
          message,
          style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(
            color: AppTheme.textSec(ctx),
            height: 1.45,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(cancelLabel),
          ),
          ElevatedButton(
            onPressed: () {
              HapticFeedback.heavyImpact();
              Navigator.pop(ctx, true);
            },
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(88, 44),
              backgroundColor: destroys ? AppTheme.dangerColor : scheme.primary,
              foregroundColor: destroys ? Colors.white : scheme.onPrimary,
            ),
            child: Text(confirmLabel),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Guards a back/pop gesture on a form with unsaved edits.
///
/// Returns true when it is safe to leave — either nothing changed, or the user
/// confirmed discarding. Every add/edit screen asked this the same way, so the
/// wording stays consistent by living here.
Future<bool> confirmDiscardChanges(
  BuildContext context, {
  required bool hasChanges,
}) async {
  if (!hasChanges) return true;
  return showConfirmDialog(
    context,
    title: 'Leave without saving?',
    message: 'Your changes are not saved. Go back?',
    confirmLabel: 'Leave',
  );
}

/// Themed, floating snackbar content with a leading status [icon].
Widget _snackContent(IconData icon, String message, Color fg) {
  return Row(
    children: [
      Icon(icon, color: fg, size: 20),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          message,
          style: TextStyle(color: fg, fontWeight: FontWeight.w500),
        ),
      ),
    ],
  );
}

RoundedRectangleBorder get _snackShape =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));

/// A few words need no bar across the whole page of a computer. Null is as wide
/// as the page.
double? _snackWidth(BuildContext context) =>
    context.getInheritedWidgetOfExactType<DeskScope>()?.menu ?? false
    ? 460
    : null;

void showErrorSnackBar(
  BuildContext context,
  String message, {
  VoidCallback? onRetry,
}) {
  final cs = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: _snackContent(Icons.error_outline_rounded, message, cs.onError),
      backgroundColor: cs.error,
      behavior: SnackBarBehavior.floating,
      width: _snackWidth(context),
      shape: _snackShape,
      action: onRetry != null
          ? SnackBarAction(
              label: 'RETRY',
              textColor: cs.onError,
              onPressed: onRetry,
            )
          : null,
    ),
  );
}

void showSuccessSnackBar(BuildContext context, String message) {
  // The green is dark by day and light by night, and so are the words on it.
  final ink = AppTheme.isDark(context) ? AppTheme.toyInk : Colors.white;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: _snackContent(Icons.check_circle_rounded, message, ink),
      backgroundColor: AppTheme.success(context),
      behavior: SnackBarBehavior.floating,
      width: _snackWidth(context),
      shape: _snackShape,
    ),
  );
}

void showInfoSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
}) {
  final cs = Theme.of(context).colorScheme;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: _snackContent(
        Icons.info_outline_rounded,
        message,
        cs.onInverseSurface,
      ),
      backgroundColor: cs.inverseSurface,
      duration: duration,
      behavior: SnackBarBehavior.floating,
      width: _snackWidth(context),
      shape: _snackShape,
    ),
  );
}

void showUndoSnackBar(
  BuildContext context,
  String message,
  VoidCallback onUndo,
) {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      margin: _snackWidth(context) == null
          ? const EdgeInsets.fromLTRB(16, 0, 16, 20)
          : null,
      width: _snackWidth(context),
      clipBehavior: Clip.antiAlias,
      duration: const Duration(seconds: 5),
      behavior: SnackBarBehavior.floating,
      content: _UndoSnackBarContent(
        message: message,
        onUndoPressed: () {
          onUndo();
        },
      ),
    ),
  );
}

class _UndoSnackBarContent extends StatefulWidget {
  const _UndoSnackBarContent({
    required this.message,
    required this.onUndoPressed,
  });

  final String message;
  final VoidCallback onUndoPressed;

  @override
  State<_UndoSnackBarContent> createState() => _UndoSnackBarContentState();
}

class _UndoSnackBarContentState extends State<_UndoSnackBarContent>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  static const _duration = Duration(seconds: 5);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onUndo() {
    _controller.stop();
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    widget.onUndoPressed();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final surface = AppTheme.card(context);
    final border = AppTheme.dividerC(context).withValues(alpha: 0.65);
    final progressColor = cs.primary;

    return Material(
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.18),
      color: surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: border, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  Icons.check_circle_rounded,
                  size: 22,
                  color: AppTheme.success(context).withValues(alpha: 0.95),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.message,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _onUndo,
                  style: TextButton.styleFrom(
                    foregroundColor: cs.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Undo',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              // Under reduce-motion, show a static full bar (no churn); the
              // countdown still drives auto-dismiss via the status listener.
              final t = reduceMotion(context) ? 1.0 : (1.0 - _controller.value);
              return ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(16),
                ),
                child: LinearProgressIndicator(
                  minHeight: 3,
                  value: t.clamp(0.0, 1.0),
                  backgroundColor: AppTheme.dividerC(
                    context,
                  ).withValues(alpha: 0.35),
                  valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Shows a dialog with a single text field to add a named item (e.g. location, size).
/// [onAdd] is called with the trimmed name; return true if added successfully.
/// Returns the new name on success, null on cancel or if [onAdd] returns false.
Future<String?> showAddNameDialog(
  BuildContext context, {
  required String title,
  required String labelText,
  String hint = '',
  String? Function(String?)? validator,
  required Future<bool> Function(String) onAdd,
}) {
  return _showAppDialog<String>(
    context,
    builder: (_) => _AddNameDialog(
      title: title,
      labelText: labelText,
      hint: hint,
      validator: validator,
      onAdd: onAdd,
    ),
  );
}

class _AddNameDialog extends StatefulWidget {
  const _AddNameDialog({
    required this.title,
    required this.labelText,
    required this.hint,
    required this.validator,
    required this.onAdd,
  });

  final String title;
  final String labelText;
  final String hint;
  final String? Function(String?)? validator;
  final Future<bool> Function(String) onAdd;

  @override
  State<_AddNameDialog> createState() => _AddNameDialogState();
}

class _AddNameDialogState extends State<_AddNameDialog> {
  final _nameController = TextEditingController();
  String? _errorText;
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Enter a name');
      return;
    }
    if (widget.validator != null) {
      final vError = widget.validator!(name);
      if (vError != null) {
        setState(() => _errorText = vError);
        return;
      }
    }
    setState(() => _isSaving = true);
    final ok = await widget.onAdd(name);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, name);
    } else {
      setState(() {
        _isSaving = false;
        _errorText = 'Already exists';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 440),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_kDialogRadius),
        side: BorderSide(color: AppTheme.dividerC(context)),
      ),
      title: Text(widget.title),
      content: TextField(
        controller: _nameController,
        autofocus: true,
        enabled: !_isSaving,
        textInputAction: TextInputAction.done,
        scrollPadding: const EdgeInsets.only(bottom: 100),
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hint,
          errorText: _errorText,
        ),
        textCapitalization: TextCapitalization.words,
        onChanged: (_) {
          if (_errorText != null) setState(() => _errorText = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: _isSaving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(minimumSize: const Size(88, 44)),
          onPressed: _isSaving ? null : _submit,
          child: _isSaving
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Add'),
        ),
      ],
    );
  }
}
