import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../widgets/floating_bottom_nav.dart' show FloatingBottomNav;
import 'guide_parts.dart';
import 'target.dart';

/// Something on the screen that a guide can point at.
class Seen {
  Seen._(this._element, this.words, {required this.canPress});

  final Element _element;

  /// What stands on it.
  final String words;

  /// It can be pressed or written in. Otherwise it is only there to be read.
  final bool canPress;

  /// False once its page has gone, or has been built anew without it.
  bool get isThere => _element.mounted && Eyes._isDrawn(_element);

  Rect get rect => _rectOf(_element.renderObject! as RenderBox);

  bool get hasCursor {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at is! Element || !at.mounted) return false;
    if (identical(at, _element)) return true;
    var isIn = false;
    at.visitAncestorElements((up) => !(isIn = identical(up, _element)));
    return isIn;
  }

  /// What somebody has written in it. Without a box to write in, all the words that
  /// stand there: a number that was tapped in on a pad.
  String get written {
    String? text;
    final words = <String>[];
    void walk(Element e) {
      if (text != null) return;
      switch (e.widget) {
        case final EditableText field:
          text = field.controller.text;
          return;
        case final Text said:
          words.add(said.data ?? said.textSpan?.toPlainText() ?? '');
        default:
      }
      e.visitChildElements(walk);
    }

    walk(_element);
    return text ?? words.join(' ');
  }
}

Rect _rectOf(RenderBox box) =>
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);

/// Finds things in the running app by the words on them, as a person does.
class Eyes {
  const Eyes(this.roots, {this.ground});

  /// Where to look: the page on top, then the menu beside it.
  final Iterable<Element> Function() roots;

  /// The whole app without Chiku. His own words may lie over what he looks for, and
  /// do not hide it from him.
  final RenderBox? Function()? ground;

  /// What [target] means now. Only what a finger can reach: not what lies under
  /// a sheet, on the page below, or further down.
  Seen? find(Target target) =>
      _all(target).where((seen) => _inReach(seen, whole: false)).firstOrNull;

  /// The same, and brings it into view first. A page that shows it already stands
  /// still.
  Future<Seen?> bring(Target target, {Duration ride = Duration.zero}) async {
    final here = find(target);
    if (here != null && _inReach(here, whole: true)) return here;
    var found = _all(target).firstOrNull;
    if (found == null) {
      // A long list draws only what is near. Down to its end, and then from the
      // top.
      final list = _longest();
      if (list == null) return null;
      final start = list.pixels;
      var turned = false;
      while (found == null) {
        if (list.pixels >= list.maxScrollExtent - .5 && !turned) {
          turned = true;
          list.jumpTo(list.minScrollExtent);
        } else if (turned && list.pixels >= start) {
          list.jumpTo(start.clamp(0, list.maxScrollExtent));
          return null;
        } else {
          final next = list.pixels + list.viewportDimension * .8;
          list.jumpTo(next.clamp(0, list.maxScrollExtent));
        }
        await WidgetsBinding.instance.endOfFrame;
        if (!list.hasPixels) return null;
        found = _all(target).firstOrNull;
      }
    }
    if (!_inReach(found, whole: true) && found._element.mounted) {
      await Scrollable.ensureVisible(
        found._element,
        alignment: .4,
        duration: ride,
        curve: Curves.easeOutCubic,
      );
      await WidgetsBinding.instance.endOfFrame;
    }
    return find(target);
  }

  /// The upper edge of what stands at the lower end of the page and has to stay free:
  /// a message with its "Undo", or the bar with the tabs.
  double? get foot {
    double? top;
    _walk((e) {
      if (e.widget is! SnackBar && e.widget is! FloatingBottomNav) return true;
      if (_isDrawn(e)) {
        final at = _rectOf(e.renderObject! as RenderBox).top;
        top = math.min(top ?? at, at);
      }
      return false;
    });
    return top;
  }

  /// Whether [target] is on the page at all, also further down, where no finger can
  /// reach it yet.
  bool has(Target target) => _all(target).any((seen) => seen.isThere);

  /// Where the thing with [key] is drawn, also when something lies over it.
  Rect? placeOf(Key key) => _byKey(key).firstOrNull?.rect;

  Iterable<Seen> _all(Target target) => switch (target) {
    WordsTarget(:final words) => _byWords(
      (said) => said == _plain(words),
      orUnder: true,
    ),
    StartTarget(:final words) => _byWords(
      (said) => said.startsWith(_plain(words)),
    ),
    PatternTarget(:final pattern) => _byWords(
      RegExp(pattern, caseSensitive: false).hasMatch,
    ),
    KeyTarget(:final key) => _byKey(key),
    CursorTarget(:final butNot) => _cursor(butNot),
    AnyTarget(:final targets) => targets.expand(_all),
  };

  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[*…]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Goes through everything that is drawn. [visit] says whether to go on inside.
  void _walk(bool Function(Element e) visit) {
    void walk(Element e) {
      switch (e.widget) {
        case Offstage(offstage: true):
        case Visibility(visible: false):
        case TickerMode(enabled: false):
          return;
        default:
      }
      if (visit(e)) e.visitChildElements(walk);
    }

    roots().forEach(walk);
  }

  static bool _isDrawn(Element e) {
    final box = e.renderObject;
    return box is RenderBox && box.attached && box.hasSize;
  }

  Iterable<Seen> _byWords(
    bool Function(String said) isIt, {
    bool orUnder = false,
  }) {
    final found = <Seen>[];
    _walk((e) {
      final said = switch (e.widget) {
        final Text w => w.data ?? w.textSpan?.toPlainText(),
        final Tooltip w => w.message ?? w.richMessage?.toPlainText(),
        _ => null,
      };
      if (said != null && _isDrawn(e) && isIt(_plain(said))) {
        final on = _pressable(e);
        if (!found.any((s) => identical(s._element, on ?? e))) {
          found.add(Seen._(on ?? e, said.trim(), canPress: on != null));
        }
      }
      return true;
    });
    // What can be pressed comes before a heading with the same words.
    final press = found.where((s) => s.canPress);
    final read = [
      for (final seen in found)
        if (!seen.canPress) (orUnder ? _under(seen) : null) ?? seen,
    ];
    return <Seen>{...press, ...read.where((s) => s.canPress), ...read};
  }

  static bool _isPressable(Widget w) => switch (w) {
    TextField() || InputDecorator() || Switch() => true,
    final ButtonStyleButton b => b.enabled,
    FloatingActionButton() => true,
    final InkResponse i => i.onTap != null,
    final GestureDetector g => g.onTap != null || g.onTapDown != null,
    _ => false,
  };

  /// What the words of [e] stand on. Beyond a list, a form or a page it is not one
  /// thing any more.
  static Element? _pressable(Element e) {
    if (_isPressable(e.widget)) return e;
    Element? hit;
    e.visitAncestorElements((up) {
      if (up.widget is Scrollable ||
          up.widget is Scaffold ||
          up.widget is Form) {
        return false;
      }
      if (_isPressable(up.widget) && _isDrawn(up)) hit = up;
      return hit == null;
    });
    return hit;
  }

  /// A label often stands above the box it names. Then it is the nearest thing
  /// below it, in the same column.
  Seen? _under(Seen label) {
    final from = label.rect;
    Seen? best;
    var nearest = double.infinity;
    _walk((e) {
      if (!_isPressable(e.widget) || !_isDrawn(e)) return true;
      final r = _rectOf(e.renderObject! as RenderBox);
      final below = r.top >= from.top - 4 && r.top <= from.bottom + 90;
      final besides = r.left <= from.right && r.right >= from.left;
      final far = (r.top - from.top).abs() + (r.left - from.left).abs() * .3;
      if (below && besides && r.height < 160 && far < nearest - .5) {
        nearest = far;
        best = Seen._(e, label.words, canPress: true);
      }
      return true;
    });
    return best;
  }

  Iterable<Seen> _byKey(Key key) {
    final found = <Seen>[];
    _walk((e) {
      final isIt = switch (e.widget) {
        final GuideMark mark => mark.when && mark.part == key,
        final w => w.key == key,
      };
      if (!isIt || !_isDrawn(e)) return true;
      found.add(Seen._(e, _wordsIn(e), canPress: true));
      return false;
    });
    return found;
  }

  static String _wordsIn(Element e) {
    String? first;
    void walk(Element e) {
      if (first != null) return;
      if (e.widget case final Text w) {
        first = w.data ?? w.textSpan?.toPlainText();
        return;
      }
      e.visitChildElements(walk);
    }

    walk(e);
    return first ?? '';
  }

  Iterable<Seen> _cursor(Key? butNot) {
    final at = FocusManager.instance.primaryFocus?.context;
    if (at is! Element) return const [];
    Element? field = at.widget is TextField ? at : null;
    var isOther = false;
    at.visitAncestorElements((up) {
      if (up.widget is TextField) field ??= up;
      if (butNot != null && up.widget.key == butNot) isOther = true;
      return up.widget is! Scaffold;
    });
    final box = field;
    if (box == null || isOther || box.widget.key == butNot && butNot != null) {
      return const [];
    }
    var isHere = false;
    _walk((e) {
      if (identical(e, box)) isHere = true;
      return !isHere;
    });
    return [if (isHere && _isDrawn(box)) Seen._(box, '', canPress: true)];
  }

  /// Whether a finger can get at it. With [whole] all of it has to be in view.
  bool _inReach(Seen seen, {required bool whole}) {
    final e = seen._element;
    if (!e.mounted || !_isDrawn(e)) return false;
    final view = View.maybeOf(e);
    if (view == null) return false;
    // The keyboard lies over the lower end.
    final ratio = view.devicePixelRatio, full = view.physicalSize / ratio;
    final screen = Rect.fromLTRB(
      0,
      0,
      full.width,
      full.height - view.viewInsets.bottom / ratio,
    );
    final rect = seen.rect;
    if (rect.isEmpty) return false;
    if (whole &&
        (rect.top < screen.top - 1 ||
            rect.bottom > screen.bottom + 1 &&
                rect.height < screen.height * .8)) {
      return false;
    }
    final part = rect.intersect(screen);
    if (part.width < 1 || part.height < math.min(12, rect.height)) return false;
    // The bar at the top may lie over its upper edge.
    if (whole &&
        rect.height > 24 &&
        rect.height < screen.height * .8 &&
        !_isOnTop(
          e.renderObject!,
          Offset(part.center.dx, part.top + 5),
          view.viewId,
        )) {
      return false;
    }
    // Its middle may be a gap between two of its children.
    return [
      part.center,
      Alignment.centerLeft.withinRect(part.deflate(part.shortestSide * .2)),
      Alignment.centerRight.withinRect(part.deflate(part.shortestSide * .2)),
    ].any((at) => _isOnTop(e.renderObject!, at, view.viewId));
  }

  bool _isOnTop(RenderObject it, Offset at, int view) {
    final HitTestResult hit;
    if (ground?.call() case final app? when app.attached && app.hasSize) {
      hit = BoxHitTestResult();
      app.hitTest(hit as BoxHitTestResult, position: app.globalToLocal(at));
    } else {
      hit = HitTestResult();
      WidgetsBinding.instance.hitTestInView(hit, at, view);
    }
    final top = hit.path.map((h) => h.target).whereType<RenderObject>();
    if (top.isEmpty) return false;
    // On it, or on something in it.
    for (RenderObject? up = top.first; up != null; up = up.parent) {
      if (identical(up, it)) return true;
    }
    // On something it is a part of: then nothing lies over it.
    for (RenderObject? up = it; up != null; up = up.parent) {
      if (identical(up, top.first)) return true;
    }
    return false;
  }

  /// The list a person would scroll: the tallest that can be.
  ScrollPosition? _longest() {
    ScrollPosition? longest;
    _walk((e) {
      if (e is StatefulElement && e.state is ScrollableState) {
        final at = (e.state as ScrollableState).position;
        if (at.axis == Axis.vertical &&
            at.hasContentDimensions &&
            at.maxScrollExtent > at.minScrollExtent &&
            at.viewportDimension > (longest?.viewportDimension ?? 0)) {
          longest = at;
        }
      }
      return true;
    });
    return longest;
  }
}
