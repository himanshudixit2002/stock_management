import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/shop_rooms.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/services/key_service.dart';
import 'package:stock_management/services/keys_on_device.dart';
import 'package:stock_management/services/member_removal_service.dart';
import 'package:stock_management/services/people_service.dart';
import 'package:stock_management/services/side_accounts.dart';
import 'package:stock_management/utils/person_key.dart';

/// The accounts of Firebase, kept in a map: address to uid and password.
class PretendAccounts extends SideAccounts {
  final all = <String, (String uid, String password)>{};

  /// Runs before the answer to a changed password comes back.
  void Function()? onChange;

  bool opens(HelperKey key, {String? digits}) =>
      all[PersonKey.addressOf(key.number)]?.$2 ==
      PersonKey.passwordOf(key.number, digits ?? key.digits);

  @override
  Future<String> create({
    required String address,
    required String password,
    required Future<void> Function(String uid) write,
  }) async {
    final uid = 'uid${all.length + 1}';
    all[address] = (uid, password);
    try {
      await write(uid);
    } catch (_) {
      all.remove(address);
      rethrow;
    }
    return uid;
  }

  @override
  Future<bool> fits({
    required String address,
    required String password,
  }) async => all[address]?.$2 == password;

  @override
  Future<bool> changePassword({
    required String address,
    required String from,
    required String to,
  }) async {
    if (!await fits(address: address, password: from)) return false;
    all[address] = (all[address]!.$1, to);
    onChange?.call();
    return true;
  }

  @override
  Future<bool> delete({
    required String address,
    required String password,
  }) async {
    if (!await fits(address: address, password: password)) return false;
    all.remove(address);
    return true;
  }
}

/// One that cannot be written down.
class _BrokenRole extends RoleModel {
  _BrokenRole()
    : super(
        id: 'broken',
        name: 'Broken',
        permissions: const {},
        companyId: 'A',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  @override
  Map<String, dynamic> toMap() => throw StateError('no');
}

void main() {
  late FakeFirebaseFirestore db;
  late PretendAccounts accounts;
  late KeyService keys;

  CollectionReference<Map<String, dynamic>> inShop(String what) =>
      db.collection('companies').doc('A').collection(what);
  Future<bool> there(DocumentReference<Map<String, dynamic>> ref) async =>
      (await ref.get()).exists;

  setUp(() {
    db = FakeFirebaseFirestore();
    accounts = PretendAccounts();
    keys = KeyService(
      companyId: 'A',
      shop: 'Sharma Kirana',
      byUid: 'owner',
      byName: 'Ramesh',
      firestore: db,
      accounts: accounts,
    );
  });

  Future<HelperKey> give() {
    final job = ShopRooms.jobOf('job_counter')!;
    return keys.give(
      name: 'Sunita',
      roleId: job.roleId,
      roleName: job.name,
      newRole: job.roleIn('A'),
    );
  }

  test(
    'a key puts somebody into the shop with the job they were given',
    () async {
      final key = await give();
      expect(accounts.opens(key), isTrue);

      final account = UserModel.fromMap(
        (await db.collection('users').doc(key.uid).get()).data()!,
      );
      expect(account.name, 'Sunita');
      expect(account.companyId, 'A');
      expect(account.companyName, 'Sharma Kirana');
      expect(account.roleId, 'job_counter');
      expect(account.role, 'staff');
      expect(PersonKey.numberOf(account.email), key.number);
      expect(account.companyMemberships.single.companyId, 'A');

      final member = (await inShop('members').doc(key.uid).get()).data()!;
      expect(member['roleId'], 'job_counter');
      // The shop has that job from now on, to be changed like any other.
      final role = RoleModel.fromMap(
        (await inShop('roles').doc('job_counter').get()).data()!,
        id: 'job_counter',
      );
      expect(role.name, 'At the counter');
      expect(
        ShopRooms.lightOf(ShopRooms.counter, role.permissions),
        RoomLight.on,
      );
      final entry = (await inShop('auditLogs').get()).docs.single.data();
      expect(entry['action'], 'key_added');
      expect(entry['changes'], {'job': 'At the counter'});
    },
  );

  test('the tag says the names and never the digits', () async {
    final key = await give();
    final tag = await KeyService.tagOf(key.number, firestore: db);
    expect(tag!.shop, 'Sharma Kirana');
    expect(tag.name, 'Sunita');
    final stored = (await db.collection('keyTags').doc(key.number).get())
        .data()!;
    expect(stored.values, isNot(contains(key.digits)));
    expect(await KeyService.tagOf('KX7M2QPA', firestore: db), isNull);
  });

  test('nothing is left of a key that could not be written down', () async {
    await expectLater(
      keys.give(name: 'Sunita', roleId: 'broken', newRole: _BrokenRole()),
      throwsStateError,
    );
    expect(accounts.all, isEmpty);
    expect((await db.collection('users').get()).docs, isEmpty);
  });

  test('the owner reads the digits again, and changes them', () async {
    final key = await give();
    expect((await keys.of(key.uid))!.digits, key.digits);
    expect(await keys.of('somebody with an email'), isNull);

    final changed = await keys.changeDigits(key);
    expect(changed.digits, isNot(key.digits));
    expect(accounts.opens(changed), isTrue);
    expect(accounts.opens(key), isFalse, reason: 'the old ones');
    expect((await keys.of(key.uid))!.digits, changed.digits);
  });

  test(
    'digits shown are the ones that fit, also after a break halfway',
    () async {
      final key = await give();
      // The internet goes right after the lock was changed.
      accounts.onChange = () =>
          throw FirebaseException(plugin: 'firestore', code: 'unavailable');
      await expectLater(keys.changeDigits(key), throwsA(anything));
      accounts.onChange = null;

      final shown = (await keys.of(key.uid))!;
      expect(accounts.opens(shown), isTrue);
      expect(shown.digits, isNot(key.digits));
      final stored = (await inShop('keys').doc(key.uid).get()).data()!;
      expect(stored.containsKey('nextDigits'), isFalse);

      // And when it goes before the lock was changed.
      await inShop('keys').doc(key.uid).update({'nextDigits': '208331'});
      expect((await keys.of(key.uid))!.digits, shown.digits);

      // It can be changed again.
      expect(accounts.opens(await keys.changeDigits(shown)), isTrue);
    },
  );

  test('says so when the lock was changed by somebody else', () async {
    final key = await give();
    accounts.all.updateAll((_, account) => (account.$1, 'their own'));
    await expectLater(
      keys.changeDigits(key),
      throwsA(
        isA<PeopleException>().having(
          (e) => e.message,
          'message',
          contains('Take the key back'),
        ),
      ),
    );
  });

  test(
    'removing somebody takes the key back, and all that hangs on it',
    () async {
      final key = await give();
      await db.collection('companies').doc('A').set({'companyName': 'A'});
      await MemberRemovalService(
        firestore: db,
        accounts: accounts,
      ).removeMember(companyId: 'A', uid: key.uid, name: 'Sunita');

      expect(accounts.all, isEmpty);
      expect(await there(db.collection('users').doc(key.uid)), isFalse);
      expect(await there(inShop('members').doc(key.uid)), isFalse);
      expect(await there(inShop('keys').doc(key.uid)), isFalse);
      expect(await there(db.collection('keyTags').doc(key.number)), isFalse);
      expect(await there(inShop('removedMembers').doc(key.uid)), isTrue);
      // The others at the counter keep their job.
      expect(await there(inShop('roles').doc('job_counter')), isTrue);
    },
  );

  test('the device knows the last keys, and never their digits', () async {
    SharedPreferences.setMockInitialValues({});
    KeyTag tag(int i) => KeyTag(
      number: 'KX7M2QP${'ABCDEFGHJKLM'[i]}',
      shop: 'Sharma Kirana',
      name: 'Helper $i',
    );
    for (var i = 0; i < 10; i++) {
      await KeysOnDevice.remember(tag(i));
    }
    await KeysOnDevice.remember(tag(5));
    var known = await KeysOnDevice.load();
    expect(known, hasLength(8));
    expect(known.first.name, 'Helper 5');
    expect({for (final k in known) k.number}, hasLength(8));

    await KeysOnDevice.forget(tag(5).number);
    known = await KeysOnDevice.load();
    expect(known.first.name, 'Helper 9');

    SharedPreferences.setMockInitialValues({KeysOnDevice.storageKey: 'junk'});
    expect(await KeysOnDevice.load(), isEmpty);
  });
}
