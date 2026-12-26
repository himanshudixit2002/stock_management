import 'package:flutter/material.dart';

import '../config/theme.dart';
import 'glass_panel.dart';

/// One record in a list: a bill, an order, a customer, a delivery.
///
/// Who or what it is comes first and has the room, how much is on the right in
/// painted figures, and its state in one or two words below. Thirty lists had
/// thirty cards for this; now they read alike.
///
/// [leading] is the picture: `LetterBlock` for a person or a firm,
/// `ProductAvatar` for a product, `ToyBlock` for anything else.
class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.badges = const [],
    this.amount,
    this.amountColor,
    this.note,
    this.noteColor,
    this.trailing,
    this.footer,
    this.onTap,
    this.semanticLabel,
  });

  final Widget? leading;
  final String title;

  /// The facts, in one line of plain words: "3 items, 24 Dec 2026".
  final String? subtitle;

  /// Mostly one [StatusBadge]. They stand under the words, where a long one
  /// does not push the name together.
  final List<Widget> badges;

  /// Money or a count, already written out.
  final String? amount;
  final Color? amountColor;

  /// A few words under the amount: "Due ₹5,628".
  final String? note;
  final Color? noteColor;

  /// A menu button, at the very end.
  final Widget? trailing;

  /// Something as wide as the card: a bar, or buttons.
  final Widget? footer;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => GlassCard(
    onTap: onTap,
    semanticLabel: semanticLabel,
    child: Padding(
      padding: EdgeInsets.fromLTRB(14, 12, trailing == null ? 14 : 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, box) {
              final counts = amount != null || note != null;
              // Picture, name, amount and a menu do not fit side by side on the
              // smallest phones, and with big letters not even without a menu.
              // Then the amount stands under the name.
              final room =
                  box.maxWidth / MediaQuery.textScalerOf(context).scale(1);
              final under = counts && room < (trailing == null ? 250 : 320);
              return Row(
                children: [
                  if (leading case final leading?) ...[
                    leading,
                    const SizedBox(width: 12),
                  ],
                  Expanded(child: _words(context, withFigures: under)),
                  if (counts && !under) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      // The name is what people look for, so it gets the most.
                      constraints: BoxConstraints(
                        maxWidth: (box.maxWidth * .36).clamp(84, 150),
                      ),
                      child: _figures(context),
                    ),
                  ],
                  ?trailing,
                ],
              );
            },
          ),
          if (footer case final footer?) ...[
            const SizedBox(height: 10),
            footer,
          ],
        ],
      ),
    ),
  );

  Widget _words(BuildContext context, {required bool withFigures}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 15,
          height: 1.25,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPri(context),
        ),
      ),
      if (subtitle case final subtitle? when subtitle.isNotEmpty) ...[
        const SizedBox(height: 2),
        Text(
          subtitle,
          // With big letters two lines are not enough for the same words.
          maxLines: MediaQuery.textScalerOf(context).scale(10) > 12 ? 3 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            height: 1.35,
            color: AppTheme.textSec(context),
          ),
        ),
      ],
      if (badges.isNotEmpty) ...[
        const SizedBox(height: 7),
        Wrap(spacing: 6, runSpacing: 5, children: badges),
      ],
      if (withFigures) ...[
        const SizedBox(height: 6),
        _figures(context, start: true),
      ],
    ],
  );

  Widget _figures(BuildContext context, {bool start = false}) => Column(
    crossAxisAlignment: start
        ? CrossAxisAlignment.start
        : CrossAxisAlignment.end,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (amount case final amount?)
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            amount,
            style: AppTheme.display(
              16,
              height: 1.25,
              color: amountColor ?? AppTheme.textPri(context),
            ),
          ),
        ),
      if (note case final note?)
        Text(
          note,
          maxLines: 2,
          textAlign: start ? TextAlign.start : TextAlign.end,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: noteColor ?? AppTheme.textSec(context),
          ),
        ),
    ],
  );
}

/// The state of a record in a word or two, on a pale ground of its colour.
///
/// [color] may be a fixed one from a const table; at night it is lifted.
class StatusBadge extends StatelessWidget {
  const StatusBadge(this.label, {super.key, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final paint = AppTheme.adaptiveAccent(context, color);
    // On its own tint the paint alone is a shade too weak for letters of 12.
    final ink = Color.lerp(paint, AppTheme.textPri(context), .15)!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.tint(context, paint),
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12,
          height: 1.3,
          fontWeight: FontWeight.w600,
          color: ink,
        ),
      ),
    );
  }
}
