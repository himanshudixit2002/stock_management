import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../widgets/empty_state_widget.dart' show EmptyStateWidget;
import '../widgets/floating_bottom_nav.dart' show FloatingBottomNav;
import '../widgets/shimmer_loading.dart' show ShimmerLoading;
import 'guide_parts.dart';
import 'target.dart';

/// Something on the screen that a guide can point at.
class Seen {
  Seen._(this._eyes, this._element, this.words, {required this.canPress});

  final Eyes _eyes;
  final Element _element;

  /// What stands on it.
  final String words;

  /// It can be pressed or written in. Otherwise it is only there to be read.
  final bool canPress;

  /// False once its page has gone, or has been built anew without it.
  bool get isThere => _element.mounted && Eyes._isDrawn(_element);

  Rect get rect => _eyes._rectOf(_element);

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

/// Everything there is to see, gathered in one walk through the page.
class _Sight {
  _Sight(this.roots) {
    void walk(Element e) {
      final widget = e.widget;
      switch (widget) {
        case Offstage(offstage: true):
        case Visibility(visible: false):
        case TickerMode(enabled: false):
          return;
        case Text(:final data, :final textSpan):
          _say(e, data ?? textSpan?.toPlainText());
        case Tooltip(:final message, :final richMessage):
          _say(e, message ?? richMessage?.toPlainText());
        case SnackBar():
        case FloatingBottomNav():
          low.add(e);
        case AutocompleteHighlightedOption():
          choices.add(e);
        case ShimmerLoading() || ProgressIndicator(value: null):
          isLoading = true;
        case EmptyStateWidget():
          isEmpty = true;
        case GuideMark(when: true, :final part):
          (byKey[part] ??= []).add(e);
        default:
      }
      if (widget.key case final ValueKey key) (byKey[key] ??= []).add(e);
      if (Eyes._isPressable(widget)) press.add(e);
      if (e is StatefulElement && e.state is ScrollableState) {
        lists.add(e.state as ScrollableState);
      }
      e.visitChildElements(walk);
    }

    roots.forEach(walk);
  }

  final List<Element> roots;

  /// What can be read, as it is written and as it is compared.
  final List<(Element, String, String)> words = [];
  final Map<Key, List<Element>> byKey = {};
  final List<Element> press = [], low = [], choices = [];
  final List<ScrollableState> lists = [];

  /// Something still turns or shimmers.
  bool isLoading = false;

  /// "Nobody owes you."
  bool isEmpty = false;

  void _say(Element e, String? said) {
    if (said != null && said.trim().isNotEmpty) {
      words.add((e, said.trim(), Eyes._plain(said)));
    }
  }
}

/// Finds things in the running app by the words on them, as a person does.
class Eyes {
  Eyes(this.roots, {this.ground});

  /// Where to look: the page on top, then the menu beside it.
  final Iterable<Element> Function() roots;

  /// The whole app without Chiku. His own words may lie over what he looks for, and
  /// do not hide it from him. Every place is measured on it: over it may be a strip.
  final RenderBox? Function()? ground;

  RenderBox? get _ground => switch (ground?.call()) {
    final app? when app.attached && app.hasSize => app,
    _ => null,
  };

  Rect _rectOf(Element e) {
    final box = e.renderObject! as RenderBox;
    return MatrixUtils.transformRect(
      box.getTransformTo(_ground),
      Offset.zero & box.size,
    );
  }

  /// Between two pictures nothing changes, so it is gathered once for each.
  _Sight? _sight;
  _Sight get _now {
    if (_sight case final sight? when sight.roots.every((e) => e.mounted)) {
      return sight;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _sight = null);
    return _sight = _Sight([...roots()]);
  }

  /// What [target] means now. Only what a finger can reach: not what lies under
  /// a sheet, on the page below, or further down.
  Seen? find(Target target) =>
      _all(target).where((seen) => _inReach(seen, whole: false)).firstOrNull;

  /// The page waits for what belongs on it.
  bool get isLoading => _now.isLoading;

  /// It says that there is nothing on it.
  bool get isEmpty => _now.isEmpty;

  /// The same, and brings it into view first. A page that shows it already stands
  /// still. [goesOn] is asked while it goes through a long list.
  Future<Seen?> bring(
    Target target, {
    Duration ride = Duration.zero,
    bool Function()? goesOn,
  }) async {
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
        if (!list.hasPixels || !(goesOn?.call() ?? true)) return null;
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

  /// The list that opened under a box to write in, with what was found.
  Rect? get found {
    Rect? list;
    void walk(Element e) {
      if (list != null) return;
      if (e.widget is Material && _isDrawn(e)) {
        list = _rectOf(e);
        return;
      }
      e.visitChildElements(walk);
    }

    _now.choices.firstOrNull?.visitChildElements(walk);
    return list;
  }

  /// The upper edge of what stands at the lower end of the page and has to stay free:
  /// a message with its "Undo", or the bar with the tabs.
  double? get foot => [
    for (final e in _now.low)
      if (_isDrawn(e)) _rectOf(e).top,
  ].fold(null, (top, at) => math.min(top ?? at, at));

  /// Everything a finger can press now, but for what [but] is and stands on. A whole
  /// page that takes taps is none of it.
  List<Rect> free({Rect? but}) => {
    for (final e in _now.press)
      if (e.mounted && _isDrawn(e))
        if (_rectOf(e) case final rect
            when rect.height < 170 &&
                !(but?.inflate(2).contains(rect.center) ?? false) &&
                !(but != null && rect.contains(but.center)) &&
                _inReach(Seen._(this, e, '', canPress: true), whole: false))
          rect,
  }.toList();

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

  static bool _isDrawn(Element e) {
    final box = e.renderObject;
    return box is RenderBox && box.attached && box.hasSize;
  }

  Iterable<Seen> _byWords(
    bool Function(String said) isIt, {
    bool orUnder = false,
  }) {
    final found = <Seen>[];
    for (final (e, said, plain) in _now.words) {
      if (!isIt(plain) || !e.mounted || !_isDrawn(e)) continue;
      final on = _pressable(e);
      if (!found.any((s) => identical(s._element, on ?? e))) {
        found.add(Seen._(this, on ?? e, said, canPress: on != null));
      }
    }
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
    for (final e in _now.press) {
      if (!e.mounted || !_isDrawn(e)) continue;
      final r = _rectOf(e);
      final below = r.top >= from.top - 4 && r.top <= from.bottom + 90;
      final besides = r.left <= from.right && r.right >= from.left;
      final far = (r.top - from.top).abs() + (r.left - from.left).abs() * .3;
      if (below && besides && r.height < 160 && far < nearest - .5) {
        nearest = far;
        best = Seen._(this, e, label.words, canPress: true);
      }
    }
    return best;
  }

  Iterable<Seen> _byKey(Key key) => [
    for (final e in _now.byKey[key] ?? const <Element>[])
      if (e.mounted && _isDrawn(e))
        Seen._(this, e, _wordsIn(e), canPress: true),
  ];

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
    final isHere = _now.press.any((e) => identical(e, box));
    return [if (isHere && _isDrawn(box)) Seen._(this, box, '', canPress: true)];
  }

  /// Whether a finger can get at it. With [whole] all of it has to be in view.
  bool _inReach(Seen seen, {required bool whole}) {
    final e = seen._element;
    if (!e.mounted || !_isDrawn(e)) return false;
    final view = View.maybeOf(e);
    if (view == null) return false;
    // The keyboard lies over the lower end.
    final ratio = view.devicePixelRatio, full = view.physicalSize / ratio;
    final app = _ground, over = app?.localToGlobal(Offset.zero).dy ?? 0;
    final end = full.height - view.viewInsets.bottom / ratio - over;
    final screen = Rect.fromLTRB(
      0,
      0,
      app?.size.width ?? full.width,
      math.min(app?.size.height ?? end, end),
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
    if (_ground case final app?) {
      hit = BoxHitTestResult();
      app.hitTest(hit as BoxHitTestResult, position: at);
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
    for (final list in _now.lists) {
      if (!list.mounted) continue;
      final at = list.position;
      if (at.axis == Axis.vertical &&
          at.hasContentDimensions &&
          at.maxScrollExtent > at.minScrollExtent &&
          at.viewportDimension > (longest?.viewportDimension ?? 0)) {
        longest = at;
      }
    }
    return longest;
  }
}
