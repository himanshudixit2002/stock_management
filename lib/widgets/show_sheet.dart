import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/desk.dart';
import '../utils/responsive.dart';

/// A question or a list of choices over the page: from the bottom edge on a
/// phone, where the thumb is, and in the middle of the window on a computer.
///
/// Takes what `showModalBottomSheet` takes.
Future<T?> showSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  BoxConstraints? constraints,
  Color? backgroundColor,
  Color? barrierColor,
  ShapeBorder? shape,
  Clip? clipBehavior,
  double? elevation,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool isDismissible = true,
  bool enableDrag = true,
  bool? showDragHandle,
  bool useRootNavigator = false,
  RouteSettings? routeSettings,
  AnimationStyle? sheetAnimationStyle,
}) {
  if (!Desk.of(context)) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      constraints: constraints,
      backgroundColor: backgroundColor,
      barrierColor: barrierColor,
      shape: shape,
      clipBehavior: clipBehavior,
      elevation: elevation,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      showDragHandle: showDragHandle,
      useRootNavigator: useRootNavigator,
      routeSettings: routeSettings,
      sheetAnimationStyle: sheetAnimationStyle,
    );
  }
  final asked = constraints?.maxWidth;
  final width = asked != null && asked.isFinite
      ? asked
      : Responsive.dialogMaxWidth(context).clamp(480.0, 560.0);
  return showDialog<T>(
    context: context,
    barrierColor: barrierColor,
    barrierDismissible: isDismissible,
    routeSettings: routeSettings,
    builder: (context) => SheetInMiddle(
      child: Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: backgroundColor == Colors.transparent
            ? AppTheme.surface(context)
            : backgroundColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: width,
            minWidth: width.clamp(0, 420),
            maxHeight: MediaQuery.sizeOf(context).height * .86,
          ),
          child: Builder(builder: builder),
        ),
      ),
    ),
  );
}

/// Tells what is in it that it is a window and not a sheet: no handle to pull,
/// and round at the bottom too.
class SheetInMiddle extends InheritedWidget {
  const SheetInMiddle({super.key, required super.child});

  static bool isHere(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SheetInMiddle>() != null;

  @override
  bool updateShouldNotify(SheetInMiddle old) => false;
}

/// The small bar at the top of a sheet that says it can be pulled. A window in
/// the middle cannot, and has none.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key, this.width = 40, this.color});

  final double width;
  final Color? color;

  @override
  Widget build(BuildContext context) => SheetInMiddle.isHere(context)
      ? SizedBox(width: width)
      : Container(
          width: width,
          height: 4,
          decoration: BoxDecoration(
            color: color ?? AppTheme.dividerStrongC(context),
            borderRadius: BorderRadius.circular(4),
          ),
        );
}

/// A long list in a sheet, which can be pulled higher on a phone. In a window in
/// the middle it only scrolls.
class SheetPages extends StatefulWidget {
  const SheetPages({
    super.key,
    required this.builder,
    this.initialChildSize = .5,
    this.minChildSize = .25,
    this.maxChildSize = 1,
    this.expand = true,
    this.controller,
    this.snap = false,
    this.snapSizes,
  });

  final ScrollableWidgetBuilder builder;
  final double initialChildSize;
  final double minChildSize;
  final double maxChildSize;
  final bool expand;
  final DraggableScrollableController? controller;
  final bool snap;
  final List<double>? snapSizes;

  @override
  State<SheetPages> createState() => _SheetPagesState();
}

class _SheetPagesState extends State<SheetPages> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SheetInMiddle.isHere(context)
      ? widget.builder(context, _scroll)
      : DraggableScrollableSheet(
          initialChildSize: widget.initialChildSize,
          minChildSize: widget.minChildSize,
          maxChildSize: widget.maxChildSize,
          expand: widget.expand,
          controller: widget.controller,
          snap: widget.snap,
          snapSizes: widget.snapSizes,
          builder: widget.builder,
        );
}
