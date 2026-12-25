import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/widgets/permission_gate.dart';

import '../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  _Auth(this._user);
  final UserModel? _user;
  @override
  UserModel? get currentUser => _user;
}

void main() {
  setUpAll(setupFirebaseForTests);

  Future<void> open(WidgetTester tester, UserModel? user) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AuthProvider>.value(
        value: _Auth(user),
        child: MaterialApp(
          home: const Text('front page'),
          routes: {
            AppRoutes.login: (_) => const Text('sign in page'),
            AppRoutes.productList: (_) => const PermissionGate(
              permission: AppPermissions.viewProducts,
              featureName: 'Products',
              child: Text('the products'),
            ),
          },
        ),
      ),
    );
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed(AppRoutes.productList);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a signed-out person is asked to sign in', (tester) async {
    await open(tester, null);
    expect(find.text('Sign in first'), findsOneWidget);
    expect(find.textContaining('Ask the owner'), findsNothing);
    expect(find.text('the products'), findsNothing);

    await tester.tap(find.text('Sign in'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('sign in page'), findsOneWidget);

    // The locked page is gone, so signing in does not come back to it.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('front page'), findsOneWidget);
  });

  testWidgets('staff without the permission are sent to the owner', (
    tester,
  ) async {
    await open(
      tester,
      testOwner().copyWith(
        role: 'staff',
        roleId: 'staff',
        permissions: {
          for (final key in AppPermissions.allTrue().keys)
            key: key != AppPermissions.viewProducts,
        },
      ),
    );
    expect(find.text('This room is closed'), findsOneWidget);
    expect(find.textContaining('Ask the owner'), findsOneWidget);
    expect(find.text('Sign in first'), findsNothing);
  });
}
