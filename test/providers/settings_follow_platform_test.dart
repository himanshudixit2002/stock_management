import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/plan_limits.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/services/database_service.dart';

import '../helpers/firebase_test_setup.dart';

// A shop that is open hears at once what the platform changes about it.

void main() {
  late FakeFirebaseFirestore db;
  late SettingsProvider settings;
  int told = 0;

  setUpAll(setupFirebaseForTests);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    await db.collection('companies').doc('c1').set({
      'companyName': 'My Shop',
      'adminUid': 'u1',
      'counts': {'products': 3},
      'settings': {
        'locations': ['Shop'],
        'vendorsEnabled': true,
      },
    });
    settings = SettingsProvider(firestore: db);
    addTearDown(settings.dispose);
    await settings.initialize('c1');
    await pumpEventQueue();
    told = 0;
    settings.addListener(() => told++);
  });

  Future<void> change(Map<String, Object?> what) async {
    await db.collection('companies').doc('c1').update(what);
    await pumpEventQueue();
  }

  test('a stop, and going on again', () async {
    await change({'status': 'suspended', 'statusNote': 'Please pay first.'});
    expect(settings.isWorkspaceUsable, isFalse);
    expect(settings.company?.status, CompanyStatus.suspended);
    expect(settings.company?.statusNote, 'Please pay first.');
    expect(told, 1);
    await change({'status': 'active', 'statusNote': ''});
    expect(settings.isWorkspaceUsable, isTrue);
  });

  test('another plan holds for the next save', () async {
    await change({
      'plan': {
        'planId': 'starter',
        'limitOverrides': {'users': 0},
      },
    });
    expect(settings.plan.planId, 'starter');
    expect(settings.plan.limitFor(PlanLimitKeys.users), 0);
    expect(told, 1);
  });

  test('a counter that moves is nobody\'s news', () async {
    await change({
      'counts': {'products': 4},
    });
    expect(told, 0);
  });

  test(
    'a setting the platform changed is there, and others are told',
    () async {
      Map<String, dynamic>? heard;
      settings.onChangedByPlatform = (fresh) => heard = fresh;
      await change({
        'settings': {
          'locations': ['Shop', 'Godown'],
          'vendorsEnabled': false,
        },
        'settingsChangedAt': Timestamp.now(),
      });
      expect(settings.locations, ['Shop', 'Godown']);
      expect(settings.vendorsEnabled, isFalse);
      expect(heard?['vendorsEnabled'], isFalse);
    },
  );

  test('who has left the shop hears nothing more of it', () async {
    settings.reset();
    told = 0;
    await change({'status': 'suspended'});
    expect(told, 0);
    expect(settings.isWorkspaceUsable, isTrue);
  });

  group('one more person', () {
    Future<void> member(String uid) => db
        .collection('companies')
        .doc('c1')
        .collection('members')
        .doc(uid)
        .set({'uid': uid});

    test('only while the plan has room', () async {
      final shop = DatabaseService.on(db, companyId: 'c1')
        ..setPlan(const CompanyPlan(limitOverrides: {PlanLimitKeys.users: 2}));
      await member('u1');
      await shop.ensureRoomForPerson();
      await member('u2');
      await expectLater(
        shop.ensureRoomForPerson(),
        throwsA(isA<PlanLimitException>().having((e) => e.limit, 'limit', 2)),
      );
      shop.setPlan(const CompanyPlan());
      await shop.ensureRoomForPerson();
    });
  });
}
