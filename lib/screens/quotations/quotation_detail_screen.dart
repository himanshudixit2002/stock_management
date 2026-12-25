import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/quotation_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/quotation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/billing_pdf_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../utils/quotation_paper.dart';
import '../../utils/responsive.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_paper.dart' show KhataPaint;
import '../../widgets/not_found_state.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../billing/widgets/bill_leaf.dart' show PaidStamp;
import '../billing/widgets/bill_paper.dart';
import '../billing/widgets/bill_tiles.dart';
import '../orders/widgets/order_kit.dart';

/// What somebody can do with a quotation beside sending it and billing it.
enum _Do {
  yes('They said yes'),
  no('They said no'),
  order('Make an order of it'),
  change('Change it'),
  throwAway('Throw it away');

  const _Do(this.label);

  final String label;
}

/// One quotation, on the same paper as a bill: send it, and when they take it, make
/// the bill.
class QuotationDetailScreen extends StatefulWidget {
  const QuotationDetailScreen({super.key, required this.quotationId});

  final String quotationId;

  @override
  State<QuotationDetailScreen> createState() => _QuotationDetailScreenState();
}

class _QuotationDetailScreenState extends State<QuotationDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isNotEmpty) {
        context.read<QuotationProvider>().initialize(companyId: companyId);
      }
    });
  }

  InvoiceModel _paperOf(QuotationModel quotation) => quotationPaper(
    quotation,
    shop: context.read<BillingSettingsProvider>().settings,
    customer: context.read<CustomerProvider>().getCustomerById(
      quotation.customerId,
    ),
  );

  // --- What can be done --------------------------------------------------------------

  /// Sent is sent: nobody has to say so afterwards.
  Future<void> _send(QuotationModel quotation) async {
    final went = await shareQuotationOnWhatsApp(
      context,
      quotation,
      paper: _paperOf(quotation),
      settings: context.read<BillingSettingsProvider>().settings,
    );
    if (went && mounted) await _wentOut(quotation);
  }

  Future<void> _wentOut(QuotationModel quotation) async {
    final user = context.read<AuthProvider>().currentUser;
    if (quotation.canSend &&
        (user?.hasPermission(AppPermissions.manageQuotations) ?? false)) {
      await context.read<QuotationProvider>().markSent(quotation);
    }
  }

  Future<void> _out(
    QuotationModel quotation,
    Future<void> Function(BillingPdfService service) how,
    String failure,
  ) async {
    try {
      await how(BillingPdfService());
      if (mounted) await _wentOut(quotation);
    } catch (error) {
      if (mounted) {
        showErrorSnackBar(context, friendlyError(error, fallback: failure));
      }
    }
  }

  void _bill(QuotationModel quotation) => Navigator.pushNamed(
    context,
    AppRoutes.createInvoice,
    arguments: <String, dynamic>{'quotationId': quotation.id},
  );

  Future<bool> _decide(QuotationModel quotation, {required bool yes}) async {
    // Nothing is a good answer too: a no without a reason is still a no.
    final note = await showDialog<String>(
      context: context,
      builder: (_) => OrderNoteDialog(
        title: yes ? 'They said yes' : 'They said no',
        hint: yes
            ? 'What else did they ask for? (optional)'
            : 'Why did they say no? (optional)',
        confirmLabel: 'Save',
      ),
    );
    return note != null && mounted && await _answer(quotation, yes, note);
  }

  Future<bool> _answer(QuotationModel quotation, bool yes, String note) async {
    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<QuotationProvider>();
    final ok = await provider.decide(
      quotation: quotation,
      accepted: yes,
      note: note,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!ok && mounted) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'That was not saved. Try again.',
      );
    }
    return ok;
  }

  /// For goods that go out another day.
  Future<void> _order(QuotationModel quotation) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Make a customer order of it?',
      message:
          'The order has the same goods and prices. You send them another day, '
          'and make the bill then.',
      confirmLabel: 'Make the order',
      icon: Icons.shopping_cart_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!sure || !mounted) return;
    var taken = quotation;
    if (quotation.status != QuotationStatus.accepted) {
      if (!await _answer(quotation, true, '') || !mounted) return;
      taken = quotation.copyWith(status: QuotationStatus.accepted);
    }
    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<QuotationProvider>();
    final id = await provider.convertToSalesOrder(
      quotation: taken,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (id == null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'The order was not made. Try again.',
      );
      return;
    }
    context.pushAppRoute(AppRoutes.salesOrderDetail, extra: id);
  }

  Future<void> _throwAway(QuotationModel quotation) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Throw this quotation away?',
      message: 'It was never sent. You cannot bring it back.',
      confirmLabel: 'Throw it away',
    );
    if (!sure || !mounted) return;
    final provider = context.read<QuotationProvider>();
    final ok = await provider.deleteQuotation(quotation.id);
    if (!mounted) return;
    ok
        ? Navigator.pop(context)
        : showErrorSnackBar(
            context,
            provider.errorMessage ?? 'That did not work. Try again.',
          );
  }

  void _run(_Do what, QuotationModel quotation) => switch (what) {
    _Do.yes => _decide(quotation, yes: true),
    _Do.no => _decide(quotation, yes: false),
    _Do.order => _order(quotation),
    _Do.change => context.pushAppRoute(
      AppRoutes.quotationEditor,
      extra: quotation,
    ),
    _Do.throwAway => _throwAway(quotation),
  };

  // --- The page -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.viewQuotations,
    featureName: 'Quotations',
    child: Builder(builder: _content),
  );

  Widget _content(BuildContext context) {
    final provider = context.watch<QuotationProvider>();
    final quotation = provider.byId(widget.quotationId);
    if (quotation == null) {
      return AppScreenScaffold(
        icon: Icons.request_quote_rounded,
        title: 'Quotation',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.request_quote_rounded,
          title: 'This quotation is not here',
          message: 'Somebody may have thrown it away.',
        ),
      );
    }
    final user = context.watch<AuthProvider>().currentUser;
    final settings = context.watch<BillingSettingsProvider>().settings;
    context.watch<CustomerProvider>();
    // Its bill, or the one somebody has begun. A cancelled one leaves room.
    final bill = context
        .watch<BillingProvider>()
        .invoices
        .where((i) => i.quotationId == quotation.id && !i.isCancelled)
        .firstOrNull;
    final next = _next(quotation, user, bill, busy: provider.isBusy);
    final may = user?.hasPermission ?? (_) => false;
    final manages = may(AppPermissions.manageQuotations);
    final order = quotation.convertedSalesOrderId;
    final done = bill != null && !bill.isDraft || order.isNotEmpty;
    final menu = [
      if (!done && manages && quotation.canDecide) ...[_Do.yes, _Do.no],
      if (!done && may(AppPermissions.convertQuotations)) _Do.order,
      if (!done && manages && quotation.canEdit) _Do.change,
      if (manages && quotation.canDelete) _Do.throwAway,
    ];
    return PageScaffold(
      maxWidth: FormSides.widest,
      appBar: AppBar(
        title: const Text('Quotation'),
        actions: [
          if (menu.isNotEmpty)
            PopupMenuButton<_Do>(
              key: const Key('quotation-menu'),
              tooltip: 'What else can be done',
              onSelected: (what) => _run(what, quotation),
              itemBuilder: (_) => [
                for (final what in menu)
                  PopupMenuItem(value: what, child: Text(what.label)),
              ],
            ),
        ],
      ),
      body: _parts(quotation, settings.enablePaymentTracking, bill, next),
      bottomNavigationBar: next != null && !FormSides.fitsIn(context)
          ? BottomActionBar(
              maxWidth: Responsive.formMaxWidth(context),
              minimum: EdgeInsets.symmetric(
                horizontal: Responsive.horizontalPadding(context),
                vertical: 8,
              ),
              child: next,
            )
          : null,
    );
  }

  Widget _parts(
    QuotationModel quotation,
    bool tracksMoney,
    InvoiceModel? bill,
    Widget? next,
  ) {
    const gap = SizedBox(height: 14);
    final settings = context.read<BillingSettingsProvider>().settings;
    final paper = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: BillPaper(
          bill: _paperOf(quotation),
          settings: settings,
          stamp: _stamp(quotation, bill),
          until: quotation.validUntil,
        ),
      ),
    );
    final service = _paperOf(quotation);
    final tiles = BillTiles([
      BillTile(
        id: 'whatsApp',
        icon: Icons.chat_rounded,
        color: AppTheme.successColor,
        words: 'WhatsApp',
        onTap: () => _send(quotation),
      ),
      BillTile(
        id: 'pdf',
        icon: Icons.picture_as_pdf_rounded,
        color: AppTheme.warningColor,
        words: 'PDF',
        onTap: () => _out(
          quotation,
          (pdf) => pdf.shareQuotation(quotation, service, settings),
          'The PDF was not made. Try again.',
        ),
      ),
      BillTile(
        id: 'print',
        icon: Icons.print_rounded,
        color: AppTheme.primaryColor,
        words: 'Print',
        onTap: () => _out(
          quotation,
          (pdf) => pdf.printQuotation(quotation, service, settings),
          'It did not print. Look at the printer and try again.',
        ),
      ),
    ]);
    final rest = [
      if (quotation.convertedSalesOrderId.isNotEmpty) ...[
        gap,
        RowPanel(
          children: [
            AppListRow(
              icon: Icons.shopping_cart_rounded,
              title: orderNumber('SO', quotation.convertedSalesOrderId),
              subtitle: 'The order that was made of it',
              onTap: () => context.pushAppRoute(
                AppRoutes.salesOrderDetail,
                extra: quotation.convertedSalesOrderId,
              ),
            ),
          ],
        ),
      ],
      if (quotation.decisionNote.trim().isNotEmpty) ...[
        gap,
        GlassSectionCard(
          title: 'What they said',
          child: _words(quotation.decisionNote.trim()),
        ),
      ],
      if (quotation.notes.trim().isNotEmpty) ...[
        gap,
        GlassSectionCard(title: 'Note', child: _words(quotation.notes.trim())),
      ],
    ];
    final room = Responsive.horizontalPadding(context);
    return FormSides(
      padding: EdgeInsets.fromLTRB(room, 8, room, 24),
      main: [paper, ...rest],
      side: [
        if (next != null) ...[next, gap],
        tiles,
      ],
      narrow: [paper, gap, tiles, ...rest],
    );
  }

  Widget _words(String text) => Text(
    text,
    style: TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.textPri(context),
    ),
  );

  PaidStamp _stamp(QuotationModel quotation, InvoiceModel? bill) {
    String day(DateTime? at) => at == null ? '' : AppDates.shortDay.format(at);
    if (bill != null && !bill.isDraft) {
      return PaidStamp(
        words: 'BILL MADE',
        line: bill.invoiceNumber,
        isPaid: true,
      );
    }
    if (quotation.convertedSalesOrderId.isNotEmpty) {
      return const PaidStamp(words: 'ORDERED', isPaid: true);
    }
    return switch (quotation.effectiveStatus) {
      QuotationStatus.draft => const PaidStamp(
        words: 'NOT SENT YET',
        isPaid: false,
        ink: KhataPaint.stamp,
      ),
      QuotationStatus.accepted => PaidStamp(
        words: 'SAID YES',
        line: day(quotation.decidedAt),
        isPaid: true,
      ),
      QuotationStatus.declined => PaidStamp(
        words: 'SAID NO',
        line: day(quotation.decidedAt),
        isPaid: false,
      ),
      QuotationStatus.expired => PaidStamp(
        words: 'TOO OLD',
        line: 'ended ${day(quotation.validUntil)}',
        isPaid: false,
      ),
      // Its bill was cancelled.
      QuotationStatus.sent || QuotationStatus.converted => PaidStamp(
        words: 'SENT',
        line: day(quotation.sentAt),
        isPaid: false,
        ink: KhataPaint.stamp,
      ),
    };
  }

  /// The one next step: out it goes, or it becomes a bill.
  Widget? _next(
    QuotationModel quotation,
    UserModel? user,
    InvoiceModel? bill, {
    required bool busy,
  }) {
    Widget button(String key, String words, VoidCallback onTap) =>
        ShimmerButton.child(
          key: Key(key),
          onPressed: busy ? null : onTap,
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(words)),
        );
    final may = user?.hasPermission ?? (_) => false;
    final mayBill =
        may(AppPermissions.createInvoices) &&
        (may(AppPermissions.convertQuotations) ||
            may(AppPermissions.manageQuotations));
    if (bill != null) {
      final goesOn = bill.isDraft && may(AppPermissions.createInvoices);
      return button(
        'quotation-open-bill',
        bill.isDraft
            ? 'Go on with its bill'
            : 'Open bill ${bill.invoiceNumber}',
        () => goesOn
            ? Navigator.pushNamed(
                context,
                AppRoutes.createInvoice,
                arguments: <String, dynamic>{'draftId': bill.id},
              )
            : Navigator.pushNamed(
                context,
                AppRoutes.invoiceDetail,
                arguments: bill.id,
              ),
      );
    }
    if (!quotation.canBill) return null;
    if (quotation.canSend && may(AppPermissions.manageQuotations)) {
      final send = button(
        'quotation-send',
        'Send it on WhatsApp',
        () => _send(quotation),
      );
      // Somebody who said yes at the counter needs no message.
      return !mayBill
          ? send
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                send,
                TextButton(
                  key: const Key('quotation-bill'),
                  onPressed: busy ? null : () => _bill(quotation),
                  child: const Text('They take it now, make the bill'),
                ),
              ],
            );
    }
    return mayBill
        ? button('quotation-bill', 'Make the bill', () => _bill(quotation))
        : null;
  }
}
