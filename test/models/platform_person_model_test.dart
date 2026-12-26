import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/platform_person_model.dart';

// One person as super admin sees them: their record and their sign-in account.
// Either can be missing.

void main() {
  final made = DateTime(2026, 12, 1, 9), here = DateTime(2026, 12, 26, 18);
  final account = SignInAccount.fromRow([
    'u1',
    'asha@shop.test',
    'Asha of the account',
    false,
    true,
    made.millisecondsSinceEpoch,
    null,
    here.millisecondsSinceEpoch,
  ])!;

  test('a row of the server is read, and a broken one is left out', () {
    expect(account.email, 'asha@shop.test');
    expect(account.verified, isTrue);
    expect(account.madeAt, made);
    expect(account.signedInAt, isNull);
    expect(account.seenAt, here);
    expect(SignInAccount.fromRow(['u1', 'a@b.test']), isNull);
    expect(SignInAccount.fromRow('u1'), isNull);
  });

  test('the name is the one of the record, the account fills in', () {
    final both = PlatformPerson(
      uid: 'u1',
      account: account,
      record: {'name': 'Asha', 'email': 'asha@shop.test', 'companyId': 'c1'},
    );
    expect(both.name, 'Asha');
    expect(both.seenAt, here);
    final alone = PlatformPerson(uid: 'u1', account: account);
    expect(alone.hasRecord, isFalse);
    expect(alone.name, 'Asha of the account');
    expect(alone.email, 'asha@shop.test');
    expect(alone.companyId, isEmpty);
    expect(PlatformPerson(uid: 'u1').name, 'No name');
  });

  test('the email is the one they sign in with', () {
    PlatformPerson one(String onRecord, {bool known = true}) => PlatformPerson(
      uid: 'u1',
      account: known ? account : null,
      record: {'name': 'Asha', 'email': onRecord},
    );
    // The record only has a copy of it.
    expect(one('other@shop.test').email, 'asha@shop.test');
    expect(one('other@shop.test').recordEmail, 'other@shop.test');
    expect(one('other@shop.test').hasOtherEmail, isTrue);
    expect(one('Asha@Shop.test ').hasOtherEmail, isFalse);
    expect(one('').hasOtherEmail, isFalse);
    // While the account is not known, the copy stands in.
    expect(one('other@shop.test', known: false).email, 'other@shop.test');
    expect(one('other@shop.test', known: false).hasOtherEmail, isFalse);
  });

  test('last here is the later of what the two know', () {
    PlatformPerson one(DateTime noted, {bool known = true}) => PlatformPerson(
      uid: 'u1',
      account: known ? account : null,
      record: {
        'app': {'version': '1.0.48', 'at': Timestamp.fromDate(noted)},
      },
    );
    final later = here.add(const Duration(hours: 5));
    expect(one(later).seenAt, later);
    expect(one(made).seenAt, here);
    expect(one(later, known: false).seenAt, later);
    expect(PlatformPerson(uid: 'u1', record: const {}).seenAt, isNull);
  });

  test('blocked is who is blocked in either place', () {
    PlatformPerson one({bool record = false, bool account = false}) =>
        PlatformPerson(
          uid: 'u1',
          record: {'blocked': record, 'blockedNote': 'Please call.'},
          account: SignInAccount(uid: 'u1', blocked: account),
        );
    expect(one().blocked, isFalse);
    expect(one(record: true).blocked, isTrue);
    expect(one(account: true).blocked, isTrue);
    expect(one().blockedNote, 'Please call.');
  });

  test('somebody with a key is known by its digits, and not by a mail', () {
    final helper = PlatformPerson(
      uid: 'u2',
      record: {'name': '', 'email': 'kx7m2qpa@key.smartshelfkart.com'},
    );
    expect(helper.keyNumber, isNotNull);
    expect(helper.name, startsWith('Key '));
    expect(PlatformPerson(uid: 'u1', account: account).keyNumber, isNull);
  });

  test('the company that is open stands first', () {
    final person = PlatformPerson(
      uid: 'u1',
      record: {
        'companyId': 'c2',
        'companyMemberships': [
          {'companyId': 'c1', 'companyName': 'One'},
          {'companyId': 'c2', 'companyName': 'Two'},
          // No ids of companies.
          {'companyId': '', 'companyName': 'Nothing'},
          {'companyId': 'a/b', 'companyName': 'Something'},
          'c9',
        ],
      },
    );
    expect([for (final shop in person.shops) shop.companyId], ['c2', 'c1']);
  });

  test('which app they use, in words', () {
    String words(Object? app) =>
        PlatformPerson(uid: 'u1', record: {'app': app}).appWords;
    expect(words({'version': '1.0.48', 'on': 'android'}), '1.0.48 on Android');
    expect(words({'version': '1.0.48', 'on': 'web'}), '1.0.48 on the web');
    expect(words({'version': '1.0.48'}), '1.0.48');
    expect(words(null), isEmpty);
  });

  test('since when: the account knows better than the record', () {
    final old = Timestamp.fromDate(DateTime(2026, 12, 24));
    expect(
      PlatformPerson(uid: 'u', record: {'createdAt': old}).madeAt,
      old.toDate(),
    );
    expect(
      PlatformPerson(
        uid: 'u',
        record: {'createdAt': old},
        account: account,
      ).madeAt,
      made,
    );
    expect(PlatformPerson(uid: 'u').madeAt, isNull);
  });
}
