import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../widgets/khata/khata_paper.dart' show KhataPaint;

/// "To Sharma ji" on the paper. A tap chooses somebody else.
class BillWhoLine extends StatelessWidget {
  const BillWhoLine({
    super.key,
    required this.name,
    required this.line,
    this.asks = false,
    this.onTap,
  });

  /// Empty for somebody who only came in.
  final String name;

  /// Nobody has said yet who it is.
  final bool asks;
  final String line;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        key: const Key('bill-who-line'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
            child: Row(
              children: [
                const Text(
                  'To',
                  style: TextStyle(fontSize: 14, color: KhataPaint.quiet),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isNotEmpty
                            ? name
                            : asks
                            ? '. . . . . . . . . .'
                            : 'somebody who came in',
                        semanticsLabel: asks ? 'Who buys?' : null,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: name.isEmpty
                            ? const TextStyle(
                                fontSize: 15,
                                color: KhataPaint.quiet,
                              )
                            : AppTheme.display(
                                18,
                                weight: FontWeight.w700,
                                color: KhataPaint.pen,
                                height: 1.2,
                              ),
                      ),
                      if (line.isNotEmpty)
                        Text(
                          line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: KhataPaint.quiet,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onTap != null)
                  const Icon(
                    Icons.expand_more_rounded,
                    size: 22,
                    color: KhataPaint.quiet,
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
