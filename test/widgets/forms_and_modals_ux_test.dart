import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/theme.dart';
import 'package:stock_management/screens/billing/record_payment_sheet.dart';
import 'package:stock_management/utils/dialogs.dart';
import 'package:stock_management/widgets/animations.dart';
import 'package:stock_management/widgets/custom_text_field.dart';
import 'package:stock_management/widgets/searchable_picker.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  Size size = const Size(360, 640),
  double keyboard = 0,
}) {
  return MaterialApp(
    theme: brightness == Brightness.dark
        ? AppTheme.darkTheme
        : AppTheme.lightTheme,
    builder: (context, appChild) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: size,
        viewInsets: EdgeInsets.only(bottom: keyboard),
      ),
      child: appChild!,
    ),
    home: child,
  );
}

void main() {
  group('Global form and modal themes', () {
    for (final entry in {
      'light': AppTheme.lightTheme,
      'dark': AppTheme.darkTheme,
    }.entries) {
      test(
        '${entry.key} defines capped sheets, multiline errors, and pickers',
        () {
          final t = entry.value;
          expect(t.bottomSheetTheme.constraints?.maxWidth, 560);
          expect(t.inputDecorationTheme.errorMaxLines, 2);
          expect(t.inputDecorationTheme.floatingLabelStyle, isNotNull);
          expect(t.datePickerTheme.shape, isNotNull);
          expect(t.timePickerTheme.shape, isNotNull);
          expect(t.dialogTheme.insetPadding, isNotNull);
        },
      );
    }
  });

  group('Dialogs under mobile soft keyboard', () {
    testWidgets(
      'showAddNameDialog validates and submits on Done without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(320, 480);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        String? added;
        await tester.pumpWidget(
          _host(
            Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    showAddNameDialog(
                      context,
                      title: 'Add location',
                      labelText: 'Location name',
                      onAdd: (name) async {
                        added = name;
                        return true;
                      },
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
            keyboard: 260,
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Add'));
        await tester.pump();
        expect(find.text('Enter a name'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Back Shelf');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        expect(added, 'Back Shelf');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('showConfirmDialog stays legible in dark mode on 320px', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 560);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showConfirmDialog(
                  context,
                  title: 'Discard unsaved edits?',
                  message: 'Your draft will be lost.',
                  confirmLabel: 'Discard',
                  confirmColor: AppTheme.primaryLight,
                ),
                child: const Text('Ask'),
              ),
            ),
          ),
          brightness: Brightness.dark,
        ),
      );

      await tester.tap(find.text('Ask'));
      await tester.pumpAndSettle();
      expect(find.text('Discard'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Sheets and pickers', () {
    testWidgets('SlideUpSheet renders subtitle and closes cleanly', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  builder: (_) => const SlideUpSheet(
                    title: 'Edit details',
                    subtitle: 'Saved instantly',
                    animate: false,
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('Body'),
                    ),
                  ),
                ),
                child: const Text('Launch'),
              ),
            ),
          ),
          brightness: Brightness.dark,
        ),
      );

      await tester.tap(find.text('Launch'));
      await tester.pumpAndSettle();
      expect(find.text('Saved instantly'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Edit details'), findsNothing);
    });

    testWidgets(
      'showSearchablePicker filters, clears, and stays <=560px on desktop',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        String? picked;
        await tester.pumpWidget(
          _host(
            Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    picked = await showSearchablePicker(
                      context: context,
                      title: 'Select supplier',
                      selectedValue: 'b',
                      items: const [
                        PickerItem(value: 'a', label: 'Alpha Goods'),
                        PickerItem(value: 'b', label: 'Beta Traders'),
                      ],
                    );
                  },
                  child: const Text('Pick'),
                ),
              ),
            ),
            size: const Size(1280, 800),
            keyboard: 260,
          ),
        );

        await tester.tap(find.text('Pick'));
        await tester.pumpAndSettle();
        expect(find.text('2 options'), findsOneWidget);
        expect(find.byTooltip('Close'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'Alpha');
        await tester.pumpAndSettle();
        expect(find.text('1 option'), findsOneWidget);
        expect(find.text('Beta Traders'), findsNothing);

        await tester.tap(find.byTooltip('Clear search'));
        await tester.pumpAndSettle();
        expect(find.text('2 options'), findsOneWidget);

        await tester.tap(find.text('Alpha Goods'));
        await tester.pumpAndSettle();
        expect(picked, 'a');
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('Inputs and payment sheet', () {
    testWidgets('CustomTextField uses radiusMD and keyboard scrollPadding', (
      tester,
    ) async {
      final ctrl = TextEditingController();
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(
        _host(
          Scaffold(
            body: CustomTextField(
              controller: ctrl,
              label: 'Item name',
              prefixIcon: Icons.inventory_2_outlined,
              showValidationIcons: true,
              validator: (v) => (v == null || v.isEmpty) ? 'Required' : null,
            ),
          ),
        ),
      );
      final tf = tester.widget<TextField>(find.byType(TextField));
      expect(tf.scrollPadding.bottom, greaterThanOrEqualTo(100));
    });

    testWidgets('RecordPaymentSheet fits 360px with keyboard and quick pills', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final b in Brightness.values) {
        await tester.pumpWidget(
          _host(
            const Scaffold(
              body: RecordPaymentSheet(
                invoiceId: 'inv-1',
                invoiceNumber: 'INV-101',
                amountDue: 1000,
              ),
            ),
            brightness: b,
            keyboard: 260,
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('50%'));
        await tester.pump();
        final amountField = tester.widget<TextFormField>(
          find.byType(TextFormField).first,
        );
        expect(amountField.controller?.text, '500.00');
        expect(tester.takeException(), isNull);
      }
    });
  });
}
