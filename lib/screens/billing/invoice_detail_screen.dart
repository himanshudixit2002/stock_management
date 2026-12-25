import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/billing_settings_model.dart';
import '../../models/invoice_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/khata_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/return_provider.dart';
import '../../services/give_back_service.dart';
import '../../utils/bill_words.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../utils/upi_payment_helper.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/upi_qr_view.dart';
import '../returns/widgets/visit_sheet.dart';
import 'bill_actions.dart';
import 'widgets/bill_paper.dart';
import 'widgets/bill_tiles.dart';

/// One bill: the paper with its stamp, the one next step, and what else can be done
/// with it.
class InvoiceDetailScreen extends StatelessWidget {
  final String invoiceId;
  const InvoiceDetailScreen({super.key, required this.invoiceId});

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final billing = context.watch<BillingProvider>();
    final bill = billing.getInvoiceById(invoiceId);
    final settings = context.watch<BillingSettingsProvider>().settings;

    if (bill == null) return _missing(context, billing);

    // A supplier's bill is what the goods cost.
    if (bill.isVendorSide && !(user?.seesCosts ?? false)) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Supplier bill')),
        body: EmptyStateWidget(
          icon: Icons.lock_rounded,
          title: 'You may not see this',
          subtitle: '${askOwner(context)} to let you see what goods cost.',
        ),
      );
    }

    final actions = BillActions(context, bill, settings);
    // A delivery slip, or a bill before the sale, becomes a bill once.
    final made = bill.isNonTaxDocument
        ? billing.invoices
              .where((i) => i.fromPaperId == bill.id && !i.isCancelled)
              .firstOrNull
        : null;
    final next = _next(context, actions, made);
    return PermissionGate(
      permission: AppPermissions.viewInvoices,
      featureName: 'this bill',
      child: PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(
          title: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(paperTitleOf(bill)),
          ),
          actions: [
            PopupMenuButton<BillDo>(
              key: const Key('bill-menu'),
              tooltip: 'What else can be done',
              onSelected: actions.run,
              itemBuilder: (_) => [
                for (final what in actions.menu)
                  PopupMenuItem(value: what, child: Text(what.label)),
              ],
            ),
          ],
        ),
        body: _parts(context, bill, billing, settings, actions, next, made),
        bottomNavigationBar: next != null && !FormSides.fitsIn(context)
            ? BottomActionBar(
                // As wide as the bill above it, not the whole window.
                maxWidth: Responsive.formMaxWidth(context),
                minimum: EdgeInsets.symmetric(
                  horizontal: Responsive.horizontalPadding(context),
                  vertical: 8,
                ),
                child: next,
              )
            : null,
      ),
    );
  }

  Widget _missing(BuildContext context, BillingProvider billing) {
    if (billing.isLoading) {
      return PageScaffold(
        appBar: AppBar(title: const Text('Bill')),
        body: ListView(
          padding: EdgeInsets.fromLTRB(
            Responsive.horizontalPadding(context),
            12,
            Responsive.horizontalPadding(context),
            24,
          ),
          children: const [ShimmerLoading(layout: ShimmerLayout.detail)],
        ),
      );
    }
    return PageScaffold(
      appBar: AppBar(title: const Text('Bill')),
      body: billing.errorMessage != null
          ? EmptyStateWidget(
              icon: Icons.cloud_off_rounded,
              title: 'Could not open this bill',
              subtitle: billing.errorMessage!,
              buttonText: 'Try again',
              onButtonPressed: () {
                final cid = context.read<ProductProvider>().companyId;
                if (cid.isNotEmpty) billing.initialize(companyId: cid);
              },
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: NotFoundState(
                  icon: Icons.receipt_long_rounded,
                  title: 'This bill is not here',
                  message: 'Somebody may have thrown it away.',
                  onGoBack: () => Navigator.of(context).pop(),
                ),
              ),
            ),
    );
  }

  /// The one next step, or null when there is none.
  Widget? _next(BuildContext context, BillActions actions, InvoiceModel? made) {
    final bill = actions.bill;
    final settings = actions.settings;
    Widget button(Key key, String words, VoidCallback onTap) =>
        ShimmerButton.child(
          key: key,
          onPressed: onTap,
          // Drawn smaller before it is cut: the amount is at the end.
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(words)),
        );
    void write(Map<String, dynamic> from) =>
        Navigator.pushNamed(context, AppRoutes.createInvoice, arguments: from);
    if (actions.takesMoney && settings.enablePaymentTracking) {
      final left = Money.withSymbol(
        Money.symbolOrFallback(settings.currencySymbol),
        bill.outstanding,
      );
      return button(
        const Key('bill-take-money'),
        '${bill.isPurchase ? 'Pay' : 'Take money'}, $left left',
        () => actions.run(BillDo.takeMoney),
      );
    }
    if (bill.isDraft && actions.mayMakeBills) {
      return button(
        const Key('bill-go-on'),
        'Finish this bill',
        () => write({'draftId': bill.id, 'type': bill.invoiceType}),
      );
    }
    if (!bill.isNonTaxDocument || bill.isCancelled) return null;
    if (made != null) {
      return button(
        const Key('bill-open-made'),
        made.isDraft
            ? 'Go on with its bill'
            : 'Open bill ${made.invoiceNumber}',
        () => made.isDraft && actions.mayMakeBills
            ? write({'draftId': made.id, 'type': made.invoiceType})
            : Navigator.pushNamed(
                context,
                AppRoutes.invoiceDetail,
                arguments: made.id,
              ),
      );
    }
    return actions.mayMakeBills
        ? button(
            const Key('bill-make'),
            'Make the bill',
            () => write({'paperId': bill.id}),
          )
        : null;
  }

  /// The paper on the left, and on the right what is still to do. On a phone below
  /// each other.
  Widget _parts(
    BuildContext context,
    InvoiceModel bill,
    BillingProvider billing,
    BillingSettings settings,
    BillActions actions,
    Widget? next,
    InvoiceModel? made,
  ) {
    const gap = SizedBox(height: 14);
    final party = bill.isVendorSide ? bill.vendorId : bill.customerId;
    final user = actions.user;
    final mayOpenParty =
        party.isNotEmpty &&
        (user?.hasPermission(
              bill.isVendorSide
                  ? AppPermissions.viewVendors
                  : AppPermissions.viewCustomers,
            ) ??
            false);
    final paper = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: BillPaper(
          bill: bill,
          settings: settings,
          notes: bill.isSales || bill.isPurchase
              ? billing.creditNotesForInvoice(bill.id)
              : const [],
          gaveBack: (note) => _gaveBack(context, note),
          billMade: made != null && !made.isDraft,
          onOpenNote: (note) => Navigator.pushNamed(
            context,
            AppRoutes.invoiceDetail,
            arguments: note.id,
          ),
          onParty: mayOpenParty
              ? () => Navigator.pushNamed(
                  context,
                  bill.isVendorSide
                      ? AppRoutes.vendorDetail
                      : AppRoutes.customerDetail,
                  arguments: party,
                )
              : null,
        ),
      ),
    );
    final tiles = _tiles(actions);
    final ask = _ask(context, bill, settings);
    final rest = [
      if (_belongs(context, bill, billing) case final rows
          when rows.isNotEmpty) ...[
        gap,
        RowPanel(children: rows),
      ],
      ..._facts(context, bill, gap),
    ];
    return FormSides(
      padding: EdgeInsets.fromLTRB(
        Responsive.horizontalPadding(context),
        8,
        Responsive.horizontalPadding(context),
        24,
      ),
      main: [paper, ...rest],
      side: [
        if (next != null) ...[next, gap],
        tiles,
        if (ask != null) ...[gap, ask],
      ],
      narrow: [
        paper,
        gap,
        tiles,
        if (ask != null) ...[gap, ask],
        ...rest,
      ],
    );
  }

  Widget _tiles(BillActions actions) {
    BillTile tile(BillDo what, IconData icon, Color color, String words) =>
        BillTile(
          id: what.name,
          icon: icon,
          color: color,
          words: words,
          onTap: () => actions.run(what),
        );
    return BillTiles([
      tile(
        BillDo.whatsApp,
        Icons.chat_rounded,
        AppTheme.successColor,
        'WhatsApp',
      ),
      tile(
        BillDo.pdf,
        Icons.picture_as_pdf_rounded,
        AppTheme.warningColor,
        'PDF',
      ),
      tile(BillDo.print, Icons.print_rounded, AppTheme.primaryColor, 'Print'),
      if (actions.takesGoodsBack)
        tile(
          BillDo.goodsBack,
          Icons.undo_rounded,
          AppTheme.dangerColor,
          'Goods came back',
        )
      else if (actions.sendsGoodsBack)
        tile(
          BillDo.sendBack,
          Icons.undo_rounded,
          AppTheme.dangerColor,
          'Some goes back',
        )
      else if (actions.menu.contains(BillDo.again))
        tile(
          BillDo.again,
          Icons.replay_rounded,
          AppTheme.indigoColor,
          'Same goods again',
        ),
    ]);
  }

  /// How the money of this bill can come: they scan the code, or are reminded.
  Widget? _ask(
    BuildContext context,
    InvoiceModel bill,
    BillingSettings settings,
  ) {
    if (bill.outstanding <= 0 || !bill.isSales || bill.isDraft) return null;
    final left = Money.withSymbol(
      Money.symbolOrFallback(settings.currencySymbol),
      bill.outstanding,
    );
    final code = UpiPaymentHelper.payloadForInvoice(
      invoice: bill,
      settings: settings,
    );
    Future<void> remind() =>
        sharePaymentNudgeOnWhatsApp(context, bill, settings: settings);
    if (code.isEmpty) {
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50)),
        onPressed: remind,
        icon: const Icon(Icons.chat_rounded, size: 18),
        label: const Text('WhatsApp Reminder'),
      );
    }
    final upi = settings.upiId.trim();
    return GlassPanel(
      key: const Key('upi-payment-qr'),
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        children: [
          Text(
            'Scan to pay $left',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 2),
          Text(
            'Any UPI app can scan this',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: 14),
          UpiQrView(data: code),
          const SizedBox(height: 10),
          Text(
            upi,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: upi));
                  if (context.mounted) {
                    showSuccessSnackBar(context, 'UPI ID copied');
                  }
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy UPI ID'),
              ),
              TextButton.icon(
                onPressed: remind,
                icon: const Icon(Icons.chat_rounded, size: 16),
                label: const Text('WhatsApp Reminder'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// How a supplier gave the money on [note]. Empty when it stays with them, and null
  /// before all slips of money are here: one that is missing says nothing yet.
  String? _gaveBack(BuildContext context, InvoiceModel note) {
    final khatas = context.watch<KhataProvider>();
    final slip = khatas.receiptById(note.id);
    if (slip != null && slip.stands) return slip.ways.firstOrNull?.method ?? '';
    return khatas.hasLoaded ? '' : null;
  }

  /// What the bill was made from, and what it belongs to.
  List<Widget> _belongs(
    BuildContext context,
    InvoiceModel bill,
    BillingProvider billing,
  ) {
    AppListRow row(
      IconData icon,
      String title,
      String subtitle,
      String route,
      String id, {
      Color? accent,
    }) => AppListRow(
      icon: icon,
      accent: accent ?? AppTheme.primaryColor,
      title: title,
      subtitle: subtitle,
      onTap: () => Navigator.pushNamed(context, route, arguments: id),
    );
    // A credit note keeps its bill where other bills keep their order. So does the
    // note for goods that went back to a supplier.
    final isNote = bill.isCreditNote || bill.isDebitNote;
    final source = isNote && bill.creditedInvoiceId.isNotEmpty
        ? billing.getInvoiceById(bill.creditedInvoiceId)
        : null;
    final paper = billing.getInvoiceById(bill.fromPaperId);
    final visit = GiveBackService.madeNote(bill)
        ? context.watch<ReturnProvider>().getReturnById(bill.id)
        : null;
    return [
      if (isNote && bill.creditedInvoiceId.isNotEmpty)
        row(
          Icons.receipt_long_rounded,
          source == null ? 'Bill' : 'Bill ${source.invoiceNumber}',
          bill.isDebitNote
              ? 'They came with this bill'
              : 'It was sold with this bill',
          AppRoutes.invoiceDetail,
          bill.creditedInvoiceId,
        )
      else if (bill.linkedSalesOrderId.isNotEmpty)
        row(
          Icons.shopping_cart_rounded,
          'Customer order',
          'What they had asked for',
          AppRoutes.salesOrderDetail,
          bill.linkedSalesOrderId,
        ),
      if (visit != null)
        AppListRow(
          icon: Icons.local_shipping_rounded,
          accent: AppTheme.warningColor,
          title: 'What their van took',
          subtitle: 'And what they gave for it',
          onTap: () => showVisit(context, visit),
        ),
      if (bill.quotationId.isNotEmpty)
        row(
          Icons.request_quote_rounded,
          'Quotation',
          'The prices you had told them',
          AppRoutes.quotationDetail,
          bill.quotationId,
        ),
      if (paper != null)
        row(
          Icons.description_rounded,
          '${paperNameOf(paper.invoiceType)} ${paper.invoiceNumber}',
          'This bill was made from it',
          AppRoutes.invoiceDetail,
          paper.id,
        ),
      if (bill.nameSlipId.isNotEmpty)
        row(
          Icons.sell_rounded,
          'Name slip',
          'The goods were tied up under a name',
          AppRoutes.nameSlip,
          bill.nameSlipId,
        ),
      if (bill.linkedPurchaseOrderId.isNotEmpty)
        row(
          Icons.local_shipping_rounded,
          'The list for this bill',
          'What you asked them for, and what came',
          AppRoutes.purchaseOrderDetail,
          bill.linkedPurchaseOrderId,
          accent: AppTheme.warningColor,
        ),
    ];
  }

  /// The note, the transport and the numbers of the GST office.
  List<Widget> _facts(BuildContext context, InvoiceModel bill, Widget gap) {
    final gst = [
      if (bill.vehicleNumber.isNotEmpty || bill.transporterName.isNotEmpty)
        [
          if (bill.transporterName.isNotEmpty) bill.transporterName,
          if (bill.vehicleNumber.isNotEmpty) 'vehicle ${bill.vehicleNumber}',
          if (bill.distanceKm > 0) '${bill.distanceKm} km',
        ].join(', '),
      if (bill.eWayBillNumber.isNotEmpty)
        'E-way bill ${bill.eWayBillNumber}'
            '${bill.eWayBillDate.isNotEmpty ? ' (${bill.eWayBillDate})' : ''}',
      if (bill.irn.isNotEmpty) 'IRN ${bill.irn}',
      if (bill.ackNumber.isNotEmpty)
        'Ack ${bill.ackNumber}'
            '${bill.ackDate.isNotEmpty ? ' (${bill.ackDate})' : ''}',
    ];
    Widget words(String text) => Text(
      text,
      style: TextStyle(
        fontSize: 14,
        height: 1.45,
        color: AppTheme.textPri(context),
      ),
    );
    return [
      if (bill.notes.trim().isNotEmpty) ...[
        gap,
        GlassSectionCard(title: 'Note', child: words(bill.notes.trim())),
      ],
      if (gst.isNotEmpty) ...[
        gap,
        GlassSectionCard(
          title: 'GST and transport',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [for (final fact in gst) words(fact)],
          ),
        ),
      ],
    ];
  }
}

/// Resolves [routeArgument] as either a Firestore document id or a display invoice number.
class InvoiceDetailRouteEntry extends StatelessWidget {
  const InvoiceDetailRouteEntry({super.key, required this.routeArgument});

  final String routeArgument;

  @override
  Widget build(BuildContext context) {
    final billing = context.watch<BillingProvider>();
    final byId = billing.getInvoiceById(routeArgument);
    final resolvedId = byId != null
        ? routeArgument
        : (billing.getInvoiceByInvoiceNumber(routeArgument)?.id ??
              routeArgument);
    return InvoiceDetailScreen(invoiceId: resolvedId);
  }
}
