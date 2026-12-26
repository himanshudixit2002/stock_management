import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/platform_person_model.dart';
import 'package:stock_management/screens/super_admin/console_data.dart';
import 'package:stock_management/services/platform_api.dart';

void main() {
  group('Live', () {
    test('what did not load says so, and can be asked for again', () async {
      var asked = 0;
      final live = Live<int>(
        () => ++asked == 1 ? Stream.error(StateError('x')) : Stream.value(7),
        fallback: 'Could not load it.',
      );
      expect(live.loading, isTrue);
      live.start();
      await pumpEventQueue();
      expect(live.loading, isFalse);
      expect(live.error, 'Could not load it.');
      expect(live.value, isNull);

      // A page that starts it once more gets another try too.
      live.start();
      await pumpEventQueue();
      expect(live.value, 7);
      expect(live.error, isNull);
      live.start();
      expect(asked, 2, reason: 'It goes on, so nobody asks again.');
      live.dispose();
    });

    test('what came stays there when the stream breaks', () async {
      final source = StreamController<int>();
      final live = Live<int>(() => source.stream, fallback: 'Gone.')..start();
      source.add(3);
      await pumpEventQueue();
      source.addError(StateError('broken'));
      await pumpEventQueue();
      expect(live.value, 3);
      expect(live.error, 'Gone.');
      live.dispose();
    });
  });

  group('Asked', () {
    test('is asked once, however many pages want it', () async {
      var asked = 0;
      final answer = Completer<int>();
      final one = Asked<int>(() {
        asked++;
        return answer.future;
      }, fallback: 'No.');
      unawaited(one.start());
      unawaited(one.start());
      expect(one.asking, isTrue);
      expect(asked, 1);
      answer.complete(5);
      await pumpEventQueue();
      expect(one.value, 5);
      expect(one.asking, isFalse);
      expect(one.at, isNotNull);
      await one.start();
      expect(asked, 1);
      one.dispose();
    });

    test('what changed while it was asked is asked for once more', () async {
      final answers = <Completer<int>>[];
      final one = Asked<int>(() {
        answers.add(Completer());
        return answers.last.future;
      }, fallback: 'No.');
      unawaited(one.again());
      var told = 0;
      // Three changes, one after the other, while the first answer is on its way.
      for (var i = 0; i < 3; i++) {
        unawaited(one.again().then((_) => told = one.value ?? 0));
      }
      expect(answers, hasLength(1));
      answers.first.complete(1);
      await pumpEventQueue();
      expect(answers, hasLength(2));
      expect(told, 0, reason: 'The first answer does not know of them.');
      answers.last.complete(2);
      await pumpEventQueue();
      expect(answers, hasLength(2));
      expect((one.value, told), (2, 2));
      one.dispose();
    });

    test('one that did not work can be asked again', () async {
      var asked = 0;
      final one = Asked<int>(
        () async => ++asked == 1 ? throw StateError('x') : 7,
        fallback: 'No.',
      );
      await one.start();
      expect(one.error, 'No.');
      await one.start();
      expect((one.value, one.error), (7, null));
      one.dispose();
    });

    test('a page that is gone does not hear the answer', () async {
      final answer = Completer<int>();
      final one = Asked<int>(() => answer.future, fallback: 'No.');
      unawaited(one.again());
      one.dispose();
      answer.complete(1);
      await pumpEventQueue();
      // Nothing was thrown.
    });
  });

  group('People', () {
    late StreamController<List<Map<String, dynamic>>> records;
    late List<Completer<AllAccounts>> answers;
    late People people;

    setUp(() {
      records = StreamController();
      answers = [];
      people = People(
        Live(() => records.stream, fallback: 'No records.'),
        Live(
          () => Stream.value([
            {'id': 'u1', 'level': 'look'},
            {'id': 'u2'},
          ]),
          fallback: '',
        ),
        () {
          answers.add(Completer());
          return answers.last.future;
        },
      )..start();
    });

    tearDown(() => people.dispose());

    Map<String, dynamic> record(
      String uid, {
      String open = '',
      List<String> says = const [],
      DateTime? app,
    }) => {
      'id': uid,
      'name': uid,
      'email': '$uid@s.test',
      'companyId': open,
      'companyMemberships': [
        for (final id in says) {'companyId': id, 'roleId': 'staff'},
      ],
      if (app != null) 'app': {'at': Timestamp.fromDate(app)},
    };

    Future<void> haveRecords(List<Map<String, dynamic>> all) async {
      records.add(all);
      await pumpEventQueue();
    }

    Future<void> haveAccounts(
      List<SignInAccount> all, {
      Set<String> owners = const {},
    }) async {
      answers.last.complete(AllAccounts(all, owners: owners));
      await pumpEventQueue();
    }

    test('the records come first, and then the accounts to them', () async {
      await pumpEventQueue();
      expect(answers, isEmpty);
      expect(people.loading, isTrue);

      await haveRecords([record('u1'), record('u3')]);
      expect(answers, hasLength(1));
      expect([for (final p in people.all) p.uid], ['u1', 'u3']);
      // On its way, so nobody has none yet.
      expect(people.isKnown, isFalse);
      expect(people.hasNoAccount(people['u3']!), isFalse);
      expect(people.knowsAccountOf(people['u3']!), isFalse);

      await haveAccounts(const [SignInAccount(uid: 'u1')], owners: {'u1'});
      expect(people.isKnown, isTrue);
      expect(people.hasNoAccount(people['u1']!), isFalse);
      expect(people.hasNoAccount(people['u3']!), isTrue);
      expect(people.ownsPlatform('u1'), isTrue);
      expect(people.ownsPlatform('u3'), isFalse);
    });

    test(
      'whoever signs up meanwhile has an account soon, and not none',
      () async {
        await haveRecords([record('u1')]);
        await haveAccounts(const [SignInAccount(uid: 'u1')]);

        await haveRecords([record('u1'), record('new')]);
        expect(answers, hasLength(2), reason: 'They were not known by then.');
        expect(people.hasNoAccount(people['new']!), isFalse);
        await haveAccounts(const [
          SignInAccount(uid: 'u1'),
          SignInAccount(uid: 'new'),
        ]);
        expect(people['new']?.account, isNotNull);

        // One that is really missing is asked for once, and then it is said.
        await haveRecords([record('u1'), record('new'), record('u3')]);
        expect(answers, hasLength(3));
        await haveAccounts(const [
          SignInAccount(uid: 'u1'),
          SignInAccount(uid: 'new'),
        ]);
        expect(people.hasNoAccount(people['u3']!), isTrue);
        await haveRecords([record('u1'), record('new'), record('u3')]);
        expect(answers, hasLength(3));
      },
    );

    test('without the server nobody is said to have no account', () async {
      await haveRecords([record('u1')]);
      answers.last.completeError(StateError('x'));
      await pumpEventQueue();
      expect(people.accounts.error, isNotNull);
      expect(people.isKnown, isFalse);
      expect(people.hasNoAccount(people['u1']!), isFalse);
      // It is not asked over and over by itself.
      await haveRecords([record('u1'), record('u3')]);
      expect(answers, hasLength(1));
    });

    test('an account without a record is there too', () async {
      await haveRecords([]);
      await haveAccounts(const [SignInAccount(uid: 'lost', email: 'l@s.test')]);
      expect(people.all.single.hasRecord, isFalse);
      expect(people.all.single.name, 'l@s.test');
    });

    test('who runs the platform, and what they may', () async {
      await pumpEventQueue();
      expect(people.levelOf('u1'), 'look');
      // From before there were levels.
      expect(people.levelOf('u2'), 'full');
      expect(people.levelOf('u3'), isNull);
    });

    test('when a company was last used: by whoever has it open', () async {
      final now = DateTime(2026, 12, 26, 12);
      DateTime ago(int days) => now.subtract(Duration(days: days));
      const c1 = CompanyModel(id: 'c1', adminUid: 'boss');
      const c2 = CompanyModel(id: 'c2');
      const c3 = CompanyModel(id: 'c3');
      expect(people.lastUsed(c1), (isKnown: false, at: null));

      await haveRecords([
        record('boss', open: 'c9'),
        record('u1', open: 'c1'),
        // Only says so.
        record('u2', says: ['c1', 'c2']),
        record('u3', open: 'c3', app: ago(1)),
      ]);
      expect(people.lastUsed(c1), (isKnown: false, at: null));
      expect(people.lastUsed(c3), (isKnown: false, at: ago(1)));

      await haveAccounts([
        SignInAccount(uid: 'boss', seenAt: ago(4)),
        SignInAccount(uid: 'u1', seenAt: ago(9)),
        SignInAccount(uid: 'u2', seenAt: now),
        SignInAccount(uid: 'u3', seenAt: ago(30)),
      ]);
      expect(people.lastUsed(c1), (isKnown: true, at: ago(4)));
      expect(people.lastUsed(c2), (isKnown: true, at: null));
      expect(people.lastUsed(c3), (isKnown: true, at: ago(1)));
    });
  });
}
