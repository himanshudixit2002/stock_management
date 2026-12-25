import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../widgets/glass_panel.dart';

/// Questions with their answers under them, for a computer. There is room to
/// read down the page, so nothing has to be opened first.
class OpenAnswers extends StatelessWidget {
  const OpenAnswers(this.items, {super.key});

  /// Each question with its answer.
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, (question, answer)) in items.indexed) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(question, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  answer,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
