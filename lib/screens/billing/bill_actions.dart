// ignore_for_file: use_build_context_synchronously
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/invoice_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../services/escpos_receipt_service.dart';
import '../../services/file_helper.dart' as file_helper;
import '../../services/give_back_service.dart';
import '../../services/goods_in_service.dart';
import '../../services/gst_compliance_service.dart';
import '../../services/integrations_payload_service.dart';
import '../../services/khata_service.dart';
import '../../utils/back_rights.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../utils/give_back_ui.dart' show openPile;
import '../../utils/invoice_print_format.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_rights.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/invoice_print_format_sheet.dart';
import '../../widgets/khata/khata_data.dart' show withOldDues;
import '../../widgets/khata/take_money_sheet.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/sheet_fields.dart';
import '../../widgets/show_sheet.dart';
import '../../widgets/success_overlay.dart';
import '../pos/widgets/pos_ui.dart';
import '../returns/widgets/lay_aside_sheet.dart';
import 'widgets/goods_back_sheet.dart';

/// What somebody can do with a bill, as one says it.
enum BillDo {
  takeMoney('Take money'),
  whatsApp('WhatsApp'),
  print('Print'),
  goodsBack('Goods came back'),
  sendBack('Some goes back'),
  moneyOff('The price was wrong'),
  pdf('Send it as a PDF'),
  ask('Ask for the money'),
  again('The same goods again'),
  gst('E-invoice and e-way bill'),
  files('For another program'),
  cancel('Cancel this bill'),
  throwAway('Throw it away');

  const BillDo(this.label);

  final String label;
}

/// All that can be done with [bill], for the page of the bill. What this person
/// may not do is not there.
class BillActions {
  BillActions(this.context, this.bill, this.settings)
    : user = context.read<AuthProvider>().currentUser;

  final BuildContext context;
  final InvoiceModel bill;
  final BillingSettings settings;
  final UserModel? user;

  bool _may(String permission) => user?.hasPermission(permission) ?? false;

  /// Only a bill that counts can be paid. A credit note is money owed back, and
  /// nobody pays a delivery slip.
  bool get takesMoney =>
      (bill.isSales || bill.isPurchase) &&
      !bill.isDraft &&
      !bill.isCancelled &&
      bill.outstanding > 0 &&
      _may(AppPermissions.recordPayments);

  bool get _isTheirs => bill.isSales && !bill.isDraft && !bill.isCancelled;

  /// Something of it is still with the customer.
  bool get _hasWorth =>
      bill.grandTotal - bill.creditedAmount + bill.letGoAmount > 0.005;

  bool get takesGoodsBack =>
      _isTheirs && _hasWorth && mayTakeBack(user) && _hasReturns;

  bool get _hasReturns => pageIsOpen(context, AppRoutes.returns, listen: false);

  /// Goods of a supplier's bill that go back wait for their next van.
  bool get sendsGoodsBack =>
      bill.isPurchase &&
      !bill.isDraft &&
      !bill.isCancelled &&
      bill.vendorId.isNotEmpty &&
      BackRights.of(context, listen: false).lay &&
      _hasReturns;

  /// The one next step, for an unfinished bill and for a paper that becomes one.
  bool get mayMakeBills =>
      mayFinishBills &&
      pageIsOpen(context, AppRoutes.createInvoice, listen: false);

  /// One that was begun, also while no new ones are made.
  bool get mayFinishBills => _may(AppPermissions.createInvoices);

  /// What stands behind the three dots.
  List<BillDo> get menu => [
    if (takesMoney && !settings.enablePaymentTracking) BillDo.takeMoney,
    if (takesGoodsBack)
      BillDo.goodsBack
    else if (_isTheirs && _hasWorth && mayGiveMoneyBack(user))
      BillDo.moneyOff,
    if (sendsGoodsBack) BillDo.sendBack,
    BillDo.print,
    BillDo.pdf,
    if (bill.isSales && bill.outstanding > 0 && !bill.isDraft) BillDo.ask,
    if (mayMakeBills &&
        !bill.isDraft &&
        !bill.isCreditNote &&
        !bill.isDebitNote)
      BillDo.again,
    if (_may(AppPermissions.editInvoices) &&
        !bill.isNonTaxDocument &&
        !bill.isDraft)
      BillDo.gst,
    if (!bill.isDraft) BillDo.files,
    // Money or goods that moved are not undone by a stroke of the pen. For those
    // the goods come back.
    if (!bill.isDraft &&
        !bill.isCancelled &&
        bill.amountPaid <= 0.01 &&
        !(bill.isCreditNote && bill.stockDeducted) &&
        // It goes with what their van took, on the page of the supplier.
        !GiveBackService.madeNote(bill) &&
        _may(AppPermissions.editInvoices))
      BillDo.cancel,
    if (bill.isDraft &&
        (_may(AppPermissions.deleteInvoices) ||
            _may(AppPermissions.editInvoices)))
      BillDo.throwAway,
  ];

  /// As it is printed and sent: with what else they owe.
  InvoiceModel get _paper => withOldDues(context, bill);

  Future<void> run(BillDo what) => switch (what) {
    // This bill first. What is over goes to whatever else they owe.
    BillDo.takeMoney => showTakeMoney(
      context,
      KhataParty.ofBill(bill),
      first: bill.id,
    ),
    BillDo.whatsApp => shareInvoiceOnWhatsApp(
      context,
      bill,
      settings: settings,
    ),
    BillDo.ask => sharePaymentNudgeOnWhatsApp(
      context,
      bill,
      settings: settings,
    ),
    BillDo.print => _print(),
    BillDo.pdf => _try(
      () => BillingPdfService().shareInvoice(_paper, settings),
      'The PDF was not made. Try again.',
    ),
    BillDo.goodsBack => showGoodsBack(context, bill),
    BillDo.moneyOff => showGoodsBack(context, bill, onlyMoney: true),
    BillDo.sendBack => _sendBack(),
    BillDo.again => Navigator.pushNamed(
      context,
      AppRoutes.createInvoice,
      arguments: <String, dynamic>{
        'againId': bill.id,
        'type': bill.invoiceType,
      },
    ),
    BillDo.gst => _gstNumbers(),
    BillDo.files => _files(),
    BillDo.cancel => _cancel(),
    BillDo.throwAway => _throwAway(),
  };

  /// One of the goods on this bill is laid on the pile of its supplier, where all
  /// that goes back to them waits. What they gave for it is said there.
  Future<void> _sendBack() async {
    final products = context.read<ProductProvider>();
    final goods = {
      for (final line in bill.items)
        if (products.productById(line.productId) case final product?)
          product.id: product,
    };
    final chosen = goods.length <= 1
        ? goods.keys.firstOrNull
        : await showSearchablePicker(
            context: context,
            title: 'What goes back?',
            items: [
              for (final product in goods.values)
                PickerItem(
                  value: product.id,
                  label: product.name,
                  leading: ProductAvatar.of(product, size: 40),
                ),
            ],
          );
    if (!context.mounted) return;
    // None of it is in the products any more: there they can say what it is.
    if (goods.isEmpty) return openPile(context, bill.vendorId);
    if (chosen == null) return;
    final laid = await showLayAside(
      context,
      product: goods[chosen],
      supplierId: bill.vendorId,
    );
    if (laid > 0 && context.mounted) await openPile(context, bill.vendorId);
  }

  Future<void> _try(Future<void> Function() what, String failure) async {
    try {
      await what();
    } catch (error) {
      if (context.mounted) {
        showErrorSnackBar(context, friendlyError(error, fallback: failure));
      }
    }
  }

  Future<void> _print() => _try(() async {
    final before = await InvoicePrintPrefs.loadInvoiceFormat();
    if (!context.mounted) return;
    final format = await showInvoicePrintFormatSheet(context, selected: before);
    if (format == null || !context.mounted) return;
    await InvoicePrintPrefs.saveInvoiceFormat(format);
    if (!context.mounted) return;
    await BillingPdfService().printByFormat(_paper, settings, format);
  }, 'It did not print. Look at the printer and try again.');

  // --- For another program -----------------------------------------------------------

  /// Files a receipt printer, a payment service or a carrier can read. Few shops need
  /// them, so they stand together behind one line.
  Future<void> _files() async {
    final number = bill.invoiceNumber;
    Future<void> json(String name, Map<String, dynamic> data) =>
        file_helper.saveAndShareFile(
          '${name}_$number.json',
          utf8.encode(IntegrationsPayloadService.toPrettyJson(data)),
        );
    Future<void> printer(int width, String mm) => file_helper.saveAndShareFile(
      'escpos_${number}_$mm.bin',
      EscPosReceiptService.buildReceipt(_paper, settings, lineWidth: width),
    );
    final files = [
      (
        Icons.short_text_rounded,
        'The receipt as text, 58 mm',
        () =>
            BillingPdfService().shareReceiptText(_paper, settings, widthMm: 58),
      ),
      (
        Icons.notes_rounded,
        'The receipt as text, 80 mm',
        () =>
            BillingPdfService().shareReceiptText(_paper, settings, widthMm: 80),
      ),
      (
        Icons.receipt_rounded,
        'For a receipt printer, 58 mm (ESC/POS)',
        () => printer(EscPosReceiptService.width58mm, '58mm'),
      ),
      (
        Icons.receipt_rounded,
        'For a receipt printer, 80 mm (ESC/POS)',
        () => printer(EscPosReceiptService.width80mm, '80mm'),
      ),
      if (bill.isSales && bill.outstanding > 0)
        (
          Icons.link_rounded,
          'A payment link for Razorpay',
          () => json(
            'razorpay',
            IntegrationsPayloadService.buildRazorpayPaymentLinkPayload(
              bill,
              settings,
            ),
          ),
        ),
      if (!bill.isVendorSide && !bill.isCreditNote)
        (
          Icons.local_shipping_rounded,
          'An order for Shiprocket',
          () => json(
            'shiprocket',
            IntegrationsPayloadService.buildShiprocketOrderPayload(bill),
          ),
        ),
    ];
    final chosen = await showPosPanel<int>(
      context,
      builder: (sheet) => PosPanel(
        title: 'For another program',
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        child: RowPanel(
          children: [
            for (final (i, (icon, name, _)) in files.indexed)
              AppListRow(
                icon: icon,
                title: name,
                onTap: () => Navigator.pop(sheet, i),
              ),
            AppListRow(
              icon: Icons.copy_rounded,
              title: 'Copy the code of this bill',
              subtitle: 'For when you ask us for help',
              onTap: () => Navigator.pop(sheet, -1),
            ),
          ],
        ),
      ),
    );
    if (chosen == null || !context.mounted) return;
    if (chosen < 0) {
      await Clipboard.setData(ClipboardData(text: bill.id));
      if (context.mounted) showInfoSnackBar(context, 'Copied');
      return;
    }
    await _try(files[chosen].$3, 'The file was not made. Try again.');
  }

  // --- Gone again --------------------------------------------------------------------

  /// Its own context: beside the list the page has another navigator, and the answer
  /// closed the bill in place of the question.
  Future<bool> _ask(String title, String words, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (question) => AlertDialog(
          title: Text(title),
          content: Text(words),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(question, false),
              child: const Text('No'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(question, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  /// Says [done], or why it was not. It said "done" in both cases.
  Future<void> _tell(bool ok, String done, {bool leave = false}) async {
    if (!context.mounted) return;
    if (ok) {
      await showSuccessOverlay(context, message: done, popAfter: leave);
    } else {
      showErrorSnackBar(
        context,
        context.read<BillingProvider>().errorMessage ??
            'That did not work. Try again.',
      );
    }
  }

  Future<void> _cancel() async {
    final who = user;
    if (who == null) return;
    final moves = mayMoveStock(who);
    if (bill.stockDeducted && !moves) {
      showInfoSnackBar(
        context,
        'This bill moved goods, and you may not change stock. Ask the '
        'owner to cancel it.',
      );
      return;
    }
    final yes = await _ask(
      'Cancel this bill?',
      GoodsInService.madeBill(bill)
          ? 'Only the bill goes. Its goods stay in your stock. You cannot '
                'undo this.'
          : !bill.stockDeducted
          ? 'Your stock does not change. You cannot undo this.'
          : bill.isPurchase
          ? 'The goods it brought leave your stock again. You cannot undo '
                'this.'
          : 'Its goods go back in stock, to where they were. You cannot '
                'undo this.',
      'Yes, cancel it',
    );
    if (!yes || !context.mounted) return;
    final billing = context.read<BillingProvider>();
    final place = mainStockLocation(context.read<SettingsProvider>());
    final products = context.read<ProductProvider>();
    Future<bool> cancel({bool leaveGoods = false}) => billing.markAsCancelled(
      bill.id,
      userId: who.uid,
      userName: who.name,
      defaultLocation: place,
      leaveGoods: leaveGoods,
      mayMoveStock: moves,
      mayKeepAside: mayKeepAside(who),
    );
    var ok = await cancel();
    final gone = ok ? null : billing.goodsGone;
    if (gone != null && context.mounted) {
      final anyway = await _ask(
        'Some of it is sold already',
        '${gone.message} Cancel the bill and leave your stock as it is?',
        'Yes, cancel it',
      );
      if (!anyway) return;
      ok = await cancel(leaveGoods: true);
    }
    if (ok) {
      unawaited(
        products.refreshProductsByIds([
          for (final line in bill.items) line.productId,
        ]),
      );
    }
    final note = billing.saveWarning;
    await _tell(ok, 'Bill cancelled');
    if (ok && note != null && context.mounted) {
      showInfoSnackBar(context, note, duration: const Duration(seconds: 9));
    }
  }

  /// An unfinished bill never counted, so nothing of it has to stay. Somebody who may
  /// not delete strikes it out.
  Future<void> _throwAway() async {
    final yes = await _ask(
      'Throw this bill away?',
      'It was never finished, so nothing changes in your stock or in what '
          'anybody owes.',
      'Throw it away',
    );
    if (!yes || !context.mounted) return;
    final billing = context.read<BillingProvider>();
    final ok = _may(AppPermissions.deleteInvoices)
        ? await billing.deleteInvoice(bill.id)
        : await billing.markAsCancelled(
            bill.id,
            userId: user!.uid,
            userName: user!.name,
            defaultLocation: mainStockLocation(
              context.read<SettingsProvider>(),
            ),
          );
    await _tell(ok, 'It is gone', leave: true);
  }

  // --- For the GST office ----------------------------------------------------------------

  Future<void> _gstNumbers() async {
    final invoice = bill;
    final bs = settings;
    final billing = context.read<BillingProvider>();
    final irnCtrl = TextEditingController(text: invoice.irn);
    final ackNoCtrl = TextEditingController(text: invoice.ackNumber);
    final ackDateCtrl = TextEditingController(text: invoice.ackDate);
    final qrCtrl = TextEditingController(text: invoice.signedQrCode);
    final ewbNoCtrl = TextEditingController(text: invoice.eWayBillNumber);
    final ewbDateCtrl = TextEditingController(text: invoice.eWayBillDate);
    final vehicleCtrl = TextEditingController(text: invoice.vehicleNumber);
    final transpNameCtrl = TextEditingController(text: invoice.transporterName);
    final transpIdCtrl = TextEditingController(text: invoice.transporterId);
    final distCtrl = TextEditingController(
      text: invoice.distanceKm > 0 ? '${invoice.distanceKm}' : '',
    );

    final action = await showSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: Responsive.sheetConstraints(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppTheme.radiusLG),
        ),
      ),
      builder: (sheetCtx) => SheetFields(
        controllers: [
          irnCtrl,
          ackNoCtrl,
          ackDateCtrl,
          qrCtrl,
          ewbNoCtrl,
          ewbDateCtrl,
          vehicleCtrl,
          transpNameCtrl,
          transpIdCtrl,
          distCtrl,
        ],
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            16,
            16,
            MediaQuery.of(sheetCtx).viewInsets.bottom + 16,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'E-invoice and e-way bill',
                  style: Theme.of(sheetCtx).textTheme.titleLarge,
                ),
                const SizedBox(height: 4),
                Text(
                  'Export the file for the e-invoice or e-way bill website. Or write '
                  'the IRN and e-way bill number you got here.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSec(sheetCtx),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: irnCtrl,
                  decoration: const InputDecoration(labelText: 'IRN'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ackNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ack number',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: ackDateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ack date',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: qrCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Signed QR text',
                  ),
                  maxLines: 2,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: ewbNoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'E-way bill number',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: ewbDateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'E-way bill date',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: vehicleCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Vehicle number',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: distCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Distance (km)',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: transpNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Transporter',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: transpIdCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Transporter ID',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(sheetCtx, 'einvoice_json'),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('E-Invoice JSON'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.pop(sheetCtx, 'ewb_json'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 18),
                      label: const Text('E-way bill JSON'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ShimmerButton(
                  label: 'Save GST details',
                  onPressed: () => Navigator.pop(sheetCtx, 'save'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final updated = invoice.copyWith(
      irn: irnCtrl.text.trim(),
      ackNumber: ackNoCtrl.text.trim(),
      ackDate: ackDateCtrl.text.trim(),
      signedQrCode: qrCtrl.text.trim(),
      eWayBillNumber: ewbNoCtrl.text.trim(),
      eWayBillDate: ewbDateCtrl.text.trim(),
      vehicleNumber: vehicleCtrl.text.trim().toUpperCase(),
      transporterName: transpNameCtrl.text.trim(),
      transporterId: transpIdCtrl.text.trim(),
      distanceKm: int.tryParse(distCtrl.text.trim()) ?? 0,
      updatedAt: DateTime.now(),
    );

    if (action == null || !context.mounted) return;
    if (action == 'save') {
      final ok = await billing.saveGstDetails(updated);
      if (context.mounted) {
        if (ok) {
          showSuccessSnackBar(context, 'GST details saved');
        } else {
          showErrorSnackBar(context, 'Could not save GST details');
        }
      }
      return;
    }
    if (action == 'einvoice_json') {
      final issues = GstComplianceService.validateForEinvoice(updated, bs);
      if (issues.isNotEmpty) {
        showErrorSnackBar(context, issues.first);
        return;
      }
      final json = GstComplianceService.buildEinvoiceJson(updated, bs);
      await file_helper.saveAndShareFile(
        'einvoice_${updated.invoiceNumber}.json',
        utf8.encode(json),
      );
      if (context.mounted) {
        showSuccessSnackBar(context, 'E-Invoice JSON exported');
      }
      return;
    }
    if (action == 'ewb_json') {
      final json = GstComplianceService.buildEWayBillJson(updated, bs);
      await file_helper.saveAndShareFile(
        'ewaybill_${updated.invoiceNumber}.json',
        utf8.encode(json),
      );
      if (context.mounted) {
        showSuccessSnackBar(context, 'E-way bill JSON exported');
      }
    }
  }
}
