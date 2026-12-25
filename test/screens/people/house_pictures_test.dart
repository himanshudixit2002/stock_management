import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/shop_rooms.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/widgets/brand/shop_house.dart';
import 'package:stock_management/widgets/brand/toy_key.dart';

import '../../helpers/screen_shots.dart';

/// The drawings: they fit, they can be read out, and with
/// `--dart-define=SHOTS=<folder>` one can look at them.
void main() {
  setUpAll(loadAppFonts);

  final roles = {for (final r in RoleModel.defaultRoles('c')) r.id: r};

  Future<void> show(
    WidgetTester tester,
    Widget child, {
    double width = 360,
    double height = 640,
    Color? ground,
    double text = 1,
  }) async {
    tester.view.physicalSize = Size(width, height) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Scaffold(
          backgroundColor: ground,
          body: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Widget house(Map<String, bool> rights, {ValueChanged<ShopRoom>? onTap}) =>
      SingleChildScrollView(
        child: ShopHouse(
          name: 'Sunita',
          rooms: ShopRooms.all,
          lightOf: (room) => ShopRooms.lightOf(room, rights),
          onTap: onTap,
        ),
      );

  testWidgets('the house, with the light of the ready roles', (tester) async {
    for (final id in ['staff', 'manager', 'viewer']) {
      await show(tester, house(roles[id]!.permissions));
      await shoot(tester, 'house_$id');
    }
    await show(tester, house(AppPermissions.allFalse()));
    await shoot(tester, 'house_dark');
    await show(tester, house(AppPermissions.allTrue()), width: 600, text: 1.5);
    await shoot(tester, 'house_wide_big_letters');
    await show(
      tester,
      Wrap(
        spacing: 16,
        runSpacing: 16,
        children: [
          for (final role in roles.values)
            TinyHouse(
              rooms: ShopRooms.all,
              lightOf: (room) => ShopRooms.lightOf(room, role.permissions),
            ),
          for (final room in ShopRooms.all) RoomPicture(room.id, width: 100),
          const RoomPicture('looks', width: 100),
        ],
      ),
      height: 760,
    );
    await shoot(tester, 'tiny_and_rooms');
  });

  testWidgets('a room is read out, and tapped', (tester) async {
    final spoken = tester.ensureSemantics();
    final tapped = <String>[];
    await show(
      tester,
      house(roles['staff']!.permissions, onTap: (room) => tapped.add(room.id)),
    );
    expect(
      find.bySemanticsLabel('Counter: open. Sells, and takes the money.'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('^Your cupboard: some things')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('^Eraser: closed')), findsOneWidget);
    for (final room in ShopRooms.all) {
      final size = tester.getSize(
        find.ancestor(of: find.text(room.name), matching: find.byType(InkWell)),
      );
      expect(size.shortestSide, greaterThanOrEqualTo(48), reason: room.name);
      await tester.tap(find.text(room.name));
    }
    expect(tapped, [for (final room in ShopRooms.all) room.id]);
    spoken.dispose();
  });

  testWidgets('a key', (tester) async {
    await show(
      tester,
      const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KeyTagBoard(name: 'Sunita', line: 'At the counter'),
          ToyKey(name: 'Sunita', digits: '471902'),
          SizedBox(height: 40),
          ToyKey(name: 'Ravi', digits: '208'),
          SizedBox(height: 40),
          ToyKey(name: 'सुनीता', digits: '999000', showDigits: false),
        ],
      ),
      ground: AppTheme.peacock,
    );
    await shoot(tester, 'keys');
  });
}
