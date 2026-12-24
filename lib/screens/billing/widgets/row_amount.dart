import 'package:flutter/material.dart';

/// The amount at the end of a row.
///
/// It gets at most a [share] of the screen, and is drawn smaller when that is
/// not enough. Cut off it would be no amount, and at its full size a big one
/// left the words before it a column one letter wide.
class RowAmount extends StatelessWidget {
  const RowAmount(
    this.text, {
    super.key,
    required this.style,
    this.share = .36,
  });

  /// Already written out, with the shop's symbol.
  final String text;
  final TextStyle style;

  /// A third where a picture and a name stand before it, half after a word or
  /// two such as "Already paid".
  final double share;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.sizeOf(context).width * share,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      child: Text(text, maxLines: 1, style: style),
    ),
  );
}
