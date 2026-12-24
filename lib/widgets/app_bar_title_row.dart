import 'package:flutter/material.dart';
import '../config/theme.dart';
import 'animations.dart';

/// The title of a page, with an optional second line.
///
/// It had an icon in front, on some pages and not on others. The title says what
/// the page is; [icon] and [color] are for callers that still pass them.
class AppBarTitleRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;

  /// Optional secondary line shown beneath the title; fades + slides in.
  final String? subtitle;

  const AppBarTitleRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final words = LayoutBuilder(
      builder: (context, box) => _fitting(context, box.maxWidth),
    );
    if (subtitle == null) return words;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        words,
        FadeSlideIn(
          child: Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontSize: 12.5,
              fontWeight: FontWeight.w400,
              color: AppTheme.textSec(context),
            ),
          ),
        ),
      ],
    );
  }

  /// A little smaller where that is enough, as for "Staff, customers and
  /// suppliers". After that it is cut and not made tiny: several callers pass
  /// text somebody typed, a customer's name for example.
  Widget _fitting(BuildContext context, double room) {
    final style = DefaultTextStyle.of(context).style;
    final whole = TextPainter(
      text: TextSpan(text: title, style: style),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final size = whole.width <= room
        ? null
        : (style.fontSize ?? 18) * (room / whole.width).clamp(.8, 1.0);
    whole.dispose();
    return Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: size == null ? null : TextStyle(fontSize: size),
    );
  }
}
