import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/khata_words.dart';
import 'khata_paper.dart';

/// The small paper one gets for money: how much, what it was before, what is left.
class KhataSlip extends StatelessWidget {
  const KhataSlip({
    super.key,
    required this.receipt,
    required this.symbol,
    this.shop = '',
    this.isWaiting = false,
    this.isNew = false,
    this.showWhere = false,
  });

  final ReceiptModel receipt;
  final String symbol;
  final String shop;

  /// Still on this device.
  final bool isWaiting;

  /// It was written a moment ago: a stamp comes down now, not before.
  final bool isNew;

  /// With the bills it paid.
  final bool showWhere;

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final supplier = r.side == KhataSide.supplier;
    String money(double v) => Money.short(symbol, v);
    final struck = !r.stands;
    final back = r.kind == ReceiptKind.givenBack;

    Widget line(
      String words,
      String amount, {
      bool strong = false,
      Color color = KhataPaint.ink,
      bool cross = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: 10,
        children: [
          Expanded(
            flex: 4,
            child: Text(
              words,
              style: TextStyle(
                fontSize: strong ? 15 : 13.5,
                height: 1.3,
                fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
                color: strong ? KhataPaint.ink : KhataPaint.quiet,
              ),
            ),
          ),
          Expanded(
            flex: 5,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                amount,
                style:
                    (strong
                            ? AppTheme.display(24, color: color)
                            : TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                fontFeatures: AppTheme.tabular,
                                color: color,
                              ))
                        .copyWith(
                          decoration: cross ? TextDecoration.lineThrough : null,
                          decorationColor: KhataPaint.cross,
                          decorationThickness: 2,
                        ),
              ),
            ),
          ),
        ],
      ),
    );

    final ways = {for (final w in r.ways) wayName(w.method)}.join(' and ');
    final clear = r.owedAfter.abs() < 0.005 && !back && !struck;
    final paper = Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shop.trim().isNotEmpty)
            Text(
              shop.trim(),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.display(17, color: KhataPaint.ink),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 10),
            child: Text(
              '${r.partyName}, ${AppDates.of('d MMM y, h:mm a').format(r.date)}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: KhataPaint.quiet),
            ),
          ),
          const _Perforation(),
          const SizedBox(height: 8),
          line(
            back
                ? (supplier ? 'They gave back' : 'Given back')
                : (supplier ? 'Paid' : 'Got'),
            money(r.amount),
            strong: true,
            color: KhataPaint.got,
            cross: struck,
          ),
          if (ways.isNotEmpty) line('How', ways),
          if (r.usedKept >= 0.005)
            line('Given before, used now', money(r.usedKept)),
          if (r.letGo >= 0.005) line('Let go', money(r.letGo)),
          if (!back) ...[
            line('It was', _balance(r.owedBefore, money)),
            line(
              r.owedAfter < -0.005
                  ? (supplier ? 'They hold for you' : 'Kept for later')
                  : 'Left now',
              money(r.owedAfter.abs()),
              strong: true,
            ),
          ],
          if (showWhere) ..._where(line, money),
          if (r.takenByName.isNotEmpty || r.note.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (r.takenByName.isNotEmpty) 'By ${r.takenByName}',
                if (r.note.isNotEmpty) r.note,
              ].join('. '),
              style: const TextStyle(fontSize: 12.5, color: KhataPaint.quiet),
            ),
          ],
          if (struck) ...[
            const SizedBox(height: 10),
            Text(
              r.state == ReceiptState.bounced
                  ? 'The cheque came back. This does not count.'
                  : [
                          'Taken back',
                          if (r.stateByName.isNotEmpty) 'by ${r.stateByName}',
                          if (r.stateAt != null) 'on ${shortDay(r.stateAt!)}',
                        ].join(' ') +
                        (r.why.isEmpty ? '' : '. ${r.why}'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: KhataPaint.cross,
              ),
            ),
          ],
          if (isWaiting) ...[
            const SizedBox(height: 10),
            const Text(
              'No internet. This is safe on this phone and is sent by itself.',
              style: TextStyle(fontSize: 12.5, color: KhataPaint.quiet),
            ),
          ],
          // Room for the stamp. It lay across the amount.
          if (clear) const SizedBox(height: 34),
        ],
      ),
    );
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: CustomPaint(
          painter: const _TornPaper(),
          child: clear
              ? Stack(
                  children: [
                    paper,
                    Positioned(
                      right: 22,
                      bottom: 18,
                      child: ClearStamp(pressed: isNew),
                    ),
                  ],
                )
              : paper,
        ),
      ),
    );
  }

  static String _balance(double owed, String Function(double) money) =>
      owed < -0.005 ? '${money(-owed)} kept' : money(owed);

  List<Widget> _where(
    Widget Function(String, String) line,
    String Function(double) money,
  ) {
    final parts = [
      for (final p in receipt.spread)
        (p.isOld ? 'Old balance' : 'Bill ${p.number}', p.paid),
      if (receipt.kept >= 0.005)
        (
          receipt.keepFor.isEmpty ? 'Kept for later' : 'Kept for what is aside',
          receipt.kept,
        ),
    ];
    if (parts.length < 2 && receipt.kind != ReceiptKind.used) return const [];
    return [
      const SizedBox(height: 8),
      const _Perforation(),
      const SizedBox(height: 8),
      for (final (words, amount) in parts) line(words, money(amount)),
    ];
  }
}

class _Perforation extends StatelessWidget {
  const _Perforation();

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 1),
    painter: const _Dashes(),
  );
}

class _Dashes extends CustomPainter {
  const _Dashes();

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = const Color(0xFFB9C4CC);
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 4, 1), pen);
    }
  }

  @override
  bool shouldRepaint(_Dashes old) => false;
}

/// White paper from the roll, torn off along the bottom.
class _TornPaper extends CustomPainter {
  const _TornPaper();

  @override
  void paint(Canvas canvas, Size size) {
    const tooth = 9.0;
    final n = math.max(1, (size.width / tooth).round());
    final w = size.width / n;
    final path = Path()..lineTo(size.width, 0);
    path.lineTo(size.width, size.height - 6);
    for (var i = n; i > 0; i--) {
      path
        ..lineTo(w * (i - .5), size.height)
        ..lineTo(w * (i - 1), size.height - 6);
    }
    path.close();
    canvas
      ..drawPath(
        path.shift(const Offset(0, 1.5)),
        Paint()..color = const Color(0x26000000),
      )
      ..drawPath(path, Paint()..color = const Color(0xFFFFFEFB));
  }

  @override
  bool shouldRepaint(_TornPaper old) => false;
}
