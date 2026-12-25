import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/desk.dart';
import '../utils/responsive.dart';

/// A form in two halves on a computer: what is filled in, and beside it what it
/// comes to with the button. Each scrolls by itself, so the button and the total
/// are in view however many goods there are.
///
/// On a phone and in a pane it is one column, in the order of [narrow].
class FormSides extends StatelessWidget {
  const FormSides({
    super.key,
    required this.main,
    required this.side,
    this.narrow,
    this.sideWidth = 380,
    this.maxWidth = widest,
    this.controller,
    this.padding,
  });

  /// The page and its head stop here. Pass it to the scaffold as well.
  static const double widest = 1240;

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
  final double sideWidth;
  final double maxWidth;
  final ScrollController? controller;

  /// Around the one column of a phone.
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final room = Responsive.horizontalPadding(context);
    if (!fitsIn(context)) {
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.formMaxWidth(context),
          ),
          child: ListView(
            controller: controller,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: padding ?? EdgeInsets.fromLTRB(room, 8, room, 24),
            children: narrow ?? [...main, ...side],
          ),
        ),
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
