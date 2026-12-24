import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../screens/ai/widgets/nova_orb.dart';

/// Something the app wants to tell, said by Nova in a speech bubble.
///
/// One sentence and at most one thing to press. Tips used to be boxes with a
/// light bulb, and were read as advertisements.
class NovaSays extends StatelessWidget {
  const NovaSays({
    super.key,
    this.title,
    required this.text,
    this.action,
    this.onClose,
    this.mood = NovaMood.idle,
  });

  final String? title;
  final String text;

  /// A button, or a row of them, under the text.
  final Widget? action;
  final VoidCallback? onClose;
  final NovaMood mood;

  @override
  Widget build(BuildContext context) => Material(
    // It also lies over the whole app, as the first hints on Home do. Without a
    // Material there, Flutter marks the words as an error: yellow lines and a
    // font from nowhere.
    type: MaterialType.transparency,
    child: _bubble(context),
  );

  Widget _bubble(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      NovaOrb(size: 46, mood: mood, showAura: false),
      const SizedBox(width: 6),
      Expanded(
        child: CustomPaint(
          painter: _BubblePainter(
            AppTheme.card(context),
            shadow: !AppTheme.isDark(context),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              12,
              onClose == null ? 16 : 4,
              action == null ? 14 : 12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (title case final title?) ...[
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                      ],
                      Text(
                        text,
                        style: TextStyle(
                          fontSize: 14.5,
                          height: 1.4,
                          color: title == null
                              ? AppTheme.textPri(context)
                              : AppTheme.textSec(context),
                        ),
                      ),
                      if (action case final action?) ...[
                        const SizedBox(height: 10),
                        action,
                      ],
                    ],
                  ),
                ),
                if (onClose case final close?)
                  IconButton(
                    tooltip: 'Close',
                    onPressed: close,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: AppTheme.iconMute(context),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// A rounded box whose lower left corner points at whoever is speaking.
class _BubblePainter extends CustomPainter {
  const _BubblePainter(this.color, {required this.shadow});

  final Color color;
  final bool shadow;

  @override
  void paint(Canvas canvas, Size size) {
    const tail = 10.0;
    final bubble = Path.combine(
      PathOperation.union,
      Path()..addRRect(
        RRect.fromLTRBR(
          tail,
          0,
          size.width,
          size.height,
          const Radius.circular(20),
        ),
      ),
      Path()
        ..moveTo(tail, size.height - 34)
        ..lineTo(0, size.height - 14)
        ..lineTo(tail + 14, size.height - 14)
        ..close(),
    );
    if (shadow) {
      canvas.drawPath(
        bubble.shift(const Offset(0, 4)),
        Paint()
          ..color = const Color(0x1407333F)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }
    canvas.drawPath(bubble, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.color != color || old.shadow != shadow;
}
