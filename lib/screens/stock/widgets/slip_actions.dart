import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/app_navigation.dart';
import '../../../config/feature_visibility.dart';
import '../../../config/permissions.dart';
import '../../../config/routes.dart';
import '../../../models/name_slip.dart';
import '../../../models/product_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/khata_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/slip_provider.dart';
import '../../../services/khata_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/product_look.dart';
import '../../../utils/slip_words.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../orders/widgets/order_kit.dart' show pickOrderDay;
import '../../pos/widgets/bill_sheets.dart';
import '../../pos/widgets/pos_ui.dart' hide plainNumber;
import '../stock_words.dart';
import 'slip_money_sheet.dart';
import 'slips_here.dart';
import 'some_back_sheet.dart';

export 'slips_here.dart';

ProductLook lookOfSlip(
  NameSlip slip,
  ProductModel? Function(String id) productById,
) => switch (productById(slip.productIds.first)) {
  null => ProductLook.named(slip.lines.first.productName),
  final product => ProductLook.of(product),
};

/// The lists on this phone hold on to what was kept until they are asked again.
void refreshGoodsOf(BuildContext context, Iterable<NameSlip> slips) =>
    unawaited(
      context.read<ProductProvider>().refreshProductsByIds({
        for (final slip in slips) ...slip.productIds,
      }),
    );

/// Whether this person can turn a slip into a bill.
bool mayBillSlips(BuildContext context) {
  final vis = FeatureVisibility.watch(context);
  return vis.gates.billing &&
      vis.has(AppPermissions.createInvoices) &&
      pageIsOpen(context, AppRoutes.createInvoice);
}

/// What one does with a slip most: make the bill, or put it back.
class SlipButtons extends StatelessWidget {
  const SlipButtons(this.slip, {super.key});

  final NameSlip slip;

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final busy = context.watch<SlipProvider>().isBusy;
    final small = OutlinedButton.styleFrom(
      minimumSize: const Size(0, 44),
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    final gone = slip.isOrder && orderIsGone(context, slip.lines.first);
    if (slip.isOrder && !gone) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (!gone && mayBillSlips(context))
          FilledButton.tonal(
            style: small,
            onPressed: busy ? null : () => billSlip(context, slip),
            child: const Text('Make the bill'),
          )
        else if (!gone &&
            (user?.hasPermission(AppPermissions.releaseStock) ?? false))
          FilledButton.tonal(
            style: small,
            onPressed: busy ? null : () => handSlipOver(context, slip),
            child: const Text('They took it'),
          ),
        if (user?.mayUntie(slip) ?? false)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
            onPressed: busy ? null : () => putSlipBack(context, slip),
            child: const Text('Put back'),
          ),
        // From the last day on: they come, it stays longer, or it goes back.
        if (!gone && (slip.daysLeft() ?? 1) <= 0) ...[
          if (user?.mayUntie(slip) ?? false)
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: busy ? null : () => askOtherDay(context, slip),
              child: const Text('Another day'),
            ),
          if (slip.phone.isNotEmpty)
            TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              onPressed: () => remindOfSlip(context, slip),
              icon: const Icon(Icons.chat_rounded, size: 18),
              label: Text(slip.wasRemindedToday ? 'Remind again' : 'Remind'),
            ),
        ],
      ],
    );
  }
}

/// Tells them on WhatsApp that it waits for them, and notes that they were told:
/// two helpers reminded the same person.
Future<void> remindOfSlip(BuildContext context, NameSlip slip) async {
  final slips = context.read<SlipProvider>();
  final by = context.read<AuthProvider>().currentUser?.name ?? '';
  if (await shareSlipOnWhatsApp(context, slip)) {
    await slips.reminded(slip, by: by);
  }
}

/// Lets it wait longer, till a day they name.
Future<void> askOtherDay(BuildContext context, NameSlip slip) async {
  final slips = context.read<SlipProvider>();
  final picked = await showPosPanel<(DateTime?,)>(
    context,
    maxWidth: 420,
    builder: (context) => PosPanel(
      title: 'Till when?',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (words, day) in slipDays())
            PosChoice(
              label: words,
              selected: slip.until == day,
              onTap: () => Navigator.pop(context, (day,)),
            ),
          PosChoice(
            label: 'Another day',
            selected: false,
            onTap: () async {
              final today = DateUtils.dateOnly(DateTime.now());
              final now = slip.until ?? today;
              final day = await pickOrderDay(
                context,
                at: now.isBefore(today) ? today : now,
                first: today,
                last: DateTime(today.year + 2),
                helpText: 'Till when?',
              );
              if (day != null && context.mounted) {
                Navigator.pop(context, (day,));
              }
            },
          ),
          if (slip.until != null)
            PosChoice(
              label: 'No day',
              selected: false,
              onTap: () => Navigator.pop(context, (null,)),
            ),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  final (day,) = picked;
  final ok = await slips.change(slip, until: day, noDay: day == null);
  if (!context.mounted) return;
  ok
      ? showSuccessSnackBar(context, SlipWords.staysWords(day))
      : showErrorSnackBar(context, slips.errorMessage ?? 'It did not work.');
}

/// Opens a new bill with the goods, the name and the money of [slip] on it. True
/// when one comes back and nothing is tied up on the slip any more.
Future<bool> billSlip(BuildContext context, NameSlip slip) async {
  final slips = context.read<SlipProvider>();
  if (slips.isBusy) return false;
  // What was kept aside before there were slips becomes one, for the bill to name.
  final id = await slips.asSlip(
    slip,
    isOnline: context.read<KhataProvider>().isOnline,
  );
  if (!context.mounted) return false;
  if (id == null) {
    showErrorSnackBar(context, slips.errorMessage ?? 'It did not work.');
    return false;
  }
  await context.pushAppRoute(AppRoutes.createInvoice, extra: {'slipId': id});
  return context.mounted &&
      slipsOf(context, listen: false).every((s) => s.id != id);
}

/// Lets the goods of [slip] go back on the shelf. What becomes of money that was
/// given for them is asked, each time: nothing happens to it by itself.
///
/// True when it is back.
Future<bool> putSlipBack(BuildContext context, NameSlip slip) async {
  final slips = context.read<SlipProvider>();
  final khata = context.read<KhataProvider>();
  final user = context.read<AuthProvider>().currentUser;
  if (user == null || slips.isBusy) return false;
  final money = await khata.depositFor(slip.customerId, slip.id);
  if (!context.mounted) return false;
  MoneyEnd? end;
  if (money > 0) {
    end = await askAboutMoney(
      context,
      party: KhataParty(
        id: slip.customerId,
        name: slip.name,
        phone: slip.phone,
      ),
      amount: money,
      slipId: slip.id,
      why: '${slip.name} gave it for these goods.',
      button: 'Put the goods back',
    );
    if (!context.mounted || end == null) return false;
  }
  final went = await slips.putBack(slip, userId: user.uid, userName: user.name);
  if (!context.mounted) return went != null;
  if (went == null) {
    showErrorSnackBar(context, slips.errorMessage ?? 'It did not work.');
    return false;
  }
  refreshGoodsOf(context, [slip]);
  const said = 'Back on the shelf.';
  if (end != null) {
    // The money has gone its own way since, so there is no undo.
    final sum = Money.short(Money.symbolOf(context, listen: false), money);
    showSuccessSnackBar(context, '$said ${end.words(sum)}');
    return true;
  }
  _offerKeepAgain(context, slip, went, said);
  return true;
}

/// Lets a part of [slip] go back on the shelf, and the rest stays tied up. True
/// when nothing is left on it.
Future<bool> putSomeBack(BuildContext context, NameSlip slip) async {
  final slips = context.read<SlipProvider>();
  final user = context.read<AuthProvider>().currentUser;
  if (user == null || slips.isBusy) return false;
  final some = await askSomeBack(context, slip);
  if (some == null || !context.mounted) return false;
  final many = some.values.fold(0, (all, n) => all + n);
  // All of it is the end of the slip, and then money may lie there.
  if (many == slip.pieces) return putSlipBack(context, slip);
  final went = await slips.putBack(
    slip,
    only: some,
    userId: user.uid,
    userName: user.name,
  );
  if (!context.mounted) return false;
  if (went == null) {
    showErrorSnackBar(context, slips.errorMessage ?? 'It did not work.');
    return false;
  }
  refreshGoodsOf(context, [slip]);
  _offerKeepAgain(context, slip, went, '$many back on the shelf.');
  return false;
}

/// Says that goods are back, and ties them up again on "Undo".
void _offerKeepAgain(
  BuildContext context,
  NameSlip slip,
  Map<String, int> went,
  String said,
) {
  final slips = context.read<SlipProvider>();
  final products = context.read<ProductProvider>();
  final user = context.read<AuthProvider>().currentUser;
  showUndoSnackBar(context, said, () async {
    final again = await slips.keepAgain(
      slip,
      went,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    unawaited(products.refreshProductsByIds(slip.productIds));
    if (!again && context.mounted) {
      showErrorSnackBar(context, slips.errorMessage ?? 'It did not work.');
    }
  });
}

/// The person came and took the goods, and no bill is made here. True when they
/// are out of the stock.
Future<bool> handSlipOver(BuildContext context, NameSlip slip) async {
  final slips = context.read<SlipProvider>();
  final user = context.read<AuthProvider>().currentUser;
  if (user == null || slips.isBusy) return false;
  final places = context.read<SettingsProvider>().locations;
  var place = '';
  if (slip.lines.any((l) => !l.hasLocation)) {
    place = places.length == 1 ? places.single : '';
    if (place.isEmpty) {
      place =
          await showPosPanel<String>(
            context,
            builder: (_) => PosPlaceSheet(
              title: 'Where does it leave from?',
              places: places,
            ),
          ) ??
          '';
    }
    if (place.isEmpty || !context.mounted) return false;
  }
  final sure = await showConfirmDialog(
    context,
    title: '${slip.name} took it?',
    message: '${slip.goods} leaves your stock. No bill is written for it.',
    confirmLabel: 'They took it',
    icon: Icons.shopping_bag_rounded,
    iconColor: Theme.of(context).colorScheme.primary,
  );
  if (!sure || !context.mounted) return false;
  final gone = await slips.handOver(
    slip,
    place: place,
    userId: user.uid,
    userName: user.name,
  );
  if (!context.mounted) return gone;
  if (!gone) {
    showErrorSnackBar(context, slips.errorMessage ?? 'It did not work.');
    return false;
  }
  refreshGoodsOf(context, [slip]);
  showSuccessSnackBar(context, '${slip.name} has it now.');
  return true;
}
