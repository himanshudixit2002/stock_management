import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../config/theme.dart';
import '../../../utils/currency.dart';

/// The notes a shop finds in its drawer, the biggest first. Coins are counted as
/// one amount.
List<int> notesOf(String symbol) => switch (symbol.trim()) {
  r'$' || '€' || '£' => const [100, 50, 20, 10, 5],
  _ => const [500, 200, 100, 50, 20, 10],
};

/// What stands in a pad for all coins together.
const int coins = 1;

double padTotal(Map<int, int> pad) =>
    pad.entries.fold(0, (sum, note) => sum + note.key * note.value.toDouble());

/// Counts the drawer note by note, by touching the notes.
///
/// They have their own colours, as in the hand: whoever cannot read the number
/// knows the note.
class NotesPad extends StatefulWidget {
  const NotesPad({
    super.key,
    required this.symbol,
    required this.pad,
    required this.onChanged,
  });

  final String symbol;
  final Map<int, int> pad;
  final ValueChanged<Map<int, int>> onChanged;

  @override
  State<NotesPad> createState() => _NotesPadState();
}

class _NotesPadState extends State<NotesPad> {
  late final List<int> _notes = notesOf(widget.symbol);
  late final Map<int, TextEditingController> _fields = {
    for (final note in [..._notes, coins])
      note: TextEditingController(
        text: (widget.pad[note] ?? 0) == 0 ? '' : '${widget.pad[note]}',
      ),
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  int _count(int note) => int.tryParse(_fields[note]!.text) ?? 0;

  void _tell() => widget.onChanged({
    for (final note in _fields.keys)
      if (_count(note) > 0) note: _count(note),
  });

  void _add(int note, int by) {
    HapticFeedback.selectionClick();
    final count = math.max(0, _count(note) + by);
    final text = count == 0 ? '' : '$count';
    setState(
      () => _fields[note]!.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
    );
    _tell();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final note in _notes) _note(context, note),
      const SizedBox(height: 6),
      Row(
        children: [
          const _Coins(),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Coins in all',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          SizedBox(
            width: 104,
            child: _field(
              context,
              coins,
              label: 'Coins in all',
              prefix: widget.symbol,
            ),
          ),
        ],
      ),
    ],
  );

  Widget _note(BuildContext context, int note) {
    final count = _count(note);
    final name = Money.short(widget.symbol, note);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: '$name note, one more',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _add(note, 1),
              child: SizedBox(
                width: 74,
                height: 46,
                child: CustomPaint(
                  painter: _NotePainter(
                    worth: note,
                    pile: math.min(count, 5),
                    color: _colorOf(note, _notes.indexOf(note)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          _step(context, Icons.remove_rounded, '$name, one less', () {
            _add(note, -1);
          }, count > 0),
          SizedBox(width: 50, child: _field(context, note, label: name)),
          _step(context, Icons.add_rounded, '$name, one more', () {
            _add(note, 1);
          }, true),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                count == 0 ? '' : Money.short(widget.symbol, note * count),
                maxLines: 1,
                style: AppTheme.display(
                  15.5,
                  weight: FontWeight.w700,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(
    BuildContext context,
    IconData icon,
    String label,
    VoidCallback onTap,
    bool can,
  ) => IconButton(
    tooltip: label,
    onPressed: can ? onTap : null,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    icon: Icon(icon, size: 24),
    color: AppTheme.primary(context),
  );

  Widget _field(
    BuildContext context,
    int note, {
    required String label,
    String? prefix,
  }) => Semantics(
    label: label,
    child: TextField(
      key: Key('pad-$note'),
      controller: _fields[note],
      keyboardType: TextInputType.number,
      textAlign: TextAlign.center,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(note == coins ? 6 : 4),
      ],
      style: AppTheme.display(
        18,
        weight: FontWeight.w700,
        color: AppTheme.textPri(context),
      ),
      decoration: InputDecoration(
        isDense: true,
        hintText: '0',
        prefixText: prefix,
        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      ),
      onChanged: (_) {
        setState(() {});
        _tell();
      },
    ),
  );

  /// The colours of the notes in India. Other notes take them in turn.
  static Color _colorOf(int note, int place) => switch (note) {
    500 => const Color(0xFFB4B6A6),
    200 => const Color(0xFFF6C453),
    100 => const Color(0xFFBDB2DD),
    50 => const Color(0xFF7FD0E4),
    20 => const Color(0xFFD0D86B),
    10 => const Color(0xFFC99B79),
    _ => const [
      Color(0xFF9FCBB0),
      Color(0xFFF6C453),
      Color(0xFFBDB2DD),
      Color(0xFF7FD0E4),
      Color(0xFFC99B79),
    ][place % 5],
  };
}

/// A toy note, and as many edges under it as notes were counted, up to a small
/// wad.
class _NotePainter extends CustomPainter {
  const _NotePainter({
    required this.worth,
    required this.pile,
    required this.color,
  });

  final int worth;
  final int pile;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const edge = 2.2;
    final face = Size(size.width - 6, 34);
    final under = Paint()..color = Color.lerp(color, Colors.black, .28)!;
    final line = Paint()
      ..color = Color.lerp(color, Colors.black, .12)!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    RRect at(double dy) =>
        RRect.fromRectAndRadius(Offset(0, dy) & face, const Radius.circular(5));
    final layers = math.max(1, pile);
    final top = (size.height - face.height - (layers - 1) * edge) / 2;
    for (var i = layers - 1; i > 0; i--) {
      canvas
        ..drawRRect(at(top + i * edge + 1), under)
        ..drawRRect(at(top + i * edge), Paint()..color = color)
        ..drawRRect(at(top + i * edge), line);
    }
    canvas.drawRRect(at(top + 1.6), under);
    canvas.drawRRect(at(top), Paint()..color = color);
    final pale = Paint()..color = Color.lerp(color, Colors.white, .42)!;
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(4, top + 4, face.width - 8, face.height - 8),
          const Radius.circular(3),
        ),
        pale,
      )
      ..drawCircle(
        Offset(face.width - 16, top + face.height / 2),
        7.5,
        Paint()..color = color,
      );
    final text = TextPainter(
      text: TextSpan(
        text: '$worth',
        style: AppTheme.display(17, color: AppTheme.toyInk),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(canvas, Offset(9, top + (face.height - text.height) / 2));
    text.dispose();
  }

  @override
  bool shouldRepaint(_NotePainter old) =>
      old.pile != pile || old.worth != worth || old.color != color;
}

class _Coins extends StatelessWidget {
  const _Coins();

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: CustomPaint(size: Size(68, 40), painter: _CoinsPainter()),
  );
}

class _CoinsPainter extends CustomPainter {
  const _CoinsPainter();

  @override
  void paint(Canvas canvas, Size size) {
    void coin(double x, double y, double r, Color color) {
      canvas
        ..drawCircle(
          Offset(x, y + 2),
          r,
          Paint()..color = Color.lerp(color, Colors.black, .3)!,
        )
        ..drawCircle(Offset(x, y), r, Paint()..color = color)
        ..drawCircle(
          Offset(x, y),
          r * .62,
          Paint()..color = Color.lerp(color, Colors.white, .35)!,
        );
    }

    coin(16, 22, 13, const Color(0xFFB9C0C4));
    coin(36, 17, 13, const Color(0xFFE2B65B));
    coin(50, 25, 10, const Color(0xFFC6CCCF));
  }

  @override
  bool shouldRepaint(_CoinsPainter old) => false;
}
