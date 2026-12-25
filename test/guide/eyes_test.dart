import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/guide/eyes.dart';
import 'package:stock_management/guide/target.dart';

void main() {
  Future<Eyes> show(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
    final shown = tester.element(find.byType(Scaffold).last);
    return Eyes(() => [shown]);
  }

  Rect rectOf(WidgetTester tester, Finder f) => tester.getRect(f);

  testWidgets('a button before a heading with the same words', (tester) async {
    final eyes = await show(
      tester,
      Column(
        children: [
          const Text('Goods came in'),
          TextButton(onPressed: () {}, child: const Text('Goods came in')),
        ],
      ),
    );
    final seen = eyes.find(const Target.words('Goods came in'))!;
    // What one sees of the button, without the empty room around it.
    final painted = find.descendant(
      of: find.byType(TextButton),
      matching: find.byType(InkWell),
    );
    expect(seen.rect, rectOf(tester, painted));
    expect(seen.canPress, isTrue);
    expect(seen.words, 'Goods came in');
  });

  testWidgets('a label above its box means the box', (tester) async {
    final eyes = await show(
      tester,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Product *'),
          const SizedBox(height: 8),
          InkWell(onTap: () {}, child: const SizedBox(width: 200, height: 48)),
          const SizedBox(height: 120),
          InkWell(
            key: const Key('far'),
            onTap: () {},
            child: const SizedBox(width: 200, height: 48),
          ),
        ],
      ),
    );
    final seen = eyes.find(const Target.words('Product'))!;
    expect(seen.rect, rectOf(tester, find.byType(InkWell).first));
  });

  testWidgets('words with nothing to press near them are only words', (
    tester,
  ) async {
    final eyes = await show(tester, const Center(child: Text('Nothing here')));
    final seen = eyes.find(const Target.words('nothing here'))!;
    expect(seen.canPress, isFalse);
  });

  testWidgets('the beginning is enough, and a pattern', (tester) async {
    final eyes = await show(
      tester,
      Column(
        children: [
          TextButton(
            onPressed: () {},
            child: const Text('Put 3 things in stock'),
          ),
          const Text('1 thing is in.'),
        ],
      ),
    );
    expect(
      eyes.find(const Target.start('Put '))!.words,
      'Put 3 things in stock',
    );
    expect(eyes.find(const Target.like(r'^\d+ things? (is|are) ')), isNotNull);
    expect(eyes.find(const Target.start('Take')), isNull);
  });

  testWidgets('a name that is only on a tooltip', (tester) async {
    final eyes = await show(
      tester,
      IconButton(
        tooltip: 'Add a product',
        onPressed: () {},
        icon: const Icon(Icons.add),
      ),
    );
    expect(eyes.find(const Target.words('Add a product'))!.canPress, isTrue);
  });

  testWidgets('the first of several that is there', (tester) async {
    final eyes = await show(
      tester,
      TextButton(onPressed: () {}, child: const Text('Save')),
    );
    const either = Target.any([Target.words('Done'), Target.words('Save')]);
    expect(eyes.find(either)!.words, 'Save');
  });

  testWidgets('not what is switched off, hidden or lies under a sheet', (
    tester,
  ) async {
    final eyes = await show(
      tester,
      Column(
        children: [
          const Offstage(child: Text('Under the stage')),
          const Visibility(visible: false, child: Text('Not visible')),
          const TickerMode(enabled: false, child: Text('Another tab')),
          TextButton(onPressed: () {}, child: const Text('On the page')),
        ],
      ),
    );
    for (final hidden in ['Under the stage', 'Not visible', 'Another tab']) {
      expect(eyes.find(Target.words(hidden)), isNull, reason: hidden);
    }
    expect(eyes.find(const Target.words('On the page')), isNotNull);
    showModalBottomSheet<void>(
      context: tester.element(find.text('On the page')),
      isScrollControlled: true,
      builder: (_) => const SizedBox(height: 590, width: 800),
    );
    await tester.pumpAndSettle();
    expect(eyes.find(const Target.words('On the page')), isNull);
  });

  testWidgets('not the page below', (tester) async {
    await show(
      tester,
      TextButton(onPressed: () {}, child: const Text('Old page')),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      MaterialPageRoute(builder: (_) => const Scaffold(body: Text('New page'))),
    );
    await tester.pumpAndSettle();
    final eyes = Eyes(() => [tester.element(find.text('New page'))]);
    expect(eyes.find(const Target.words('Old page')), isNull);
    expect(eyes.find(const Target.words('New page')), isNotNull);
  });

  testWidgets('a page that is in view stands still', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final eyes = await show(
      tester,
      ListView.builder(
        controller: scroll,
        itemCount: 100,
        itemExtent: 60,
        itemBuilder: (_, i) => ListTile(title: Text('Row $i'), onTap: () {}),
      ),
    );
    final near = eyes.bring(const Target.words('Row 6'));
    await tester.pumpAndSettle();
    expect((await near)!.words, 'Row 6');
    expect(scroll.offset, 0);
  });

  testWidgets('a long list is searched, down and up again', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final eyes = await show(
      tester,
      ListView.builder(
        controller: scroll,
        itemCount: 100,
        itemExtent: 60,
        itemBuilder: (_, i) => ListTile(title: Text('Row $i'), onTap: () {}),
      ),
    );
    Future<Seen?> bring(String words) async {
      final going = eyes.bring(Target.words(words));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      return going;
    }

    final far = await bring('Row 80');
    expect(far, isNotNull);
    expect(
      const Rect.fromLTWH(0, 0, 800, 600).contains(far!.rect.center),
      isTrue,
    );
    expect((await bring('Row 2'))!.rect.top, greaterThanOrEqualTo(0));
    expect(await bring('Row 1000'), isNull);
  });

  testWidgets('where the cursor is, but not in the search', (tester) async {
    const search = Key('what-came');
    final eyes = await show(
      tester,
      const Column(
        children: [
          TextField(key: search),
          TextField(key: Key('count')),
        ],
      ),
    );
    const cursor = Target.cursor(butNot: search);
    expect(eyes.find(cursor), isNull);
    await tester.tap(find.byKey(search));
    await tester.pump();
    expect(eyes.find(cursor), isNull);
    expect(eyes.find(const Target.cursor()), isNotNull);
    await tester.tap(find.byKey(const Key('count')));
    await tester.pump();
    expect(
      eyes.find(cursor)!.rect,
      rectOf(tester, find.byKey(const Key('count'))),
    );
  });

  testWidgets('what is written in it', (tester) async {
    final eyes = await show(
      tester,
      const TextField(
        key: Key('count'),
        decoration: InputDecoration(labelText: 'How many'),
      ),
    );
    const byLabel = Target.words('How many'), byKey = Target.key(Key('count'));
    expect(eyes.find(byLabel)!.written, '');
    await tester.enterText(find.byType(TextField), '20');
    expect(eyes.find(byLabel)!.written, '20');
    expect(eyes.find(byKey)!.written, '20');
  });
}
