import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/desk.dart';
import '../utils/responsive.dart';
import 'desk/desk_nav.dart';
import 'guide/guide_face.dart';
import 'scroll_to_top_button.dart';

/// A `Scaffold` that keeps its page, the head of it and the bar under it on the
/// same two edges.
///
/// A plain one has its title in the far left corner of a computer, its buttons in
/// the far right one and "New" in the bottom right one, with the page somewhere in
/// the middle. Here all of them stand on the edges of the page, and "New" is a
/// button among the others. On a tablet only the round button stays in its corner,
/// where the thumb is. On a phone nothing is different.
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

  /// How wide the page is at most on a computer, with the room at its sides: one
  /// of [PageWidths]. The head and the body stop there, both. Without it,
  /// [Responsive.contentMaxWidth].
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

  /// The round button, and the way to the top over it. On a tablet it ends where
  /// the page ends, and not 8 further out.
  Widget? _corner(BuildContext context) {
    final button = floatingActionButton;
    final toTop = this.toTop;
    if (button == null && toTop == null) return null;
    return Padding(
      padding: EdgeInsets.only(right: Responsive.isWide(context) ? 8 : 0),
      child: toTop == null
          ? button
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: 8,
              children: [
                ScrollToTopButton(controller: toTop),
                ?button,
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bar = appBar;
    final desk = Desk.of(context);
    final wide = desk || Responsive.isWide(context);
    final most = desk && maxWidth != null
        ? maxWidth!
        : Responsive.contentMaxWidth(context);
    final page = PageColumn(maxWidth: most, child: body);
    PreferredSizeWidget? head(AppBar bar, {Widget? button}) => PreferredSize(
      preferredSize: Size.fromHeight(
        (desk ? PageHead.height : kToolbarHeight) +
            (bar.bottom?.preferredSize.height ?? 0),
      ),
      child: PageHead(maxWidth: most, bar: bar, button: button),
    );
    if (!desk || bar == null) {
      return Scaffold(
        backgroundColor: backgroundColor ?? AppTheme.bg(context),
        appBar: bar == null
            ? null
            : wide
            ? head(GuideFace.inBar(context, bar, room: 0)!)
            : GuideFace.inBar(context, bar),
        body:
            floatingActionButton == null ||
                floatingActionButton is ScrollToTopButton
            ? page
            : FadesAtFoot(child: page),
        floatingActionButton: _corner(context),
        floatingActionButtonLocation: floatingActionButtonLocation,
        bottomNavigationBar: bottomNavigationBar,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        extendBody: extendBody,
      );
    }
    final button = floatingActionButton;
    return Scaffold(
      backgroundColor: backgroundColor ?? AppTheme.bg(context),
      appBar: head(bar, button: button is ScrollToTopButton ? null : button),
      body: page,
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

/// Lets the end of a list fade out behind the round button in the corner. The button
/// lay over the amount of the last row, and half a number is worse than none.
class FadesAtFoot extends StatelessWidget {
  const FadesAtFoot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      child,
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        // The button is 56 high and 16 over the edge.
        height: 88 + MediaQuery.paddingOf(context).bottom,
        child: IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, .4],
                colors: [
                  AppTheme.bg(context).withValues(alpha: 0),
                  AppTheme.bg(context),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

/// A page in the middle of what it has, and never wider than [maxWidth].
///
/// The wheel of a mouse moves it from beside it too. On a big screen half of the
/// window is beside the page, and there the wheel did nothing.
class PageColumn extends StatefulWidget {
  const PageColumn({super.key, required this.maxWidth, required this.child});

  final double maxWidth;
  final Widget child;

  @override
  State<PageColumn> createState() => _PageColumnState();
}

class _PageColumnState extends State<PageColumn> {
  final _page = GlobalKey();

  /// What scrolls up and down on this page and has more to show. The first one,
  /// which is what the page is about.
  ScrollableState? get _main {
    ScrollableState? found;
    void look(Element element) {
      if (found != null) return;
      if (element is StatefulElement && element.state is ScrollableState) {
        final at = element.state as ScrollableState;
        if (at.position.axis == Axis.vertical &&
            at.position.hasContentDimensions &&
            at.position.maxScrollExtent > at.position.minScrollExtent) {
          found = at;
          return;
        }
      }
      element.debugVisitOnstageChildren(look);
    }

    final page = _page.currentContext;
    if (page is Element) look(page);
    return found;
  }

  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dy == 0) return;
    // Whatever lies under the mouse and can scroll was asked before this.
    GestureBinding.instance.pointerSignalResolver.register(event, (event) {
      final at = _main?.position;
      if (at == null || !at.physics.shouldAcceptUserOffset(at)) return;
      at.pointerScroll((event as PointerScrollEvent).scrollDelta.dy);
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerSignal: _onSignal,
    child: Center(
      child: ConstrainedBox(
        key: _page,
        constraints: BoxConstraints.expand(width: widget.maxWidth),
        child: widget.child,
      ),
    ),
  );
}

/// The head of a page that is wider than a phone, made from what its `AppBar` was
/// given.
class PageHead extends StatelessWidget {
  const PageHead({
    super.key,
    required this.maxWidth,
    required this.bar,
    this.button,
  });

  /// On a computer. A tablet has the bar of a phone.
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
    // A window that was made narrow has the record over its list, not beside it.
    if (PaneFirstPage.isHere(context) && Desk.of(context)) {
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
    final desk = Desk.of(context);
    // As much as the page under it: a pane beside Settings is as wide as a page.
    final side = Responsive.horizontalPadding(context);
    final back = _back(context);
    // An icon button has room around its picture; the picture stands in line.
    final lean = back == null
        ? 0.0
        : desk
        ? 10.0
        : 12.0;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: EdgeInsets.fromLTRB(math.max(0, side - lean), 0, side, 0),
          child: AppBar(
            automaticallyImplyLeading: false,
            leading: back,
            leadingWidth: desk ? 44 : 48,
            titleSpacing: back == null ? 0 : 4,
            toolbarHeight: desk ? height : kToolbarHeight,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            centerTitle: false,
            titleTextStyle: AppTheme.display(
              desk && !inPane ? 24 : 20,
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
            // The arrow leans out of the page a little. What stands under the
            // title does not.
            bottom: bar.bottom == null
                ? null
                : PreferredSize(
                    preferredSize: bar.bottom!.preferredSize,
                    child: Padding(
                      padding: EdgeInsets.only(left: math.min(lean, side)),
                      child: bar.bottom,
                    ),
                  ),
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
    const size = ButtonStyle(minimumSize: WidgetStatePropertyAll(Size(0, 50)));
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
    // Buttons are lower for a mouse than for a finger, and this one like them.
    final height = 50 + theme.visualDensity.baseSizeAdjustment.dy;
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
                minimumSize: const Size(0, 50),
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
                    extendedSizeConstraints: BoxConstraints(
                      minHeight: height,
                      maxHeight: height,
                    ),
                    extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
                    extendedIconLabelSpacing: 6,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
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
