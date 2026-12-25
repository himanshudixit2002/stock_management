import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/providers/connectivity_provider.dart';
import 'package:stock_management/services/offline_queue_service.dart';
import 'package:stock_management/utils/web_device.dart';
import 'package:stock_management/widgets/confirm_sign_out.dart';
import 'package:stock_management/widgets/empty_state_widget.dart';
import 'package:stock_management/widgets/new_version_bar.dart';
import 'package:stock_management/widgets/offline_banner.dart';

class _Network extends ConnectivityPlatform {
  _Network(this.now);
  final ConnectivityResult now;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => [now];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

Future<void> _show(
  WidgetTester tester,
  Widget child, {
  required bool online,
}) async {
  ConnectivityPlatform.instance = _Network(
    online ? ConnectivityResult.wifi : ConnectivityResult.none,
  );
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => ConnectivityProvider(),
      child: MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            size: Size(320, 640),
          ),
          child: child,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the band at the top', () {
    testWidgets('says what still works, with no lines under it', (
      tester,
    ) async {
      await _show(
        tester,
        const Column(children: [OfflineBanner()]),
        online: false,
      );
      final text = find.text('No internet. You can still look and sell');
      expect(text, findsOneWidget);
      final drawn = tester.widget<RichText>(
        find.descendant(of: text, matching: find.byType(RichText)),
      );
      expect(
        drawn.text.style?.decoration ?? TextDecoration.none,
        TextDecoration.none,
      );
    });

    testWidgets('calls what waits by its name', (tester) async {
      for (final (id, operation) in [
        ('s1', 'counterSale'),
        ('s2', 'counterSale'),
        ('g1', 'goodsIn'),
        ('m1', 'takeMoney'),
      ]) {
        await OfflineQueueService().enqueue(
          QueuedMutation(
            id: id,
            companyId: 'c1',
            operation: operation,
            payload: const {},
            createdAt: DateTime(2026),
          ),
        );
      }
      await _show(
        tester,
        const Column(children: [OfflineBanner()]),
        online: false,
      );
      expect(
        find.text(
          'No internet. 2 bills, 1 delivery and 1 payment will be sent when it '
          'is back',
        ),
        findsOneWidget,
      );
    });

    testWidgets('is not there with internet', (tester) async {
      await _show(
        tester,
        const Column(children: [OfflineBanner()]),
        online: true,
      );
      expect(find.textContaining('No internet'), findsNothing);
    });
  });

  group('an empty list', () {
    const list = Scaffold(
      body: EmptyStateWidget(icon: Icons.people, title: 'No customers'),
    );

    testWidgets('admits without internet that it may not be all', (
      tester,
    ) async {
      await _show(tester, list, online: false);
      expect(
        find.text('There is no internet, so this may not be everything.'),
        findsOneWidget,
      );
    });

    testWidgets('says nothing of it with internet', (tester) async {
      await _show(tester, list, online: true);
      expect(find.textContaining('may not be everything'), findsNothing);
    });

    testWidgets('works where nobody tells it about the network', (
      tester,
    ) async {
      await tester.pumpWidget(const MaterialApp(home: list));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('No customers'), findsOneWidget);
    });
  });

  group('logging out', () {
    late bool? answer;

    Future<void> press(
      WidgetTester tester,
      Future<bool> Function({required bool online}) hasUnsent, {
      bool askFirst = true,
    }) async {
      answer = null;
      await _show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await confirmSignOut(
                context,
                askFirst: askFirst,
                hasUnsent: hasUnsent,
              ),
              child: const Text('go'),
            ),
          ),
        ),
        online: true,
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
    }

    testWidgets('goes straight on when everything is sent', (tester) async {
      await press(tester, ({required online}) async => false);
      await tester.tap(find.text('Log out').last);
      await tester.pumpAndSettle();
      expect(answer, isTrue);
      expect(find.text('Some changes are not sent yet'), findsNothing);
    });

    testWidgets('warns before something is lost, and staying keeps it', (
      tester,
    ) async {
      await press(tester, ({required online}) async => true);
      await tester.tap(find.text('Log out').last);
      await tester.pumpAndSettle();
      expect(find.text('Some changes are not sent yet'), findsOneWidget);
      await tester.tap(find.text('Stay'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });

    testWidgets('says what it waits for, and goes on by itself', (
      tester,
    ) async {
      answer = null;
      await press(
        tester,
        askFirst: false,
        ({required online}) =>
            Future.delayed(const Duration(seconds: 3), () => false),
      );
      // pumpAndSettle in [press] stops at the first still frame, and a spinner
      // has none, so the wait is played through here.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('Sending your last changes…'), findsNothing);
      expect(answer, isTrue);
    });

    test('a phone keeps its unsent changes, so it never warns', () async {
      expect(await WebDevice.hasUnsentChanges(online: false), isFalse);
      expect(WebDevice.holdsShopData, isFalse);
    });
  });

  testWidgets('a new version waits for the person', (tester) async {
    addTearDown(() {
      WebDevice.newVersionReady.value = false;
      WebDevice.closeOtherTabs.value = false;
    });
    await _show(
      tester,
      const Column(children: [NewVersionBar()]),
      online: true,
    );
    expect(find.text('Update'), findsNothing);

    WebDevice.newVersionReady.value = true;
    await tester.pump();
    expect(find.text('A new version is ready.'), findsOneWidget);

    WebDevice.closeOtherTabs.value = true;
    await tester.pump();
    expect(find.textContaining('Close the other tabs'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('Update'), findsNothing);
  });
}
