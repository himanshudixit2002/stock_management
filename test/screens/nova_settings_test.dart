import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stock_management/screens/ai/actions/nova_settings.dart';
import 'package:stock_management/screens/ai/widgets/chat_action_card.dart';

import 'package:stock_management/models/chat_message.dart';

import '../helpers/firebase_test_setup.dart';
import '../helpers/pretend_shop.dart';

void main() {
  setUpAll(setupFirebaseForTests);

  testWidgets('Nova changes a setting after a yes, and can put it back', (
    tester,
  ) async {
    final shop = await PretendShop.open(needs: {'billing'});
    late BuildContext context;
    await tester.pumpWidget(
      stillApp(
        providers: shop.providers,
        child: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );

    expect(NovaSettings.cardFor(context, 'how much did I sell today'), isNull);
    // On already, so there is nothing to change and the assistant may answer.
    expect(NovaSettings.cardFor(context, 'turn on billing'), isNull);

    final card = NovaSettings.cardFor(context, 'gst 18%')!;
    expect(ChatActionCard.fits(card), isTrue);
    expect(card['fields'], [
      {'label': 'Charge GST', 'value': 'Off to On'},
      {'label': 'Usual GST', 'value': 'None to 18%'},
    ]);
    expect(shop.billing.settings.enableTax, isFalse);

    // As it comes back from the saved chat.
    final kept = jsonDecode(jsonEncode(card)) as Map<String, dynamic>;
    final outcome = await NovaSettings.run(context, kept);
    expect(outcome.ok, isTrue);
    expect(outcome.message, contains('**Usual GST**: None to 18%'));
    expect(shop.now.hasNeed('gst'), isTrue);
    expect(shop.billing.settings.defaultTaxRate, 18);

    expect((await outcome.undo!()).ok, isTrue);
    expect(shop.now.hasNeed('gst'), isFalse);
    expect(shop.billing.settings.defaultTaxRate, 0);

    // A card says "no limit" in words, for the 0 it is saved as means "none" when
    // somebody says it.
    await shop.now.needs.set('counter', true);
    await shop.now.changeBill((b) => b.copyWith(posMaxDiscountPercent: 5));
    final free = NovaSettings.cardFor(context, 'helper discount no limit')!;
    final again = jsonDecode(jsonEncode(free)) as Map<String, dynamic>;
    expect((await NovaSettings.run(context, again)).ok, isTrue);
    expect(shop.billing.settings.posMaxDiscountPercent, 0);

    // What goes along with the next question: the wish for GST, and not the
    // UPI ID the phone has read by itself.
    ChatMessage said(String text) =>
        ChatMessage(text: text, role: ChatRole.user);
    ChatMessage shown(Map<String, dynamic> card) => ChatMessage(
      text: 'Shall I change this?',
      role: ChatRole.assistant,
      pendingAction: card,
      isActionExecuted: true,
    );
    const private = 'my upi id is verma@okaxis';
    final upi = NovaSettings.cardFor(context, private)!;
    final sent = NovaSettings.toSend([
      said('gst 18%'),
      shown(card),
      said(private),
      shown(upi),
      said('what sold best?'),
    ]);
    expect(
      [for (final m in sent.where((m) => m.isUser)) m.text],
      ['gst 18%', 'what sold best?'],
    );
  });
}
