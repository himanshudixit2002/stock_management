import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/shop_rooms.dart';
import 'package:stock_management/models/person_rights.dart';
import 'package:stock_management/models/role_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/workspace_member_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/screens/users/job_card.dart';
import 'package:stock_management/screens/users/job_screen.dart';
import 'package:stock_management/screens/users/job_sheet.dart';
import 'package:stock_management/screens/users/jobs_screen.dart';
import 'package:stock_management/screens/users/people_screen.dart';
import 'package:stock_management/screens/users/person_screen.dart';
import 'package:stock_management/services/key_service.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/brand/shop_house.dart';
import 'package:stock_management/widgets/brand/toy_key.dart';
import 'package:stock_management/widgets/record_card.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/people_test_app.dart';

/// Phones, small letters and big ones, day and night, then computers.
const _sizes = [
  (320.0, 640.0, 1.0, false),
  (360.0, 640.0, 1.3, true),
  (390.0, 844.0, 2.0, false),
  (390.0, 844.0, 1.0, false),
  (1028.0, 760.0, 1.0, false),
  (1216.0, 800.0, 1.0, true),
  (1696.0, 1000.0, 1.0, false),
];

Future<void> _down(WidgetTester tester) async {
  for (final list in find.byType(Scrollable).evaluate().toList()) {
    if (!list.mounted) continue;
    final at = (list as StatefulElement).state as ScrollableState;
    if (!at.mounted || at.position.axis == Axis.horizontal) continue;
    while (at.mounted && at.position.extentAfter > 0) {
      at.position.jumpTo(at.position.pixels + 400);
      await tester.pumpAndSettle();
    }
  }
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what.first);
  await tester.pumpAndSettle();
  await tester.tap(what.first);
  await tester.pumpAndSettle();
}

/// A tap that is answered with a message. It counts down, so waiting until all is
/// quiet would wait until it is gone.
Future<void> _tapAndRead(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what.first);
  await tester.pumpAndSettle();
  await tester.tap(what.first);
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// [page] over another one, as in the app: it can go back.
Widget _over(Widget page) => Builder(
  builder: (context) => Scaffold(
    body: TextButton(
      onPressed: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => page)),
      child: const Text('in'),
    ),
  ),
);

/// The words of a message go away again.
Future<void> _later(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 11));
  await tester.pumpAndSettle();
}

Finder _save(String words) => find.widgetWithText(ShimmerButton, words);

/// Somebody with a key, and the rights of [roleId].
UserModel _withKey(String uid, String name, String roleId) => UserModel(
  uid: uid,
  name: name,
  email: 'kx7m2qpa@key.smartshelfkart.com',
  role: 'staff',
  roleId: roleId,
  companyId: 'c1',
  companyName: 'My Shop',
  createdAt: DateTime(2026, 12, 25),
  permissions: const {},
);

RoomLight _light(WidgetTester tester, String name) {
  final house = tester.widget<ShopHouse>(find.byType(ShopHouse));
  return house.lightOf(house.rooms.firstWhere((room) => room.name == name));
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('the people', () {
    testWidgets('fit every screen, and so does what opens from there', (
      tester,
    ) async {
      final pages = <String, Widget Function(PeopleShop shop)>{
        'people': (_) => const PeopleScreen(),
        'person': (_) => const PersonScreen(uid: 'u2'),
        'person_long': (_) => const PersonScreen(uid: 'u3'),
        'person_nothing': (_) => const PersonScreen(uid: 'u4'),
        'person_elsewhere': (_) => const PersonScreen(uid: 'u5'),
        'jobs': (_) => const JobsScreen(),
        'job': (shop) => JobScreen(role: shop.roles.list.last),
        'job_new': (_) => const JobScreen(),
      };
      for (final (width, height, text, dark) in _sizes) {
        for (final MapEntry(key: name, value: page) in pages.entries) {
          final shop = PeopleShop();
          await shop.show(
            tester,
            page(shop),
            width: width,
            height: height,
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: '$name $width x$text');
          await shoot(tester, '${name}_${width.toInt()}_$text');
          await _down(tester);
          expect(tester.takeException(), isNull, reason: '$name end $width');
          if (find.text('Every switch').evaluate().isNotEmpty) {
            await _tap(tester, find.text('Every switch'));
            await _down(tester);
            expect(tester.takeException(), isNull, reason: '$name switches');
          }
        }
      }
    });

    testWidgets('are a name, what they do and a house', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const PeopleScreen(), height: 1200);
      expect(find.byType(RecordCard), findsNWidgets(5));
      expect(find.byType(TinyHouse), findsNWidgets(5));
      // What is special about them stands on the card.
      expect(find.text('With changes'), findsOneWidget);
      expect(find.text('Counter and godown'), findsWidgets);
      expect(find.text('No job'), findsOneWidget);
      expect(find.textContaining('Sell, take money'), findsWidgets);
      expect(find.text('In another shop right now'), findsOneWidget);

      await _tap(tester, find.text('Ravi Menon'));
      expect(shop.opened, [(AppRoutes.staffPermissions, 'u2')]);
      await shop.show(tester, const PeopleScreen(), height: 1200);
      await _tap(tester, find.text('You'));
      expect(shop.opened.last.$1, AppRoutes.profile);
    });

    testWidgets('a house is read out by its open rooms', (tester) async {
      final spoken = tester.ensureSemantics();
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'staff');
      await shop.show(tester, const PeopleScreen(), height: 1200);
      expect(
        find.bySemanticsLabel(RegExp('Open: Counter, Godown')),
        findsWidgets,
      );
      expect(find.bySemanticsLabel(RegExp('Every room is open')), findsWidgets);
      spoken.dispose();
    });

    testWidgets('get a search when they are many, and it finds a job', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(tester, const PeopleScreen());
      expect(find.byType(TextField), findsNothing);

      shop.auth.staff.addAll([
        for (var i = 0; i < 6; i++) _withKey('k$i', 'Helper $i', 'viewer'),
      ]);
      await shop.show(tester, const PeopleScreen(), height: 2000);
      Future<void> look(String words) async {
        await tester.enterText(find.byType(TextField), words);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
      }

      final asked = shop.auth.staffAsked;
      await look('only looks');
      expect(find.byType(RecordCard), findsNWidgets(6));
      await look('kx7m 2q');
      expect(find.byType(RecordCard), findsNWidgets(6));
      await look('ravi');
      expect(find.byType(RecordCard), findsOneWidget);
      await look('nobody like that');
      expect(find.text('Nobody found'), findsOneWidget);
      // Each letter used to ask the server for everybody again.
      expect(shop.auth.staffAsked, asked);
    });

    testWidgets('are not called nobody when they did not load', (tester) async {
      final shop = PeopleShop()..auth.staffFails = true;
      await shop.show(tester, const PeopleScreen());
      expect(find.text('Could not load the people'), findsOneWidget);
      shop.auth.staffFails = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Ravi Menon'), findsOneWidget);

      shop.auth.staffFails = true;
      await shop.show(tester, const PersonScreen(uid: 'u2'));
      expect(find.text('Could not load the people'), findsOneWidget);
      shop.auth.staffFails = false;
      await shop.show(tester, const PersonScreen(uid: 'gone'));
      expect(find.text('Not in your shop any more'), findsOneWidget);
    });

    testWidgets('an owner who works alone reads what a key is', (tester) async {
      final shop = PeopleShop();
      shop.auth.staff = [shop.auth.user];
      shop.auth.elsewhere = [];
      await shop.show(tester, const PeopleScreen());
      expect(find.text('Does somebody help you?'), findsOneWidget);
      await _tap(tester, find.text('Give a key'));
      expect(shop.opened, [(AppRoutes.giveKey, null)]);
    });

    testWidgets('are not for somebody who may not add people', (tester) async {
      final shop = PeopleShop(
        user: testOwner().copyWith(role: 'staff', roleId: 'staff'),
      );
      for (final page in <Widget>[
        const PeopleScreen(),
        const PersonScreen(uid: 'u2'),
        const JobsScreen(),
        const JobScreen(),
      ]) {
        await shop.show(tester, page);
        expect(find.textContaining('is not open for you'), findsOneWidget);
        expect(find.byType(ShopHouse), findsNothing);
        expect(find.byType(TinyHouse), findsNothing);
      }
      expect(shop.auth.staffAsked, 0, reason: 'nobody is asked for either');
    });
  });

  group('one person', () {
    testWidgets('a tap on a room says and saves what it opens', (tester) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'job_counter');
      shop.roles.list.add(ShopRooms.jobOf('job_counter')!.roleIn('c1')!);
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      expect(_light(tester, 'Counter'), RoomLight.on);
      expect(_light(tester, 'Godown'), RoomLight.off);
      expect(find.textContaining('They can: sell, take money'), findsOneWidget);
      expect(find.textContaining('see what you pay and earn'), findsOneWidget);
      expect(_save('Save'), findsNothing, reason: 'nothing to save yet');

      await _tap(tester, find.text('Godown'));
      expect(_light(tester, 'Godown'), RoomLight.on);
      expect(find.textContaining('add stock'), findsOneWidget);
      await _tapAndRead(tester, _save('Save'));
      final saved = shop.auth.calls.single;
      expect(saved, startsWith('rights u2 {'));
      expect(saved, contains('canStockIn: true'));
      expect(saved, isNot(contains('false')));
      expect(saved, isNot(contains('canUseFastPos')), reason: 'had it before');

      // Back with one tap.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(shop.auth.calls.last, contains('canStockIn: false'));
      await _later(tester);
    });

    testWidgets('tapped by mistake, tapped again, nothing is left', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'job_counter');
      shop.roles.list.add(ShopRooms.jobOf('job_counter')!.roleIn('c1')!);
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      for (final room in ['Godown', 'Price tags', 'Eraser']) {
        await _tap(tester, find.text(room));
        await _tap(tester, find.text(room));
        expect(_save('Save'), findsNothing, reason: room);
      }
      // Or all at once.
      await _tap(tester, find.text('Khata'));
      await _tap(tester, find.text('Godown'));
      await _tap(tester, find.text('As before'));
      expect(_save('Save'), findsNothing);
      expect(_light(tester, 'Khata'), RoomLight.off);
    });

    testWidgets('a half open room opens first, and closes then', (
      tester,
    ) async {
      final shop = PeopleShop();
      // Ravi may correct the stock, and nothing else with the eraser.
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      expect(_light(tester, 'Eraser'), RoomLight.half);
      expect(find.text('some things'), findsWidgets);
      await _tap(tester, find.text('Eraser'));
      expect(_light(tester, 'Eraser'), RoomLight.on);
      await _tap(tester, find.text('Eraser'));
      expect(_light(tester, 'Eraser'), RoomLight.off);
      await _tap(tester, _save('Save'));
      expect(shop.auth.calls.single, contains('canAdjustStock: false'));
      await _later(tester);
    });

    testWidgets('the cupboard asks whether it is really the owner', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'viewer');
      final viewer = shop.roles.list.indexWhere((r) => r.id == 'viewer');
      shop.roles.list[viewer] = shop.roles.list[viewer].copyWith(
        permissions: {AppPermissions.viewProducts: true},
      );
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Your cupboard'));
      await _tap(tester, _save('Save'));
      expect(find.text('Is it you?'), findsOneWidget);
      expect(find.textContaining('for Sunita'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(shop.auth.calls, isEmpty);
      expect(_light(tester, 'Your cupboard'), RoomLight.on, reason: 'not lost');

      await _tap(tester, _save('Save'));
      await tester.enterText(find.byType(TextField), 'mine');
      await _tap(tester, _save('Open it'));
      expect(shop.auth.calls.single, endsWith('said mine'));
      await _later(tester);

      // Closing it asks nobody.
      await _tap(tester, find.text('Your cupboard'));
      await _tap(tester, _save('Save'));
      expect(find.text('Is it you?'), findsNothing);
      expect(shop.auth.calls, hasLength(2));
      await _later(tester);
    });

    testWidgets('what is different for them is told in rooms', (tester) async {
      final shop = PeopleShop();
      PersonRights rights(Map<String, bool> now) {
        final own = RoleModel(
          id: 'p_u2',
          name: 'Ravi',
          permissions: now,
          companyId: 'c1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          personUid: 'u2',
          basedOn: 'staff',
        );
        return PersonRights.ofRole(
          'p_u2',
          (id) => id == 'p_u2' ? own : shop.roles.getRoleById(id),
        );
      }

      final staff = shop.roles.getRoleById('staff')!.permissions;
      String words(Map<String, bool> now) =>
          specialInWords(rights(now), used: (_) => true, atMost: 2);
      final khata = ShopRooms.switched(staff, ShopRooms.khata, open: true);
      expect(words(khata), 'Also: Khata.');
      expect(
        words(ShopRooms.switched(khata, ShopRooms.godown, open: false)),
        startsWith('Also: Khata. Not: Godown'),
      );
      expect(
        words({...staff, AppPermissions.adjustStock: true}),
        'Can: Correct stock.',
      );
      expect(words(staff), isEmpty);
    });

    testWidgets('what was refused is said, and stays on the page', (
      tester,
    ) async {
      final shop = PeopleShop()..auth.noKey = 'No internet. Check it.';
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Khata'));
      await _tap(tester, _save('Save'));
      expect(find.text('No internet. Check it.'), findsOneWidget);
      expect(_light(tester, 'Khata'), RoomLight.on);
      expect(_save('Save'), findsOneWidget);
      await _later(tester);
    });

    testWidgets('as everybody with the job again, nothing of their own stays', (
      tester,
    ) async {
      final shop = PeopleShop();
      final own = RoleModel.ownKeyId('u2');
      final staff = shop.roles.getRoleById('staff')!;
      shop.roles.list.add(
        RoleModel(
          id: own,
          name: 'Ravi Menon',
          permissions: {...staff.permissions, AppPermissions.adjustStock: true},
          companyId: 'c1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
          personUid: 'u2',
          basedOn: 'staff',
        ),
      );
      shop.auth.staff[1] = _withKey('u2', 'Ravi Menon', own);
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Every switch'));
      await _tap(tester, find.text('Stock work'));
      expect(find.text('More than their job'), findsOneWidget);
      await _tap(tester, find.text('Correct stock'));
      await _tap(tester, _save('Save'));
      expect(shop.auth.calls, ['role u2 staff']);
      await _later(tester);
    });

    testWidgets('a single switch brings what it needs, and says so', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'nothing');
      shop.roles.list.add(
        RoleModel(
          id: 'nothing',
          name: 'Helper',
          permissions: {
            ...AppPermissions.allFalse(),
            AppPermissions.viewInvoices: true,
          },
          companyId: 'c1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      expect(find.textContaining('They can: do nothing yet'), findsOneWidget);
      await _tap(tester, find.text('Every switch'));
      await _tap(tester, find.text('Bills and money'));
      await _tapAndRead(tester, find.text('Sell at the counter'));
      expect(
        find.text('Also on: Goods went out, Make bills.'),
        findsOneWidget,
        reason: 'the counter was allowed, and the first sale refused',
      );
      await _tap(tester, _save('Save'));
      expect(
        shop.auth.calls.single,
        'rights u2 {canStockOut: true, canCreateInvoices: true, '
        'canUseFastPos: true}',
      );
      await _later(tester);
    });

    testWidgets('nobody is offered the switches that open all the others', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1600);
      await _tap(tester, find.text('Every switch'));
      expect(find.text('Let people in and out'), findsNothing);
      // The one group that held only these is not there at all.
      expect(find.widgetWithText(ExpansionTile, 'People'), findsNothing);

      // Who has it keeps it, and it can be taken away.
      shop.roles.list.add(
        RoleModel(
          id: 'chief',
          name: 'Chief',
          permissions: const {AppPermissions.manageUsers: true},
          companyId: 'c1',
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );
      shop.auth.staff[1] = _withKey('u2', 'Ravi Menon', 'chief');
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1600);
      await _tap(tester, find.text('Every switch'));
      await _tap(tester, find.widgetWithText(ExpansionTile, 'People'));
      expect(find.text('Say what a job may do'), findsNothing);
      await _tap(tester, find.text('Let people in and out'));
      await _tap(tester, _save('Save'));
      expect(shop.auth.calls, ['rights u2 {canManageUsers: false}']);
      await _later(tester);
    });

    testWidgets('a second owner has no switches that would do nothing', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = shop.auth.staff[1].copyWith(
        role: 'admin',
        roleId: 'admin',
        permissions: const {},
      );
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      expect(find.textContaining('They are a second owner'), findsOneWidget);
      expect(find.text('Every switch'), findsNothing);
      await _tap(tester, find.text('Khata'));
      expect(_light(tester, 'Khata'), RoomLight.on);
      expect(_save('Save'), findsNothing);
      // Another job is the way to give them less.
      expect(find.text('Second owner'), findsWidgets);
    });

    testWidgets('nobody touches the owner', (tester) async {
      final shop = PeopleShop(user: testOwner().copyWith(uid: 'me'));
      shop.auth.staff.insert(0, testOwner().copyWith(name: 'Asha'));
      await shop.show(tester, PersonScreen(uid: testOwner().uid), height: 1200);
      expect(find.textContaining('The shop is theirs'), findsOneWidget);
      expect(find.text('Remove from the shop'), findsNothing);
      expect(find.text('Every switch'), findsNothing);
    });

    testWidgets('leaving with something changed asks first', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Khata'));
      final dynamic app = tester.state(find.byType(WidgetsApp));
      await app.didPopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave without saving?'), findsOneWidget);
    });

    testWidgets('their key is shown again, and changed', (tester) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'staff');
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      expect(find.textContaining('Key KX7M 2QPA'), findsOneWidget);
      await _tap(tester, find.text('Their key'));
      expect(find.textContaining('did not load'), findsNothing);
      expect(find.textContaining('not written down'), findsOneWidget);
      await _later(tester);

      shop.auth.keys['u2'] = const HelperKey(
        uid: 'u2',
        number: 'KX7M2QPA',
        digits: '471902',
        name: 'Sunita',
      );
      await _tap(tester, find.text('Their key'));
      expect(tester.widget<ToyKey>(find.byType(ToyKey)).digits, '471902');
      expect(tester.takeException(), isNull);

      // Somebody with an email has none.
      await shop.show(tester, const PersonScreen(uid: 'u3'), height: 1400);
      expect(find.text('Their key'), findsNothing);
    });

    testWidgets('are out after one yes, and the old code is spoken of', (
      tester,
    ) async {
      for (final (removal, words) in [
        (Removal.done, findsNothing),
        (Removal.codeStillOld, findsOneWidget),
      ]) {
        final shop = PeopleShop()..auth.removal = removal;
        await shop.show(
          tester,
          _over(const PersonScreen(uid: 'u2')),
          height: 1400,
        );
        await _tap(tester, find.text('in'));
        await _tap(tester, find.text('Remove from the shop'));
        expect(
          find.textContaining('Your shop code changes too'),
          findsOneWidget,
        );
        expect(shop.auth.calls, isEmpty);
        await _tapAndRead(
          tester,
          find.widgetWithText(OutlinedButton, 'Remove'),
        );
        expect(shop.auth.calls, ['remove u2']);
        expect(find.textContaining('still the one they know'), words);
        expect(find.textContaining('Ravi Menon is out'), findsOneWidget);
        // Back where one came from, not on a page about nobody.
        expect(find.byType(PersonScreen), findsNothing);
        await _later(tester);
      }

      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'staff');
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Take the key back'));
      expect(find.textContaining('opens nothing any more'), findsOneWidget);
      await _tap(tester, find.text('Cancel'));
      expect(shop.auth.calls, isEmpty);
    });
  });

  group('another job', () {
    testWidgets('is one tap on a picture, and one back', (tester) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = _withKey('u2', 'Sunita', 'staff');
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Counter and godown').first);
      expect(find.text('What will Sunita do?'), findsOneWidget);
      expect(
        tester
            .widgetList<JobCard>(find.byType(JobCard))
            .where((card) => card.chosen)
            .single
            .job
            .roleId,
        'staff',
      );
      // Six digits are too few for a second owner.
      expect(find.text('Second owner'), findsNothing);
      await _tapAndRead(tester, find.text('In the godown'));
      expect(shop.auth.calls, ['role u2 job_godown, a new role']);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(shop.auth.calls.last, 'role u2 staff');
      await _later(tester);
    });

    testWidgets('asks about what is special for them', (tester) async {
      for (final keep in [false, true]) {
        final shop = PeopleShop();
        final viewer = shop.roles.list.indexWhere((r) => r.id == 'viewer');
        shop.roles.list[viewer] = shop.roles.list[viewer].copyWith(
          permissions: {AppPermissions.viewProducts: true},
        );
        await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
        await _tap(tester, find.text('Counter and godown').first);
        expect(
          find.descendant(
            of: find.byType(SlideUpSheet),
            matching: find.text('Can: Correct stock.'),
          ),
          findsOneWidget,
        );
        if (keep) {
          await _tap(tester, find.text('Keep what is special for them'));
        }
        await _tap(tester, find.text('Only looks'));
        expect(shop.auth.calls, [
          'role u2 viewer${keep ? ' {canAdjustStock: true}' : ''}',
        ]);
        await _later(tester);
      }
    });

    testWidgets('that opens the cupboard asks for the own password', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.auth.staff[1] = shop.auth.staff[1].copyWith(permissions: const {});
      final staff = shop.roles.list.indexWhere((r) => r.id == 'staff');
      shop.roles.list[staff] = shop.roles.list[staff].copyWith(
        permissions: {
          ...shop.roles.list[staff].permissions,
          AppPermissions.viewCosts: false,
        },
      );
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Counter and godown').first);
      await _tap(tester, find.text('Second owner'));
      expect(shop.auth.calls, isEmpty);
      await tester.enterText(find.byType(TextField), 'mine');
      await _tap(tester, _save('Give the job'));
      expect(shop.auth.calls, ['role u2 admin, said mine']);
      await _later(tester);
    });

    testWidgets('waits until what was changed is saved', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Khata'));
      await _tap(tester, find.text('Counter and godown').first);
      expect(find.byType(JobCard), findsNothing);
      expect(find.textContaining('Save or go back first'), findsOneWidget);
      await _later(tester);
    });

    testWidgets('a helper who adds people gives only the jobs there are', (
      tester,
    ) async {
      final shop = PeopleShop(
        user: testOwner().copyWith(
          uid: 'me',
          role: 'staff',
          roleId: 'staff',
          permissions: {AppPermissions.manageUsers: true},
        ),
      );
      await shop.show(tester, const PersonScreen(uid: 'u2'), height: 1400);
      await _tap(tester, find.text('Counter and godown').first);
      final names = [
        for (final card in tester.widgetList<JobCard>(find.byType(JobCard)))
          card.job.name,
      ];
      expect(names, contains('Runs the shop'));
      expect(names, isNot(contains('In the godown')));
      expect(names, isNot(contains('Second owner')));
    });
  });

  group('the jobs', () {
    testWidgets('one that nobody has yet is made when it is changed', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(tester, const JobsScreen(), height: 1600);
      await _tap(tester, find.text('At the counter'));
      final (route, role) = shop.opened.single;
      expect(route, AppRoutes.roleEditor);

      await shop.show(
        tester,
        JobScreen(role: role! as RoleModel),
        height: 1600,
      );
      expect(_light(tester, 'Counter'), RoomLight.on);
      expect(find.text('Nobody has this job now.'), findsOneWidget);
      await _tap(tester, find.text('Godown'));
      await _tap(tester, _save('Save'));
      final made = shop.roles.made.single;
      expect(made.id, 'job_counter');
      expect(made.name, 'At the counter');
      expect(made.permissions[AppPermissions.stockIn], isTrue);
      expect(made.permissions[AppPermissions.useFastPos], isTrue);
      expect(shop.auth.calls, isEmpty);
      await _later(tester);
    });

    testWidgets('are changed for everybody who has them, by name', (
      tester,
    ) async {
      final shop = PeopleShop();
      shop.auth.withRole = {
        'cashier': ['Meena', 'Imran'],
      };
      await shop.show(
        tester,
        _over(JobScreen(role: shop.roles.getRoleById('cashier'))),
        height: 1600,
      );
      await _tap(tester, find.text('in'));
      expect(find.text('It counts for all 2'), findsOneWidget);
      await _tap(tester, find.text('Khata'));
      await tester.enterText(find.byType(TextField), 'Cashier');
      await tester.pumpAndSettle();
      await _tapAndRead(tester, _save('Save'));
      expect(find.text('Saved for Meena and Imran'), findsOneWidget);
      expect(shop.auth.calls.single, startsWith('change cashier Cashier {'));
      expect(shop.auth.calls.single, isNot(contains('canViewProducts')));
      await _later(tester);
    });

    testWidgets('one somebody has is deleted only with a new one for them', (
      tester,
    ) async {
      final shop = PeopleShop();
      Future<void> delete() async {
        await shop.show(
          tester,
          JobScreen(role: shop.roles.getRoleById('cashier')),
          height: 1600,
        );
        await tester.tap(find.byTooltip('More'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
      }

      shop.auth.withRole = {
        'cashier': ['Meena', longName],
      };
      await delete();
      expect(find.textContaining('Meena and $longName have'), findsOneWidget);
      final button = find.widgetWithText(ElevatedButton, 'Delete');
      expect(tester.widget<ElevatedButton>(button).enabled, isFalse);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      // Nobody becomes a second owner by an accident.
      expect(find.text('Second owner'), findsNothing);
      await tester.tap(find.text('Only looks').last);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(shop.auth.calls, ['delete cashier, viewer instead']);
      await _later(tester);

      shop.auth.withRole = {};
      await delete();
      expect(find.text('Nobody has this job.'), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(shop.auth.calls.last, 'delete cashier, staff instead');
      await _later(tester);
    });

    testWidgets('one like it starts from it, and the ready ones stay', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(
        tester,
        JobScreen(role: shop.roles.getRoleById('manager')),
        height: 1600,
      );
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Delete'), findsNothing);
      await tester.tap(find.text('Make one like it'));
      await tester.pumpAndSettle();
      expect(shop.roles.made.single.name, 'Like Runs the shop');
      expect(find.text('Like Runs the shop'), findsWidgets);

      // Nothing to change or to copy where everything is open.
      await shop.show(
        tester,
        JobScreen(role: shop.roles.getRoleById('admin')),
        height: 1600,
      );
      expect(find.byTooltip('More'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('no room can be closed'), findsOneWidget);
    });
  });

  testWidgets('somebody in another shop has a page like all the others', (
    tester,
  ) async {
    final shop = PeopleShop();
    shop.auth.elsewhere = const [
      WorkspaceMember(
        uid: 'u5',
        name: 'Sunita Pawar',
        email: 's@demo.test',
        roleId: 'staff',
        role: 'staff',
      ),
    ];
    await shop.show(tester, const PersonScreen(uid: 'u5'), height: 1400);
    expect(_light(tester, 'Counter'), RoomLight.on);
    await _tap(tester, find.text('Khata'));
    await _tap(tester, _save('Save'));
    expect(shop.auth.calls.single, startsWith('rights u5 {'));
    await _later(tester);
  });
}
