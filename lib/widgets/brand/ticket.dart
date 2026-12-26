import 'package:flutter/material.dart';

import '../../config/theme.dart';

/// A paper ticket, as from a fair: a stub with a picture, a line to tear along with a
/// notch at each end, and beside it what stands on the ticket.
///
/// It is the invitation to open a shop here, on the page where somebody hands it in and
/// in super admin where it is given out. Cream in both themes, as all toys are, so what
/// lies on it is written in [AppTheme.toyInk].
class Ticket extends StatelessWidget {
  const Ticket({
    super.key,
    required this.child,
    this.icon = Icons.confirmation_number_rounded,
    this.edge,
    this.height = 68,
  });

  final Widget child;
  final IconData icon;

  /// The line around it. A stronger one is for when somebody types on it, or when it
  /// does not count.
  final Color? edge;

  /// At least so high.
  final double height;

  static const double _stub = 58;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _TicketPainter(
      edge: edge ?? AppTheme.toyInk.withValues(alpha: 0.16),
    ),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Row(
        children: [
          SizedBox(
            width: _stub,
            child: Icon(icon, size: 26, color: AppTheme.peacock),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
              child: child,
            ),
          ),
        ],
      ),
    ),
  );
}

class _TicketPainter extends CustomPainter {
  const _TicketPainter({required this.edge});

  final Color edge;

  static const double _notch = 7;

  @override
  void paint(Canvas canvas, Size size) {
    const x = Ticket._stub;
    final paper = Path.combine(
      PathOperation.difference,
      Path()..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          const Radius.circular(AppTheme.radiusMD),
        ),
      ),
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(x, 0), radius: _notch))
        ..addOval(
          Rect.fromCircle(center: Offset(x, size.height), radius: _notch),
        ),
    );
    canvas.drawPath(paper, Paint()..color = AppTheme.cream);
    final tear = Paint()
      ..color = AppTheme.toyInk.withValues(alpha: 0.28)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var y = _notch + 6; y < size.height - _notch - 5; y += 9) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 3.5), tear);
    }
    canvas.drawPath(
      paper,
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(_TicketPainter old) => old.edge != edge;
}
