import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../widgets/neumorphic.dart';

/// The page around sign-in and sign-up: the shop on one side, the form on the
/// other. On a phone the shop stands on top.
///
/// Wide or narrow, the three signed-out pages keep the same scene in the same
/// place, so going from one to the next changes only the words.
class AuthFrame extends StatelessWidget {
  const AuthFrame({
    super.key,
    required this.scene,
    required this.child,
    this.onBack,
    this.sceneHeight = 236,
  });

  final Widget scene;
  final Widget child;
  final VoidCallback? onBack;

  /// Height of the scene on a phone. A short phone gets less of it, so that the
  /// button of the form is on the screen without scrolling.
  final double sceneHeight;

  static const double wideFrom = 880;

  /// How far the form lies over the scene on a phone.
  static const double overlap = 22;

  /// Whether this is a phone on which every line above the button counts.
  static bool isShort(BuildContext context) =>
      !isWide(context) && MediaQuery.sizeOf(context).height < 700;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wideFrom;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final short = isShort(context);
    final sceneHeight = this.sceneHeight - (short ? 86 : 0);
    final back = onBack == null
        ? null
        : Material(
            color: AppTheme.peacockDeep,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: IconButton(
              tooltip: 'Back',
              onPressed: onBack,
              color: Colors.white,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          );

    final form = Align(
      alignment: wide ? Alignment.center : Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: child,
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The scene is dark in both themes.
      value: AppTheme.systemBars(!wide || AppTheme.isDark(context)),
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          backgroundColor: wide ? AppTheme.bg(context) : AppTheme.peacock,
          body: wide
              ? Row(
                  children: [
                    Expanded(
                      flex: 6,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          scene,
                          if (back != null)
                            Positioned(left: 20, top: 20, child: back),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 5,
                      child: Stack(
                        children: [
                          LayoutBuilder(
                            builder: (context, box) => SingleChildScrollView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                                vertical: 64,
                              ),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: (box.maxHeight - 128).clamp(
                                    0,
                                    double.infinity,
                                  ),
                                ),
                                child: form,
                              ),
                            ),
                          ),
                          const Positioned(
                            right: 20,
                            top: 16,
                            child: NeumorphicThemeToggle(),
                          ),
                        ],
                      ),
                    ),
                  ],
                )
              : SafeArea(
                  bottom: false,
                  child: LayoutBuilder(
                    builder: (context, box) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: IntrinsicHeight(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: sceneHeight - overlap,
                                child: OverflowBox(
                                  alignment: Alignment.topCenter,
                                  maxHeight: sceneHeight,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      scene,
                                      if (back != null)
                                        Positioned(
                                          left: 12,
                                          bottom: overlap + 16,
                                          child: back,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Container(
                                  // On a tablet the room beside the form is
                                  // padding. The page asks how high it will be,
                                  // and a line that breaks only in the narrower
                                  // form was not counted.
                                  padding: EdgeInsets.fromLTRB(
                                    math.max(22, (box.maxWidth - 400) / 2),
                                    short ? 18 : 26,
                                    math.max(22, (box.maxWidth - 400) / 2),
                                    16 + MediaQuery.paddingOf(context).bottom,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.bg(context),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(28),
                                    ),
                                  ),
                                  alignment: Alignment.topCenter,
                                  child: form,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// What went wrong, in a line above the form.
class AuthError extends StatelessWidget {
  const AuthError(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    final color = AppTheme.danger(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline_rounded, color: color, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: color, fontSize: 14, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Something good to know above a form, like a small tag on a shelf.
class AuthTag extends StatelessWidget {
  const AuthTag(this.words, {super.key, this.icon = Icons.sell_rounded});

  final String words;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.fromLTRB(10, 6, 13, 6),
      decoration: BoxDecoration(
        color: AppTheme.marigold.withValues(alpha: 0.24),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 17,
            color: AppTheme.isDark(context)
                ? AppTheme.marigold
                : AppTheme.warning(context),
          ),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              words,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Shows or hides a password.
class PasswordEye extends StatelessWidget {
  const PasswordEye({super.key, required this.shown, required this.onPressed});

  final bool shown;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: shown ? 'Hide password' : 'Show password',
    onPressed: onPressed,
    icon: Icon(
      shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      size: 20,
      color: AppTheme.textTer(context),
    ),
  );
}

/// The way over to the other form.
class AuthSwitch extends StatelessWidget {
  const AuthSwitch({
    super.key,
    required this.question,
    required this.action,
    required this.onPressed,
  });

  final String question;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        question,
        style: TextStyle(color: AppTheme.textSec(context), fontSize: 15),
      ),
      TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          minimumSize: const Size(0, 44),
          foregroundColor: AppTheme.primaryText(context),
          textStyle: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        child: Text(action),
      ),
    ],
  );
}
