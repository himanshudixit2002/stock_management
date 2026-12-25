import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/setup/everything_screen.dart';
import 'package:stock_management/screens/setup/setup_chat_screen.dart';
import 'package:stock_management/screens/setup/setup_home_screen.dart';
import 'package:stock_management/screens/setup/widgets/talk_turns.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/setup_chat_service.dart';
import 'package:stock_management/services/unsent_changes.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';
import '../helpers/screen_shots.dart';

SetupChatService _away() => SetupChatService(
  client: MockClient((_) async => http.Response('', 503)),
  headers: () async => {},
);

const _setUp = {
  'shopType': 'kirana',
  'setup': {'label': 'Kirana store', 'source': 'ai'},
  'billing': {'businessName': 'Verma Kirana', 'nextInvoiceNumber': 1},
  'locations': ['Shop Floor'],
};

Future<void> _pump(
  WidgetTester tester,
  PretendShop shop,
  Widget screen, {
  Size size = const Size(390, 844),
  bool dark = false,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    stillApp(
      providers: shop.providers,
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      textScale: textScale,
      routes: {
        AppRoutes.setupTalk: (context) => SetupChatScreen(
          args: ModalRoute.of(context)!.settings.arguments! as SetupTalkArgs,
          service: _away(),
        ),
        AppRoutes.setupEverything: (_) => const EverythingScreen(),
        AppRoutes.onboarding: (_) => const Scaffold(body: Text('Describe')),
        AppRoutes.userManagement: (_) => const Scaffold(body: Text('People')),
      },
      child: screen,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('talk-box')), text);
  await tester.pump();
  await tester.tap(find.byKey(const Key('talk-send')));
  await tester.pumpAndSettle();
}

/// How much of [what] can be seen above [bottom], from 0 to 1, going by every
/// box around it that scrolls.
double _seen(WidgetTester tester, Finder what, double bottom) {
  final own = tester.getRect(what.last);
  var seen = own.intersect(Rect.fromLTRB(0, 0, 9999, bottom));
  what.evaluate().last.visitAncestorElements((around) {
    if (around.widget is SingleChildScrollView) {
      final box = around.renderObject! as RenderBox;
      seen = seen.intersect(box.localToGlobal(Offset.zero) & box.size);
    }
    return true;
  });
  return seen.height <= 0 ? 0 : seen.height / own.height;
}

class _Voice extends NovaVoiceService {
  final said = <String>[];

  @override
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async => said.add(rawText);

  @override
  Future<void> stopSpeaking() async {}
}

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  const needs = {'billing', 'counter', 'suppliers', 'profit'};

  testWidgets('the hub shows what is done and goes on from there', (
    tester,
  ) async {
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(tester, shop, const SetupHomeScreen());
    expect(find.textContaining('short questions left'), findsOneWidget);
    expect(find.text('Go on: Your shop'), findsOneWidget);
    await shoot(tester, 'hub-phone');

    await _tap(tester, find.byKey(const Key('setup-go-on')));
    // The name is there already, so it is not asked again.
    expect(
      find.text('What phone number should customers call?'),
      findsOneWidget,
    );
  });

  testWidgets('a shop that never said what it does starts with that', (
    tester,
  ) async {
    final shop = await PretendShop.open();
    await _pump(tester, shop, const SetupHomeScreen());
    await _tap(tester, find.byKey(const Key('setup-go-on')));
    expect(find.text('Describe'), findsOneWidget);
  });

  testWidgets('talking through how the shop sells', (tester) async {
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(part: 'selling'),
        service: _away(),
      ),
    );
    expect(find.text('Make bills for customers'), findsOneWidget);
    expect(
      find.text('How much discount may a helper give without asking you?'),
      findsOneWidget,
    );
    await shoot(tester, 'talk-choice');

    await _tap(tester, find.text('5%'));
    expect(shop.billing.settings.posMaxDiscountPercent, 5);
    await _tap(tester, find.byKey(const Key('answer-no')));
    await _tap(tester, find.byKey(const Key('answer-yes')));
    expect(shop.billing.settings.enableRoundOff, isTrue);

    expect(
      find.text('Do customers buy on credit and pay later?'),
      findsOneWidget,
    );
    await shoot(tester, 'talk-need');
    await _tap(tester, find.byKey(const Key('answer-yes')));
    expect(shop.now.hasNeed('credit'), isTrue);
    expect(find.textContaining('You find it here'), findsOneWidget);
    await shoot(tester, 'talk-placed');

    await _type(tester, 'turn on expiry and barcode');
    expect(find.text('Shall I change this?'), findsOneWidget);
    // All of it can be seen without scrolling.
    expect(find.byKey(const Key('offer-yes')).hitTestable(), findsOneWidget);
    await shoot(tester, 'talk-offer');
    await _tap(tester, find.byKey(const Key('offer-yes')));
    expect(shop.now.hasNeed('expiry'), isTrue);
    expect(find.text('Undo'), findsOneWidget);

    await _tap(tester, find.text('15 days'));
    // A grocer is not asked about quotations or cashier shifts, but can find
    // them here.
    expect(find.text('Tap any line to change it.'), findsOneWidget);
    expect(find.byKey(const ValueKey('also-quotes')), findsOneWidget);
    await shoot(tester, 'talk-finished');
    await _tap(tester, find.textContaining('more choices'));
    await _tap(tester, find.byKey(const ValueKey('row-sell.discounts')));
    expect(shop.billing.settings.enableDiscounts, isFalse);

    await _tap(tester, find.byKey(const Key('next-part')));
    expect(find.text('Do you charge GST?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bill changes while it is being set up', (tester) async {
    final shop = await PretendShop.open(
      needs: {...needs, 'gst'},
      settings: _setUp,
    );
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(part: 'bills'),
        service: _away(),
      ),
    );
    await _type(tester, '27AAPFU0939F1ZV');
    expect(shop.billing.settings.taxId, '27AAPFU0939F1ZV');
    expect(find.textContaining('GSTIN 27AAPFU0939F1ZV'), findsOneWidget);
    await _tap(tester, find.text('18%'));
    expect(shop.billing.settings.defaultTaxRate, 18);
    await shoot(tester, 'talk-bill');
    await _tap(tester, find.byKey(const Key('answer-yes')));
    expect(find.text('GST inside'), findsOneWidget);
    await _tap(tester, find.text('Without GST'));
    await _type(tester, 'verma');
    expect(find.textContaining('looks like shop@okaxis'), findsOneWidget);
    await _type(tester, 'my upi id is verma@okaxis');
    expect(shop.billing.settings.upiId, 'verma@okaxis');
    await _type(tester, '241');
    // There is no way back from this one, so it is shown first.
    expect(shop.billing.settings.nextInvoiceNumber, 1);
    expect(find.textContaining('can only go up'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('offer-yes')));
    expect(shop.billing.settings.nextInvoiceNumber, 241);
  });

  testWidgets('names are ticked, typed and saved together', (tester) async {
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(optionId: 'stock.places'),
        service: _away(),
      ),
    );
    await _tap(tester, find.text('Godown').last);
    await _type(tester, 'Andheri shop');
    await shoot(tester, 'talk-list');
    await _tap(tester, find.byKey(const Key('list-done')));
    // The place there was already stays the main one, and stands first.
    expect(shop.settings.locations, ['Shop Floor', 'Andheri shop', 'Godown']);
  });

  testWidgets('names the assistant found join the ones that were ticked', (
    tester,
  ) async {
    final shop = await PretendShop.open(settings: _setUp);
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(optionId: 'stock.units'),
        service: SetupChatService(
          client: MockClient(
            (_) async => http.Response('{"answer": ["Bori", "Kilo"]}', 200),
          ),
          headers: () async => {},
        ),
      ),
    );
    await _type(tester, 'dozen');
    await _type(tester, 'cheeni bori me aati hai aur kilo me bikti hai');
    expect(
      find.textContaining('I ticked these below: Bori, kg'),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const Key('list-done')));
    expect(shop.settings.units, containsAll(['kg', 'dozen', 'Bori']));
    expect(shop.settings.units, isNot(contains('Kilo')));
  });

  testWidgets('with no internet the talk goes on and says what happens', (
    tester,
  ) async {
    UnsentChanges.instance.reset();
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(part: 'shop'),
        service: _away(),
      ),
    );
    shop.line.cut();
    await _type(tester, '98200 12345');
    await tester.pump(UnsentChanges.patience);
    await tester.pumpAndSettle();
    expect(find.text('Where is your shop?'), findsOneWidget);
    expect(find.textContaining('No internet now'), findsOneWidget);
    await shoot(tester, 'talk-no-internet');

    shop.line.back();
    await tester.pumpAndSettle();
    expect(find.textContaining('No internet now'), findsNothing);
  });

  testWidgets('the first product ends the talk, wherever it was added', (
    tester,
  ) async {
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(part: 'products'),
        service: _away(),
      ),
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Add products'));
    // The list of ways closes before the page of the chosen one opens.
    Navigator.of(tester.element(find.text('Type it in'))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Stop here'), findsNothing);

    shop.products.put('Tata Salt');
    await tester.pumpAndSettle();
    expect(find.text('1 so far'), findsOneWidget);
    // Other parts are still open.
    expect(find.text('Stop here'), findsOneWidget);
  });

  testWidgets('having none of it is one tap', (tester) async {
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(optionId: 'pay.upi'),
        service: _away(),
      ),
    );
    await _tap(tester, find.text('I do not use UPI'));
    expect(shop.settings.guideAnswered, contains('pay.upi'));
    expect(shop.billing.settings.upiId, isEmpty);

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(part: 'helpers'),
        service: _away(),
      ),
    );
    await _tap(tester, find.text('No, I work alone'));
    expect(find.text('Tap any line to change it.'), findsOneWidget);
  });

  testWidgets('every kind of question fits with the keyboard open', (
    tester,
  ) async {
    for (final size in const [Size(320, 568), Size(360, 640)]) {
      for (final id in [
        'credit', 'sell.creditDays', 'shop.state', 'pay.upi', 'shop.phone', //
        'numbers.bill.next', 'stock.units', 'stock.categories', 'stock.brands',
        'helpers.invite', 'products.add', 'sell.beyondStock',
      ]) {
        final shop = await PretendShop.open(
          needs: {...needs, 'gst', 'credit'},
          settings: _setUp,
        );
        await _pump(
          tester,
          shop,
          SetupChatScreen(
            args: SetupTalkArgs(optionId: id),
            service: _away(),
          ),
          size: size,
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 290);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$id at $size');
        // The box to type in is above the keyboard.
        final box = tester.getRect(find.byKey(const Key('talk-box')));
        expect(box.bottom, lessThanOrEqualTo(size.height - 290), reason: id);
        tester.view.resetViewInsets();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('Save and the question are seen above the keyboard', (
    tester,
  ) async {
    for (final (size, keyboard) in const [
      (Size(360, 640), 260.0),
      (Size(360, 720), 300.0),
      (Size(360, 800), 300.0),
    ]) {
      for (final (id, button) in const [
        ('credit', 'answer-yes'),
        ('shop.address', 'talk-send'),
        ('stock.categories', 'list-done'),
        ('stock.units', 'list-done'),
      ]) {
        final shop = await PretendShop.open(needs: needs, settings: _setUp);
        // The bars of the phone take room as well.
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 48);
        await _pump(
          tester,
          shop,
          SetupChatScreen(
            args: SetupTalkArgs(optionId: id),
            service: _away(),
          ),
          size: size,
        );
        await tester.tap(find.byKey(const Key('talk-box')));
        tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
        tester.view.padding = const FakeViewPadding(top: 24);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$id at $size');

        final bottom = size.height - keyboard;
        final question = find.byWidgetPredicate(
          (w) => w is NovaBubble && w.current,
        );
        expect(_seen(tester, question, bottom), greaterThan(.5), reason: id);
        expect(
          _seen(tester, find.byKey(Key(button)), bottom),
          greaterThan(.7),
          reason: '$id at $size',
        );
        tester.view.reset();
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('what was explained and the buttons are seen together', (
    tester,
  ) async {
    for (final size in const [
      Size(1366, 650),
      Size(1280, 720),
      Size(360, 720),
    ]) {
      final shop = await PretendShop.open(needs: needs, settings: _setUp);
      await _pump(
        tester,
        shop,
        SetupChatScreen(
          args: const SetupTalkArgs(optionId: 'credit'),
          service: _away(),
        ),
        size: size,
      );
      await _type(tester, 'what is expiry?');
      final said = find.byWidgetPredicate((w) => w is NovaBubble && !w.current);
      final yes = find.byKey(const Key('offer-yes'));
      expect(_seen(tester, said, size.height), 1, reason: '$size');
      expect(_seen(tester, yes, size.height), 1, reason: '$size');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('every question is read aloud, and a card as well', (
    tester,
  ) async {
    final voice = _Voice();
    final shop = await PretendShop.open(needs: const {'billing', 'counter'});
    SharedPreferences.setMockInitialValues({'setup_read_aloud': true});
    await _pump(
      tester,
      shop,
      SetupChatScreen(
        args: const SetupTalkArgs(part: 'shop'),
        service: _away(),
        createVoice: () => voice,
      ),
    );
    // The bill moves along with these, and a question went unread each time.
    for (final (line, next) in const [
      ('Verma Kirana', 'What phone number should customers call?'),
      ('98200 12345', 'Where is your shop?'),
      ('turn on barcode', 'Use barcodes: Off to On. Shall I change this?'),
      ('yes', 'Use barcodes is on now. You find it here:'),
    ]) {
      voice.said.clear();
      await _type(tester, line);
      expect(voice.said.single, startsWith(next));
    }
  });

  testWidgets('everything the app can do, with a switch and a closer look', (
    tester,
  ) async {
    final shop = await PretendShop.open(needs: needs, settings: _setUp);
    await _pump(tester, shop, const EverythingScreen());
    await shoot(tester, 'everything-phone');
    await tester.enterText(find.byType(TextField), 'udhaar');
    await tester.pumpAndSettle();
    expect(find.text('Sell on credit (udhaar)'), findsOneWidget);
    expect(find.text('Sell at a counter'), findsNothing);

    await _tap(tester, find.text('Sell on credit (udhaar)'));
    expect(find.text('Send a reminder on WhatsApp'), findsOneWidget);
    await shoot(tester, 'everything-look');
    await _tap(tester, find.text('Turn it on'));
    expect(shop.now.hasNeed('credit'), isTrue);
    expect(find.text('Open it'), findsOneWidget);
  });

  group('fits', () {
    for (final (name, size, dark, scale) in [
      ('small phone, big words', const Size(320, 640), false, 1.3),
      ('desktop', const Size(1440, 900), false, 1.0),
      ('dark phone', const Size(390, 844), true, 1.0),
    ]) {
      testWidgets(name, (tester) async {
        final tag = name.split(',').first.replaceAll(' ', '-');
        for (final (screen, widget) in [
          ('hub', const SetupHomeScreen() as Widget),
          ('everything', const EverythingScreen()),
          (
            'talk-selling',
            SetupChatScreen(
              args: const SetupTalkArgs(part: 'selling'),
              service: _away(),
            ),
          ),
          (
            'talk-stock',
            SetupChatScreen(
              args: const SetupTalkArgs(optionId: 'stock.units'),
              service: _away(),
            ),
          ),
          ('talk-anything', SetupChatScreen(service: _away())),
        ]) {
          final shop = await PretendShop.open(needs: needs, settings: _setUp);
          await _pump(
            tester,
            shop,
            widget,
            size: size,
            dark: dark,
            textScale: scale,
          );
          expect(tester.takeException(), isNull, reason: screen);
          await shoot(tester, '$tag-$screen');
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  });
}
