import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/screens/auth/key_screen.dart';
import 'package:stock_management/screens/users/give_key_screen.dart';
import 'package:stock_management/screens/users/job_card.dart';
import 'package:stock_management/services/key_service.dart';
import 'package:stock_management/services/keys_on_device.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/brand/toy_key.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../inside/people_test_app.dart';

/// Phones first, small letters and big ones, day and night, then computers.
const _sizes = [
  (360.0, 640.0, 1.0, false),
  (360.0, 640.0, 1.3, true),
  (390.0, 844.0, 2.0, false),
  (1028.0, 760.0, 1.0, false),
  (1216.0, 800.0, 1.0, true),
  (1696.0, 1000.0, 1.0, false),
];

const _tag = KeyTag(number: 'KX7M2QPA', shop: 'Sharma Kirana', name: 'Sunita');

/// Lets in whoever types 471902.
class _Door extends AuthProvider {
  final tried = <String>[];
  String? _why;

  @override
  String? get errorMessage => _why;

  @override
  void clearError() => _why = null;

  @override
  Future<bool> loginWithKey(KeyTag key, String digits) async {
    tried.add('${key.number} $digits');
    if (digits == '471902') return true;
    _why = 'These digits do not fit.';
    return false;
  }
}

Future<void> _down(WidgetTester tester) async {
  for (final list in find.byType(Scrollable).evaluate().toList()) {
    final at = (list as StatefulElement).state as ScrollableState;
    if (!at.mounted || at.position.axis == Axis.horizontal) continue;
    at.position.jumpTo(at.position.maxScrollExtent);
    await tester.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.ensureVisible(what.first);
  await tester.pumpAndSettle();
  await tester.tap(what.first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  group('giving a key', () {
    testWidgets('is one name and one tap', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      expect(find.text('Who is it?'), findsOneWidget);
      expect(find.text('What will they do?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), ' Sunita ');
      await _tap(tester, find.text('At the counter'));

      // The shop does not have that job yet, so it comes along.
      expect(shop.auth.calls, ['key Sunita job_counter, a new role']);
      // The page is now the place where the key is handed over.
      expect(find.text('Sunita’s key'), findsOneWidget);
      final key = tester.widget<ToyKey>(find.byType(ToyKey));
      expect(key.name, 'Sunita');
      expect(key.digits, '471902');
      expect(find.text('Key number KX7M 2QPA'), findsOneWidget);
      expect(
        find.widgetWithText(ShimmerButton, 'Send on WhatsApp'),
        findsOneWidget,
      );
      expect(find.textContaining('six digits yourself'), findsOneWidget);

      await _tap(tester, find.text('Give another key'));
      expect(find.text('Who is it?'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
    });

    testWidgets('asks for a name first, and twice a tap is one key', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      await _tap(tester, find.text('In the godown'));
      expect(find.text('Write the name first'), findsOneWidget);
      expect(shop.auth.calls, isEmpty);

      await tester.enterText(find.byType(TextField), 'Imran');
      await tester.pumpAndSettle();
      expect(find.text('Write the name first'), findsNothing);
      await tester.ensureVisible(find.text('In the godown'));
      await tester.tap(find.text('In the godown'));
      await tester.tap(find.text('In the godown'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(shop.auth.calls, hasLength(1));
    });

    testWidgets('asks who holds the phone before it opens the cupboard', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      await tester.enterText(find.byType(TextField), 'Mehta ji');
      await _tap(tester, find.text('My accountant'));
      expect(shop.auth.calls, isEmpty);
      expect(find.text('Is it you?'), findsOneWidget);

      // Not without a password, and closing it makes no key.
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Make the key'));
      expect(find.text('Type your password'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(shop.auth.calls, isEmpty);

      await _tap(tester, find.text('My accountant'));
      await tester.enterText(find.byType(TextField).last, 'mine');
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Make the key'));
      expect(shop.auth.calls, [
        'key Mehta ji job_accountant, a new role, said mine',
      ]);
      expect(find.text('Mehta ji’s key'), findsOneWidget);
    });

    testWidgets('keeps the name when no key was made, and says why', (
      tester,
    ) async {
      final shop = PeopleShop()..auth.noKey = 'No internet. Check it.';
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      await tester.enterText(find.byType(TextField), 'Sunita');
      await _tap(tester, find.text('At the counter'));
      expect(find.text('No internet. Check it.'), findsOneWidget);
      expect(find.text('Sunita'), findsOneWidget);
      expect(find.byType(ToyKey), findsNothing);
    });

    testWidgets('offers the jobs the owner made, and a second owner by email', (
      tester,
    ) async {
      final shop = PeopleShop();
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      final jobs = [
        for (final card in tester.widgetList<JobCard>(find.byType(JobCard)))
          card.job.name,
      ];
      expect(jobs.take(6), [
        'At the counter',
        'In the godown',
        'Counter and godown',
        'Runs the shop',
        'My accountant',
        'Only looks',
      ]);
      expect(jobs[6], startsWith('Cashier at the counter'));
      expect(jobs.last, 'Second owner');

      await _tap(tester, find.text('Second owner'));
      expect(find.text('A second owner'), findsOneWidget);
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Rohit');
      await tester.enterText(fields.at(1), 'rohit@shop.test');
      await tester.enterText(fields.at(2), 'secret-1');
      await tester.enterText(fields.at(3), 'mine');
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Let them in'));
      expect(shop.auth.calls, ['add Rohit rohit@shop.test admin']);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
    });

    testWidgets('an email that has an account gets an invite, with the job', (
      tester,
    ) async {
      final shop = PeopleShop()..auth.hiring = Hiring.hasAccount;
      await shop.show(tester, const GiveKeyScreen(), height: 1000);
      await _tap(tester, find.text('They have an email or an account here'));
      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Meena');
      await tester.enterText(fields.at(1), 'meena@ca.test');
      await tester.enterText(fields.at(2), 'secret-1');
      await tester.enterText(fields.at(3), 'mine');
      await _tap(tester, find.byType(DropdownButtonFormField<String>));
      await tester.tap(find.text('My accountant').last);
      await tester.pumpAndSettle();
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Let them in'));
      expect(shop.auth.calls, ['add Meena meena@ca.test job_accountant']);

      // The other way stands ready, and nothing has to be chosen again.
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Make an invite'));
      // It opens the cupboard, so whoever holds the phone says who they are.
      expect(find.text('Is it you?'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'mine');
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Make the invite'));
      expect(
        shop.auth.calls.last,
        'invite job_accountant, a new role, said mine',
      );
      expect(find.text('An invite: My accountant'), findsOneWidget);
      expect(find.text('WMQ8W4'), findsOneWidget);
    });

    testWidgets('fits every screen, before and after', (tester) async {
      for (final (width, height, text, dark) in _sizes) {
        final shop = PeopleShop();
        Future<void> show() => shop.show(
          tester,
          const GiveKeyScreen(),
          width: width,
          height: height,
          text: text,
          dark: dark,
        );
        await show();
        expect(tester.takeException(), isNull, reason: '$width x$text');
        await shoot(tester, 'give_${width.toInt()}_$text');
        await _down(tester);
        expect(tester.takeException(), isNull, reason: 'end, $width x$text');

        await show();
        await tester.enterText(find.byType(TextField), longName);
        await _tap(tester, find.text('At the counter'));
        expect(tester.takeException(), isNull, reason: 'key, $width x$text');
        expect(find.byType(ToyKey), findsOneWidget);
        await shoot(tester, 'given_${width.toInt()}_$text');
        await _down(tester);
        expect(tester.takeException(), isNull, reason: 'key end, $width');
        await shoot(tester, 'given_end_${width.toInt()}_$text');
      }
    });

    testWidgets('new digits cut a new key', (tester) async {
      final shop = PeopleShop();
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      await tester.enterText(find.byType(TextField), 'Sunita');
      await _tap(tester, find.text('At the counter'));
      await _tap(tester, find.text('New digits'));
      expect(find.textContaining('open nothing any more'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'New digits'));
      await tester.pumpAndSettle();
      expect(shop.auth.calls.last, 'digits new');
      expect(tester.widget<ToyKey>(find.byType(ToyKey)).digits, '208331');
    });

    testWidgets('the link is copied without the digits', (tester) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      final shop = PeopleShop();
      await shop.show(tester, const GiveKeyScreen(), height: 844);
      await tester.enterText(find.byType(TextField), 'Sunita');
      await _tap(tester, find.text('At the counter'));
      await _tap(tester, find.text('Copy the link'));
      expect(copied.single, endsWith('?key=KX7M2QPA'));
      expect(copied.single, isNot(contains('471902')));
    });
  });

  group('opening the shop with a key', () {
    late _Door door;

    Future<void> show(
      WidgetTester tester, {
      String? number,
      Future<KeyTag?> Function(String number)? tagOf,
      List<KeyTag> before = const [],
      double width = 390,
      double height = 844,
      double text = 1,
      bool dark = false,
    }) async {
      SharedPreferences.setMockInitialValues({});
      for (final tag in before.reversed) {
        await KeysOnDevice.remember(tag);
      }
      tester.view.physicalSize = Size(width, height);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      door = _Door();
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          key: UniqueKey(),
          value: door,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(text),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const Scaffold(body: Text('the first page')),
          ),
        ),
      );
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => KeyScreen(
                number: number,
                tagOf: tagOf ?? (n) async => n == _tag.number ? _tag : null,
              ),
            ),
          );
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String digits) async {
      for (final digit in digits.split('')) {
        await tester.ensureVisible(find.text(digit));
        await tester.tap(find.text(digit));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('the link leads to the right door, and six digits open it', (
      tester,
    ) async {
      await show(tester, number: _tag.number);
      expect(find.text('Namaste, Sunita'), findsOneWidget);
      expect(find.text('Sharma Kirana'), findsOneWidget, reason: 'the board');

      await type(tester, '47190');
      // Each digit cuts a tooth.
      expect(tester.widget<ToyKey>(find.byType(ToyKey)).digits, '47190');
      expect(door.tried, isEmpty);
      await type(tester, '2');
      expect(door.tried, ['KX7M2QPA 471902']);
      expect(find.text('the first page'), findsOneWidget);
    });

    testWidgets('wrong digits are said, and one starts again', (tester) async {
      await show(tester, number: _tag.number);
      await type(tester, '111119');
      expect(find.text('These digits do not fit.'), findsOneWidget);
      expect(tester.widget<ToyKey>(find.byType(ToyKey)).digits, isEmpty);
      await type(tester, '4');
      expect(find.text('These digits do not fit.'), findsNothing);
      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pumpAndSettle();
      expect(tester.widget<ToyKey>(find.byType(ToyKey)).digits, isEmpty);
      await type(tester, '471902');
      expect(door.tried, hasLength(2));
      expect(find.text('the first page'), findsOneWidget);
    });

    testWidgets('the number keys of a computer work too', (tester) async {
      await show(tester, number: _tag.number, width: 1216, height: 800);
      for (final key in [
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit9,
        LogicalKeyboardKey.digit0,
        LogicalKeyboardKey.digit2,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.pumpAndSettle();
      expect(door.tried, ['KX7M2QPA 471902']);
    });

    testWidgets('a key that was taken back says so', (tester) async {
      await show(
        tester,
        number: 'KX7M2QPB',
        before: [
          _tag,
          const KeyTag(number: 'KX7M2QPB', shop: 'Sharma Kirana', name: 'Ravi'),
        ],
      );
      expect(find.textContaining('opens nothing any more'), findsOneWidget);
      // And the device forgets it.
      expect((await KeysOnDevice.load()).single.name, 'Sunita');
    });

    testWidgets('no internet is not called a wrong key', (tester) async {
      await show(
        tester,
        number: _tag.number,
        tagOf: (_) async => throw Exception('offline'),
        before: [_tag],
      );
      expect(find.textContaining('No internet'), findsOneWidget);
      expect(find.textContaining('opens nothing'), findsNothing);
      expect(await KeysOnDevice.load(), hasLength(1));
      // The keys of this phone are there all the same.
      await tester.tap(find.text('Sunita'));
      await tester.pumpAndSettle();
      expect(find.text('Namaste, Sunita'), findsOneWidget);
    });

    testWidgets('without a link one types the number, or picks oneself', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('You have a key'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'hello');
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Go to the door'));
      expect(find.textContaining('8 letters and numbers'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'kx7m 2qpa');
      await _tap(tester, find.widgetWithText(ShimmerButton, 'Go to the door'));
      expect(find.text('Namaste, Sunita'), findsOneWidget);
      await _tap(tester, find.text('Not Sunita?'));
      expect(find.text('Namaste, Sunita'), findsNothing);

      // The phone at the counter, used by two.
      await show(
        tester,
        before: [
          _tag,
          const KeyTag(number: 'KX7M2QPB', shop: 'Sharma Kirana', name: 'Ravi'),
        ],
      );
      expect(find.text('Who is it?'), findsOneWidget);
      await _tap(tester, find.text('Ravi'));
      expect(find.text('Namaste, Ravi'), findsOneWidget);
    });

    testWidgets('fits every screen', (tester) async {
      for (final (width, height, text, dark) in _sizes) {
        for (final number in [_tag.number, null]) {
          await show(
            tester,
            number: number,
            tagOf: (n) async =>
                KeyTag(number: n, shop: longName, name: longName),
            before: number == null
                ? const [
                    _tag,
                    KeyTag(number: 'KX7M2QPB', shop: longName, name: longName),
                  ]
                : const [],
            width: width,
            height: height,
            text: text,
            dark: dark,
          );
          expect(tester.takeException(), isNull, reason: '$width x$text');
          await _down(tester);
          expect(tester.takeException(), isNull, reason: 'end $width x$text');
        }
        await show(
          tester,
          number: _tag.number,
          width: width,
          height: height,
          text: text,
          dark: dark,
        );
        await type(tester, '471');
        await shoot(tester, 'door_${width.toInt()}_$text');
        // All of the pad is in view on an ordinary phone, without scrolling.
        if (text == 1) {
          final pad = tester.getBottomLeft(find.text('0')).dy;
          expect(pad, lessThan(height), reason: '$width x $height');
        }
      }
    });
  });
}
