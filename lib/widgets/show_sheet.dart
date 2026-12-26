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

/// The top of a sheet or a window, the same on all of them: the bar to pull it by,
/// what it is about, and the cross.
///
/// Every sheet drew its own. The bars were 36, 40 and 48 wide, one was dark and
/// thick, the titles had five sizes, and eleven sheets had no cross.
class SheetHead extends StatelessWidget {
  const SheetHead(
    this.title, {
    super.key,
    this.below,
    this.leading,
    this.trailing,
    this.canClose = true,
    this.hasCross = true,
  });

  /// Without a title there is only the bar, with the cross beside it.
  final String? title;

  /// A line under the title.
  final String? below;

  /// A picture before the title.
  final Widget? leading;

  /// Another button, before the cross.
  final Widget? trailing;

  /// False while something is being saved.
  final bool canClose;

  /// Without one where the sheet cannot be left like that.
  final bool hasCross;

  @override
  Widget build(BuildContext context) {
    final cross = !hasCross
        ? null
        : IconButton(
            tooltip: 'Close',
            onPressed: canClose ? () => Navigator.maybePop(context) : null,
            icon: Icon(Icons.close_rounded, color: AppTheme.textSec(context)),
          );
    final title = this.title;
    if (title == null) {
      return Stack(
        alignment: Alignment.topCenter,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: SheetHandle(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [?trailing, cross ?? const SizedBox(height: 16)],
            ),
          ),
        ],
      );
    }
    final below = this.below?.trim() ?? '';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: Center(child: SheetHandle()),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(20, 6, cross == null ? 20 : 8, 6),
          child: Row(
            children: [
              if (leading case final picture?) ...[
                picture,
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      container: true,
                      header: true,
                      child: Text(
                        title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.display(
                          20,
                          height: 1.25,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                    ),
                    if (below.isNotEmpty)
                      Text(
                        below,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          color: AppTheme.textSec(context),
                        ),
                      ),
                  ],
                ),
              ),
              ?trailing,
              ?cross,
            ],
          ),
        ),
      ],
    );
  }
}

/// A sheet that is a [SheetHead] and what stands under it. The head stays while
/// the rest scrolls, and all of it stays over the keyboard.
class SheetBody extends StatelessWidget {
  const SheetBody({
    super.key,
    required this.title,
    this.below,
    this.leading,
    this.trailing,
    this.canClose = true,
    this.padding = const EdgeInsets.fromLTRB(20, 8, 20, 20),
    required this.child,
  });

  final String? title;
  final String? below;
  final Widget? leading;
  final Widget? trailing;
  final bool canClose;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHead(
            title,
            below: below,
            leading: leading,
            trailing: trailing,
            canClose: canClose,
          ),
          Flexible(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: padding,
              child: child,
            ),
          ),
        ],
      ),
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
