import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/super_admin/super_admin_company_screen.dart';
import 'package:stock_management/screens/super_admin/super_admin_shell.dart';

import 'super_admin_platform.dart';

// The console can switch off and delete real businesses. These tests hold every
// question that stands before it as strict as it is.

/// Only what looking inside a company touches.
class _Auth implements AuthProvider {
  String? inside;

  @override
  void beginInspection({
    required String companyId,
    required String companyName,
  }) => inside = companyId;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

void main() {
  late PretendPlatform platform;
  late SuperAdminProvider provider;

  setUp(() => SharedPreferences.setMockInitialValues({}));

  /// The page of the company [id], over an empty page it can go back to.
  Future<void> openCompany(WidgetTester tester, String id) async {
    screenOf(tester, const Size(500, 2600));
    platform = PretendPlatform();
    provider = await platformAdmin(platform);
    await tester.pumpWidget(
      consoleApp(
        provider,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => SuperAdminCompanyScreen(
                    company: provider.companyById(id)!,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
  }

  /// The button in the question that says yes.
  Finder yes(String label) => find.descendant(
    of: find.byType(AlertDialog),
    matching: find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    ),
  );

  bool canPress(WidgetTester tester, Finder button) =>
      tester.widget<ButtonStyleButton>(button).onPressed != null;

  group('Stop this company', () {
    testWidgets('asks first, and no means no', (tester) async {
      await openCompany(tester, 'c1');
      await tester.tap(find.text('Stop this company'));
      await _settle(tester);
      expect(find.text('Stop this company?'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('Gupta General Store'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(platform.asked, isEmpty);

      await tester.tap(find.text('Stop this company'));
      await _settle(tester);
      // Beside the question is a no as well.
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(platform.asked, isEmpty);
    });

    testWidgets('stops it with the same stored reason as ever', (tester) async {
      await openCompany(tester, 'c1');
      await tester.tap(find.text('Stop this company'));
      await _settle(tester);
      await tester.tap(yes('Stop'));
      await _settle(tester);
      // The people of the company read this reason.
      expect(platform.asked, ['suspended c1 (Suspended by platform admin)']);
      // And the page follows: now it can be started again.
      expect(find.text('Stop this company'), findsNothing);
      expect(find.text('Start it again'), findsOneWidget);
      expect(find.text('Delete this company'), findsOneWidget);
      expect(find.text('Delete forever'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a stopped company starts again without a question', (
    tester,
  ) async {
    await openCompany(tester, 'c4');
    expect(find.text('Stop this company'), findsNothing);
    await tester.tap(find.text('Start it again'));
    await _settle(tester);
    expect(platform.asked, ['active c4 ()']);
    expect(find.text('Stop this company'), findsOneWidget);
  });

  group('Delete this company', () {
    testWidgets('needs the exact name', (tester) async {
      await openCompany(tester, 'c1');
      await tester.tap(find.text('Delete this company'));
      await _settle(tester);
      expect(find.text('Delete this company?'), findsOneWidget);

      final delete = yes('Delete');
      expect(canPress(tester, delete), isFalse);
      for (final wrong in [
        'Gupta',
        'gupta general store',
        'Gupta General Stores',
        'delete',
        '   ',
      ]) {
        await tester.enterText(find.byType(TextField), wrong);
        await tester.pump();
        expect(canPress(tester, delete), isFalse, reason: '"$wrong"');
        await tester.tap(delete, warnIfMissed: false);
        await _settle(tester);
      }
      // Return on the keyboard is not a yes either.
      await tester.enterText(find.byType(TextField), 'Gupta General Store');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _settle(tester);
      expect(platform.asked, isEmpty);
      expect(canPress(tester, delete), isTrue);

      await tester.tap(delete);
      await _settle(tester);
      expect(platform.asked, ['deleted c1 (Deleted by platform admin)']);
      // It used to throw while the question was closing.
      expect(tester.takeException(), isNull);
    });

    testWidgets('can be called off with the name typed', (tester) async {
      await openCompany(tester, 'c1');
      await tester.tap(find.text('Delete this company'));
      await _settle(tester);
      await tester.enterText(find.byType(TextField), 'Gupta General Store');
      await tester.pump();
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(platform.asked, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('Delete forever', () {
    testWidgets('is only there for a deleted company', (tester) async {
      for (final id in ['c1', 'c4']) {
        await openCompany(tester, id);
        expect(find.text('Delete forever'), findsNothing, reason: id);
        expect(find.text('Bring it back'), findsNothing, reason: id);
        await tester.pageBack();
        await _settle(tester);
      }
      await openCompany(tester, 'c5');
      expect(find.text('Delete forever'), findsOneWidget);
      expect(find.text('Bring it back'), findsOneWidget);
      expect(find.text('Stop this company'), findsNothing);
      expect(find.text('Delete this company'), findsNothing);
    });

    testWidgets('needs the exact name, and cannot be left halfway', (
      tester,
    ) async {
      await openCompany(tester, 'c5');
      platform.purge = Completer<void>();
      await tester.tap(find.text('Delete forever'));
      await _settle(tester);
      expect(find.textContaining('There are no backups'), findsWidgets);

      final purge = yes('Delete forever');
      expect(canPress(tester, purge), isFalse);
      await tester.enterText(find.byType(TextField), 'old shop');
      await tester.pump();
      expect(canPress(tester, purge), isFalse);
      await tester.enterText(find.byType(TextField), 'Old Shop');
      await tester.pump();
      await tester.tap(purge);
      await _settle(tester);
      expect(platform.asked, ['purge c5']);
      expect(find.text('Deleting stock ledger: 1,500'), findsOneWidget);

      // Neither a tap beside it nor the back button of the phone closes it.
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text('Deleting stock ledger: 1,500'), findsOneWidget);

      platform.purge!.complete();
      await _settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SuperAdminCompanyScreen), findsNothing);
      expect(find.text('The company is deleted forever'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a deleted company comes back without a question', (
      tester,
    ) async {
      await openCompany(tester, 'c5');
      await tester.tap(find.text('Bring it back'));
      await _settle(tester);
      expect(platform.asked, ['active c5 ()']);
    });
  });

  group('several companies at once', () {
    Future<void> openList(WidgetTester tester) async {
      screenOf(tester, const Size(500, 2600));
      platform = PretendPlatform();
      provider = await platformAdmin(platform);
      await tester.pumpWidget(consoleApp(provider, const SuperAdminShell()));
      await _settle(tester);
      await tester.tap(find.text('Companies'));
      await _settle(tester);
    }

    testWidgets('are named in the question before they are stopped', (
      tester,
    ) async {
      await openList(tester);
      await tester.tap(find.byTooltip('More'));
      await _settle(tester);
      await tester.tap(find.text('Choose companies'));
      await _settle(tester);
      expect(find.text('Tap the companies you want'), findsOneWidget);
      // Nothing is chosen, so there is nothing to stop.
      expect(find.text('Stop'), findsNothing);

      await tester.tap(find.text('Gupta General Store'));
      await tester.pump();
      await tester.tap(find.text('Rangoli Textiles'));
      await _settle(tester);
      expect(find.text('2 chosen'), findsOneWidget);

      await tester.tap(find.text('Stop'));
      await _settle(tester);
      expect(find.text('Stop 2 companies?'), findsOneWidget);
      expect(
        find.textContaining('Gupta General Store and Rangoli Textiles cannot'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(platform.asked, isEmpty);
      expect(find.text('2 chosen'), findsOneWidget);

      await tester.tap(find.text('Stop'));
      await _settle(tester);
      await tester.tap(yes('Stop'));
      await _settle(tester);
      expect(platform.asked, [
        'suspended c1 (Bulk Suspend from the platform console)',
        'suspended c3 (Bulk Suspend from the platform console)',
      ]);
      // The bar is gone, so the same tap cannot hit them twice.
      expect(find.textContaining('chosen'), findsNothing);
    });

    testWidgets('start again after a question', (tester) async {
      await openList(tester);
      await tester.longPress(find.text('Sai Medical & General'));
      await _settle(tester);
      await tester.tap(find.text('Start again'));
      await _settle(tester);
      expect(platform.asked, isEmpty);
      await tester.tap(yes('Start again'));
      await _settle(tester);
      expect(platform.asked, [
        'active c4 (Bulk Reactivate from the platform console)',
      ]);
    });

    testWidgets('are let go when a filter hides them', (tester) async {
      // Or "2 chosen" would stop a company nobody can see.
      await openList(tester);
      await tester.longPress(find.text('Gupta General Store'));
      await _settle(tester);
      await tester.tap(find.text('Sai Medical & General'));
      await _settle(tester);
      expect(find.text('2 chosen'), findsOneWidget);
      await tester.tap(find.text('Stopped (1)'));
      await _settle(tester);
      expect(find.text('1 chosen'), findsOneWidget);
    });

    testWidgets('a tap opens a company only when none is being chosen', (
      tester,
    ) async {
      await openList(tester);
      await tester.longPress(find.text('Gupta General Store'));
      await _settle(tester);
      await tester.tap(find.text('Rangoli Textiles'));
      await _settle(tester);
      expect(find.byType(SuperAdminCompanyScreen), findsNothing);
      await tester.tap(find.byTooltip('Done choosing'));
      await _settle(tester);
      await tester.tap(find.text('Rangoli Textiles'));
      await _settle(tester);
      expect(find.byType(SuperAdminCompanyScreen), findsOneWidget);
    });
  });

  group('Look inside', () {
    late _Auth auth;

    Future<void> open(WidgetTester tester, String id) async {
      screenOf(tester, const Size(500, 2600));
      platform = PretendPlatform();
      provider = await platformAdmin(platform);
      auth = _Auth();
      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: consoleApp(
            provider,
            SuperAdminCompanyScreen(company: provider.companyById(id)!),
          ),
        ),
      );
      await _settle(tester);
    }

    testWidgets('asks, and then writes the visit down', (tester) async {
      await open(tester, 'c1');
      await tester.tap(find.text('Look inside'));
      await _settle(tester);
      expect(find.text('Look inside Gupta General Store?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(platform.asked, isEmpty);
      expect(auth.inside, isNull);

      await tester.tap(find.text('Look inside'));
      await _settle(tester);
      await tester.tap(yes('Look inside'));
      await _settle(tester);
      expect(platform.asked, ['enter c1']);
      expect(auth.inside, 'c1');
      expect(provider.inspectCompanyId, 'c1');
    });

    testWidgets('says that a stopped company shows nothing', (tester) async {
      await open(tester, 'c4');
      // Not the next step for a company with nothing to see, but still there.
      expect(find.text('Look inside'), findsNothing);
      await tester.tap(find.byIcon(Icons.visibility_rounded));
      await _settle(tester);
      expect(
        find.textContaining('you only see the page that says so'),
        findsOneWidget,
      );
    });
  });
}
