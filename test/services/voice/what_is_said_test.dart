import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/config/shop_scan_words.dart';
import 'package:stock_management/screens/ai/widgets/spoken_answer.dart';
import 'package:stock_management/services/voice/voice_piece.dart';

/// What pages give to her voice, and how the words light up with it.
void main() {
  group('Shop Scan', () {
    test('its questions are made once, a name of the shop is not', () {
      const words = ShopScanWords(ScanLanguage.english);
      final said = words.aloud((w) => 'Parle-G 100g. ${w.askBoth('pcs')}');
      expect(
        [for (final line in said.lines) (line.text, line.same)],
        [
          ('Parle-G 100g.', false),
          ('What is the price, and how many do you have?', true),
        ],
      );
    });

    test('a price said back is new, the question after it is not', () {
      const words = ShopScanWords(ScanLanguage.hindi);
      final said = words.aloud(
        (w) => '${w.sayBack(price: 10, stock: 24)}. ${w.isThisRight}',
      );
      expect(
        [for (final line in said.lines) (line.text, line.same)],
        [('10 रुपये, 24 पीस.', false), ('सही है?', true)],
      );
    });

    test('Hinglish is spoken from the Hindi, by the same voice', () {
      const hinglish = ShopScanWords(ScanLanguage.hinglish);
      final said = hinglish.aloud((w) => w.didNotCatch);
      expect(said.text, 'समझ नहीं आया। फिर से बोलिए।');
      expect(said.lines.every((line) => line.same), isTrue);
      expect(said.lang, 'hi-IN');
      expect(
        {for (final line in hinglish.always) line.text},
        {
          for (final line in const ShopScanWords(ScanLanguage.hindi).always)
            line.text,
        },
      );
    });

    test('nothing that is kept for every shop has a number in it', () {
      for (final language in ScanLanguage.values) {
        final always = ShopScanWords(language).always;
        expect(always.length, greaterThan(20));
        for (final line in always) {
          expect(line.text, isNot(matches(r'[₹]|[2-9]')), reason: line.text);
        }
      }
    });

    test('she says in their language why she is quiet', () {
      for (final why in VoiceQuiet.values) {
        for (final language in ScanLanguage.values) {
          expect(ShopScanWords(language).cannotSpeak(why), isNotEmpty);
        }
      }
    });
  });

  testWidgets('words light up whole, and a sum is one word', (tester) async {
    final said = ValueNotifier(0.0);
    await tester.pumpWidget(
      MaterialApp(
        home: SpokenAnswer(text: 'You sold ₹1,25,000 today.', spoken: said),
      ),
    );
    String bright() {
      final span = tester.widget<Text>(find.byType(Text)).textSpan! as TextSpan;
      return (span.children!.first as TextSpan).text!;
    }

    expect(bright(), 'You sold ₹1,25,000 today.', reason: 'before she begins');
    for (final (share, words) in const [
      (.25, 'You'),
      (.5, 'You sold'),
      (.75, 'You sold ₹1,25,000'),
    ]) {
      said.value = share;
      await tester.pumpAndSettle();
      expect(bright(), words);
    }
    said.value = 1;
    await tester.pumpAndSettle();
    expect(bright(), 'You sold ₹1,25,000 today.');
  });
}
