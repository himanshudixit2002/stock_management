import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'desk.dart';
import '../widgets/show_sheet.dart';

enum ScreenType { mobile, tablet, desktop }

/// How wide a page is at most, with the room at its sides.
///
/// There are three on a computer, and a page takes one of them. When each had a
/// width of its own there were twenty, and the title stood somewhere else after
/// every click in the menu.
abstract final class PageWidths {
  /// One thing: a question, an answer, something to read.
  static const double one = 760;

  /// What is filled in, with what it comes to beside it. And one record.
  static const double form = 1240;

  /// Lists and reports.
  static const double list = 1600;

  /// Every page of a tablet, so that the arrow back stays where it is.
  static const double tablet = 900;
}

class Responsive {
  static const double mobileBreakpoint = 560;
  static const double tabletBreakpoint = 1024;

  static ScreenType screenType(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= tabletBreakpoint) return ScreenType.desktop;
    if (width >= mobileBreakpoint) return ScreenType.tablet;
    return ScreenType.mobile;
  }

  static bool isMobile(BuildContext context) =>
      screenType(context) == ScreenType.mobile;

  static bool isTablet(BuildContext context) =>
      screenType(context) == ScreenType.tablet;

  static bool isDesktop(BuildContext context) =>
      screenType(context) == ScreenType.desktop;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= mobileBreakpoint;

  static double horizontalPadding(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return 16;
      case ScreenType.tablet:
        return 24;
      case ScreenType.desktop:
        return 32;
    }
  }

  static double contentMaxWidth(BuildContext context) {
    // Beside the menu of a computer, with Nova open too, a page can be as narrow
    // as a tablet. It needs all of that and no more empty room at its sides.
    if (Desk.of(context)) return PageWidths.list;
    return isMobile(context) ? double.infinity : PageWidths.tablet;
  }

  /// Room left and right of what is at most [width] wide, in the middle of a
  /// page of `AppScreenScaffold`.
  ///
  /// Such a page stands in a column that ends at [contentMaxWidth]. Worked out
  /// from the window, the two sides ate up that column on a big screen: at 1920 a
  /// list was only 540 wide, and at 2560 there was none.
  static double sideInPage(BuildContext context, double width) => math.max(
    horizontalPadding(context),
    (math.min(MediaQuery.sizeOf(context).width, contentMaxWidth(context)) -
            width) /
        2,
  );

  static double cardPadding(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return 14;
      case ScreenType.tablet:
        return 16;
      case ScreenType.desktop:
        return 18;
    }
  }

  static double chartHeight(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return 200;
      case ScreenType.tablet:
        return 240;
      case ScreenType.desktop:
        return 280;
    }
  }

  static double iconSize(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return 20;
      case ScreenType.tablet:
        return 22;
      case ScreenType.desktop:
        return 24;
    }
  }

  static EdgeInsets responsivePadding(BuildContext context) {
    final h = horizontalPadding(context);
    return EdgeInsets.symmetric(horizontal: h, vertical: h * 0.75);
  }

  /// For a page that is one column. On a tablet it is as wide as the lists are:
  /// narrower, its title and the arrow back stood beside it.
  static double formMaxWidth(BuildContext context) =>
      Desk.of(context) ? PageWidths.one : contentMaxWidth(context);

  static int gridColumns(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return 1;
      case ScreenType.tablet:
        return 2;
      case ScreenType.desktop:
        return 4;
    }
  }

  /// Max width for bottom sheets and dialogs on wider screens.
  static double dialogMaxWidth(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return double.infinity;
      case ScreenType.tablet:
        return 480;
      case ScreenType.desktop:
        return 560;
    }
  }

  /// Grid columns for list screens (less aggressive than product grid).
  static int listGridColumns(BuildContext context) {
    switch (screenType(context)) {
      case ScreenType.mobile:
        return 1;
      case ScreenType.tablet:
        return 2;
      case ScreenType.desktop:
        return 3;
    }
  }

  /// Scales font size by the system text scaler (accessibility).
  /// Use for text that should respect user's font size preferences.
  static double fontSizeScaled(BuildContext context, double baseSize) {
    return MediaQuery.textScalerOf(context).scale(baseSize);
  }

  /// Minimum touch target size per Apple HIG (44 logical pixels).
  static const double minTouchTargetSize = 44;

  /// Padding to wrap small icon buttons to meet min touch target (44pt).
  static double minTouchTargetPadding(BuildContext context) {
    return (minTouchTargetSize - iconSize(context)) / 2;
  }

  /// Returns constraints for bottom sheets — null on mobile, max-width on wider screens.
  static BoxConstraints? sheetConstraints(BuildContext context) {
    if (isMobile(context)) return null;
    return BoxConstraints(maxWidth: dialogMaxWidth(context));
  }

  /// Android: ClampingScrollPhysics for native feel. Others: AlwaysScrollableScrollPhysics.
  static ScrollPhysics scrollPhysics(BuildContext context) {
    return Theme.of(context).platform == TargetPlatform.android
        ? const ClampingScrollPhysics()
        : const AlwaysScrollableScrollPhysics();
  }
}

class ResponsiveBuilder extends StatelessWidget {
  final Widget mobile;
  final Widget? tablet;
  final Widget? desktop;

  const ResponsiveBuilder({
    super.key,
    required this.mobile,
    this.tablet,
    this.desktop,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= Responsive.tabletBreakpoint) {
          return desktop ?? tablet ?? mobile;
        }
        if (constraints.maxWidth >= Responsive.mobileBreakpoint) {
          return tablet ?? mobile;
        }
        return mobile;
      },
    );
  }
}

class ResponsiveCenter extends StatelessWidget {
  final double maxWidth;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const ResponsiveCenter({
    super.key,
    this.maxWidth = 600,
    this.padding,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: padding != null
            ? Padding(padding: padding!, child: child)
            : child,
      ),
    );
  }
}

/// A bottom sheet wrapper that constrains width on tablet/desktop.
Future<T?> showResponsiveBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool useSafeArea = true,
  Color? backgroundColor,
  double? maxHeightFactor,
}) {
  final isMobile = Responsive.isMobile(context);
  return showSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    backgroundColor: backgroundColor ?? Colors.transparent,
    constraints: isMobile
        ? null
        : BoxConstraints(maxWidth: Responsive.dialogMaxWidth(context)),
    builder: (sheetCtx) {
      final child = builder(sheetCtx);
      if (maxHeightFactor != null) {
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * maxHeightFactor,
          ),
          child: child,
        );
      }
      return child;
    },
  );
}

/// Lays children side-by-side on tablet/desktop, stacked on mobile.
/// Useful for form fields like Name + Email, Price + Quantity.
class ResponsiveFormRow extends StatelessWidget {
  final List<Widget> children;

  /// Between fields sitting side by side.
  final double spacing;

  /// Between fields stacked on a phone. Pass 0 when each field already brings
  /// its own bottom padding.
  final double stackedSpacing;

  const ResponsiveFormRow({
    super.key,
    required this.children,
    this.spacing = 12,
    this.stackedSpacing = 16,
  });

  @override
  Widget build(BuildContext context) {
    if (Responsive.isMobile(context) || children.length < 2) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        spacing: stackedSpacing,
        children: children,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < children.length; i++) ...[
          Expanded(child: children[i]),
          if (i < children.length - 1) SizedBox(width: spacing),
        ],
      ],
    );
  }
}

/// Wraps body content in a centered ConstrainedBox with responsive padding.
/// Use as the body of a Scaffold for consistent layout across screens.
class ResponsiveBody extends StatelessWidget {
  final Widget child;
  final bool useFormWidth;

  const ResponsiveBody({
    super.key,
    required this.child,
    this.useFormWidth = false,
  });

  @override
  Widget build(BuildContext context) {
    final maxW = useFormWidth
        ? Responsive.formMaxWidth(context)
        : Responsive.contentMaxWidth(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxW),
        child: child,
      ),
    );
  }
}
