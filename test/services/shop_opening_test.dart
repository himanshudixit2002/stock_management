import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/invitation_model.dart';
import 'package:stock_management/services/shop_opening.dart';
import 'package:stock_management/utils/person_key.dart';

void main() {
  late FakeFirebaseFirestore db;
  late ShopOpening opening;

  setUp(() {
    db = FakeFirebaseFirestore();
    opening = ShopOpening(firestore: db);
  });

  Future<void> invite(String code, [Map<String, Object?> more = const {}]) =>
      db.doc('invitations/$code').set({
        'name': 'Sharma Kirana',
        'places': 1,
        'used': 0,
        'until': null,
        'stopped': false,
        ...more,
      });

  Future<void> says(Map<String, Object?> config) =>
      db.doc('publicConfig/platform').set(config);

  Matcher refuses(String words) =>
      throwsA(predicate((e) => '$e'.contains(words), 'says "$words"'));

  group('who may open a shop', () {
    test('before anybody has said so, only with an invitation', () async {
      await invite('KX7M2QPA');
      await expectLater(opening.start(), refuses('by invitation now'));
      await expectLater(
        opening.start(invitation: 'hello'),
        refuses('8 letters and digits'),
      );
      await expectLater(
        opening.start(invitation: 'KX7M2QPB'),
        refuses('do not know this invitation'),
      );
      // However it was typed, and also as the whole link.
      for (final typed in [
        'KX7M2QPA',
        ' kx7m 2qpa ',
        'KX7M-2QPA',
        'https://smartshelfkart.com/app?invite=KX7M2QPA',
      ]) {
        final start = await opening.start(invitation: typed);
        expect(start.invitation, 'KX7M2QPA', reason: typed);
        expect(start.plan['planId'], 'max');
      }
    });

    test('one that is used, too old or taken back says which', () async {
      final yesterday = DateTime.now().subtract(const Duration(days: 1));
      for (final (more, words) in [
        ({'used': 1}, 'was used already'),
        ({'places': 5, 'used': 5}, 'All places of this invitation are taken'),
        ({'until': Timestamp.fromDate(yesterday)}, 'is too old'),
        ({'stopped': true}, 'does not count any more'),
      ]) {
        await invite('KX7M2QPA', more);
        await expectLater(
          opening.start(invitation: 'KX7M2QPA'),
          refuses(words),
        );
      }
    });

    test('whoever has a shop here needs none for the next one', () async {
      await db.doc('companies/c1').set({'adminUid': 'asha'});
      await db.doc('companies/c2').set({
        'adminUid': 'ravi',
        'status': 'suspended',
      });
      for (final (uid, open) in [
        ('asha', 'c1'),
        ('helper', 'c1'),
        ('ravi', 'c2'),
        ('nowhere', ''),
        ('late', 'gone'),
      ]) {
        await db.doc('users/$uid').set({'companyId': open});
      }
      expect((await opening.start(uid: 'asha')).invitation, isNull);
      for (final uid in ['helper', 'ravi', 'nowhere', 'late', 'unknown']) {
        await expectLater(
          opening.start(uid: uid),
          refuses('by invitation now'),
          reason: uid,
        );
      }
    });

    // The line dropped right after "Open": the shop is there and took the place, and the
    // record of the person does not know of it.
    test('who had opened one goes on with that, and needs no other', () async {
      await invite('KX7M2QPA', {'used': 1, 'lastCompany': 'mine'});
      await db.doc('companies/mine').set({
        'adminUid': 'asha',
        'companyName': 'Sharma Kirana',
      });
      await db.doc('users/asha').set({'companyId': ''});
      final again = await opening.start(invitation: 'KX7M2QPA', uid: 'asha');
      expect(again.begun, (id: 'mine', name: 'Sharma Kirana'));
      // Also when the invitation still has places: one shop is enough.
      await invite('GR9UPABC', {'places': 9, 'used': 4, 'lastCompany': 'mine'});
      expect(
        (await opening.start(invitation: 'GR9UPABC', uid: 'asha')).begun?.id,
        'mine',
      );
      // For anybody else it is an invitation that was used.
      await db.doc('users/ravi').set({'companyId': ''});
      for (final uid in ['ravi', '']) {
        await expectLater(
          opening.start(invitation: 'KX7M2QPA', uid: uid),
          refuses('was used already'),
          reason: uid,
        );
      }
      expect(
        (await opening.start(invitation: 'GR9UPABC', uid: 'ravi')).begun,
        isNull,
      );
    });

    test('but not with one they left, or that was stopped', () async {
      await invite('KX7M2QPA', {'used': 1, 'lastCompany': 'mine'});
      await db.doc('companies/mine').set({'adminUid': 'asha'});
      await db.doc('users/asha').set({
        'companyId': '',
        'companyMemberships': [
          {'companyId': 'mine'},
        ],
      });
      await expectLater(
        opening.start(invitation: 'KX7M2QPA', uid: 'asha'),
        refuses('was used already'),
      );
      await db.doc('users/asha').set({'companyId': ''});
      await db.doc('companies/mine').update({'status': 'suspended'});
      await expectLater(
        opening.start(invitation: 'KX7M2QPA', uid: 'asha'),
        refuses('was used already'),
      );
    });

    test('anybody, once the platform says so', () async {
      await says({
        'signups': {'byInvitation': false},
      });
      final start = await opening.start(invitation: 'whatever');
      expect(start.invitation, isNull);
    });

    test('nobody while sign-ups are closed, also not with one', () async {
      await invite('KX7M2QPA');
      await says({
        'signups': {'open': false, 'note': 'Back in May.'},
      });
      await expectLater(
        opening.start(invitation: 'KX7M2QPA'),
        refuses('Back in May.'),
      );
    });
  });

  test('the shop, its owner and the place come in one step', () async {
    await invite('KX7M2QPA', {'places': 2});
    final company = db.collection('companies').doc('new');
    await opening.open(
      company: company,
      shop: {'companyName': 'Sharma Kirana', 'adminUid': 'asha'},
      start: await opening.start(invitation: 'KX7M2QPA'),
      uid: 'asha',
      person: {'uid': 'asha', 'companyId': 'new'},
    );
    final shop = (await company.get()).data()!;
    expect(shop['invitation'], 'KX7M2QPA');
    expect((shop['plan'] as Map)['planId'], 'max');
    expect((await db.doc('users/asha').get()).data()!['companyId'], 'new');
    final used = (await db.doc('invitations/KX7M2QPA').get()).data()!;
    expect((used['used'], used['lastCompany']), (1, 'new'));
  });

  test('a shop that needed none names none', () async {
    await says({
      'signups': {'byInvitation': false},
    });
    final company = db.collection('companies').doc('new');
    await opening.open(
      company: company,
      shop: {'adminUid': 'asha'},
      start: await opening.start(),
    );
    expect((await company.get()).data(), isNot(contains('invitation')));
    expect((await db.collection('users').get()).docs, isEmpty);
  });

  test('only a clear no takes the new account away again', () {
    FirebaseException says(String code) =>
        FirebaseException(plugin: 'cloud_firestore', code: code);
    expect(ShopOpening.wasRefused(says('permission-denied')), isTrue);
    // It can have worked all the same.
    expect(ShopOpening.wasRefused(says('unavailable')), isFalse);
    expect(ShopOpening.wasRefused(says('deadline-exceeded')), isFalse);
    expect(ShopOpening.wasRefused(Exception('no internet')), isFalse);
  });

  group('the code', () {
    test('is read out of a link, a message or odd typing', () {
      final link = InvitationCode.linkFor('KX7M2QPA');
      expect(link.queryParameters, {'invite': 'KX7M2QPA'});
      expect(InvitationCode.read('$link'), 'KX7M2QPA');
      expect(
        InvitationCode.read('You are invited!\n$link\nSee you'),
        'KX7M2QPA',
      );
      expect(InvitationCode.read('kx7m 2qpa'), 'KX7M2QPA');
      for (final odd in ['', 'KX7M2QP', 'KX7M2QPAA', 'KX7M2QPO', 'CHAI42']) {
        expect(InvitationCode.read(odd), isNull, reason: odd);
      }
      expect(InvitationCode.shown('KX7M2QPA'), 'KX7M 2QPA');
      expect(InvitationCode.read(InvitationCode.random()), isNotNull);
    });

    test('an invitation knows how it stands', () {
      final noon = DateTime(2027, 1, 5, 12);
      InvitationState at(Map<String, dynamic> map) =>
          Invitation.fromMap(map, 'KX7M2QPA').stateAt(noon);
      expect(at({'places': 2, 'used': 1}), InvitationState.good);
      expect(at({'places': 2, 'used': 2}), InvitationState.used);
      expect(
        at({'places': 1, 'until': Timestamp.fromDate(DateTime(2027, 1, 5))}),
        InvitationState.over,
      );
      expect(at({'places': 1, 'stopped': true}), InvitationState.stopped);
      // Nothing on it is no invitation.
      expect(at({}), InvitationState.used);
    });
  });
}
