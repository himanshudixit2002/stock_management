import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/feature_map.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/customer_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../services/khata_service.dart';
import '../../../services/database_service.dart';
import '../../../services/rag_api_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../../widgets/khata/khata_data.dart';
import '../../../widgets/khata/khata_remind.dart';
import 'nova_actions.dart';
import 'nova_open.dart';
import 'nova_settings.dart';

/// Carries out a card from wherever Nova is on screen, chat or voice.
///
/// Checks access as the app sees it now, does the thing, then refreshes both
/// the app's own screens and what Nova knows.
Future<NovaOutcome> carryOutNovaAction(
  BuildContext context,
  Map<String, dynamic> action,
) async {
  final tool = action['tool']?.toString() ?? '';
  final needed = tool == NovaSettings.tool
      ? AppPermissions.manageCompanySettings
      : NovaActionRunner.permissions[tool];
  final who = FeatureVisibility.read(context);
  if (needed == null) {
    return const NovaOutcome.failed(
      'This version of the app cannot do that yet. Update the app and '
      'try again.',
    );
  }
  if (!who.has(needed)) {
    return NovaOutcome.failed(
      'You may not do that. ${context.read<AuthProvider>().askOwner} if you '
      'need it.',
    );
  }

  // The card can be from before it was switched off.
  if ((NovaActionRunner.features[tool], who.plan) case (
    final feature?,
    final plan?,
  ) when !FeatureMap.isInPlan(feature, plan)) {
    return const NovaOutcome.failed(
      'This is switched off for now, so I cannot do it. Ask support if you '
      'need it.',
      hinglish:
          'Yeh abhi band hai, isliye main yeh nahi kar sakti. Zaroorat ho to '
          'support se poochiye.',
    );
  }

  if (tool == NovaSettings.tool) return NovaSettings.run(context, action);

  final args = Map<String, dynamic>.from(action['args'] as Map? ?? const {});
  final user = context.read<AuthProvider>().currentUser;
  final products = context.read<ProductProvider>();
  final outcome = await switch (tool) {
    'remind_customer' => _remind(context, args),
    'start_bill' => _startBill(context, args),
    _ => NovaActionRunner(
      DatabaseService(),
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
      symbol: Money.symbolOf(context, listen: false),
    ).run(action),
  };
  if (outcome.changedNothing) return outcome;
  return outcome.followedBy(await _refresh(products, outcome));
}

/// Runs an [NovaOutcome.undo] and refreshes the same way.
Future<NovaOutcome> undoNovaAction(
  BuildContext context,
  Future<NovaOutcome> Function() undo,
) async {
  final products = context.read<ProductProvider>();
  try {
    final outcome = await undo();
    await _refresh(products, outcome);
    return outcome;
  } catch (_) {
    return const NovaOutcome.failed(
      "I couldn't undo that. Check it by hand.",
      hinglish: 'Yeh wapas nahi ho paya. Ek baar khud dekh lijiye.',
    );
  }
}

/// Reads again what [outcome] changed, here and at Nova's. Returns what she says
/// next, if anything.
Future<RagResponse?> _refresh(ProductProvider products, NovaOutcome outcome) {
  if (outcome.productIds.isNotEmpty) {
    unawaited(products.refreshProductsByIds(outcome.productIds));
    unawaited(products.loadAnalytics(force: true));
  }
  // Waited for: the next question may be asked the moment this returns.
  return RagApiService.actionDone();
}

Future<NovaOutcome> _remind(
  BuildContext context,
  Map<String, dynamic> args,
) async {
  final name = args['customer']?.toString() ?? '';
  final customer = context.read<CustomerProvider>().getCustomerById(
    args['customer_id']?.toString() ?? '',
  );
  final known = customer != null && KhataRights.of(context, listen: false).see;
  if (known) {
    // Nova adds up their bills. The khata also knows the balance of the old book
    // and what they gave before, and it remembers that they were asked.
    final opened = await remindParty(
      context,
      KhataParty.ofCustomer(customer),
      khataView(context, customer.id, listen: false).owed,
      sure: true,
    );
    if (!opened) {
      return const NovaOutcome.failed(
        'WhatsApp did not open, so nobody was asked.',
        hinglish: 'WhatsApp nahi khula, isliye kisi ko message nahi gaya.',
      );
    }
  } else {
    await shareCustomerReminderOnWhatsApp(
      context,
      phone: customer?.phone ?? '',
      customerName: name,
      totalDue: (args['total_due'] as num?)?.toDouble() ?? 0,
    );
  }
  return NovaOutcome(
    'The reminder for **$name** is ready in WhatsApp for you to send.'
    '${(customer?.phone ?? '').isEmpty ? ' No phone number is saved for them, so pick the chat yourself.' : ''}',
    hinglish:
        '**$name** ka reminder WhatsApp mein taiyaar hai, bas bhej dijiye.'
        '${(customer?.phone ?? '').isEmpty ? ' Unka number save nahi hai, chat khud chuniye.' : ''}',
  );
}

Future<NovaOutcome> _startBill(
  BuildContext context,
  Map<String, dynamic> args,
) async {
  final navigator = Navigator.of(context);
  final products = context.read<ProductProvider>();
  final customerId = args['customer_id']?.toString() ?? '';
  final items = [
    for (final row in (args['items'] as List? ?? const []).whereType<Map>())
      (
        productId: row['product_id'].toString(),
        name: row['name'].toString(),
        quantity: (row['quantity'] as num).toInt(),
      ),
  ];
  // The bill prices its lines from the catalogue, so it has to be there.
  if (items.isNotEmpty && !products.isAnalyticsLoaded) {
    await products.loadAnalytics();
  }
  unawaited(
    navigator.pushNamed(
      AppRoutes.createInvoice,
      arguments: <String, dynamic>{
        if (customerId.isNotEmpty) 'customerId': customerId,
        if (customerId.isNotEmpty) 'customerName': args['customer'],
        'items': items,
      },
    ),
  );
  return const NovaOutcome(
    'Opened the bill. Check it, then save.',
    hinglish: 'Bill khol diya. Dekh lijiye, phir save kijiye.',
  );
}

/// Opens [screen], or says why it cannot.
String openNovaScreen(BuildContext context, NovaScreen screen) {
  final reason = NovaOpen.blocked(screen, FeatureVisibility.read(context));
  if (reason != null) return reason;
  unawaited(Navigator.of(context).pushNamed(screen.route));
  return 'Opened **${screen.label}**.';
}

/// What [openNovaScreen] said, as something Nova reports in either language.
NovaOutcome openedNovaScreen(String said, NovaScreen screen) => NovaOutcome(
  said,
  hinglish: said == 'Opened **${screen.label}**.'
      ? '**${screen.label}** khol diya.'
      : null,
);

const novaWhichPage = NovaOutcome(
  'Which one should I open?',
  hinglish: 'Kaunsa page kholun?',
);

const novaDropped = NovaOutcome(
  'Cancelled. Nothing was changed.',
  hinglish: 'Theek hai, chhod diya. Kuch nahi badla.',
);
