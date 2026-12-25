import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import 'pos_ui.dart';
import 'product_panel.dart' show PosKeyCap;

/// The keys that run the counter without a mouse.
class PosHelp extends StatelessWidget {
  const PosHelp({super.key});

  static const _keys = <(List<String>, String)>[
    (['Type or scan'], 'Find a product from anywhere on the screen'),
    (['Enter'], 'Add the first match'),
    (['3*'], 'Put a number first to add many, like 3*milk'),
    (['F2'], 'Go to search'),
    (['F4'], 'Choose the customer'),
    (['Up', 'Down'], 'Move through the bill'),
    (['+', '-'], 'One more or one less'),
    (['Del'], 'Remove the item'),
    (['F8'], 'Finish this bill later'),
    (['Shift', 'F8'], 'Bills to finish'),
    (['F9'], 'Pay, then finish the sale'),
    (['Esc'], 'Clear the search or close a panel'),
  ];

  @override
  Widget build(BuildContext context) => PosPanel(
    title: 'Keyboard shortcuts',
    child: Column(
      children: [
        for (final (keys, does) in _keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                SizedBox(
                  width: 118,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final key in keys)
                        PosKeyCap(key, color: AppTheme.textSec(context)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    does,
                    style: TextStyle(
                      fontSize: 14,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
