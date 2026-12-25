import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/services/people_service.dart';

/// The shop as it is written down. Whether the rules let these writes through is
/// pinned in test/rules/firestore_rules_test.mjs.
void main() {
  late FakeFirebaseFirestore db;
  late PeopleService people;

  DocumentReference<Map<String, dynamic>> user(String uid) =>
      db.collection('users').doc(uid);
  CollectionReference<Map<String, dynamic>> inShop(String what, [String? id]) =>
      db.collection('companies').doc(id ?? 'A').collection(what);
  Future<Map<String, dynamic>> read(
    DocumentReference<Map<String, dynamic>> ref,
  ) async => (await ref.get()).data()!;

  /// What [uid] may do in A, worked out from what is saved, as the app does it.
  Future<Map<String, bool>> rightsOf(String uid) async {
    final account = UserModel.fromMap(await read(user(uid)));
    final role = await inShop('roles').doc(account.roleId).get();
    return AppPermissions.withSpecial(
      role.exists
          ? RoleModel.fromMap(role.data()!, id: role.id).permissions
          : AppPermissions.allFalse(),
      account.overridesApply ? account.permissions : null,
    );
  }

  Future<List<Map<String, dynamic>>> log() async => [
    for (final d in (await inShop('auditLogs').get()).docs) d.data(),
  ];

  Future<void> hire(
    String uid,
    String name, {
    String roleId = 'staff',
    Map<String, bool> special = const {},
    String specialOf = 'A',
    List<String> shops = const ['A'],
    String open = 'A',
  }) async {
    final role = RoleModel.userRoleFieldForRoleId(roleId);
    await user(uid).set({
      'uid': uid,
      'name': name,
      'email': '$uid@a.test',
      'role': role,
      'roleId': open == 'A' ? roleId : 'viewer',
      'companyId': open,
      'permissions': special,
      if (special.isNotEmpty) 'permissionsCompanyId': specialOf,
      'companyMemberships': [
        for (final id in shops)
          {'companyId': id, 'companyName': id, 'role': role, 'roleId': roleId},
      ],
    });
    for (final id in shops) {
      await inShop('members', id).doc(uid).set({
        'uid': uid,
        'name': name,
        'role': role,
        'roleId': roleId,
      });
    }
  }

  setUp(() async {
    db = FakeFirebaseFirestore();
    people = PeopleService(
      companyId: 'A',
      byUid: 'owner',
      byName: 'Ramesh',
      firestore: db,
    );
    for (final id in ['A', 'B']) {
      for (final role in RoleModel.defaultRoles(id)) {
        await inShop('roles', id).doc(role.id).set(role.toMap());
      }
    }
    await inShop('roles').doc('cashier').set({
      'name': 'Cashier',
      'permissions': {AppPermissions.useFastPos: true},
      'isSystem': false,
      'companyId': 'A',
    });
  });

  group('what one person may do', () {
    test(
      'becomes a role of their own, with all they had and the change',
      () async {
        await hire(
          'sunita',
          'Sunita',
          special: {AppPermissions.adjustStock: true},
        );
        final before = await rightsOf('sunita');
        expect(before[AppPermissions.adjustStock], isTrue);

        await people.changeRights(
          uid: 'sunita',
          name: 'Sunita',
          changes: {AppPermissions.exportData: false},
        );

        expect(await rightsOf('sunita'), {
          ...before,
          AppPermissions.exportData: false,
        });
        final own = await read(inShop('roles').doc('p_sunita'));
        expect(own['name'], 'Sunita');
        expect(own['personUid'], 'sunita');
        expect(own['basedOn'], 'staff');
        expect(own['isSystem'], isFalse);
        // In all three places, so that they agree.
        final account = await read(user('sunita'));
        expect(account['roleId'], 'p_sunita');
        expect(account['permissions'], isEmpty);
        expect(
          (account['companyMemberships'] as List).single['roleId'],
          'p_sunita',
        );
        expect(
          (await read(inShop('members').doc('sunita')))['roleId'],
          'p_sunita',
        );
        // The role the others have is as it was.
        final staff = await read(inShop('roles').doc('staff'));
        expect(staff['permissions'][AppPermissions.exportData], isTrue);
      },
    );

    test('two owners at once: what the other changed stays', () async {
      await hire('sunita', 'Sunita');
      // Both opened the page before either of them saved.
      await people.changeRights(
        uid: 'sunita',
        name: 'Sunita',
        changes: {AppPermissions.exportData: false},
      );
      await people.changeRights(
        uid: 'sunita',
        name: 'Sunita',
        changes: {AppPermissions.adjustStock: true},
      );
      final rights = await rightsOf('sunita');
      expect(rights[AppPermissions.exportData], isFalse);
      expect(rights[AppPermissions.adjustStock], isTrue);
    });

    test('leaves alone what another shop had set for them', () async {
      // An accountant in two shops. B gave them stock counts, A changes one
      // thing: B's special right used to be gone.
      await hire(
        'asha',
        'Asha',
        special: {AppPermissions.manageStockTakes: true},
        specialOf: 'B',
        shops: ['A', 'B'],
      );
      expect(
        (await rightsOf('asha'))[AppPermissions.manageStockTakes],
        isFalse,
        reason: 'it was given in B',
      );

      await people.changeRights(
        uid: 'asha',
        name: 'Asha',
        changes: {AppPermissions.viewReports: true},
      );

      expect((await rightsOf('asha'))[AppPermissions.viewReports], isTrue);
      final account = await read(user('asha'));
      expect(account['permissions'], {AppPermissions.manageStockTakes: true});
      expect(account['permissionsCompanyId'], 'B');
      expect(
        (await read(inShop('members', 'B').doc('asha')))['roleId'],
        'staff',
      );
    });

    test('is ready for somebody who has another shop open', () async {
      await hire('asha', 'Asha', shops: ['A', 'B'], open: 'B');
      final before = await read(user('asha'));
      await people.changeRights(
        uid: 'asha',
        name: 'Asha',
        changes: {AppPermissions.viewReports: true},
      );
      expect(await read(user('asha')), before);
      expect((await read(inShop('members').doc('asha')))['roleId'], 'p_asha');
      final own = await read(inShop('roles').doc('p_asha'));
      expect(own['permissions'][AppPermissions.viewReports], isTrue);
      expect(own['permissions'][AppPermissions.stockOut], isTrue);
    });

    test('cannot be less than everything for a second owner', () async {
      await hire('second', 'Second', roleId: 'admin');
      await expectLater(
        people.changeRights(
          uid: 'second',
          name: 'Second',
          changes: {AppPermissions.exportData: false},
        ),
        throwsA(isA<PeopleException>()),
      );
      expect((await inShop('roles').doc('p_second').get()).exists, isFalse);
    });

    test('is written in the log, in words', () async {
      await hire('sunita', 'Sunita');
      await people.changeRights(
        uid: 'sunita',
        name: 'Sunita',
        changes: {
          AppPermissions.exportData: false,
          AppPermissions.adjustStock: true,
        },
      );
      final entry = (await log()).single;
      expect(entry['entityName'], 'Sunita');
      expect(entry['userId'], 'owner');
      expect(entry['userName'], 'Ramesh');
      expect(entry['changes'], {
        'allowed': 'Correct stock',
        'stopped': 'Take lists away',
      });
    });
  });

  group('another role for somebody', () {
    test('takes their special rights away', () async {
      await hire('ravi', 'Ravi', special: {AppPermissions.adjustStock: true});
      await people.giveJob(uid: 'ravi', name: 'Ravi', roleId: 'viewer');
      final rights = await rightsOf('ravi');
      expect(rights[AppPermissions.adjustStock], isFalse);
      expect(rights[AppPermissions.stockOut], isFalse);
      expect(rights[AppPermissions.viewReports], isTrue);
      expect((await read(user('ravi')))['permissions'], isEmpty);
    });

    test('or keeps the ones the owner wants to keep', () async {
      await hire('ravi', 'Ravi', special: {AppPermissions.adjustStock: true});
      await people.giveJob(
        uid: 'ravi',
        name: 'Ravi',
        roleId: 'viewer',
        special: {AppPermissions.adjustStock: true},
      );
      final rights = await rightsOf('ravi');
      expect(rights[AppPermissions.adjustStock], isTrue);
      expect(rights[AppPermissions.stockOut], isFalse);
      expect((await read(inShop('roles').doc('p_ravi')))['basedOn'], 'viewer');
    });

    test('throws a role away that was only theirs', () async {
      await hire('ravi', 'Ravi');
      await people.changeRights(
        uid: 'ravi',
        name: 'Ravi',
        changes: {AppPermissions.adjustStock: true},
      );
      await people.giveJob(uid: 'ravi', name: 'Ravi', roleId: 'manager');
      expect((await inShop('roles').doc('p_ravi').get()).exists, isFalse);
      final account = await read(user('ravi'));
      expect(account['role'], 'manager');
      expect(account['roleId'], 'manager');
    });
  });

  group('a role', () {
    test('is changed only in what was switched', () async {
      final ref = inShop('roles').doc('cashier');
      await people.changeRole(
        roleId: 'cashier',
        name: 'Cashier',
        changes: {AppPermissions.viewReports: true},
      );
      // The other owner had the page open since before that.
      await people.changeRole(
        roleId: 'cashier',
        name: 'Cashier',
        newName: 'At the till',
        changes: {AppPermissions.exportData: true},
      );
      final role = await read(ref);
      expect(role['name'], 'At the till');
      expect(role['permissions'][AppPermissions.useFastPos], isTrue);
      expect(role['permissions'][AppPermissions.viewReports], isTrue);
      expect(role['permissions'][AppPermissions.exportData], isTrue);
    });

    test(
      'from before the right for buying prices does not get it by the way',
      () async {
        final ref = inShop('roles').doc('cashier');
        await people.changeRole(
          roleId: 'cashier',
          name: 'Cashier',
          changes: {AppPermissions.editProducts: true},
        );
        final role = RoleModel.fromMap(await read(ref), id: 'cashier');
        expect(role.hasPermission(AppPermissions.editProducts), isTrue);
        expect(role.hasPermission(AppPermissions.viewCosts), isFalse);
      },
    );

    test('for everything has no switches', () async {
      await expectLater(
        people.changeRole(
          roleId: 'admin',
          name: 'Admin',
          changes: {AppPermissions.exportData: false},
        ),
        throwsA(isA<PeopleException>()),
      );
    });

    test('is deleted only with a new one for everybody who had it', () async {
      await hire('meena', 'Meena', roleId: 'cashier');
      await hire(
        'imran',
        'Imran',
        roleId: 'cashier',
        shops: ['A', 'B'],
        open: 'B',
      );
      await hire('ravi', 'Ravi');
      expect(await people.peopleWith('cashier'), {
        'meena': 'Meena',
        'imran': 'Imran',
      });

      await people.deleteRole(
        roleId: 'cashier',
        name: 'Cashier',
        moveTo: 'staff',
      );

      expect((await inShop('roles').doc('cashier').get()).exists, isFalse);
      expect((await rightsOf('meena'))[AppPermissions.useFastPos], isTrue);
      expect((await read(user('meena')))['roleId'], 'staff');
      for (final uid in ['meena', 'imran', 'ravi']) {
        expect((await read(inShop('members').doc(uid)))['roleId'], 'staff');
      }
      // Imran has the other shop open, whose record is not ours to change.
      expect((await read(user('imran')))['roleId'], 'viewer');
      expect(await people.peopleWith('cashier'), isEmpty);
    });
  });

  test('the shop hears of somebody who came in with a code', () async {
    await PeopleService(
      companyId: 'A',
      byUid: 'new',
      byName: 'Sunita',
      firestore: db,
    ).tellJoined(uid: 'new', name: 'Sunita');
    final alert = (await inShop('notifications').get()).docs.single.data();
    expect(alert['title'], 'Sunita joined your shop');
    expect(alert['type'], 'user_joined');
    expect(alert['entityId'], 'new');
    expect(alert['isRead'], isFalse);
    expect((await log()).single['action'], 'person_joined');
  });
}
