import 'dart:async';

import 'package:flutter/foundation.dart';

/// How many changes made here have not reached the server yet.
///
/// With no internet a save does not fail, it waits. The change is on this
/// device already, and the database sends it by itself once the line is back,
/// even after the app was closed in between. Somebody who is answering
/// questions must not be made to wait with it: the setup talk used to stand
/// still after the first answer, with every button dead and nothing said.
class UnsentChanges extends ValueNotifier<int> {
  UnsentChanges._() : super(0);

  static final UnsentChanges instance = UnsentChanges._();

  /// Enough for a slow line, and too short to look stuck.
  static const Duration patience = Duration(seconds: 4);

  /// While others are waiting, the next one will too.
  static const Duration _shortly = Duration(milliseconds: 500);

  /// True once [save] is saved, or kept here and on its way. False when it was
  /// refused.
  ///
  /// [refused] is told when that turns out only later, after this said true.
  /// The provider has put the old value back by then.
  Future<bool> keep(Future<bool> save, {VoidCallback? refused}) {
    final answer = Completer<bool>();
    final timer = Timer(value > 0 ? _shortly : patience, () {
      value++;
      answer.complete(true);
    });
    unawaited(
      save.catchError((Object _) => false).then((saved) {
        if (timer.isActive) {
          timer.cancel();
          answer.complete(saved);
          return;
        }
        value--;
        if (!saved) refused?.call();
      }),
    );
    return answer.future;
  }

  @visibleForTesting
  void reset() => value = 0;
}
