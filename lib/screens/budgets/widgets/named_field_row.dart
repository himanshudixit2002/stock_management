import 'package:flutter/material.dart';

/// Something with a picture and a name, a small field for its number, and a
/// cross to take it out again: a part of a budget, the rate of a category.
///
/// On a narrow phone, or with big letters, the field stands under the name.
/// Beside it, "Purchases" had room for three letters.
class NamedFieldRow extends StatelessWidget {
  const NamedFieldRow({
    super.key,
    required this.picture,
    required this.name,
    required this.field,
    required this.fieldWidth,
    required this.onRemove,
  });

  /// 40 wide, as the toys in a list are.
  final Widget picture;
  final String name;
  final Widget field;

  /// As wide as the field is beside the name.
  final double fieldWidth;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final left = box.maxWidth - 40 - 12 - 8 - fieldWidth - 48;
      final beside = left >= MediaQuery.textScalerOf(context).scale(92);
      final words = Text(
        name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.titleMedium,
      );
      return Row(
        children: [
          picture,
          const SizedBox(width: 12),
          Expanded(
            // The same three either way, so that the field keeps what is typed
            // in it when the phone is turned.
            child: Flex(
              direction: beside ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: beside
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.stretch,
              children: [
                if (beside) Expanded(child: words) else words,
                const SizedBox.square(dimension: 8),
                SizedBox(width: beside ? fieldWidth : null, child: field),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      );
    },
  );
}
