import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/feature_map.dart';
import 'package:stock_management/config/permissions.dart';
import 'package:stock_management/config/routes.dart';
import 'package:stock_management/models/company_plan_model.dart';
import 'package:stock_management/models/bom_model.dart';
import 'package:stock_management/models/job_work_model.dart';
import 'package:stock_management/models/service_job_model.dart';
import 'package:stock_management/providers/bom_provider.dart';
import 'package:stock_management/screens/dashboard/dashboard_screen.dart';
import 'package:stock_management/screens/excel/excel_export_screen.dart';
import 'package:stock_management/screens/features/all_features_screen.dart';
import 'package:stock_management/screens/jobwork/create_job_work_screen.dart';
import 'package:stock_management/screens/jobwork/job_work_detail_screen.dart';
import 'package:stock_management/screens/jobwork/job_work_list_screen.dart';
import 'package:stock_management/screens/manufacturing/bom_editor_screen.dart';
import 'package:stock_management/screens/manufacturing/bom_list_screen.dart';
import 'package:stock_management/screens/service/create_service_job_screen.dart';
import 'package:stock_management/screens/service/service_job_detail_screen.dart';
import 'package:stock_management/screens/service/service_job_list_screen.dart';
import 'package:stock_management/screens/settings/data_health_screen.dart';
import 'package:stock_management/screens/settings/home_customization_screen.dart';
import 'package:stock_management/screens/settings/manage_list_sheet.dart';
import 'package:stock_management/screens/settings/plan_features_screen.dart';
import 'package:stock_management/screens/settings/unit_conversions_screen.dart';
import 'package:stock_management/screens/settings/widgets/setting_rows.dart';
import 'package:stock_management/services/database_service.dart';
import 'package:stock_management/widgets/animations.dart';

import '../../helpers/firebase_test_setup.dart';
import '../../helpers/screen_shots.dart';
import '../products/product_test_app.dart' show staffWithout;
import 'make_test_app.dart';

/// The number boxes named [label], from top to bottom.
List<String> _typed(WidgetTester tester, String label) => [
  for (final field in tester.widgetList<TextField>(
    find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == label,
    ),
  ))
    field.controller!.text,
];

Finder _button(String label) => find.widgetWithText(ShimmerButton, label);

bool _isOn(WidgetTester tester, String label) =>
    tester.widget<ShimmerButton>(_button(label)).onPressed != null;

void main() {
  setUpAll(() async {
    await setupFirebaseForTests();
    await loadAppFonts();
  });

  final parts = [
    const ServicePart(
      productId: 'button',
      productName: longName,
      unit: 'packets',
      quantity: 12345,
      unitPrice: 1234.5,
    ),
    const ServicePart(
      productId: 'cloth',
      productName: 'Cotton Cloth',
      unit: 'metre',
      quantity: 2,
      chargeable: false,
      issued: true,
    ),
  ];
  final jobs = [
    job('a', due: daysAgo(2)),
    job(
      'long',
      number: 'JW-2026-000123',
      product: longName,
      vendor: longName,
      status: JobWorkStatus.partiallyReceived,
      toMake: 1234567,
      back: 123456,
      sent: 9876543,
      due: daysAgo(-3),
      charge: 1234.5,
      unit: 'square feet',
    ),
    job(
      'bare',
      number: '',
      product: '',
      vendor: '',
      status: JobWorkStatus.draft,
      toMake: 40,
      sent: 0,
      sentDaysAgo: null,
      charge: 0,
      unit: '',
    ),
    job('off', status: JobWorkStatus.cancelled, sentDaysAgo: null),
  ];
  final repairs = [
    repair('a', warranty: daysAgo(-90), promised: daysAgo(-2)),
    repair(
      'long',
      number: 'SJ-2026-000123',
      customer: longName,
      product: longName,
      serial: 'MG5-26-0101-LONG-SERIAL-NUMBER-0001',
      status: ServiceJobStatus.awaitingParts,
      parts: parts,
      charges: const [ServiceCharge(label: longName, amount: 1234567.5)],
      promised: daysAgo(2),
    ),
    repair('bare', number: '', customer: '', product: '', serial: ''),
  ];
  final recipes = [
    recipe('a', made: 12),
    recipe(
      'long',
      name: longName,
      makes: 'long',
      makesName: '$longName Box',
      each: 1000,
      parts: const [
        BomComponent(
          productId: 'cloth',
          productName: longName,
          quantity: 1234567,
          unit: 'square feet',
          wastagePercent: 2.5,
        ),
      ],
    ),
    recipe('draft', name: 'Draft Shirt', status: BomStatus.draft),
    recipe('old', name: 'Shirt, last year', status: BomStatus.archived),
  ];

  group('nothing is cut off or spills over', () {
    for (final look in looks) {
      testWidgets('${look.width.round()} px, letters x${look.letters}'
          '${look.dark ? ', night' : ''}', (tester) async {
        Future<void> show(Widget page, List<String> words) async {
          await MakeTestApp(
            recipes: recipes,
            jobs: jobs,
            repairs: repairs,
          ).pump(
            tester,
            page,
            size: Size(look.width, 3600),
            letters: look.letters,
            dark: look.dark,
          );
          expectFits(tester, '$page');
          for (final word in words) {
            expect(find.textContaining(word), findsWidgets, reason: word);
          }
        }

        await show(const JobWorkListScreen(), [
          'With supplier',
          'Some came back',
          'to make',
          'not made',
          'New job work',
        ]);
        await show(const JobWorkDetailScreen(orderId: 'long'), [
          'Goods came back',
          'Close and take the rest back',
        ]);
        await show(const JobWorkDetailScreen(orderId: 'bare'), [
          'Send the parts',
        ]);
        await show(CreateJobWorkScreen(order: jobs[1]), ['Save']);
        await show(const CreateJobWorkScreen(), ['Save']);

        await show(const BomListScreen(), ['Make', 'New recipe']);
        await show(BomEditorScreen(bom: recipes[1]), ['Save']);
        await show(const BomEditorScreen(), ['Save']);

        await show(const ServiceJobListScreen(), [
          'Late since',
          'Not billed yet',
        ]);
        await show(const ServiceJobDetailScreen(jobId: 'long'), [
          'Take 12345 parts from stock',
          'Free',
        ]);
        await show(const ServiceJobDetailScreen(jobId: 'bare'), [
          'Problem found',
          'Cancel this repair',
        ]);
        await show(const CreateServiceJobScreen(), ['Save']);

        await show(const ExcelExportScreen(), ['Save on this phone']);

        await show(const HomeCustomizationScreen(), [
          'What Home shows',
          'More shortcuts',
        ]);
        await show(const PlanFeaturesScreen(), ['What you can use']);
        await show(const DataHealthScreen(), ['What was checked']);
      });
    }
  });

  group('what it costs', () {
    testWidgets('nothing, and no plan and no price is named', (tester) async {
      final app = MakeTestApp();
      await app.pump(tester, const PlanFeaturesScreen());
      expect(find.text('Switch more on'), findsNothing);
      app.settings.off = {'quotations', 'repairs', 'returns'};
      await app.pump(tester, const PlanFeaturesScreen());
      expect(find.text('What you can use'), findsOneWidget);
      expect(find.text('Everything here is free.'), findsOneWidget);
      expect(
        find.text('No limit on products, orders, bills or people.'),
        findsOneWidget,
      );
      for (final words in ['₹', 'a month', 'MAX', 'plan', 'Plan', 'upgrade']) {
        expect(find.textContaining(words), findsNothing, reason: words);
      }
      // What is switched off is free too, and here is the way to it.
      await tester.tap(find.text('Switch more on'));
      await tester.pumpAndSettle();
      expect(app.opened, [(AppRoutes.settingsFeatures, null)]);
    });

    testWidgets('the plan and its price are back once the plans count', (
      tester,
    ) async {
      PlanCatalog.freeForAll = false;
      addTearDown(() => PlanCatalog.freeForAll = true);
      await MakeTestApp().pump(tester, const PlanFeaturesScreen());
      expect(find.text('Your plan'), findsOneWidget);
      expect(find.text('MAX plan'), findsOneWidget);
      expect(find.text('₹999 a month'), findsOneWidget);
      expect(find.text('Everything here is free.'), findsNothing);
    });

    testWidgets('what we switched off is not in the list, nor counted', (
      tester,
    ) async {
      final app = MakeTestApp();
      await app.pump(tester, const PlanFeaturesScreen());
      final all = FeatureMap.all.length;
      expect(find.text('$all'), findsOneWidget);
      PlanCatalog.offFeatures = {'quotations', 'boms'};
      addTearDown(() => PlanCatalog.offFeatures = const {});
      await app.pump(tester, const PlanFeaturesScreen());
      expect(find.text('${all - 2}'), findsOneWidget);
      expect(find.text('features, and you can use them all'), findsOneWidget);
      // There is no way to them, so nobody is sent looking for one.
      expect(find.text('Switch more on'), findsNothing);
    });

    testWidgets(
      'and in the list of all features it is found by its name only',
      (tester) async {
        PlanCatalog.offFeatures = {'quotations'};
        addTearDown(() => PlanCatalog.offFeatures = const {});
        final app = MakeTestApp();
        await app.pump(tester, const AllFeaturesScreen());
        expect(find.text('Switched off for now'), findsNothing);
        await tester.enterText(find.byType(TextField).first, 'quotat');
        await tester.pumpAndSettle();
        expect(find.text('Switched off for now'), findsOneWidget);
        expect(find.text('What you saved is safe'), findsOneWidget);
        await tester.tap(find.text('Quotations'));
        await tester.pumpAndSettle();
        expect(app.opened, isEmpty);
      },
    );

    testWidgets('fits every screen, both ways', (tester) async {
      addTearDown(() => PlanCatalog.freeForAll = true);
      for (final free in [true, false]) {
        PlanCatalog.freeForAll = free;
        for (final look in looks) {
          final app = MakeTestApp()..settings.off = {'returns'};
          await app.pump(
            tester,
            const PlanFeaturesScreen(),
            size: Size(look.width, 844),
            letters: look.letters,
            dark: look.dark,
          );
          expectFits(tester, 'free $free, ${look.width} x${look.letters}');
        }
      }
    });
  });

  group('job work', () {
    testWidgets('a card says what is out, since when, and that it is late', (
      tester,
    ) async {
      final app = MakeTestApp(jobs: [job('a', used: 50, due: daysAgo(2))]);
      await app.pump(tester, const JobWorkListScreen());

      expect(find.text('1 job is out, 1 late'), findsOneWidget);
      expect(find.text('50 parts with them for 11 days'), findsOneWidget);
      expect(find.text('Late'), findsOneWidget);

      await tester.tap(find.text('50 parts with them for 11 days'));
      await tester.pumpAndSettle();
      expect(app.opened, [('/job-work/detail', 'a')]);
    });

    testWidgets('a list that did not load says so, and can be tried again', (
      tester,
    ) async {
      final app = MakeTestApp();
      await app.pump(tester, const JobWorkListScreen());
      expect(find.text('Nothing out for job work'), findsOneWidget);

      app.jobs
        ..failWith = 'Could not load your jobs.'
        ..notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Nothing out for job work'), findsNothing);
      expect(find.text('Could not load your jobs.'), findsOneWidget);

      final before = app.jobs.loads;
      await tester.tap(_button('Try again'));
      await tester.pumpAndSettle();
      expect(app.jobs.loads, before + 1);
      expect(find.text('Nothing out for job work'), findsOneWidget);
    });

    testWidgets('no more comes back than is still to come', (tester) async {
      final app = MakeTestApp(jobs: [job('a', back: 20, used: 40)]);
      await app.pump(tester, const JobWorkDetailScreen(orderId: 'a'));
      await tester.tap(_button('Goods came back'));
      await tester.pumpAndSettle();
      expect(_typed(tester, 'How many came back'), ['30']);

      final box = find.widgetWithText(TextField, 'How many came back');
      await tester.enterText(box, '31');
      await tester.pumpAndSettle();
      expect(find.text('Only 30 still to come'), findsOneWidget);
      expect(_isOn(tester, 'Put in stock'), isFalse);

      await tester.enterText(box, '12');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close the job with this'));
      await tester.pumpAndSettle();
      await tester.tap(_button('Put in stock'));
      await tester.pumpAndSettle();
      expect(app.jobs.calls, ['back a 12 and close']);
      expect(find.text('12 came back, at ₹190.00 each.'), findsOneWidget);
    });

    testWidgets('a recipe may name one product twice', (tester) async {
      final app = MakeTestApp(recipes: [recipe('old', parts: twins)]);
      await app.pump(
        tester,
        const CreateJobWorkScreen(),
        size: const Size(390, 2400),
      );
      await tester.tap(find.text('Who will do the work?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mangal Tailors'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use a recipe'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blue Shirt'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_typed(tester, 'Each'), ['2', '7']);

      // The one that stays keeps its own number.
      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();
      expect(_typed(tester, 'Each'), ['7']);
      expect(find.textContaining('Sends 7 metre'), findsOneWidget);

      await tester.tap(_button('Save'));
      await tester.pumpAndSettle();
      final saved = app.jobs.saved.single;
      expect([for (final p in saved.components) p.quantityPerOutput], [7]);
      expect(saved.vendorName, 'Mangal Tailors');
    });
  });

  group('recipes', () {
    testWidgets('a part keeps its number when its twin is taken out', (
      tester,
    ) async {
      const howMany = 'How many (metre)';
      final app = MakeTestApp();
      await app.pump(
        tester,
        BomEditorScreen(bom: recipe('old', parts: twins)),
        size: const Size(390, 2400),
      );
      expect(_typed(tester, howMany), ['2', '7']);

      // Less room, as when the phone is turned: the boxes move, and one goes on
      // typing where one was.
      await tester.tap(find.widgetWithText(TextField, howMany).last);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(320, 2400);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.hasAnyClients, isTrue);

      await tester.tap(find.byTooltip('Remove').first);
      await tester.pumpAndSettle();
      expect(_typed(tester, howMany), ['7']);

      await tester.tap(_button('Save'));
      await tester.pumpAndSettle();
      expect(app.boms.saved.single.components.single.quantity, 7);
    });

    testWidgets('making it counts one product once, and checks for all of it', (
      tester,
    ) async {
      // 40 metres are there. Each shirt takes 2 and 7: four can be made.
      final app = MakeTestApp(recipes: [recipe('old', parts: twins)]);
      await app.pump(tester, const BomListScreen());
      expect(find.text('You can make 4 now'), findsOneWidget);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Make'));
      await tester.pumpAndSettle();
      expect(find.text('Your stock is enough for 4.'), findsOneWidget);
      expect(find.text('9 metre'), findsOneWidget);
      expect(find.text('2 metre'), findsNothing);

      final box = find.widgetWithText(TextField, 'How many');
      await tester.enterText(box, '5');
      await tester.pumpAndSettle();
      expect(_isOn(tester, 'Not enough parts'), isFalse);
      expect(find.text('You have only 40'), findsOneWidget);

      await tester.enterText(box, '4');
      await tester.pumpAndSettle();
      await tester.tap(_button('Make 4'));
      await tester.pumpAndSettle();
      expect(app.boms.made, ['make old 4 Main']);
      expect(find.text('Made 4 Blue Shirt.'), findsOneWidget);
    });

    test('errors speak of recipes, as the page does', () async {
      // Nothing answers here, so each of them fails.
      DatabaseService().setCompanyId('c1');
      final boms = BomProvider();
      final bom = recipe('a');
      Future<String?> after(Future<Object?> doing) async {
        expect(await doing, anyOf(isNull, isFalse));
        return boms.errorMessage;
      }

      expect(await after(boms.addBom(bom)), 'Could not save the recipe.');
      expect(await after(boms.updateBom(bom)), 'Could not save the recipe.');
      expect(await after(boms.deleteBom('a')), 'Could not delete the recipe.');
      Future<int?> run({required bool reverse}) => boms.runAssembly(
        bom: bom,
        runs: 1,
        location: 'Main',
        userId: 'u1',
        userName: 'Asha',
        reverse: reverse,
      );
      expect(await after(run(reverse: false)), 'Could not make it.');
      expect(await after(run(reverse: true)), 'Could not take it apart.');
    }, timeout: const Timeout(Duration(seconds: 30)));
  });

  group('repairs', () {
    testWidgets('a card has the serial number, and cancelling asks first', (
      tester,
    ) async {
      final app = MakeTestApp(repairs: [repair('a')]);
      await app.pump(tester, const ServiceJobListScreen());
      expect(find.text('1 thing in the shop'), findsOneWidget);
      expect(
        find.textContaining('Serial number MG5-26-0101, came in'),
        findsOneWidget,
      );

      await app.pump(
        tester,
        const ServiceJobDetailScreen(jobId: 'a'),
        size: const Size(390, 1600),
      );
      expect(find.textContaining(', 4 days ago'), findsOneWidget);
      await tester.tap(find.text('Cancel this repair'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      expect(app.repairs.calls, isEmpty);

      await tester.tap(find.text('Cancel this repair'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel repair'));
      await tester.pumpAndSettle();
      expect(app.repairs.calls, ['a is cancelled']);
    });

    testWidgets('what is wrong has to be written, also with the keyboard up', (
      tester,
    ) async {
      final app = MakeTestApp();
      await app.pump(
        tester,
        const CreateServiceJobScreen(),
        size: const Size(320, 568),
        letters: 1.4,
      );
      await tester.tap(find.text('What is broken?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cotton Cloth'));
      await tester.pumpAndSettle();

      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      Future<void> save() async {
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -3000),
        );
        await tester.pumpAndSettle();
        await tester.tap(_button('Save'));
        await tester.pumpAndSettle();
      }

      await save();
      expect(app.repairs.saved, isEmpty);
      // It is said where one can see it.
      final wrong = find.text('Write what is wrong with it');
      expect(wrong.hitTestable(), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'What the customer says'),
        'It is torn',
      );
      await tester.pumpAndSettle();
      await save();
      expect(app.repairs.saved.single.faultDescription, 'It is torn');
    });
  });

  testWidgets('what one could do from the Dashboard is in its menu', (
    tester,
  ) async {
    final app = MakeTestApp(
      user: staffWithout({AppPermissions.damage, AppPermissions.exportData}),
    );
    await app.pump(
      tester,
      const DashboardScreen(),
      size: const Size(320, 640),
      letters: 1.4,
    );
    expectFits(tester);
    await tester.tap(find.byTooltip('Quick actions'));
    await tester.pumpAndSettle();
    expectFits(tester);
    for (final (label, there) in [
      ('Goods came in', true),
      ('Goods went out', true),
      ('Send to another place', true),
      ('Damage', false),
      ('Add a product', true),
      ('Bring your list', true),
      ('Take your list out', false),
    ]) {
      expect(find.text(label), there ? findsOneWidget : findsNothing);
    }
    await tester.tap(find.text('Send to another place'));
    await tester.pumpAndSettle();
    expect(app.opened, [(AppRoutes.stockTransfer, null)]);
  });

  testWidgets('a choice that was not saved stays open and says so', (
    tester,
  ) async {
    const said = 'Not saved. Check your internet and try again.';
    var online = false;
    final asked = <int>[];
    await MakeTestApp().pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showChoiceSetting<int>(
              context,
              title: 'When is stock low?',
              choices: const {5: '5 left', 10: '10 left'},
              selected: 5,
              onSave: (value) async {
                asked.add(value);
                return online;
              },
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 left'));
    await tester.pumpAndSettle();
    expect(find.text(said), findsOneWidget);

    online = true;
    await tester.tap(find.text('10 left'));
    await tester.pumpAndSettle();
    expect(asked, [10, 10]);
    expect(find.text('10 left'), findsNothing);
  });

  testWidgets('a list keeps what is new, and says what is already there', (
    tester,
  ) async {
    final app = MakeTestApp();
    await app.pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showManageSizesSheet(context),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('2 sizes'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '250g');
    await tester.tap(_button('Add'));
    await tester.pumpAndSettle();
    expect(find.text('You have "250g" already.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Red');
    await tester.tap(_button('Add'));
    await tester.pumpAndSettle();
    expect(find.text('You have "250g" already.'), findsNothing);
    expect(app.settings.sizes, ['250g', '500g', 'Red']);

    await tester.tap(find.byTooltip('Remove').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(app.settings.sizes, ['500g', 'Red']);
  });

  testWidgets('box and pcs can be read on the smallest phone', (tester) async {
    for (final letters in [1.0, 1.4]) {
      await MakeTestApp().pump(
        tester,
        const UnitConversionsScreen(),
        size: const Size(320, 1200),
        letters: letters,
      );
      await tester.tap(_button('Add a conversion'));
      await tester.pumpAndSettle();
      expectFits(tester);
      for (final unit in ['box', 'pcs']) {
        final word = find.text(unit);
        final painter = TextPainter(
          text: TextSpan(
            text: unit,
            style: DefaultTextStyle.of(tester.element(word)).style,
          ),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(letters),
        )..layout();
        expect(
          tester.getSize(word).width,
          greaterThanOrEqualTo(painter.width.floorToDouble()),
        );
        painter.dispose();
      }
    }
  });
}
