import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/desk.dart';
import '../utils/responsive.dart';
import 'desk/desk_nav.dart';
import 'guide/guide_face.dart';
import 'scroll_to_top_button.dart';

/// A `Scaffold` whose head stands in line with its page on a computer.
///
/// There a plain one has its title in the far left corner, its buttons in the
/// far right one and "New" in the bottom right one, with the page somewhere in
/// the middle. Here all three stand on the edges of the page, and "New" is a
/// button among the others. On a phone and a tablet nothing is different.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.maxWidth,
    this.backgroundColor,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.toTop,
    this.bottomNavigationBar,
    this.resizeToAvoidBottomInset,
    this.extendBody = false,
  });

  final AppBar? appBar;
  final Widget body;

  /// How wide the page is at most, with the room at its sides. The head stops
  /// there too. Without it, [Responsive.contentMaxWidth].
  final double? maxWidth;
  final Color? backgroundColor;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;

  /// The list to bring back to its top, with a button for it over
  /// [floatingActionButton].
  final ScrollController? toTop;
  final Widget? bottomNavigationBar;
  final bool? resizeToAvoidBottomInset;
  final bool extendBody;

  @override
  Widget build(BuildContext context) {
    final bar = appBar;
    if (!Desk.of(context) || bar == null) {
      return Scaffold(
        backgroundColor: backgroundColor ?? AppTheme.bg(context),
        appBar: GuideFace.inBar(context, bar),
        body: body,
        floatingActionButton: toTop == null
            ? floatingActionButton
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 8,
                children: [
                  ScrollToTopButton(controller: toTop!),
                  ?floatingActionButton,
                ],
              ),
        floatingActionButtonLocation: floatingActionButtonLocation,
        bottomNavigationBar: bottomNavigationBar,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        extendBody: extendBody,
      );
    }
    final button = floatingActionButton;
    final below = bar.bottom;
    return Scaffold(
      backgroundColor: backgroundColor ?? AppTheme.bg(context),
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(
          PageHead.height + (below?.preferredSize.height ?? 0),
        ),
        child: PageHead(
          maxWidth: maxWidth ?? Responsive.contentMaxWidth(context),
          bar: bar,
          button: button is ScrollToTopButton ? null : button,
        ),
      ),
      body: body,
      floatingActionButton: button is ScrollToTopButton
          ? button
          : toTop == null
          ? null
          : ScrollToTopButton(controller: toTop!),
      bottomNavigationBar: bottomNavigationBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      extendBody: extendBody,
    );
  }
}

/// The head of a page on a computer, made from what its `AppBar` was given.
class PageHead extends StatelessWidget {
  const PageHead({
    super.key,
    required this.maxWidth,
    required this.bar,
    this.button,
  });

  static const double height = 68;

  final double maxWidth;
  final AppBar bar;

  /// What was the round button in the corner.
  final Widget? button;

  /// The arrow back. A page that was opened from the menu needs none: the menu
  /// is still there. The first page of a pane has a cross instead.
  Widget? _back(BuildContext context) {
    if (bar.leading case final leading?) return leading;
    final route = ModalRoute.of(context);
    final pane = PaneScope.maybeOf(context);
    if (PaneFirstPage.isHere(context)) {
      if (pane?.close == null) return null;
      return IconButton(
        tooltip: 'Close (Esc)',
        onPressed: pane?.close,
        icon: const Icon(Icons.close_rounded),
      );
    }
    if (!bar.automaticallyImplyLeading) return null;
    if (pane == null &&
        Desk.hasMenu(context) &&
        DeskNav.instance.isFirstPage(route)) {
      return null;
    }
    return route?.impliesAppBarDismissal ?? false ? const BackButton() : null;
  }

  @override
  Widget build(BuildContext context) {
    final inPane = Desk.inPane(context);
    // As much as the page under it: a pane beside Settings is as wide as a page.
    final side = Responsive.horizontalPadding(context);
    final back = _back(context);
    // An icon button has room around its picture; the picture stands in line.
    final lean = back == null ? 0.0 : 10.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(math.max(0, side - lean), 0, side, 0),
          child: AppBar(
            automaticallyImplyLeading: false,
            leading: back,
            leadingWidth: 44,
            titleSpacing: back == null ? 0 : 4,
            toolbarHeight: height,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            centerTitle: false,
            titleTextStyle: AppTheme.display(
              inPane ? 19 : 24,
              color: AppTheme.textPri(context),
            ),
            title: bar.title,
            actions: [
              if (bar.actions case final actions?)
                _NarrowButtons(
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              if (button case final button?) ...[
                const SizedBox(width: 8),
                _HeadButton(button),
              ],
            ],
            bottom: bar.bottom,
          ),
        ),
      ),
    );
  }
}

/// The buttons of the app are as wide as they may be, for a thumb. In a row they
/// may be endless, and then nothing of the head is drawn.
class _NarrowButtons extends StatelessWidget {
  const _NarrowButtons({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const size = ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 42)));
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: size.merge(theme.filledButtonTheme.style),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: size.merge(theme.outlinedButtonTheme.style),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: size.merge(theme.elevatedButtonTheme.style),
        ),
      ),
      child: child,
    );
  }
}

/// The round button of a phone, as one of the buttons in the head.
class _HeadButton extends StatelessWidget {
  const _HeadButton(this.button);

  final Widget button;

  @override
  Widget build(BuildContext context) {
    final button = this.button;
    final theme = Theme.of(context);
    return Center(
      child: HeroMode(
        enabled: false,
        child: switch (button) {
          // Only a plus on the phone. Here there is room to say of what.
          FloatingActionButton(
            isExtended: false,
            tooltip: final words?,
            :final onPressed,
            :final child,
          ) =>
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 42),
                backgroundColor: AppTheme.marigold,
                foregroundColor: AppTheme.toyInk,
              ),
              onPressed: onPressed,
              icon: child,
              label: Text(words),
            ),
          _ => Theme(
            data: theme.copyWith(
              floatingActionButtonTheme: theme.floatingActionButtonTheme
                  .copyWith(
                    elevation: 0,
                    hoverElevation: 1,
                    focusElevation: 0,
                    highlightElevation: 0,
                    extendedSizeConstraints: const BoxConstraints(
                      minHeight: 42,
                      maxHeight: 42,
                    ),
                    extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
                    extendedIconLabelSpacing: 6,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
            ),
            child: button,
          ),
        },
      ),
    );
  }
}
