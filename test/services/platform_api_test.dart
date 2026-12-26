import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:stock_management/services/platform_api.dart';

/// What the server was asked, and what it says to it.
class _Server {
  final List<http.Request> asked = [];
  http.Response Function(http.Request request) answer = (_) =>
      http.Response('{}', 200);

  late final api = PlatformApi(
    client: MockClient((request) async {
      asked.add(request);
      return answer(request);
    }),
    idToken: () async => 'the-pass',
  );

  Map<String, dynamic> get lastBody =>
      jsonDecode(asked.last.body) as Map<String, dynamic>;
}

http.Response _json(Object? body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  late _Server server;
  setUp(() => server = _Server());

  test('every call brings the pass of whoever asks', () async {
    server.answer = (_) => _json({'admin': true, 'level': 'look'});
    final standing = await server.api.standing();
    expect(standing.admin, isTrue);
    expect(standing.level, 'look');
    expect(server.asked.single.headers['Authorization'], 'Bearer the-pass');
    expect(server.asked.single.url.path, '/api/platform/me');
    expect(server.asked.single.method, 'GET');
  });

  test('nobody signed in asks nothing', () async {
    final api = PlatformApi(
      client: MockClient((_) async => fail('It was asked.')),
      idToken: () async => null,
    );
    await expectLater(
      api.accounts(),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'signed_out'),
      ),
    );
  });

  test('what the server says when it refuses is said as it is', () async {
    server.answer = (_) => _json({
      'detail': {'error': 'is_owner', 'message': 'They own Asha Stores.'},
    }, 400);
    await expectLater(
      server.api.deletePerson('u1'),
      throwsA(
        isA<PlatformException>()
            .having((e) => e.message, 'message', 'They own Asha Stores.')
            .having((e) => e.code, 'code', 'is_owner'),
      ),
    );
  });

  test('it said no without a reason: too long, or not written right', () async {
    // What a check of the form alone says is a list, and no words for people.
    server.answer = (_) => _json({
      'detail': [
        {
          'loc': ['body', 'name'],
          'msg': 'String should have at most 120 characters',
        },
      ],
    }, 422);
    await expectLater(
      server.api.renameCompany('c1', 'A' * 200),
      throwsA(
        isA<PlatformException>()
            .having((e) => e.code, 'code', 'bad_request')
            .having((e) => e.message, 'message', contains('too long')),
      ),
    );
    // One that has words says them.
    server.answer = (_) => _json({
      'detail': {'error': 'bad_request', 'message': 'The name is too long.'},
    }, 422);
    await expectLater(
      server.api.renameCompany('c1', 'A' * 200),
      throwsA(
        isA<PlatformException>().having(
          (e) => e.message,
          'message',
          'The name is too long.',
        ),
      ),
    );
  });

  test('a server from before the control room is told apart', () async {
    server.answer = (_) => _json({'detail': 'Not Found'}, 404);
    await expectLater(
      server.api.checkup(),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'old_server'),
      ),
    );
  });

  test('no internet, a page of a proxy, a server that fell over', () async {
    for (final answer in [
      (http.Request _) => throw http.ClientException('no route'),
      (http.Request _) => http.Response('<html>Sign in to WiFi</html>', 200),
      (http.Request _) => http.Response('oops', 500),
    ]) {
      server.answer = answer;
      await expectLater(
        server.api.accounts(),
        throwsA(
          isA<PlatformException>().having((e) => e.code, 'code', 'offline'),
        ),
      );
    }
  });

  test('accounts come as short rows', () async {
    server.answer = (_) => _json({
      'accounts': [
        ['u1', 'a@b.test', 'Asha', false, true, 1000, 2000, 3000],
        ['u2', '', '', true, false, 1000, null, null],
        // Half a row is nobody.
        ['u3'],
      ],
      'owners': ['u1'],
    });
    final said = await server.api.accounts();
    final accounts = said.all;
    expect([for (final a in accounts) a.uid], ['u1', 'u2']);
    expect(accounts.first.verified, isTrue);
    expect(accounts.first.seenAt, DateTime.fromMillisecondsSinceEpoch(3000));
    expect(accounts.last.blocked, isTrue);
    expect(accounts.last.seenAt, isNull);
    expect(said.owners, {'u1'});

    // A server that does not say it yet.
    server.answer = (_) => _json({'accounts': <Object>[]});
    expect((await server.api.accounts()).owners, isEmpty);
  });

  test('only what is another is sent', () async {
    await server.api.editPerson('u1', phone: '');
    // Empty is a change: the number goes away.
    expect(server.lastBody, {'uid': 'u1', 'phone': ''});
  });

  test('erasing asks again until nothing is left, and adds up', () async {
    var step = 0;
    server.answer = (_) => _json(
      ++step < 3
          ? {
              'done': false,
              'gone': {'products': 400, 'people': step == 1 ? 2 : 0},
            }
          : {
              'done': true,
              'gone': {'invoices': 7},
            },
    );
    final heard = <int>[];
    await server.api.eraseCompany(
      'c1',
      withAccounts: true,
      onProgress: (gone) =>
          heard.add(gone.values.fold(0, (sum, count) => sum + count)),
    );
    expect(server.asked, hasLength(3));
    expect(server.lastBody, {'company_id': 'c1', 'accounts': true});
    expect(heard, [402, 802, 809]);
  });

  test('a new company brings the ready jobs, as the app has them', () async {
    server.answer = (_) =>
        _json({'id': 'c9', 'uid': 'u9', 'link': 'L', 'account': 'new'});
    final made = await server.api.newCompany(
      id: 'c9',
      name: 'Nayi',
      email: 'n@b.test',
      trialDays: 14,
      afterPlanId: 'starter',
      settings: const {'hiddenFeatures': <String>[]},
    );
    expect((made.id, made.owner.uid, made.owner.link), ('c9', 'u9', 'L'));
    final body = server.lastBody;
    expect(body['id'], 'c9');
    expect(body['plan'], {
      'planId': 'max',
      'trialDays': 14,
      'afterPlanId': 'starter',
      'note': '',
    });
    expect(
      [for (final role in body['roles'] as List) (role as Map)['id']],
      ['owner', 'admin', 'manager', 'staff', 'viewer'],
    );
    expect((body['roles'] as List).first['permissions'], isNotEmpty);
  });

  test('how somebody gets in, in every way the server can say it', () async {
    for (final (said, link, was) in [
      ('new', 'L', AccountWas.fresh),
      ('new', '', AccountWas.fresh),
      ('new_password', 'L', AccountWas.unproved),
      ('known', '', AccountWas.known),
      // One that does not say it yet.
      (null, 'L', AccountWas.fresh),
      (null, '', AccountWas.known),
    ]) {
      server.answer = (_) =>
          _json({'uid': 'u9', 'link': link, 'account': ?said});
      final made = await server.api.newPerson(name: 'Neha', email: 'n@b.test');
      expect((made.was, made.link), (was, link), reason: '$said, "$link"');
    }
  });

  test('a level goes by the id, and never by an email', () async {
    await server.api.setLevel('u1', full: false);
    expect(server.asked.last.url.path, '/api/platform/admins/level');
    expect(server.lastBody, {'uid': 'u1', 'level': 'look'});
  });

  test('a month of AI, and one that knows nothing', () async {
    server.answer = (_) => _json({
      'month': '202611',
      'total': 12.5,
      'calls': 40,
      'devices': 3,
      'companies': [
        {'id': 'c1', 'rupees': 12.5, 'calls': 40},
      ],
      'people': <Object>[],
      'usual': {'deviceRupees': 100, 'personRupees': 300},
      'voice': {'chars': 9, 'limit': 10},
    });
    final month = await server.api.aiMonth('202611');
    expect(server.asked.last.url.queryParameters, {'month': '202611'});
    expect(month.total, 12.5);
    expect(month.companies.single.rupees, 12.5);
    expect(month.usualPerson, 300);
    expect(month.voiceLimit, 10);

    server.answer = (_) => _json(<String, Object?>{});
    final empty = await server.api.aiMonth();
    expect(server.asked.last.url.queryParameters, isEmpty);
    expect(empty.total, 0);
    expect(empty.companies, isEmpty);
  });

  test('a new password is one of three things', () async {
    server.answer = (_) => _json({'digits': '471902'});
    final made = await server.api.newPassword('k1', how: PasswordWay.temporary);
    expect(server.lastBody, {'uid': 'k1', 'how': 'temporary'});
    expect((made.link, made.password, made.digits), ('', '', '471902'));
  });

  test('a repair says for how many it was done', () async {
    server.answer = (_) => _json({'done': 2});
    final sum = await server.api.repair('same_code', ['a', 'b']);
    expect((sum.done, sum.records), (2, 0));
    expect(sum.left, isEmpty);
    expect(server.lastBody, {
      'what': 'same_code',
      'ids': ['a', 'b'],
    });
  });

  test('a repair goes on with what is left, and adds up', () async {
    final rounds = [
      {
        'done': 1,
        'records': 400,
        'left': ['b'],
      },
      // Nobody is done in this one, but it went on.
      {
        'done': 0,
        'records': 400,
        'left': ['b'],
      },
      {'done': 1, 'records': 7, 'left': <String>[]},
    ];
    server.answer = (_) => _json(rounds[server.asked.length - 1]);
    final heard = <int>[];
    final sum = await server.api.repair('half_erased', [
      'a',
      'b',
    ], onProgress: (now) => heard.add(now.records));
    expect((sum.done, sum.records), (2, 807));
    expect(sum.left, isEmpty);
    expect(heard, [400, 800, 807]);
    expect(server.asked, hasLength(3));
    expect(server.lastBody['ids'], ['b']);
  });

  test('a repair that brings nothing stops', () async {
    server.answer = (_) => _json({
      'done': 0,
      'records': 0,
      'left': ['a'],
    });
    final sum = await server.api.repair('leftovers', ['a']);
    expect(sum.done, 0);
    expect(sum.left, ['a']);
    expect(server.asked, hasLength(1));
  });
}
