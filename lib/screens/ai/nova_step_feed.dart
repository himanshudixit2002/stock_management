import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../../models/nova_step.dart';

/// The steps of the turn in progress, revealed one at a time.
///
/// Most answers are computed in a few milliseconds, so every step lands in the
/// same frame and nobody sees the thinking at all. The feed spaces them out just
/// enough to be read as a sequence, and never holds an answer back for longer
/// than [maxHold]. An answer that genuinely took a while has already shown its
/// steps, so it is not held at all.
class NovaStepFeed extends ChangeNotifier {
  NovaStepFeed({
    this.pace = const Duration(milliseconds: 110),
    this.maxHold = const Duration(milliseconds: 600),
  });

  final Duration pace;
  final Duration maxHold;

  /// Set from the platform's reduced-motion preference: no spacing at all.
  bool instant = false;

  final List<NovaStep> _shown = [];
  final Queue<NovaStep> _waiting = Queue();
  Timer? _timer;
  Completer<void>? _settling;
  bool _hasSteps = false;

  /// How long the steps waiting now have already been held back.
  Duration _held = Duration.zero;

  List<NovaStep> get steps => List.unmodifiable(_shown);

  /// Whether every step received so far is on screen.
  bool get isSettled => _waiting.isEmpty;

  /// Completes once every step received so far is on screen.
  Future<void> get settled {
    if (isSettled) return Future.value();
    return (_settling ??= Completer<void>()).future;
  }

  void add(NovaStep step) {
    if (!_hasSteps) {
      // Real steps replace the plain status lines sent alongside them for
      // older clients.
      _hasSteps = true;
      _shown.clear();
    }
    _waiting.add(step);
    if (instant) {
      while (_waiting.isNotEmpty) {
        _show(_waiting.removeFirst());
      }
      _finishSettling();
      notifyListeners();
    } else if (_timer == null) {
      _next();
    }
  }

  /// A status line from a backend that does not send steps.
  void addStatus(String message) {
    if (_hasSteps) return;
    if (_shown.isNotEmpty) {
      if (_shown.last.label == message) return;
      final last = _shown.removeLast();
      _shown.add(NovaStep(id: last.id, label: last.label));
    }
    _shown.add(
      NovaStep(id: 'status${_shown.length}', label: message, active: true),
    );
    notifyListeners();
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    _held = Duration.zero;
    _waiting.clear();
    _shown.clear();
    _hasSteps = false;
    _finishSettling();
    notifyListeners();
  }

  void _next() {
    _timer = null;
    if (_waiting.isEmpty) {
      _held = Duration.zero;
      return;
    }
    // A long queue moves faster, so the whole of it still fits in [maxHold].
    final share = (maxHold - _held) ~/ _waiting.length;
    final step = _waiting.removeFirst();
    final isNew = _show(step);
    if (_waiting.isEmpty) _finishSettling();
    notifyListeners();
    // Finishing a step already on screen is not something new to read.
    final gap = isNew ? (share < pace ? share : pace) : Duration.zero;
    _held += gap;
    _timer = Timer(gap, _next);
  }

  bool _show(NovaStep step) {
    final at = _shown.indexWhere((s) => s.id == step.id);
    if (at == -1) {
      _shown.add(step);
      return true;
    }
    _shown[at] = step;
    return false;
  }

  void _finishSettling() {
    final settling = _settling;
    _settling = null;
    if (settling != null && !settling.isCompleted) settling.complete();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _finishSettling();
    super.dispose();
  }
}
