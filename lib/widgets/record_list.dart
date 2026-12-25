import 'package:flutter/material.dart';

import '../utils/responsive.dart';
import 'animated_list_item.dart';

/// Records below each other on a phone, two or three side by side where there is
/// room for them.
///
/// Rows of cards and not a grid: a grid gives every card the same height, and a
/// long name needs more.
class RecordList extends StatelessWidget {
  const RecordList({
    super.key,
    required this.count,
    required this.card,
    this.head,
    this.foot,
    this.controller,
    this.top = 8,
    this.bottom = 96,
  });

  final int count;
  final Widget Function(BuildContext context, int index) card;

  /// Scrolls away with the records: their totals, a note.
  final Widget? head;

  /// After the last one: "Show more".
  final Widget? foot;
  final ScrollController? controller;
  final double top;

  /// Room at the end for the round button of the page.
  final double bottom;

  static const double _gap = 12;

  /// In a card narrower than this there is no room left for a name.
  static const double _narrowest = 330;

  static int columnsFor(double width) =>
      ((width + _gap) / (_narrowest + _gap)).floor().clamp(1, 3);

  @override
  Widget build(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final first = head == null ? 0 : 1;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = columnsFor(box.maxWidth - 2 * side);
        final rows = (count / columns).ceil();
        return ListView.builder(
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            side,
            top,
            side,
            bottom + MediaQuery.paddingOf(context).bottom,
          ),
          itemCount: first + rows + (foot == null ? 0 : 1),
          itemBuilder: (context, position) {
            if (position < first) {
              return Padding(
                padding: const EdgeInsets.only(bottom: _gap),
                child: head,
              );
            }
            final row = position - first;
            if (row == rows) return foot;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnimatedListItem(
                index: row,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: _gap,
                  children: [
                    for (var i = row * columns; i < (row + 1) * columns; i++)
                      Expanded(
                        child: i < count
                            ? card(context, i)
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
