import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/services/app_visit.dart';

// Which app somebody uses is written on their own record, once a day.

void main() {
  late FakeFirebaseFirestore db;

  void app(String version, String build) => PackageInfo.setMockInitialValues(
    appName: 'SmartShelfKart',
    packageName: 'x',
    version: version,
    buildNumber: build,
    buildSignature: '',
  );

  Future<Object?> written(String uid) async =>
      (await db.collection('users').doc(uid).get()).data()?['app'];

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
    for (final uid in ['u1', 'u2']) {
      await db.collection('users').doc(uid).set({'name': uid});
    }
    app('1.0.48', '53');
  });

  test('the version and where it runs', () async {
    await AppVisit.note('u1', firestore: db);
    final said = await written('u1') as Map;
    expect(
      (said['version'], said['build'], said['on']),
      ('1.0.48', 53, 'android'),
    );
    expect(said['at'], isNotNull);
  });

  test('once a day for each person, and again for a new version', () async {
    Future<bool> writes(String uid) async {
      await db.collection('users').doc(uid).update({'app': null});
      await AppVisit.note(uid, firestore: db);
      return await written(uid) != null;
    }

    expect(await writes('u1'), isTrue);
    expect(await writes('u1'), isFalse);
    expect(await writes('u2'), isTrue);
    app('1.0.49', '54');
    expect(await writes('u2'), isTrue);
  });

  test('it never gets in the way', () async {
    await AppVisit.note('', firestore: db);
    // Without a record there is nothing to write on. The app goes on.
    await AppVisit.note('nobody', firestore: db);
    expect(await written('nobody'), isNull);
  });
}
