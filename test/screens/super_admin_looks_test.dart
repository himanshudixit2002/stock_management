import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/models/company_model.dart';
import 'package:stock_management/providers/super_admin_provider.dart';
import 'package:stock_management/screens/super_admin/inspection_banner.dart';
import 'package:stock_management/screens/super_admin/super_admin_company_screen.dart';
import 'package:stock_management/screens/super_admin/super_admin_shell.dart';

import '../helpers/screen_shots.dart';
import 'super_admin_platform.dart';

/// Whoever runs the platform opens the console on whatever is at hand.
const _screens = <String, (Size, {bool night, double letters})>{
  'the smallest phone with big letters': (
    Size(320, 640),
    night: false,
    letters: 1.4,
  ),
  'a phone at night': (Size(390, 844), night: true, letters: 1),
  'a phone on its side': (Size(740, 360), night: false, letters: 1),
  'a computer': (Size(1280, 800), night: false, letters: 1),
};

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// Down to the last line: a list only lays out what is in view.
Future<void> _scrollThrough(WidgetTester tester) async {
  for (var steps = 0; steps < 60; steps++) {
    var moved = false;
    for (final state in tester.stateList<ScrollableState>(
      find.byType(Scrollable),
    )) {
      final position = state.position;
      if (state.axisDirection != AxisDirection.down ||
          position.pixels >= position.maxScrollExtent) {
        continue;
      }
      position.jumpTo(
        math.min(position.maxScrollExtent, position.pixels + 300),
      );
      moved = true;
    }
    await tester.pump(const Duration(milliseconds: 20));
    if (!moved) break;
  }
  await _settle(tester);
}

void main() {
  setUpAll(loadAppFonts);

  Future<SuperAdminProvider> openShell(
    WidgetTester tester,
    (Size, {bool night, double letters}) screen,
  ) async {
    screenOf(tester, screen.$1);
    final provider = await platformAdmin(PretendPlatform());
    await tester.pumpWidget(
      consoleApp(
        provider,
        const SuperAdminShell(),
        night: screen.night,
        letters: screen.letters,
      ),
    );
    await _settle(tester);
    return provider;
  }

  for (final MapEntry(key: name, value: screen) in _screens.entries) {
    for (final page in ConsolePage.values) {
      testWidgets('${page.label} fits $name', (tester) async {
        await openShell(tester, screen);
        if (page != ConsolePage.overview) {
          // On its side a phone has no room for the names in the rail.
          final word = find.text(page.label);
          await tester.tap(
            word.evaluate().isEmpty ? find.byIcon(page.icon) : word.last,
          );
          await _settle(tester);
        }
        expect(tester.takeException(), isNull);
        await _scrollThrough(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the page of a company fits $name', (tester) async {
      screenOf(tester, screen.$1);
      final provider = await platformAdmin(PretendPlatform());
      provider.startWatchingGlobalUsers();
      // One after the other: a company as usual, the one with the endless name,
      // a stopped one and a deleted one.
      for (final id in ['c1', 'c2', 'c4', 'c5']) {
        await tester.pumpWidget(
          consoleApp(
            provider,
            SuperAdminCompanyScreen(
              key: ValueKey(id),
              company: provider.companyById(id)!,
            ),
            night: screen.night,
            letters: screen.letters,
          ),
        );
        await _settle(tester);
        await _scrollThrough(tester);
        expect(tester.takeException(), isNull, reason: id);
      }
    });

    testWidgets('every tab of a company fits $name', (tester) async {
      screenOf(tester, screen.$1);
      final provider = await platformAdmin(PretendPlatform());
      await tester.pumpWidget(
        consoleApp(
          provider,
          SuperAdminCompanyScreen(company: provider.companies.first),
          night: screen.night,
          letters: screen.letters,
        ),
      );
      await _settle(tester);
      final tabs = find.descendant(
        of: find.byType(TabBar),
        matching: find.byType(Tab),
      );
      expect(tabs, findsNWidgets(11));
      for (var i = 0; i < 11; i++) {
        await tester.ensureVisible(tabs.at(i));
        await _settle(tester);
        await tester.tap(tabs.at(i));
        await _settle(tester);
        expect(
          tester.takeException(),
          isNull,
          reason: tester.widget<Tab>(tabs.at(i)).text,
        );
      }
    });

    testWidgets('the strip over an opened company fits $name', (tester) async {
      screenOf(tester, screen.$1);
      final provider = await platformAdmin(PretendPlatform());
      provider.enterWorkspace(provider.companyById('c2')!);
      await tester.pumpWidget(
        consoleApp(
          provider,
          InspectionBanner(
            navigatorKey: GlobalKey(),
            child: const SizedBox.expand(),
          ),
          night: screen.night,
          letters: screen.letters,
        ),
      );
      await _settle(tester);
      expect(tester.takeException(), isNull);
      // A long name must not push out what the strip is for.
      expect(find.text('You can only look.'), findsOneWidget);
      expect(find.text('Return to console').hitTestable(), findsOneWidget);
    });
  }

  for (final width in [320.0, 360.0, 412.0]) {
    testWidgets('the bottom bar names every page on $width px', (tester) async {
      // "Workspaces" used to be cut into two lines here.
      await openShell(tester, (Size(width, 700), night: false, letters: 1.4));
      final bar = tester.getTopLeft(find.byIcon(ConsolePage.health.icon)).dy;
      for (final page in ConsolePage.values) {
        final word = find.text(page.label).last;
        expect(tester.getTopLeft(word).dy, greaterThan(bar));
        final drawn = tester.renderObject<RenderParagraph>(
          find.descendant(of: word, matching: find.byType(RichText)),
        );
        expect(
          drawn.size.width,
          greaterThanOrEqualTo(drawn.getMaxIntrinsicWidth(double.infinity)),
          reason: '${page.label} is cut',
        );
        expect(drawn.size.height, lessThan(24), reason: page.label);
      }
    });
  }

  testWidgets('what is stopped or deleted says so on every tab', (
    tester,
  ) async {
    screenOf(tester, const Size(390, 844));
    final provider = await platformAdmin(PretendPlatform());
    for (final (id, title) in [
      ('c1', 'Company'),
      ('c4', 'Stopped company'),
      ('c5', 'Deleted company'),
    ]) {
      final CompanyModel company = provider.companyById(id)!;
      await tester.pumpWidget(
        consoleApp(
          provider,
          SuperAdminCompanyScreen(key: ValueKey(id), company: company),
        ),
      );
      await _settle(tester);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text(title)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text(company.displayName),
        ),
        findsOneWidget,
      );
    }
  });
}
