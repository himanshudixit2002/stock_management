import 'package:flutter/widgets.dart';

import 'responsive.dart';

/// Whether a page is on a computer, and what is around it there.
///
/// Pages ask this and not for the width of the window: beside the menu, or
/// beside an open record, a page has less than the window. The phone never sees
/// anything that starts here.
abstract final class Desk {
  /// From this width of the window the menu stays beside every page.
  static const double menuFrom = 1100;

  /// From this width it has words and not only pictures.
  static const double wordsFrom = 1360;

  static const double wideMenu = 224;
  static const double smallMenu = 68;

  /// Nova beside the page.
  static const double nova = 400;

  /// From this width of the window a page has room left with her beside it.
  static const double novaFrom = 1360;

  /// From this width the menu keeps its words then too.
  static const double wordsWithNovaFrom = 1720;

  /// A list and an open record fit side by side in a page of this width.
  static const double paneFrom = 1040;

  static double paneWidth(double page) => (page * .42).clamp(440, 620);

  /// From this width beside the menu, which is a window of 1,920, a list opens its
  /// first record by itself: a third of that window stood empty.
  static const double firstOpenFrom = 1640;

  static bool of(BuildContext context) =>
      DeskScope.maybeOf(context)?.menu ?? Responsive.isDesktop(context);

  /// What the person has in front of them, for "it is safe on this phone".
  static String device(BuildContext context) =>
      of(context) ? 'computer' : 'phone';

  /// Whether the menu is beside this page, so the page needs none of its own.
  static bool hasMenu(BuildContext context) =>
      DeskScope.maybeOf(context)?.menu ?? false;

  /// Whether somebody is writing in a text field right now, and in which.
  static BuildContext? get writingIn {
    final field = FocusManager.instance.primaryFocus?.context;
    return field != null &&
            (field.widget is EditableText ||
                field.findAncestorWidgetOfExactType<EditableText>() != null)
        ? field
        : null;
  }

  /// Whether this page is open beside a list.
  static bool inPane(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneScope>() != null;
}

/// Put around the pages by `DeskShell`.
class DeskScope extends InheritedWidget {
  const DeskScope({super.key, required this.menu, required super.child});

  final bool menu;

  static DeskScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DeskScope>();

  @override
  bool updateShouldNotify(DeskScope old) => old.menu != menu;
}

/// Put around a record that is open beside its list.
class PaneScope extends InheritedWidget {
  const PaneScope({super.key, required this.close, required super.child});

  /// Null for a pane that is always there.
  final VoidCallback? close;

  static PaneScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneScope>();

  @override
  bool updateShouldNotify(PaneScope old) => false;
}

/// Put around the first page of a pane. It closes with a cross; the ones after
/// it have an arrow back.
class PaneFirstPage extends InheritedWidget {
  const PaneFirstPage({super.key, required super.child});

  static bool isHere(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PaneFirstPage>() != null;

  @override
  bool updateShouldNotify(PaneFirstPage old) => false;
}
