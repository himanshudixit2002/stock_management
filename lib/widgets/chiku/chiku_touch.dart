import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'chiku.dart';
import 'chiku_drawing.dart';
import 'chiku_pose.dart';

enum _Part { nose, head, belly, tail }

/// Lets people stroke, tickle and poke him, wherever he stands.
///
/// It lies over the whole page and takes only the touches that are on him.
class ChikuTouch extends LeafRenderObjectWidget {
  const ChikuTouch(this.him, {super.key, this.isOn = true});

  final Chiku him;
  final bool isOn;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTouch(him, isOn);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderTouch)
      .._him = him
      .._isOn = isOn;
  }
}

class _RenderTouch extends RenderBox {
  _RenderTouch(this._him, this._isOn);

  Chiku _him;
  bool _isOn;

  Offset? _from;
  _Part? _on;
  double _stroked = 0;

  /// When, in the seconds he has lived.
  final List<double> _pokes = [];

  @override
  bool get sizedByParent => true;
  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => _isOn && _partAt(position) != null;

  _Part? _partAt(Offset at) {
    final him = _him, p = him.pose;
    if (him.walking) return null;
    final x = (at.dx - him.at.dx) / (him.size * him.flip);
    final y = (at.dy - him.at.dy) / him.size;
    // His nose is small, and a finger is not.
    final nose = math.max(15.0, 11 / him.size);
    final dx = x - p[B.yaw] * 20 - p[B.hx];
    final dy = y + 104 - p[B.hy] - p[B.pitch] * 11;
    if (dx * dx + dy * dy < nose * nose) return _Part.nose;
    if (math.pow(x / 68, 2) + math.pow((y + 120) / 68, 2) < 1) {
      return _Part.head;
    }
    if (math.pow(x / 42, 2) + math.pow((y + 36) / 44, 2) < 1) {
      return _Part.belly;
    }
    final tail = tailNodes(p, null);
    for (var i = 1; i < tail.length ~/ 3; i++) {
      final far = Offset(x - tail[i * 3], y - tail[i * 3 + 1]).distance;
      if (far < tail[i * 3 + 2] * .75 + 6) return _Part.tail;
    }
    return null;
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    switch (event) {
      case PointerDownEvent():
        _from = event.localPosition;
        _on = _partAt(event.localPosition);
        _stroked = 0;
      case PointerMoveEvent() when _from != null:
        _stroked += event.localDelta.distance;
        final face = _on == _Part.head || _on == _Part.nose;
        if (face && _stroked > 14 && _him.move != Move.pet) {
          _him.play(Move.pet);
          unawaited(HapticFeedback.selectionClick());
        }
      case PointerUpEvent() when _from != null:
        _him.move == Move.pet
            ? _him.play(_stroked > 260 ? Move.love : Move.yes)
            : _poke(_on);
        _from = null;
      case PointerCancelEvent():
        if (_him.move == Move.pet) _him.stop();
        _from = null;
      default:
    }
  }

  void _poke(_Part? part) {
    final now = _him.time;
    unawaited(HapticFeedback.selectionClick());
    _pokes
      ..removeWhere((t) => now - t > 2.8)
      ..add(now);
    if (_pokes.length > 5) {
      _pokes.clear();
      _him.play(Move.pout);
      return;
    }
    _him.play(switch (part) {
      _Part.nose => Move.boop,
      _Part.belly => Move.tickle,
      _Part.tail => Move.tailhug,
      _ => _pokes.length > 2 ? Move.hug : Move.giggle,
    });
  }

  @override
  void paint(PaintingContext context, Offset offset) {}
}
