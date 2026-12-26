import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/motion.dart';
import '../config/theme.dart';
import '../services/unsent_changes.dart';
import '../widgets/animations.dart';
import '../widgets/bottom_action_bar.dart';
import 'app_news.dart';
import 'desk.dart';
import 'same_name.dart';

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
      // Red only for what cannot be undone. Any other yes is marigold, as the next
      // thing to press is everywhere.
      final destroys = (confirmColor ?? iconColor) == AppTheme.dangerColor;
      void yes() {
        HapticFeedback.heavyImpact();
        Navigator.pop(ctx, true);
      }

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
                    fontSize: 17,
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
          if (destroys)
            ElevatedButton(
              onPressed: yes,
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(88, 44),
                backgroundColor: AppTheme.dangerColor,
                foregroundColor: Colors.white,
              ),
              child: Text(confirmLabel),
            )
          else
            ShimmerButton.inDialog(label: confirmLabel, onPressed: yes),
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
          style: TextStyle(color: fg, fontWeight: FontWeight.w400),
        ),
      ),
    ],
  );
}

RoundedRectangleBorder get _snackShape => RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
);

/// A few words need no bar across the whole page of a computer. Null is as wide
/// as the page.
double? _snackWidth(BuildContext context) =>
    context.getInheritedWidgetOfExactType<DeskScope>()?.menu ?? false
    ? 460
    : null;

/// The message that lies above a sheet, when there is one.
OverlayEntry? _above;

/// A snack bar lies on the page, and a sheet or a question lies over the page. Asked
/// for from inside one of those the message was under it: somebody pressed, nothing
/// happened, and nobody could read why. There it comes above.
///
/// False where nothing covers the page. Then it is a snack bar like any other.
bool _showAbove(
  BuildContext context,
  Widget content, {
  required Color color,
  Duration duration = const Duration(seconds: 4),
}) {
  final route = ModalRoute.of(context);
  // One that has just been closed covers nothing any more.
  if (route is! PopupRoute || !route.isActive) return false;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return false;
  _above?.remove();
  late final OverlayEntry entry;
  void remove() {
    if (_above != entry) return;
    _above = null;
    entry.remove();
  }

  _above = entry = OverlayEntry(
    builder: (_) => _AboveSheet(
      color: color,
      duration: duration,
      onOver: remove,
      onGone: () {
        if (_above == entry) _above = null;
      },
      child: content,
    ),
  );
  overlay.insert(entry);
  return true;
}

class _AboveSheet extends StatefulWidget {
  const _AboveSheet({
    required this.color,
    required this.duration,
    required this.onOver,
    required this.onGone,
    required this.child,
  });

  final Color color;
  final Duration duration;

  /// Its time is over, or it was tapped.
  final VoidCallback onOver;

  /// The app was closed around it.
  final VoidCallback onGone;
  final Widget child;

  @override
  State<_AboveSheet> createState() => _AboveSheetState();
}

class _AboveSheetState extends State<_AboveSheet> {
  late final _clock = Timer(widget.duration, widget.onOver);

  @override
  void initState() {
    super.initState();
    _clock;
  }

  @override
  void dispose() {
    _clock.cancel();
    widget.onGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Positioned(
    left: 16,
    right: 16,
    // At the top. A sheet has its button at the bottom, and there it would lie
    // on the very thing one wants to press next.
    top: 12 + MediaQuery.viewPaddingOf(context).top,
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          builder: (_, t, child) => Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, -12 * (1 - t)),
              child: child,
            ),
          ),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Material(
              color: widget.color,
              shape: _snackShape,
              elevation: 6,
              child: InkWell(
                customBorder: _snackShape,
                onTap: widget.onOver,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What a page has at its bottom edge: [said] by the page, or found there.
double _footOf(double said) => math.max(said, StandsAtFoot.height);

/// Above the [foot] of a page that has its own buttons there. A message on top of
/// them takes the next tap for itself.
EdgeInsets? _snackMargin(BuildContext context, double foot) {
  if (foot <= 0) return null;
  final width = _snackWidth(context);
  final side = width == null
      ? 15.0
      : math.max(15.0, (MediaQuery.sizeOf(context).width - width) / 2);
  return EdgeInsets.fromLTRB(side, 5, side, foot + 10);
}

void showErrorSnackBar(
  BuildContext context,
  String message, {
  VoidCallback? onRetry,
  double foot = 0,
}) {
  final cs = Theme.of(context).colorScheme;
  final words = _snackContent(Icons.error_outline_rounded, message, cs.onError);
  if (_showAbove(
    context,
    onRetry == null
        ? words
        : Row(
            children: [
              Expanded(child: words),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: cs.onError),
                onPressed: () {
                  _above?.remove();
                  _above = null;
                  onRetry();
                },
                child: const Text('RETRY'),
              ),
            ],
          ),
    color: cs.error,
  )) {
    return;
  }
  foot = _footOf(foot);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: words,
      backgroundColor: cs.error,
      behavior: SnackBarBehavior.floating,
      margin: _snackMargin(context, foot),
      width: foot > 0 ? null : _snackWidth(context),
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

/// The last good news, for as long as somebody can read it.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _goodNews;
bool _goodNewsShown = false;

/// Says that something worked. With [replaces] it takes the place of the last good news,
/// for a page on which one thing is done after the other: the next one would wait for
/// the first, and speak of what is not so any more.
void showSuccessSnackBar(
  BuildContext context,
  String message, {
  double foot = 0,
  bool replaces = false,
}) {
  AppNews.done(message);
  // The green is dark by day and light by night, and so are the words on it.
  final ink = AppTheme.isDark(context) ? AppTheme.toyInk : Colors.white;
  if (_showAbove(
    context,
    _snackContent(Icons.check_circle_rounded, message, ink),
    color: AppTheme.success(context),
  )) {
    return;
  }
  foot = _footOf(foot);
  final messenger = ScaffoldMessenger.of(context);
  if (replaces && _goodNews != null && _goodNewsShown) {
    messenger.removeCurrentSnackBar();
  }
  _goodNewsShown = false;
  final news = _goodNews = messenger.showSnackBar(
    SnackBar(
      content: _snackContent(Icons.check_circle_rounded, message, ink),
      backgroundColor: AppTheme.success(context),
      behavior: SnackBarBehavior.floating,
      margin: _snackMargin(context, foot),
      width: foot > 0 ? null : _snackWidth(context),
      shape: _snackShape,
      onVisible: () => _goodNewsShown = true,
    ),
  );
  news.closed.whenComplete(() {
    if (_goodNews == news) _goodNews = null;
  });
}

void showInfoSnackBar(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 4),
  double foot = 0,
}) {
  final cs = Theme.of(context).colorScheme;
  if (_showAbove(
    context,
    _snackContent(Icons.info_outline_rounded, message, cs.onInverseSurface),
    color: cs.inverseSurface,
    duration: duration,
  )) {
    return;
  }
  foot = _footOf(foot);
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
      margin: _snackMargin(context, foot),
      width: foot > 0 ? null : _snackWidth(context),
      shape: _snackShape,
    ),
  );
}

void showUndoSnackBar(
  BuildContext context,
  String message,
  VoidCallback onUndo, {
  double foot = 0,
}) {
  AppNews.done(message);
  foot = _footOf(foot);
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      elevation: 0,
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      margin:
          _snackMargin(context, foot) ??
          (_snackWidth(context) == null
              ? const EdgeInsets.fromLTRB(16, 0, 16, 20)
              : null),
      width: foot > 0 ? null : _snackWidth(context),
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
    _controller =
        AnimationController(
            vsync: this,
            duration: _duration,
            // It is a clock. With animations switched off on the phone it would run
            // twenty times as fast, and "Undo" would be gone before anybody saw it.
            animationBehavior: AnimationBehavior.preserve,
          )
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
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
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
                  size: 24,
                  color: AppTheme.success(context).withValues(alpha: 0.95),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.message,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      fontWeight: FontWeight.w400,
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
                      fontWeight: FontWeight.w600,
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
                  bottom: Radius.circular(AppTheme.radiusMD),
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

/// Asks for a new name: a place, a company, a size.
///
/// Gives back the name to go on with, or null when it was closed. That is the
/// one that was there already when [names] has it in other letters, and when it
/// only looks like one of them the person is asked first: three helpers write
/// one maker in three ways, and from then on it is three makers.
///
/// [onAdd] saves it. When it says no, [whyNot] says why.
Future<String?> showAddNameDialog(
  BuildContext context, {
  required String title,
  required String labelText,
  String hint = '',
  String? Function(String?)? validator,
  required Future<bool> Function(String) onAdd,
  Iterable<String> names = const [],
  bool goods = false,
  String? Function()? whyNot,
}) {
  return _showAppDialog<String>(
    context,
    builder: (_) => _AddNameDialog(
      title: title,
      labelText: labelText,
      hint: hint,
      validator: validator,
      onAdd: onAdd,
      names: names,
      goods: goods,
      whyNot: whyNot,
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
    required this.names,
    required this.goods,
    required this.whyNot,
  });

  final String title;
  final String labelText;
  final String hint;
  final String? Function(String?)? validator;
  final Future<bool> Function(String) onAdd;
  final Iterable<String> names;
  final bool goods;
  final String? Function()? whyNot;

  @override
  State<_AddNameDialog> createState() => _AddNameDialogState();
}

class _AddNameDialogState extends State<_AddNameDialog> {
  final _nameController = TextEditingController();
  String? _errorText;
  bool _isSaving = false;

  /// One that is there and looks like the one that was typed.
  String? _twin;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// [sure]: it is another one, although it looks like [_twin].
  Future<void> _submit({bool sure = false}) async {
    if (_isSaving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Enter a name');
      return;
    }
    if (!sure) {
      final there = sameNameIn(widget.names, name, goods: widget.goods);
      if (there != null && sameLetters(there, name)) {
        Navigator.pop(context, there);
        return;
      }
      if (there != null) {
        setState(() => _twin = there);
        return;
      }
    }
    if (widget.validator != null) {
      final vError = widget.validator!(name);
      if (vError != null) {
        setState(() => _errorText = vError);
        return;
      }
    }
    setState(() => _isSaving = true);
    // Without internet the answer never comes, and this stood there turning,
    // with Cancel greyed out.
    final ok = await UnsentChanges.instance.keep(widget.onAdd(name));
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, name);
    } else {
      setState(() {
        _isSaving = false;
        _twin = null;
        _errorText = widget.whyNot?.call() ?? 'Could not save. Try again.';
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
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _nameController,
            autofocus: true,
            enabled: !_isSaving,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 100),
            decoration: InputDecoration(
              labelText: widget.labelText,
              hintText: widget.hint,
              errorText: _errorText,
              errorMaxLines: 3,
            ),
            textCapitalization: TextCapitalization.words,
            onChanged: (_) {
              if (_errorText == null && _twin == null) return;
              setState(() => _errorText = _twin = null);
            },
            onSubmitted: (_) => _submit(),
          ),
          if (_twin case final twin?)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                'You have $twin already. Is it the same?',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
        ],
      ),
      actions: _twin == null || _isSaving
          ? [
              TextButton(
                onPressed: _isSaving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              ShimmerButton.inDialog(
                label: _isSaving ? 'Saving…' : 'Add',
                onPressed: _isSaving ? null : _submit,
              ),
            ]
          : [
              TextButton(
                onPressed: () => _submit(sure: true),
                child: const Text('No, another one'),
              ),
              ShimmerButton.inDialog(
                label: 'Yes, use $_twin',
                onPressed: () => Navigator.pop(context, _twin),
              ),
            ],
    );
  }
}
