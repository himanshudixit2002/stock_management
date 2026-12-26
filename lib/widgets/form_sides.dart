import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/motion.dart';
import '../utils/desk.dart';
import '../utils/responsive.dart';
import 'bottom_action_bar.dart';

/// A form in two halves on a computer: what is filled in, and beside it what it
/// comes to with the button. Each scrolls by itself, so the button and the total
/// are in view however many goods there are.
///
/// On a phone and in a pane it is one column, in the order of [narrow], with
/// [button] at the bottom edge.
class FormSides extends StatelessWidget {
  const FormSides({
    super.key,
    required this.main,
    required this.side,
    this.narrow,
    this.button,
    this.sideWidth = 380,
    this.maxWidth = widest,
    this.controller,
    this.padding,
  });

  /// The page and its head stop here. Pass it to the scaffold as well.
  static const double widest = PageWidths.form;

  /// Two halves are cramped in less than this.
  static const double fits = 860;

  /// Whether a page of this width gets two halves. Ask it for what goes only
  /// into one of the two shapes, a bar with the button under the page for one.
  static bool fitsIn(BuildContext context) =>
      Desk.of(context) && MediaQuery.sizeOf(context).width >= fits;

  final List<Widget> main;
  final List<Widget> side;

  /// Everything below each other. Without it, [main] and then [side].
  final List<Widget>? narrow;

  /// The button of the form, for the one column. Two halves have theirs in [side].
  final Widget? button;
  final double sideWidth;
  final double maxWidth;
  final ScrollController? controller;

  /// Around the one column of a phone.
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final room = Responsive.horizontalPadding(context);
    if (!fitsIn(context)) {
      return FormColumn(
        controller: controller,
        padding: padding,
        button: button,
        children: narrow ?? [...main, ...side],
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                controller: controller,
                padding: EdgeInsets.fromLTRB(room, 4, 10, 32),
                children: main,
              ),
            ),
            SizedBox(
              // In a small window the goods need the room more.
              width:
                  math.min(
                    sideWidth,
                    math.max(300, MediaQuery.sizeOf(context).width * .32),
                  ) +
                  room +
                  10,
              child: ListView(
                primary: false,
                padding: EdgeInsets.fromLTRB(10, 4, room, 32),
                children: side,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A form in one column, with its [button] at the bottom edge.
///
/// On 20 of 34 forms the button stood under the last field, and on a phone nobody
/// saw it before scrolling there. It is in view from the beginning now, and stays
/// over the keyboard while somebody types, if there is room for both. On a computer
/// the edge of the window is far from the form, and the button follows the fields.
///
/// All fields are there from the beginning, also those under the edge: the button
/// can be pressed before somebody has scrolled, and what is missing must be found.
/// Use [checkForm] for that.
class FormColumn extends StatelessWidget {
  const FormColumn({
    super.key,
    required this.children,
    this.button,
    this.controller,
    this.padding,
  });

  final List<Widget> children;
  final Widget? button;
  final ScrollController? controller;
  final EdgeInsets? padding;

  /// Less than this over the button is too little to type in.
  static const double _least = 220;

  @override
  Widget build(BuildContext context) {
    final room = Responsive.horizontalPadding(context);
    final button = this.button;
    final pinned =
        button != null && (!Desk.of(context) || Desk.inPane(context));
    if (!pinned) return _fields(context, room, last: button);
    return LayoutBuilder(
      builder: (context, box) {
        final types = View.of(context).viewInsets.bottom > 0;
        // On a small phone with the keyboard open it stands after the last field.
        final hasRoom = !types || box.maxHeight - 74 >= _least;
        return Column(
          children: [
            Expanded(
              child: _fields(context, room, last: hasRoom ? null : button),
            ),
            if (hasRoom) StandsAtFoot(child: BottomActionBar(child: button)),
          ],
        );
      },
    );
  }

  Widget _fields(BuildContext context, double room, {Widget? last}) => Center(
    child: ConstrainedBox(
      constraints: BoxConstraints.expand(
        width: Responsive.formMaxWidth(context),
      ),
      child: SingleChildScrollView(
        controller: controller,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: padding ?? EdgeInsets.fromLTRB(room, 8, room, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...children,
            if (last != null) ...[const SizedBox(height: 14), last],
          ],
        ),
      ),
    ),
  );
}

/// Whether everything in [form] is right. If not, the first field that is wrong
/// comes into view with what is wrong about it: with the button always in sight,
/// it may be far above or below.
bool checkForm(GlobalKey<FormState> form) {
  final wrong = form.currentState?.validateGranularly() ?? const {};
  if (wrong.isEmpty) return form.currentState != null;
  double top(FormFieldState<Object?> field) {
    final box = field.context.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero).dy
        : double.infinity;
  }

  final first = wrong.reduce((a, b) => top(b) < top(a) ? b : a).context;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!first.mounted) return;
    Scrollable.ensureVisible(
      first,
      alignment: .2,
      duration: reduceMotion(first)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  });
  return false;
}
