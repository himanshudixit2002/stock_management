import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../utils/product_look.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/brand/toys.dart';

/// The racks of a place side by side, each with its boards, counted from the
/// floor up. On a board stands the toy of what is there.
class RackMap extends StatelessWidget {
  const RackMap({
    super.key,
    required this.on,
    required this.onTap,
    this.letters,
    this.chosen = '',
  });

  /// What stands where, by the rack: `{'A3': ['Biscuits']}`.
  final Map<String, List<String>> on;
  final ValueChanged<String> onTap;

  /// Which racks to draw. All from A to Z when somebody is choosing one.
  final List<String>? letters;
  final String chosen;

  static const int boards = 6;

  static final List<String> _all = [
    for (var i = 0; i < 26; i++) String.fromCharCode(65 + i),
  ];

  /// The racks with something on them, in order.
  static List<String> used(Iterable<String> racks) => {
    for (final rack in racks)
      if (RegExp(r'^[A-Z]{1,2}\d').hasMatch(rack))
        rack.replaceAll(RegExp(r'\d'), ''),
  }.toList()..sort();

  @override
  Widget build(BuildContext context) {
    final racks = letters ?? _all;
    final letter = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.4).scale(1);
    final width = 66 * letter;
    final board = 40 * letter;
    return SizedBox(
      height: (board + 5) * boards + 36 * letter + 8,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: racks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) => SizedBox(
          width: width,
          child: Column(
            children: [
              SizedBox(
                height: 36 * letter,
                child: Center(
                  child: Text(
                    racks[i],
                    textScaler: TextScaler.linear(letter),
                    style: AppTheme.display(
                      17,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(AppTheme.radiusSM),
                child: Column(
                  children: [
                    for (var level = boards; level >= 1; level--)
                      _Board(
                        rack: '${racks[i]}$level',
                        level: level,
                        height: board,
                        letter: letter,
                        things: on['${racks[i]}$level'] ?? const [],
                        chosen: chosen == '${racks[i]}$level',
                        onTap: onTap,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.rack,
    required this.level,
    required this.height,
    required this.letter,
    required this.things,
    required this.chosen,
    required this.onTap,
  });

  final String rack;
  final int level;
  final double height;
  final double letter;
  final List<String> things;
  final bool chosen;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    final first = things.firstOrNull;
    return Semantics(
      button: true,
      selected: chosen,
      label: [
        rack,
        if (things.isEmpty) 'empty' else things.take(3).join(', '),
      ].join(', '),
      onTap: () => onTap(rack),
      excludeSemantics: true,
      child: Material(
        color: chosen ? AppTheme.cream : AppTheme.peacock,
        child: InkWell(
          key: Key('rack-$rack'),
          onTap: () => onTap(rack),
          child: Column(
            children: [
              SizedBox(
                height: height,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 6, 0),
                  child: Row(
                    children: [
                      Text(
                        '$level',
                        textScaler: TextScaler.linear(letter),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: chosen
                              ? AppTheme.toyInk
                              : things.isEmpty
                              ? AppTheme.sceneQuiet.withValues(alpha: .6)
                              : AppTheme.sceneQuiet,
                        ),
                      ),
                      const Spacer(),
                      if (first != null)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: _toy(first, height - 8),
                        ),
                    ],
                  ),
                ),
              ),
              Container(
                height: 5,
                color: chosen ? AppTheme.creamShade : AppTheme.peacockLit,
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _toy(String name, double height) {
    final look = ProductLook.named(name, category: name);
    if (look.toy case final id?) {
      final toy = toys[id]!;
      final tall = toy.width * height / toy.height > 34
          ? 34 * toy.height / toy.width
          : height;
      return ToyView(id, height: tall);
    }
    return LetterBlock(
      look.letter,
      size: height * .8,
      paint: ToyBlock.paintFor(look.paint) == AppTheme.peacock
          ? AppTheme.sky
          : look.paint,
    );
  }
}
