import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/permissions.dart';
import '../config/routes.dart';
import '../config/theme.dart';
import '../models/goods_in.dart';
import '../models/purchase_order_model.dart';
import '../models/user_model.dart';
import '../models/vendor_model.dart';
import '../providers/auth_provider.dart';
import '../providers/billing_settings_provider.dart';
import '../providers/product_provider.dart';
import '../providers/purchase_order_provider.dart';
import '../providers/vendor_provider.dart';
import '../services/buy_lists.dart';
import '../services/demand.dart';
import '../widgets/show_sheet.dart';
import 'desk.dart';
import 'dialogs.dart';
import 'shop_plan.dart';
import 'stock_rights.dart';
import 'supplier_message.dart';
import 'whatsapp_share.dart';

const _languageKey = 'supplier_list_language';

/// What somebody may do with the lists for suppliers. Asked in one place, so
/// that no page offers what the database refuses.
class BuyRights {
  const BuyRights._(this._user);

  factory BuyRights.of(BuildContext context, {bool listen = true}) =>
      BuyRights._(
        Provider.of<AuthProvider>(context, listen: listen).currentUser,
      );

  final UserModel? _user;

  bool _has(String right) => _user?.hasPermission(right) ?? false;

  bool get seesCosts => _user?.seesCosts ?? false;

  /// Write on a list. A new one is created, an open one changed.
  bool get write => _has(AppPermissions.createPurchaseOrders) && changeOrders;

  /// Send it. Shops can keep this for one person: then the others write, and
  /// that one looks it over and sends.
  bool get send => write && _has(AppPermissions.approvePurchaseOrders);

  /// Change an order that is there, as the rules have it.
  bool get changeOrders =>
      _user?.hasAnyPermission(const [
        AppPermissions.editPurchaseOrders,
        AppPermissions.approvePurchaseOrders,
        AppPermissions.receivePurchaseOrders,
        AppPermissions.cancelPurchaseOrders,
      ]) ??
      false;

  bool get callOff => _has(AppPermissions.cancelPurchaseOrders);

  /// Put in what came. Whoever may put goods in may do it for a whole list.
  bool get takeIn => mayTakeGoodsIn(_user);

  /// Say who sells a thing.
  bool get chooseSupplier => _has(AppPermissions.editProducts);

  /// Open the page of a supplier.
  bool get seesSuppliers => _has(AppPermissions.viewVendors);
}

/// "It came": everything on [order] stands there ticked, as it was asked for.
void openGoodsOf(BuildContext context, PurchaseOrderModel order) =>
    Navigator.of(context).pushNamed(
      AppRoutes.goodsIn,
      arguments: GoodsInStart(
        vendorId: order.vendorId,
        vendorName: order.vendorName,
        orderId: order.id,
      ),
    );

/// The day a supplier should come when they are asked now.
DateTime dayTheyCome(VendorModel? supplier, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final days = (supplier?.leadTimeDays ?? 0) > 0
      ? supplier!.leadTimeDays
      : Demand.unknownLeadDays;
  return DateTime(today.year, today.month, today.day + days);
}

/// The language for [supplierId]: what the last list to them was written in,
/// else what this phone used last. Null when neither is known.
Future<ListLanguage?> languageFor(BuyLists lists, String supplierId) async {
  final last = lists.languageOf(supplierId);
  if (last != null) return last;
  final prefs = await SharedPreferences.getInstance();
  return ListLanguage.of(
    prefs.getString(_languageKey) ??
        // Chosen once for messages to customers.
        prefs.getString('whatsapp_share_language') ??
        '',
  );
}

/// The same for a message that is no list.
Future<ListLanguage?> languageOfSupplier(
  BuildContext context,
  String supplierId,
) => languageFor(shopBuyLists(context, listen: false), supplierId);

/// The words for [list], as the supplier gets them.
String textOfList(
  BuildContext context,
  BuyList list, {
  required ListLanguage language,
  String note = '',
}) => supplierListText(
  supplier: nameToGreet(
    context.read<VendorProvider>().getVendorById(list.supplierId),
    list.supplierName,
  ),
  shop: shopNameOf(context),
  lines: [
    for (final line in list.lines)
      ListLine(
        name: line.product.name,
        quantity: line.quantity,
        unit: line.product.baseUnit,
        packUnit: line.product.packUnit,
        unitsPerPack: line.product.unitsPerPack,
      ),
  ],
  language: language,
  day: DateTime.now(),
  note: note,
);

/// The words for an [order] that was sent before, with the same numbers.
String textOfOrder(BuildContext context, PurchaseOrderModel order) {
  final products = context.read<ProductProvider>();
  return supplierListText(
    supplier: nameToGreet(
      context.read<VendorProvider>().getVendorById(order.vendorId),
      order.vendorName,
    ),
    shop: shopNameOf(context),
    lines: [
      for (final (number, line) in order.numbered)
        if (number != null)
          ListLine.of(line, products.productById(line.productId)),
    ],
    language: ListLanguage.of(order.language) ?? ListLanguage.english,
    day: order.askedOn,
    note: order.notes,
  );
}

/// People are greeted by their own name where the shop knows it.
String nameToGreet(VendorModel? supplier, String firm) {
  final person = supplier?.contactName.trim() ?? '';
  return person.isNotEmpty ? person : (supplier?.name ?? firm);
}

String shopNameOf(BuildContext context) {
  final onBills = context
      .read<BillingSettingsProvider>()
      .settings
      .businessName
      .trim();
  return onBills.isNotEmpty
      ? onBills
      : context.read<AuthProvider>().currentUser?.companyName ?? '';
}

/// Asks the supplier for everything on [list]: opens their chat with the whole
/// of it, and writes down that it was asked. [byHand]: somebody told them
/// already, on the phone or at the counter, so no chat opens.
///
/// The chat opens first and without waiting for anything: a browser lets only
/// the tap itself open a window.
Future<void> askSupplier(
  BuildContext context,
  BuyList list, {
  required ListLanguage? language,
  DateTime? expected,
  String note = '',
  bool byHand = false,
}) async {
  final orders = context.read<PurchaseOrderProvider>();
  final user = context.read<AuthProvider>().currentUser;
  final supplier = context.read<VendorProvider>().getVendorById(
    list.supplierId,
  );
  if (user == null || list.lines.isEmpty) return;
  final chosen =
      language ?? (byHand ? null : await _chooseLanguage(context, list));
  if ((chosen == null && !byHand) || !context.mounted) return;

  final text = chosen == null
      ? ''
      : textOfList(context, list, language: chosen, note: note);
  final phone = supplier?.phone ?? '';
  final long = !byHand && _isTooLong(phone, text);
  if (long && !await _copyFirst(context, text)) return;
  if (!context.mounted) return;

  final papers = shopBuyLists(context, listen: false).papersOf(list.supplierId);
  Future<bool> writeDown() => orders.sendList(
    list,
    papers: papers,
    language: chosen,
    expected: expected ?? dayTheyCome(supplier),
    note: note,
    userId: user.uid,
    userName: user.name,
  );
  final saving = writeDown();
  if (byHand) {
    if (await saving) orders.reallySent(list.supplierId);
  } else {
    final opened = await WhatsAppShare.shareText(
      phone: phone,
      message: long ? '' : text,
    );
    if (!opened) {
      if (await saving) await orders.notSent(list.supplierId);
      if (context.mounted) {
        showErrorSnackBar(
          context,
          'Could not open WhatsApp. The list is still here.',
        );
      }
      return;
    }
    unawaited(_rememberLanguage(chosen!));
  }
  if (await saving || !context.mounted) return;
  showErrorSnackBar(
    context,
    '${orders.errorMessage ?? 'Could not write this down.'} The list does not '
    'say yet that they were asked.',
    onRetry: () => unawaited(writeDown()),
  );
}

/// Opens the chat with [phone] and puts [text] in it, also a long one.
Future<bool> openChatWith(
  BuildContext context, {
  required String phone,
  required String text,
}) async {
  final long = _isTooLong(phone, text);
  if (long && !await _copyFirst(context, text)) return true;
  return WhatsAppShare.shareText(phone: phone, message: long ? '' : text);
}

/// Too long for the link that opens a chat. Without a number the phone asks whom
/// to send it to, and hands the text over whole.
bool _isTooLong(String phone, String text) =>
    (kIsWeb || WhatsAppShare.normalizePhone(phone).isNotEmpty) &&
    !WhatsAppShare.fitsInLink(phone, text);

/// The way out for a long list: it is copied, and pasted in the chat.
Future<bool> _copyFirst(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  return context.mounted &&
      await showConfirmDialog(
        context,
        title: 'This list is long',
        message:
            'It is copied. In the chat, press long where you write, and choose '
            'Paste.',
        confirmLabel: 'Open the chat',
        icon: Icons.content_paste_rounded,
        iconColor: AppTheme.primaryColor,
      );
}

Future<void> _rememberLanguage(ListLanguage language) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_languageKey, language.name);
}

/// Asked once, with the first words of the list in each language.
Future<ListLanguage?> _chooseLanguage(BuildContext context, BuyList list) =>
    showSheet<ListLanguage>(
      context: context,
      showDragHandle: true,
      builder: (_) => LanguageChoice(
        textIn: (language) => textOfList(context, list, language: language),
      ),
    );

/// "How do you write to them?", with the first words in each language. Pops with
/// the one that was chosen.
class LanguageChoice extends StatelessWidget {
  const LanguageChoice({super.key, required this.textIn});

  final String Function(ListLanguage language) textIn;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      // On a computer it is a window without a handle at its top.
      padding: EdgeInsets.fromLTRB(16, Desk.of(context) ? 20 : 4, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'How do you write to them?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final language in ListLanguage.values)
            ListTile(
              title: Text(language.label),
              subtitle: Text(
                textIn(language).split('\n').first,
                style: TextStyle(color: AppTheme.textSec(context)),
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppTheme.radiusMD),
              ),
              onTap: () => Navigator.pop(context, language),
            ),
        ],
      ),
    ),
  );
}
