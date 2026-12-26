import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stock_management/config/business_needs.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/models/billing_settings_model.dart';
import 'package:stock_management/models/category_model.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/product_model.dart';
import 'package:stock_management/models/user_model.dart';
import 'package:stock_management/models/workspace_setup_plan.dart';
import 'package:stock_management/providers/auth_provider.dart';
import 'package:stock_management/providers/billing_settings_provider.dart';
import 'package:stock_management/providers/category_provider.dart';
import 'package:stock_management/providers/home_customization_provider.dart';
import 'package:stock_management/providers/notification_provider.dart';
import 'package:stock_management/providers/product_provider.dart';
import 'package:stock_management/providers/settings_provider.dart';
import 'package:stock_management/providers/theme_provider.dart';
import 'package:stock_management/screens/onboarding/onboarding_screen.dart';
import 'package:stock_management/screens/setup/scenes/scene_kit.dart';
import 'package:stock_management/services/business_description_reader.dart';
import 'package:stock_management/services/workspace_setup_service.dart';
import 'package:stock_management/services/workspace_usage_probe.dart';

import '../helpers/firebase_test_setup.dart';

class _Auth extends AuthProvider {
  String? renamedTo;

  @override
  UserModel? get currentUser => testOwner();

  @override
  Future<bool> renameWorkspace(String name) async {
    renamedTo = name;
    return true;
  }
}

class _Settings extends SettingsProvider {
  _Settings({this.existing = false});

  final bool existing;
  int failures = 0;
  Set<String>? savedNeeds;
  final answered = <String>{};

  @override
  Set<String> get guideAnswered => answered;

  @override
  Future<void> markGuideAnswered(Iterable<String> ids) async =>
      answered.addAll(ids);

  WorkspaceSetupRecord? savedSetup;
  List<String> savedLocations = const [];
  List<String> savedUnits = const [];
  bool? fromScratch;
  Set<String> hidden = const {};

  @override
  Set<String> get hiddenFeatures => hidden;

  @override
  String get companyId => 'c1';

  @override
  List<String> get locations => existing ? ['Main'] : const [];

  @override
  Future<bool> applyNeeds(
    Set<String> needs, {
    required bool billingOn,
    bool fromScratch = false,
    WorkspaceSetupRecord? setup,
    List<String> locations = const [],
    List<String> sizes = const [],
    List<String> brands = const [],
    List<String> units = const [],
  }) async {
    if (failures > 0) {
      failures--;
      return false;
    }
    savedNeeds = needs;
    savedSetup = setup;
    savedLocations = locations;
    savedUnits = units;
    this.fromScratch = fromScratch;
    hidden = BusinessNeeds.hiddenFeaturesFor(needs);
    return true;
  }
}

class _Billing extends BillingSettingsProvider {
  BillingSettings? saved;

  @override
  BillingSettings get settings => saved ?? const BillingSettings();

  @override
  Future<bool> change(
    BillingSettings Function(BillingSettings now) edit,
  ) async {
    saved = edit(settings);
    return true;
  }

  @override
  Future<bool> updateSettings(BillingSettings updated) async {
    saved = updated;
    return true;
  }
}

class _Categories extends CategoryProvider {
  final names = <String>[];

  @override
  Future<CategoryModel?> addCategory(
    String name, {
    String description = '',
    String userId = '',
    String userName = '',
  }) async {
    names.add(name);
    return CategoryModel(
      id: 'cat-${names.length}',
      name: name,
      createdAt: DateTime(2026),
    );
  }
}

class _Products extends ProductProvider {
  final added = <ProductModel>[];

  @override
  int get totalProducts => added.length;

  @override
  Future<bool> addProduct(ProductModel product) async {
    added.add(product);
    return true;
  }
}

class _Service extends WorkspaceSetupService {
  _Service(this.answer)
    : super(client: MockClient((_) async => http.Response('', 200)));

  final Future<WorkspaceSetupPlan> Function(String description) answer;
  final asked = <String>[];

  @override
  Future<WorkspaceSetupPlan> propose(
    String description, {
    String businessName = '',
  }) {
    asked.add(description);
    return answer(description);
  }
}

class _Probe implements WorkspaceUsageProbe {
  @override
  Future<Set<String>> needsInUse(
    String companyId, {
    required Set<String> current,
  }) async => {'billing', 'expiry'};
}

class _Harness {
  _Harness({bool existing = false}) : settings = _Settings(existing: existing);

  final auth = _Auth();
  final _Settings settings;
  final billing = _Billing();
  final categories = _Categories();
  final products = _Products();
  late final service = _Service((text) async => readBusinessDescription(text));

  Future<void> pump(WidgetTester tester, {_Service? using}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<BillingSettingsProvider>.value(value: billing),
          ChangeNotifierProvider<CategoryProvider>.value(value: categories),
          ChangeNotifierProvider<ProductProvider>.value(value: products),
          ChangeNotifierProvider<NotificationProvider>(
            create: (_) => NotificationProvider(),
          ),
          ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
          ChangeNotifierProvider<HomeCustomizationProvider>(
            create: (_) => HomeCustomizationProvider(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          // The orb breathes forever, which would keep pumpAndSettle waiting.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: OnboardingScreen(service: using ?? service, probe: _Probe()),
          routes: {
            AppRoutes.setupGuide: (_) =>
                const Scaffold(body: Text('All parts')),
            AppRoutes.setupTalk: (context) => Scaffold(
              body: Text(
                'Talk about ${(ModalRoute.of(context)!.settings.arguments! as SetupTalkArgs).part}',
              ),
            ),
            AppRoutes.home: (_) => const Scaffold(body: Text('Home')),
            AppRoutes.addProduct: (_) => const Scaffold(body: Text('Add it')),
            AppRoutes.excelImport: (_) => const Scaffold(body: Text('Import')),
          },
        ),
      ),
    );
    await tester.pump();
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(setupFirebaseForTests);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('one question, and nothing to fill in to begin', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    expect(find.text('What do you sell?'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Speak'), findsOneWidget);
    expect(find.text('Skip for now'), findsOneWidget);
    // Only for a company that has records to go by.
    expect(find.textContaining('go by what I already use'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a description becomes a setup, and nothing saves before yes', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    await tester.enterText(
      find.byType(TextField),
      'I run a shop called Sharma Medical. We give udhaar.',
    );
    await tester.pump();
    await _tap(tester, find.text('Set it up for me'));

    expect(find.text('Here is your setup'), findsOneWidget);
    expect(find.textContaining('could not connect'), findsOneWidget);
    expect(find.text('Sell on credit (udhaar)'), findsOneWidget);
    expect(find.text('Track expiry dates'), findsOneWidget);
    expect(h.settings.savedNeeds, isNull);
    expect(h.categories.names, isEmpty);

    await _tap(tester, find.text('Looks good, set it up'));

    expect(find.text('Sharma Medical is open!'), findsOneWidget);
    expect(h.auth.renamedTo, 'Sharma Medical');
    expect(h.billing.saved?.businessName, 'Sharma Medical');
    expect(h.settings.savedSetup?.businessType, 'pharmacy');
    expect(h.settings.savedNeeds, containsAll(['billing', 'credit', 'expiry']));
    expect(h.settings.savedLocations, ['Shop']);
    expect(h.settings.savedUnits, contains('strip'));
    expect(h.settings.fromScratch, isTrue);
    expect(h.categories.names, contains('Tablets'));
    // The app is empty, so the next thing is getting products in.
    expect(find.text('Bring your list'), findsOneWidget);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('onboarding_completed_c1'), isTrue);

    await _tap(tester, find.text('Go to Home'));
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('it promises nothing that is switched off in super admin', (
    tester,
  ) async {
    PlanCatalog.offFeatures = {'batchTracking', 'expiryAlerts', 'excelImport'};
    addTearDown(() => PlanCatalog.offFeatures = const {});
    final h = _Harness();
    await h.pump(tester);
    await tester.enterText(
      find.byType(TextField),
      'I run a shop called Sharma Medical. We give udhaar.',
    );
    await tester.pump();
    await _tap(tester, find.text('Set it up for me'));
    expect(find.text('Sell on credit (udhaar)'), findsOneWidget);
    expect(find.text('Track expiry dates'), findsNothing);
    await _tap(tester, find.text('Add something else'));
    expect(find.text('Track expiry dates'), findsNothing);
    await _tap(tester, find.text('Looks good, set it up'));
    // The shop does need it. It is there on the day it is switched on again.
    expect(h.settings.savedNeeds, contains('expiry'));
    expect(find.text('Sharma Medical is open!'), findsOneWidget);
    expect(find.text('Bring your list'), findsNothing);
  });

  testWidgets('each line can be looked at before saying yes', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    await _tap(tester, find.text('Kirana / Grocery'));
    await _tap(tester, find.text('Track expiry dates'));
    expect(find.byType(SceneStage), findsOneWidget);
    expect(find.text('Get a warning in time'), findsOneWidget);
    // Nothing is saved yet, so there is nothing to open.
    expect(find.text('Open it'), findsNothing);
    await _tap(tester, find.text('Turn it off'));
    await _tap(tester, find.byTooltip('Close'));
    expect(find.byTooltip('Remove Track expiry dates'), findsNothing);
    await _tap(tester, find.text('Looks good, set it up'));
    expect(h.settings.savedNeeds, isNot(contains('expiry')));
    // It has been answered, so the talk will not ask it again.
    expect(h.settings.answered, containsAll(['expiry', 'billing']));
  });

  testWidgets(
    'a setting they mention is kept, and the talk goes on from there',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      await tester.enterText(
        find.byType(TextField),
        'Kirana shop, we give udhaar. Credit days 15.',
      );
      await tester.pump();
      await _tap(tester, find.text('Set it up for me'));
      expect(find.text('You also told me'), findsOneWidget);
      expect(find.text('15 days'), findsOneWidget);
      await _tap(tester, find.text('Looks good, set it up'));
      expect(h.billing.saved?.defaultPaymentTermDays, 15);

      await _tap(tester, find.byKey(const Key('setup-go-on')));
      expect(find.text('Talk about shop'), findsOneWidget);
      // Back from it is where setup stands, not the end of this screen again.
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      expect(find.text('All parts'), findsOneWidget);
    },
  );

  testWidgets('one tap on a kind of business is enough', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    await _tap(tester, find.text('Kirana / Grocery'));
    expect(find.text('Here is your setup'), findsOneWidget);
    expect(h.service.asked, isEmpty);

    // Questions come one at a time and go once answered.
    expect(find.text('Do you charge GST?'), findsOneWidget);
    await _tap(tester, find.text('Yes'));
    expect(find.text('Do you charge GST?'), findsNothing);
    expect(find.text('Charge GST'), findsOneWidget);
    await _tap(tester, find.text('No'));

    await _tap(tester, find.byTooltip('Remove Use barcodes'));
    await _tap(tester, find.text('Looks good, set it up'));
    expect(h.settings.savedNeeds, contains('gst'));
    expect(h.settings.savedNeeds, isNot(contains('barcode')));
    expect(h.settings.savedSetup?.source, 'preset');
  });

  testWidgets('a correction asks again and keeps what was changed', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    await _tap(tester, find.text('Mobiles / Electronics'));
    await _tap(tester, find.byTooltip('Remove Use barcodes'));
    final box = find.widgetWithText(
      TextField,
      'Example: we also repair phones',
    );
    await tester.ensureVisible(box);
    await tester.enterText(box, 'we also repair phones');
    await _tap(tester, find.byTooltip('Send'));

    expect(h.service.asked.single, contains('we also repair phones'));
    expect(find.text('Repair for customers'), findsOneWidget);
    expect(find.text('Use barcodes'), findsNothing);
  });

  testWidgets('products they named are added with their stock', (tester) async {
    final h = _Harness();
    final service = _Service(
      (_) async => WorkspaceSetupPlan.fromAi({
        'business_type': 'pharmacy',
        'needs': ['billing'],
        'categories': ['Tablets'],
        'items': [
          {
            'name': 'Crocin',
            'category': 'Tablets',
            'unit': 'strip',
            'price': 30,
            'quantity': 50,
          },
          {'name': 'Bandage'},
        ],
      }),
    );
    await h.pump(tester, using: service);
    await tester.enterText(find.byType(TextField), 'medical store');
    await tester.pump();
    await _tap(tester, find.text('Set it up for me'));
    expect(find.text('50 strip · sells at ₹30'), findsOneWidget);
    await _tap(tester, find.text('Looks good, set it up'));

    final [crocin, bandage] = h.products.added;
    expect(crocin.categoryName, 'Tablets');
    expect(crocin.categoryId, 'cat-1');
    expect(crocin.quantity, 50);
    expect(crocin.locationQuantities, {'Shop': 50});
    expect(crocin.sellingPrice, 30);
    // Nothing was said about these, so nothing is made up.
    expect(bandage.quantity, 0);
    expect(bandage.sellingPrice, 0);
    expect(bandage.categoryName, 'General');
  });

  testWidgets('a step that fails can be retried without doubling the rest', (
    tester,
  ) async {
    final h = _Harness();
    h.settings.failures = 1;
    await h.pump(tester);
    await _tap(tester, find.text('Kirana / Grocery'));
    await _tap(tester, find.text('Looks good, set it up'));
    expect(find.text('Almost there'), findsOneWidget);
    final made = h.categories.names.length;

    await _tap(tester, find.text('Try again'));
    expect(h.settings.savedNeeds, isNotNull);
    expect(h.categories.names, hasLength(made));
    expect(find.text('Your shop is open!'), findsOneWidget);
  });

  testWidgets('waiting can be cancelled, and a late answer is ignored', (
    tester,
  ) async {
    final h = _Harness();
    final late = Completer<WorkspaceSetupPlan>();
    await h.pump(tester, using: _Service((_) => late.future));
    await tester.enterText(find.byType(TextField), 'kirana shop');
    await tester.pump();
    await _tap(tester, find.text('Set it up for me'));
    expect(find.text('Working out what you need…'), findsOneWidget);

    await _tap(tester, find.text('Cancel'));
    late.complete(readBusinessDescription('kirana shop'));
    await tester.pumpAndSettle();
    expect(find.text('What do you sell?'), findsOneWidget);
    expect(find.text('kirana shop'), findsOneWidget);
  });

  testWidgets('skipping leaves without saving and does not come back', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    await _tap(tester, find.text('Skip for now'));
    expect(find.text('Home'), findsOneWidget);
    expect(h.settings.savedNeeds, isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('onboarding_completed_c1'), isTrue);
  });

  group('a company already using the app', () {
    testWidgets('can be set up from its records, without typing', (
      tester,
    ) async {
      final h = _Harness(existing: true);
      await h.pump(tester);
      expect(find.text('What do you sell?'), findsOneWidget);
      await _tap(tester, find.textContaining('go by what I already use'));
      expect(
        find.text('This is what your records show you use.'),
        findsOneWidget,
      );
      // Its own categories and units are not touched.
      expect(find.text('Starter lists'), findsNothing);

      await _tap(tester, find.text('Looks good, set it up'));
      expect(h.settings.savedNeeds, {'billing', 'expiry'});
      expect(h.settings.fromScratch, isFalse);
      expect(h.settings.savedUnits, isEmpty);
      expect(h.categories.names, isEmpty);
    });

    testWidgets('never loses something it has records for', (tester) async {
      final h = _Harness(existing: true);
      await h.pump(tester);
      // Hardware shops do not usually track expiry; this one has batches.
      await _tap(tester, find.text('Hardware / Electricals'));
      expect(find.text('Track expiry dates'), findsOneWidget);
    });
  });
}
