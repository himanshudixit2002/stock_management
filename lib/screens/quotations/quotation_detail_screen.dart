import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/quotation_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/quotation_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart' show FigureCell;
import '../orders/widgets/order_kit.dart';
import 'quotation_list_screen.dart' show QuotationCard;

/// One quotation, with the actions that move it along.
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

  Future<void> _send(QuotationModel quotation) async {
    final provider = context.read<QuotationProvider>();
    final ok = await provider.markSent(quotation);
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Marked as sent.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not update.');
    }
  }

  Future<void> _decide(QuotationModel quotation, bool accepted) async {
    // Empty is allowed: a lost deal with no reason recorded is still worth
    // recording as lost.
    final note = await showDialog<String>(
      context: context,
      builder: (_) => OrderNoteDialog(
        title: accepted ? 'They said yes' : 'They said no',
        hint: accepted
            ? 'What else did they ask for? (optional)'
            : 'Why did they say no? (optional)',
        confirmLabel: 'Save',
      ),
    );
    if (note == null || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<QuotationProvider>();
    final ok = await provider.decide(
      quotation: quotation,
      accepted: accepted,
      note: note,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(
        context,
        accepted ? 'Quotation accepted.' : 'Quotation declined.',
      );
    } else {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not record the decision.',
      );
    }
  }

  Future<void> _convert(QuotationModel quotation) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Make a sales order?',
      message:
          'This makes a draft sales order with the same items and prices. '
          'The quotation is then closed.',
      confirmLabel: 'Make it',
      icon: Icons.receipt_long_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!confirmed || !mounted) return;

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<QuotationProvider>();
    final orderId = await provider.convertToSalesOrder(
      quotation: quotation,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (orderId == null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not convert this quotation.',
      );
      return;
    }
    showSuccessSnackBar(context, 'Sales order created.');
    context.pushAppRoute(AppRoutes.salesOrderDetail, extra: orderId);
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewQuotations,
      featureName: 'Quotations',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<QuotationProvider>();
    final quotation = provider.byId(widget.quotationId);
    final symbol = Money.symbolOf(context);

    if (quotation == null) {
      return AppScreenScaffold(
        icon: Icons.request_quote_rounded,
        title: 'Quotation',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          icon: Icons.request_quote_rounded,
          title: 'Quotation not found',
          message: 'It may have been deleted since this link was opened.',
        ),
      );
    }

    final user = context.watch<AuthProvider>().currentUser;
    final canManage =
        user?.hasPermission(AppPermissions.manageQuotations) ?? false;
    final canConvert =
        user?.hasPermission(AppPermissions.convertQuotations) ?? false;
    final busy = provider.isBusy;
    final day = AppDates.day;
    final until = quotation.validUntil;
    final order = quotation.convertedSalesOrderId;
    // A column only for what at least one of the goods has.
    final less = quotation.lines.any((l) => l.discountPercent > 0);
    final taxed = quotation.lines.any((l) => l.taxRate > 0);
    String percent(double value) => value > 0 ? '${plainNumber(value)}%' : '–';

    return OrderPage(
      icon: Icons.request_quote_rounded,
      title: 'Quotation',
      number: quotation.quoteNumber,
      actions: [
        if (canManage && quotation.canEdit)
          IconButton(
            tooltip: 'Edit',
            onPressed: () => context.pushAppRoute(
              AppRoutes.quotationEditor,
              extra: quotation,
            ),
            icon: const Icon(Icons.edit_rounded),
          ),
      ],
      head: OrderHead(
        picture: LetterBlock(QuotationCard.nameOf(quotation), size: 52),
        title: QuotationCard.nameOf(quotation),
        line: [
          howMany(quotation.lines.length, 'item'),
          if (until != null)
            quotation.hasLapsed
                ? 'ended ${shortDate(until)}'
                : 'valid until ${shortDate(until)}',
        ].join(', '),
        amount: Money.withSymbol(symbol, quotation.grandTotal),
        badges: [
          StatusBadge(
            quotation.statusLabel,
            color: QuotationCard.statusColor(
              context,
              quotation.effectiveStatus,
            ),
          ),
        ],
      ),
      goods: OrderGoods(
        lines: [
          for (final line in quotation.lines)
            OrderLine(
              name: line.productName,
              words: [
                '${amountOf(line.quantity, line.unit)} at '
                    '${Money.short(symbol, line.unitPrice)}',
                if (line.discountPercent > 0)
                  '${plainNumber(line.discountPercent)}% off',
                if (line.taxRate > 0) '${plainNumber(line.taxRate)}% tax',
              ].join(', '),
              amount: Money.withSymbol(symbol, line.total),
            ),
        ],
        columns: [
          const OrderColumn.name(),
          const OrderColumn('How many', width: 96),
          const OrderColumn('Price of 1', width: 96),
          if (less) const OrderColumn('Discount', width: 72),
          if (taxed) const OrderColumn('Tax', width: 56),
          const OrderColumn('Amount', width: 116),
        ],
        rows: [
          for (final line in quotation.lines)
            [
              OrderName(line.productName),
              FigureCell(amountOf(line.quantity, line.unit)),
              FigureCell(
                Money.withSymbol(symbol, line.unitPrice),
                strong: false,
              ),
              if (less)
                FigureCell(percent(line.discountPercent), strong: false),
              if (taxed) FigureCell(percent(line.taxRate), strong: false),
              FigureCell(Money.withSymbol(symbol, line.total)),
            ],
        ],
        sums: [
          if (quotation.totalTax > 0)
            OrderSum(
              'Tax included',
              Money.withSymbol(symbol, quotation.totalTax),
            ),
          OrderSum(
            'Total',
            Money.withSymbol(symbol, quotation.grandTotal),
            strong: true,
          ),
        ],
      ),
      facts: [
        ('How many', howMany(quotation.totalUnits, 'unit')),
        ('Made on', day.format(quotation.createdAt)),
        ('Made by', quotation.createdByName),
        if (quotation.sentAt != null) ('Sent', day.format(quotation.sentAt!)),
        if (quotation.decidedAt != null)
          ('Answered', day.format(quotation.decidedAt!)),
        ('What they said', quotation.decisionNote),
        if (order.isNotEmpty) ('Sales order', orderNumber('SO', order)),
        ('Note', quotation.notes),
      ],
      next: canManage && quotation.canSend
          ? ShimmerButton(
              icon: Icons.send_rounded,
              label: 'Mark as sent',
              onPressed: busy ? null : () => _send(quotation),
            )
          : canManage && quotation.canDecide
          ? _answer(context, quotation, busy: busy)
          : canConvert && quotation.canConvert
          ? ShimmerButton(
              icon: Icons.receipt_long_rounded,
              label: 'Make a sales order',
              onPressed: busy ? null : () => _convert(quotation),
            )
          : null,
      more: [
        if (quotation.status == QuotationStatus.accepted && !canConvert)
          Text(
            'The customer said yes. You need the Convert Quotations permission '
            'to make it a sales order.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
      ],
    );
  }

  Widget _answer(
    BuildContext context,
    QuotationModel quotation, {
    required bool busy,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'What did the customer say?',
        style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
      ),
      const SizedBox(height: 8),
      Row(
        spacing: 12,
        children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => _decide(quotation, false),
              icon: const Icon(Icons.close_rounded),
              label: const Text('No'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.danger(context),
              ),
            ),
          ),
          Expanded(
            child: ShimmerButton(
              icon: Icons.check_rounded,
              label: 'Yes',
              onPressed: busy ? null : () => _decide(quotation, true),
            ),
          ),
        ],
      ),
    ],
  );
}
