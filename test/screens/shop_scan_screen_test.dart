import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/shop_scan_words.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/stock_provider.dart';
import 'package:stock_management/screens/shop_scan/shop_capture_screen.dart';
import 'package:stock_management/screens/shop_scan/shop_scan_screen.dart';
import 'package:stock_management/services/nova_voice_service.dart';
import 'package:stock_management/services/nova_voices.dart';
import 'package:stock_management/services/voice/voice_piece.dart';
import 'package:stock_management/services/shop_scan/shop_scan_controller.dart';
import 'package:stock_management/services/shop_scan/shop_scan_service.dart';
import 'package:stock_management/services/shop_scan/shop_video.dart';

import '../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  @override
  UserModel? get currentUser => testOwner();
}

class _Settings extends SettingsProvider {
  @override
  List<String> get locations => ['Shop Floor'];
  @override
  Future<bool> addCompaniesFromImport(List<String> names) async => true;
  @override
  Future<bool> addSizesFromImport(List<String> names) async => true;
}

class _Categories extends CategoryProvider {
  @override
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async => CategoryModel(id: name, name: name, createdAt: DateTime(2026));
}

class _Products extends ProductProvider {
  _Products(this.existing);
  final List<ProductModel> existing;
  final added = <ProductModel>[];

  @override
  Future<List<ProductModel>> fullCatalog() async => existing;

  @override
  Future<bool> addProduct(ProductModel product) async {
    added.add(product);
    return true;
  }
}

/// Answers each question with the next line of a script.
class _Voice extends NovaVoiceService {
  _Voice(this.answers);
  final List<String> answers;
  static final spoken = <String>[];

  /// Holds the microphone open until completed.
  static Completer<void>? pause;
  static int opened = 0;
  static VoiceQuiet? why;
  @override
  VoiceQuiet? get quiet => why;
  String _heard = '';

  @override
  bool get isListening => false;
  @override
  bool get isSpeaking => false;
  @override
  String get liveTranscript => _heard;
  @override
  List<String> get alternatives => const [];

  @override
  Future<void> speak(
    String rawText, {
    String? messageId,
    NovaSpeech? speech,
  }) async => spoken.add(rawText);

  @override
  Future<bool> startListening({
    VoidCallback? onFinalResult,
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
    bool hold = false,
  }) async {
    opened++;
    if (pause case final wait?) {
      unawaited(wait.future.then((_) => onFinalResult?.call()));
      return true;
    }
    _heard = answers.isEmpty ? '' : answers.removeAt(0);
    scheduleMicrotask(() => onFinalResult?.call());
    return true;
  }

  @override
  Future<void> stopAll() async {}
  @override
  Future<void> cancelListening() async {}
}

/// A 1 by 1 PNG, so pictures decode.
final Uint8List _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Map<String, Object?> found(
  String name, {
  double? mrp,
  double? price,
  int? quantity,
  String size = '',
  bool clear = true,
  int visible = 3,
  String said = '',
}) => {
  'photo': 0,
  'box': [0.1, 0.1, 0.4, 0.5],
  'name': name,
  'name_clear': clear,
  'brand': 'Parle',
  'size': size,
  'category': 'Snacks',
  'unit': 'pcs',
  'visible': visible,
  'mrp': mrp,
  'price': price,
  'price_sure': price != null,
  'quantity': quantity,
  'quantity_sure': quantity != null,
  'said': said,
};

void main() {
  late _Products products;
  late List<String> script;

  setUpAll(setupFirebaseForTests);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    script = [];
    _Voice.spoken.clear();
  });

  Future<void> open(
    WidgetTester tester,
    List<Map<String, Object?>> items, {
    Size size = const Size(390, 844),
    double textScale = 1,
    List<ProductModel> existing = const [],
    http.Response Function()? answer,
    ThemeMode mode = ThemeMode.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    products = _Products(existing);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>(create: (_) => _Auth()),
          ChangeNotifierProvider<SettingsProvider>(create: (_) => _Settings()),
          ChangeNotifierProvider<CategoryProvider>(
            create: (_) => _Categories(),
          ),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<StockProvider>(create: (_) => StockProvider()),
          ChangeNotifierProvider<BillingSettingsProvider>(
            create: (_) => BillingSettingsProvider(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: mode,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(textScale),
            ),
            child: child!,
          ),
          routes: {
            AppRoutes.productList: (_) => const Scaffold(body: Text('Listed')),
          },
          home: ShopScanScreen(
            createVoice: () => _Voice(script),
            pickPhotos: () async => [_dot],
            pickVideo: () async => XFile('walk.mp4'),
            film: (_) async => ShopCapture(photos: [_dot]),
            createController: (shop) => ShopScanController(
              companyId: 'c1',
              context: shop,
              thumbOf: (_) async => null,
              shrink: (b) async => b,
              openVideo: (_) async =>
                  throw const ShopVideoException('not a video'),
              service: ShopScanService(
                headers: () async => {},
                client: MockClient(
                  (request) async => request.method == 'GET'
                      ? http.Response(
                          '{"photos_left": 280, "monthly_photos": 300}',
                          200,
                        )
                      : answer?.call() ??
                            http.Response(
                              jsonEncode({
                                'items': items,
                                'photos_left': 279,
                                'monthly_photos': 300,
                              }),
                              200,
                            ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  /// Not pumpAndSettle: the companion's orb never stops moving.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder.first);
    await tester.pump();
    await tester.tap(finder.first);
    await settle(tester);
  }

  Future<void> toCards(WidgetTester tester) async {
    await tap(tester, find.text('Make a video'));
    await tap(tester, find.textContaining(RegExp(r'^Check \d')));
  }

  testWidgets('from a filmed shelf to a listed product', (tester) async {
    await open(tester, [found('Parle-G', mrp: 10, size: '100 g')]);
    expect(find.text('280 of 300 photos left this month'), findsOneWidget);
    await toCards(tester);

    // The price came off the pack; only the count is asked.
    expect(find.text('Parle-G 100 g'), findsOneWidget);
    expect(find.text('How many do you have?'), findsOneWidget);
    expect(find.text('Yes, right'), findsNothing);
    await tap(tester, find.text('2'));
    await tap(tester, find.text('4'));
    await tap(tester, find.text('Next'));
    await tap(tester, find.text('Yes, right'));

    expect(find.text('1 product is ready'), findsOneWidget);
    expect(products.added, isEmpty, reason: 'not before Save');
    await tap(tester, find.text('Save 1 product'));
    expect(find.text('1 product saved'), findsOneWidget);
    final p = products.added.single;
    expect((p.name, p.sellingPrice, p.quantity), ('Parle-G 100 g', 10, 24));
    await tap(tester, find.text('See my products'));
    expect(find.text('Listed'), findsOneWidget);
  });

  for (final size in [
    const Size(360, 720),
    const Size(390, 760),
    const Size(1366, 700),
  ]) {
    testWidgets('the whole number pad is in view at $size', (tester) async {
      await open(tester, [
        found('Khari', mrp: 10, said: 'khari das rupaye'),
        for (final n in ['Lux', 'Dove', 'Maggi'])
          found(n, price: 10, quantity: 5),
      ], size: size);
      await toCards(tester);
      final next = tester.getTopLeft(find.text('Next')).dy;
      final zero = tester.getBottomLeft(find.text('0')).dy;
      expect(find.text('Talk to me'), findsOneWidget);
      expect(zero, lessThan(next));
    });
  }

  test('money reads the Indian way', () {
    const w = ShopScanWords(ScanLanguage.english);
    expect(w.money(8182), '₹8,182');
    expect(w.money(125000), '₹1,25,000');
    expect(w.money(12500000.5), '₹1,25,00,000.50');
    expect(w.money(999), '₹999');
    const dollars = ShopScanWords(ScanLanguage.english, symbol: r'$');
    expect(dollars.money(125000), r'$125,000');
  });

  testWidgets('one spoken answer fills in both', (tester) async {
    script = ['das rupaye do darjan'];
    await open(tester, [found('Khari')]);
    await toCards(tester);
    expect(find.text('What price do you sell it at?'), findsOneWidget);
    await tap(tester, find.text('Speak'));
    expect(find.text('₹10'), findsOneWidget);
    expect(find.text('24'), findsOneWidget);
    expect(find.text('Yes, right'), findsOneWidget);
  });

  testWidgets('words that make no sense are asked for again', (tester) async {
    script = ['hello hello'];
    await open(tester, [found('Khari')]);
    await toCards(tester);
    await tap(tester, find.text('Speak'));
    expect(find.textContaining('I did not understand.'), findsOneWidget);
  });

  group('talking', () {
    Future<void> talk(
      WidgetTester tester,
      List<Map<String, Object?>> items,
      List<String> answers, {
      List<ProductModel> existing = const [],
    }) async {
      script = answers;
      await open(tester, items, existing: existing);
      await toCards(tester);
      await tap(tester, find.text('Talk to me'));
      await settle(tester);
    }

    testWidgets('goes through the shop hands free', (tester) async {
      await talk(
        tester,
        [found('Khari'), found('Maggi')],
        ['das rupaye do darjan', 'haan', 'chaudah', 'bees', 'yes'],
      );
      expect(_Voice.spoken, [
        // Asked together, since most people answer together.
        'Khari. What is the price, and how many do you have?',
        '10 rupees, 24. Is this right?',
        'OK. Maggi. What is the price, and how many do you have?',
        // What was heard is said back on the way to the next question.
        '14 rupees. How many do you have?',
        '14 rupees, 20. Is this right?',
        '2 products are ready',
      ]);
      expect(find.text('2 products are ready'), findsOneWidget);
    });

    testWidgets('a price nobody knows is asked for last, not for ever', (
      tester,
    ) async {
      await talk(
        tester,
        [found('Khari'), found('Maggi')],
        ['pata nahi', 'das rupaye bees packet', 'haan', 'pata nahi'],
      );
      expect(_Voice.spoken[1], startsWith('OK. I will ask this at the end.'));
      expect(_Voice.spoken[1], contains('Maggi.'));
      expect(_Voice.spoken.last, contains('Khari.'));
      expect(
        find.textContaining('Something is still missing here'),
        findsOneWidget,
      );
      expect(find.text('Talk to me'), findsOneWidget);
    });

    testWidgets('what is wrong is asked, not guessed', (tester) async {
      await talk(
        tester,
        [found('Khari', price: 10, quantity: 24)],
        ['galat hai', 'naam galat hai', 'iska naam Good Day hai', 'haan'],
      );
      expect(_Voice.spoken, [
        'Khari. 10 rupees, 24. Is this right?',
        'What is wrong? Say price, count or name.',
        'What is its name?',
        'Good Day. 10 rupees, 24. Is this right?',
        '1 product is ready',
      ]);
    });

    testWidgets('a number alone is never put in the wrong place', (
      tester,
    ) async {
      await talk(
        tester,
        [found('Khari', price: 10, quantity: 24)],
        ['nahi bees', 'ginti', 'haan'],
      );
      expect(_Voice.spoken[1], '20 is the price, or how many you have?');
      expect(_Voice.spoken[2], '10 rupees, 20. Is this right?');
    });

    testWidgets('two answers in one are both offered', (tester) async {
      await talk(
        tester,
        [found('Khari')],
        ['das ya barah rupaye', 'barah', 'do peti, ek mein chaubees', 'haan'],
      );
      expect(_Voice.spoken[1], '10 or 12 rupees?');
      expect(_Voice.spoken[2], '12 rupees. How many do you have?');
      expect(_Voice.spoken[3], '12 rupees, 48. Is this right?');
    });

    testWidgets('a worked out price is said back first', (tester) async {
      await talk(
        tester,
        [found('Khari', quantity: 12)],
        ['das ke do', 'nahi', 'paanch rupaye', 'haan'],
      );
      expect(_Voice.spoken[1], '5 rupees. Is this right?');
      expect(_Voice.spoken[2], 'What price do you sell it at?');
      expect(_Voice.spoken[3], '5 rupees, 12. Is this right?');
    });

    testWidgets('words do what the buttons do', (tester) async {
      await talk(
        tester,
        [found('Khari'), found('Maggi')],
        ['hatao', 'wapas', 'phir se bolo', 'ruko'],
      );
      expect(_Voice.spoken[1], startsWith('Removed. Maggi.'));
      expect(_Voice.spoken[2], startsWith('OK, back. Khari.'));
      expect(_Voice.spoken[3], 'What is the price, and how many do you have?');
      expect(_Voice.spoken, hasLength(4));
      expect(find.text('Talk to me'), findsOneWidget);
    });

    testWidgets('more of a listed product is added, not lost', (tester) async {
      await talk(
        tester,
        [found('Parle-G', mrp: 10)],
        ['bees packet', 'haan'],
        existing: [
          ProductModel(
            id: 'p1',
            name: 'Parle-G',
            categoryId: 'x',
            quantity: 12,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ],
      );
      expect(
        _Voice.spoken.first,
        'Parle-G is already in your list. You have 12 pcs. '
        'How many more to add? Or say: next.',
      );
      expect(_Voice.spoken[1], '20. Is this right?');
      expect(find.text('1 product is ready'), findsOneWidget);
    });

    testWidgets('silence ends it, with a word about why', (tester) async {
      await talk(tester, [found('Khari')], []);
      expect(find.textContaining('I cannot hear you'), findsOneWidget);
      expect(_Voice.spoken, hasLength(3));
    });

    testWidgets(
      'without her voice the questions are read, and still answered',
      (tester) async {
        _Voice.why = VoiceQuiet.offline;
        addTearDown(() => _Voice.why = null);
        await talk(tester, [found('Khari')], ['das rupaye do darjan', 'haan']);
        expect(find.text('1 product is ready'), findsOneWidget);
      },
    );

    testWidgets('during a call she does not listen in', (tester) async {
      _Voice.why = VoiceQuiet.call;
      _Voice.opened = 0;
      addTearDown(() => _Voice.why = null);
      await talk(tester, [found('Khari')], ['das rupaye do darjan', 'haan']);
      expect(_Voice.opened, 0);
      expect(find.text(VoiceQuiet.call.words), findsOneWidget);
      expect(find.text('Talk to me'), findsOneWidget, reason: 'for later');
    });

    testWidgets('a miss is answered with an example', (tester) async {
      await talk(tester, [found('Khari', quantity: 5)], ['hello', 'das']);
      expect(
        _Voice.spoken[1],
        startsWith('I did not understand. Say only the price.'),
      );
      expect(_Voice.spoken[2], '10 rupees, 5. Is this right?');
    });

    testWidgets('the conversation can be read as well as heard', (
      tester,
    ) async {
      script = ['das rupaye do darjan'];
      _Voice.pause = Completer<void>();
      addTearDown(() => _Voice.pause = null);
      await open(tester, [found('Khari')]);
      await toCards(tester);
      await tap(tester, find.text('Talk to me'));
      expect(
        find.text('Khari. What is the price, and how many do you have?'),
        findsOneWidget,
      );
      expect(find.textContaining('You can say:'), findsOneWidget);
      // Reaching for the keys brings them back, and quiets the voice.
      await tap(tester, find.text('Price'));
      expect(find.text('7'), findsOneWidget);
      _Voice.pause!.complete();
      await settle(tester);
    });
  });

  testWidgets('complete products are checked together', (tester) async {
    await open(tester, [
      for (final name in ['Khari', 'Maggi', 'Lux', 'Dove'])
        found(name, price: 10, quantity: 5),
    ]);
    await toCards(tester);
    await tap(tester, find.text('4 are ready. Check them together'));
    await tap(tester, find.text('Dove')); // that one is not right
    await tap(tester, find.text('Yes, all 3 are right'));
    expect(find.text('Dove'), findsOneWidget);
    expect(find.text('3 of 4'), findsOneWidget);
  });

  testWidgets('a price above the MRP is questioned', (tester) async {
    await open(tester, [found('Lux', mrp: 38, price: 40, quantity: 2)]);
    await toCards(tester);
    expect(find.text('This price is more than the MRP.'), findsOneWidget);
  });

  testWidgets('a product already in the list is left alone', (tester) async {
    await open(
      tester,
      [found('Parle-G', mrp: 10)],
      existing: [
        ProductModel(
          id: 'p1',
          name: 'Parle-G',
          categoryId: 'x',
          quantity: 12,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ],
    );
    await toCards(tester);
    expect(find.text('Already in your list. You have 12 pcs'), findsOneWidget);
    await tap(tester, find.text('Leave it'));
    expect(find.text('Nothing to save yet'), findsOneWidget);
    expect(products.added, isEmpty);
  });

  testWidgets('leaving half way keeps the list', (tester) async {
    await open(tester, [found('Khari'), found('Maggi')]);
    await toCards(tester);
    await tester.pump(const Duration(seconds: 1)); // the draft is written
    await tester.pumpWidget(const SizedBox()); // the app is closed
    await open(tester, []);
    expect(find.text('2 products left to check'), findsOneWidget);
    await tap(tester, find.text('Continue'));
    expect(find.text('Khari'), findsOneWidget);
  });

  testWidgets('no internet is said plainly and can be tried again', (
    tester,
  ) async {
    var up = false;
    await open(
      tester,
      [],
      answer: () => up
          ? http.Response(
              jsonEncode({
                'items': [found('Khari')],
              }),
              200,
            )
          : throw http.ClientException('down'),
    );
    await tap(tester, find.text('Make a video'));
    expect(find.textContaining('No internet.'), findsOneWidget);
    up = true;
    await tap(tester, find.text('Try again'));
    expect(find.text('Check 1 product'), findsOneWidget);
  });

  testWidgets('a file that is not a video goes back to the start', (
    tester,
  ) async {
    await open(tester, []);
    await tap(tester, find.text('Video'));
    expect(find.textContaining('did not open'), findsOneWidget);
    expect(find.text('Make a video'), findsOneWidget);
  });

  testWidgets('on a computer the keys do the work', (tester) async {
    await open(tester, [
      found('Khari', mrp: 10),
      found('Maggi', mrp: 14),
    ], size: const Size(1280, 800));
    await toCards(tester);
    expect(find.text('Maggi'), findsOneWidget, reason: 'listed at the side');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.text('1 of 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await settle(tester);
    expect(find.text('1 product is ready'), findsOneWidget);
  });

  group('fits', () {
    for (final (name, size, scale, language, mode) in [
      ('a small phone', const Size(320, 568), 1.0, 'English', ThemeMode.light),
      ('large text', const Size(360, 740), 1.5, 'हिन्दी', ThemeMode.light),
      ('a phone', const Size(390, 844), 1.0, 'हिन्दी', ThemeMode.dark),
      ('a tablet', const Size(820, 1180), 1.0, 'Hinglish', ThemeMode.light),
      ('a computer', const Size(1440, 900), 1.0, 'हिन्दी', ThemeMode.dark),
    ]) {
      testWidgets(name, (tester) async {
        // Any overflow fails the test by itself.
        await open(
          tester,
          [
            found(
              'Khari',
              clear: false,
              said: 'khari das rupaye ki hai bhaiya',
            ),
            for (final n in ['Parle-G Original Gluco Biscuits Family Pack'])
              found(n, price: 1250.5, quantity: 2400, size: '1.5 kg', mrp: 999),
            for (final n in ['Lux', 'Dove', 'Maggi'])
              found(n, price: 10, quantity: 5),
          ],
          size: size,
          textScale: scale,
          mode: mode,
        );
        await tap(tester, find.text(language));
        await tap(tester, find.byIcon(Icons.videocam_rounded));
        await tap(
          tester,
          find.widgetWithText(FilledButton, switch (language) {
            'English' => 'Check 5 products',
            'Hinglish' => '5 saamaan dekhiye',
            _ => '5 सामान देखिए',
          }),
        );
        // The name, then the price and the count.
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await settle(tester);
        for (var question = 0; question < 2; question++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.digit9, character: '9');
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await settle(tester);
        }
        await tap(tester, find.byIcon(Icons.done_all_rounded));
        await tap(tester, find.byIcon(Icons.done_all_rounded));
        await tap(tester, find.byIcon(Icons.edit_rounded));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
