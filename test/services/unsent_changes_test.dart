import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/services/unsent_changes.dart';

void main() {
  final unsent = UnsentChanges.instance;
  setUp(unsent.reset);

  test('a save that answers is what it says, and nothing is left behind', () {
    fakeAsync((time) {
      final said = <bool>[];
      unsent.keep(Future.value(true)).then(said.add);
      unsent.keep(Future.value(false)).then(said.add);
      unsent.keep(Future.error('no')).then(said.add);
      time.flushMicrotasks();
      expect(said, [true, false, false]);
      expect(unsent.value, 0);
      expect(time.pendingTimers, isEmpty);
    });
  });

  test('with no internet nobody waits for ever, and the next one hardly', () {
    fakeAsync((time) {
      final first = Completer<bool>();
      final second = Completer<bool>();
      final said = <String>[];
      unsent.keep(first.future).then((ok) => said.add('first $ok'));
      time.elapse(const Duration(seconds: 3));
      expect(said, isEmpty);
      time.elapse(const Duration(seconds: 2));
      expect(said, ['first true']);
      expect(unsent.value, 1);

      unsent.keep(second.future).then((ok) => said.add('second $ok'));
      time.elapse(const Duration(seconds: 1));
      expect(said, ['first true', 'second true']);
      expect(unsent.value, 2);

      // The line is back.
      first.complete(true);
      second.complete(true);
      time.flushMicrotasks();
      expect(unsent.value, 0);
    });
  });

  test('one that is refused after all is told', () {
    fakeAsync((time) {
      final late = Completer<bool>();
      var refused = 0;
      unsent.keep(late.future, refused: () => refused++);
      time.elapse(UnsentChanges.patience);
      expect(refused, 0);
      late.complete(false);
      time.flushMicrotasks();
      expect(refused, 1);
      expect(unsent.value, 0);
    });
  });
}
