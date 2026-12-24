import 'package:flutter/material.dart';

/// Two fields side by side, or one below the other where half the width is too
/// little for their names: on a small phone, or with big letters.
///
/// The same two stand there either way, so one can go on typing when the phone
/// is turned.
class FieldPair extends StatelessWidget {
  const FieldPair(this.first, this.second, {super.key, this.room = 320});

  final Widget first;
  final Widget second;

  /// The width they need beside each other, with ordinary letters.
  final double room;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 12.0;
      final beside =
          box.maxWidth >= MediaQuery.textScalerOf(context).scale(room);
      final width = beside
          ? ((box.maxWidth - gap) / 2).floorToDouble()
          : box.maxWidth;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          SizedBox(width: width, child: first),
          SizedBox(width: width, child: second),
        ],
      );
    },
  );
}
