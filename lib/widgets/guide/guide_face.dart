import 'package:flutter/material.dart';

import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../chiku/chiku_door.dart';
import '../desk/desk_nav.dart';
import 'guide_layer.dart';

/// Chiku's round door, in the bar of a page. A tap calls him.
///
/// It is not there where he does not live: before signing in, on a camera, at the
/// counter, and in a test that is about something else. Nor beside the menu of a
/// computer, which has it.
class GuideFace extends StatelessWidget {
  const GuideFace({super.key, this.size = 40, this.room});

  final double size;

  /// From the door to the right edge of what it stands in. In a bar over the
  /// whole phone that is the room at the side of the page, and so the door ends
  /// where the cards below it end.
  final double? room;

  /// The words a screen reader says, and that lie under a mouse.
  static const label = 'Chiku shows you how';

  @override
  Widget build(BuildContext context) {
    final layer = GuideLayer.of(context);
    if (layer == null || Desk.hasMenu(context)) return const SizedBox.shrink();
    final room = this.room ?? Responsive.horizontalPadding(context);
    return ListenableBuilder(
      listenable: DeskNav.instance,
      builder: (context, _) => !layer.isOffered
          ? const SizedBox.shrink()
          : Tooltip(
              message: label,
              child: Semantics(
                button: true,
                label: label,
                excludeSemantics: true,
                onTap: layer.call,
                // A finger needs more room than his door has. It may also touch
                // the edge of the phone beside it.
                child: InkResponse(
                  onTap: layer.call,
                  radius: size / 2 + 6,
                  child: Container(
                    height: 48,
                    width: 48 + room,
                    padding: EdgeInsets.only(right: room),
                    alignment: Alignment.centerRight,
                    child: ChikuDoor(key: GuideLayer.door, size: size),
                  ),
                ),
              ),
            ),
    );
  }

  static bool _hasArrow(BuildContext context, AppBar bar) =>
      bar.leading != null ||
      bar.automaticallyImplyLeading &&
          (ModalRoute.of(context)?.impliesAppBarDismissal ?? false);

  /// [bar] with his door as the last of its buttons. The very same bar where he does
  /// not live, and on a computer: there he is in the menu.
  ///
  /// On a phone the title stands close to the arrow back. With the room that is
  /// usual there, "Close the day" had to be written smaller.
  static AppBar? inBar(BuildContext context, AppBar? bar, {double? room}) {
    if (bar == null ||
        GuideLayer.of(context) == null ||
        Desk.of(context) ||
        Desk.inPane(context)) {
      return bar;
    }
    return AppBar(
      key: bar.key,
      leading: bar.leading,
      automaticallyImplyLeading: bar.automaticallyImplyLeading,
      title: bar.title,
      actions: [
        ...?bar.actions,
        GuideFace(room: room),
      ],
      automaticallyImplyActions: bar.automaticallyImplyActions,
      flexibleSpace: bar.flexibleSpace,
      bottom: bar.bottom,
      elevation: bar.elevation,
      scrolledUnderElevation: bar.scrolledUnderElevation,
      notificationPredicate: bar.notificationPredicate,
      shadowColor: bar.shadowColor,
      surfaceTintColor: bar.surfaceTintColor,
      shape: bar.shape,
      backgroundColor: bar.backgroundColor,
      foregroundColor: bar.foregroundColor,
      iconTheme: bar.iconTheme,
      actionsIconTheme: bar.actionsIconTheme,
      primary: bar.primary,
      centerTitle: bar.centerTitle,
      excludeHeaderSemantics: bar.excludeHeaderSemantics,
      titleSpacing: bar.titleSpacing ?? (_hasArrow(context, bar) ? 0 : null),
      toolbarOpacity: bar.toolbarOpacity,
      bottomOpacity: bar.bottomOpacity,
      toolbarHeight: bar.toolbarHeight,
      leadingWidth: bar.leadingWidth,
      toolbarTextStyle: bar.toolbarTextStyle,
      titleTextStyle: bar.titleTextStyle,
      systemOverlayStyle: bar.systemOverlayStyle,
      forceMaterialTransparency: bar.forceMaterialTransparency,
      useDefaultSemanticsOrder: bar.useDefaultSemanticsOrder,
      clipBehavior: bar.clipBehavior,
      actionsPadding: bar.actionsPadding,
      animateColor: bar.animateColor,
    );
  }
}
