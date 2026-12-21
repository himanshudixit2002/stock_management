import 'package:firebase_core/firebase_core.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/models/user_model.dart';

/// Initializes Firebase + SharedPreferences mocks so providers can be
/// constructed in widget tests without a live project.
Future<void> setupFirebaseForTests() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupFirebaseCoreMocks();
  SharedPreferences.setMockInitialValues({});
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // Already initialized by a previous test in this isolate.
  }
}

UserModel testOwner({
  String companyId = 'c1',
  String companyName = 'My Shop',
}) {
  return UserModel(
    uid: 'u1',
    name: 'Owner',
    email: 'owner@shop.com',
    role: 'admin',
    roleId: 'owner',
    companyId: companyId,
    companyName: companyName,
    createdAt: DateTime(2026, 1, 1),
    permissions: const {},
  );
}
