import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/requisition_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/requisition_provider.dart';
import '../../utils/currency.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/supplier_list_ui.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart' show FigureCell;
import '../orders/widgets/order_kit.dart';
import 'requisition_list_screen.dart' show RequisitionCard;

/// One request: read it, decide it, or turn it into a purchase order.
class RequisitionDetailScreen extends StatelessWidget {
  const RequisitionDetailScreen({super.key, required this.requisitionId});

  final String requisitionId;

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewRequisitions,
      featureName: 'Stock requests',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<RequisitionProvider>();
    // Always the live copy: a decision made from another device must not be
    // overwritten by the stale model this route was pushed with.
    final requisition = provider.byId(requisitionId);
    if (requisition == null) {
      return AppScreenScaffold(
        icon: Icons.assignment_rounded,
        title: 'Stock request',
        isLoading: provider.isLoading,
        body: const NotFoundState(
          title: 'Stock request not found',
          message:
              'Someone may have deleted it, or it is from another business.',
        ),
      );
    }

    final user = context.read<AuthProvider>().currentUser;
    final canApprove =
        user?.hasPermission(AppPermissions.approveRequisitions) ?? false;
    final canEdit =
        (user?.hasPermission(AppPermissions.createRequisitions) ?? false) &&
        requisition.canEdit;
    final symbol = Money.symbolOf(context);
    final busy = provider.isBusy;
    final rejected = requisition.status == RequisitionStatus.rejected;
    final units = piecesSaid(requisition.totalQuantity);
    final time = AppDates.dayTime;
    // Whoever says yes or no asks first how much there still is.
    final open = requisition.canEdit || requisition.canDecide;
    final stock = {
      if (open)
        for (final p in context.watch<ProductProvider>().analyticsProducts)
          p.id: p.quantity,
    };
    final sees = user?.seesCosts ?? false;
    final priced = sees && requisition.estimatedTotal > 0;

    return OrderPage(
      icon: Icons.assignment_rounded,
      title: 'Stock request',
      number: requisition.referenceNumber,
      actions: [
        if (canEdit && pageIsOpen(context, AppRoutes.createRequisition))
          IconButton(
            onPressed: () => context.pushAppRoute(
              AppRoutes.createRequisition,
              extra: requisition,
            ),
            icon: const Icon(Icons.edit_rounded),
            tooltip: 'Edit',
          ),
      ],
      head: OrderHead(
        picture: RequisitionCard.pictureOf(requisition, size: 52),
        title: RequisitionCard.titleOf(requisition),
        line: [
          if (requisition.requestedByName.isNotEmpty)
            'Asked by ${requisition.requestedByName}',
          if (requisition.neededBy != null)
            'needed by ${shortDate(requisition.neededBy!)}',
        ].join(', '),
        amount: priced
            ? 'About ${Money.withSymbol(symbol, requisition.estimatedTotal)}'
            : units,
        badges: RequisitionCard.badgesOf(context, requisition),
        footer: requisition.decisionNote.isEmpty
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    rejected ? 'Why it was rejected' : 'Note from the owner',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: rejected
                          ? AppTheme.danger(context)
                          : AppTheme.success(context),
                    ),
                  ),
                  Text(
                    requisition.decisionNote,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ],
              ),
      ),
      goods: OrderGoods(
        lines: [
          for (final line in requisition.lines)
            OrderLine(
              name: line.productName,
              words: [
                if (sees && line.estimatedTotal > 0)
                  '${amountOf(line.quantity, line.unit)}, about '
                      '${Money.short(symbol, line.estimatedUnitCost)} each'
                else if (line.note.isNotEmpty)
                  line.note,
                if (Desk.of(context) && stock[line.productId] != null)
                  '${stock[line.productId]} in stock',
              ].join(', '),
              note: sees && line.estimatedTotal > 0 && line.note.isNotEmpty
                  ? line.note
                  : null,
              amount: sees && line.estimatedTotal > 0
                  ? Money.withSymbol(symbol, line.estimatedTotal)
                  : amountOf(line.quantity, line.unit),
            ),
        ],
        columns: [
          const OrderColumn.name(),
          if (open) const OrderColumn('In stock', width: 80),
          const OrderColumn('How many', width: 96),
          if (priced) ...[
            const OrderColumn('Cost of 1', width: 100),
            const OrderColumn('About', width: 116),
          ],
        ],
        rows: [
          for (final line in requisition.lines)
            [
              OrderName(line.productName, line: line.note),
              if (open)
                FigureCell(stock[line.productId]?.toString(), strong: false),
              FigureCell(amountOf(line.quantity, line.unit)),
              if (priced) ...[
                FigureCell(
                  line.estimatedUnitCost > 0
                      ? Money.withSymbol(symbol, line.estimatedUnitCost)
                      : null,
                  strong: false,
                ),
                FigureCell(
                  line.estimatedTotal > 0
                      ? Money.withSymbol(symbol, line.estimatedTotal)
                      : null,
                ),
              ],
            ],
        ],
      ),
      facts: [
        ('Why it is needed', requisition.justification),
        ('Supplier', requisition.vendorName),
        ('Department', requisition.department),
        ('How many', units),
        if (requisition.submittedAt != null)
          ('Sent on', time.format(requisition.submittedAt!)),
        if (requisition.decidedAt != null) ...[
          (
            rejected ? 'Rejected on' : 'Approved on',
            time.format(requisition.decidedAt!),
          ),
          (rejected ? 'Rejected by' : 'Approved by', requisition.decidedByName),
        ],
        if (requisition.purchaseOrderId.isNotEmpty)
          ('On the list', orderNumber('PO', requisition.purchaseOrderId)),
      ],
      next: canEdit && requisition.canSubmit
          ? ShimmerButton(
              onPressed: busy ? null : () => _submit(context, requisition),
              icon: Icons.send_rounded,
              label: 'Send for approval',
            )
          : canApprove && requisition.canDecide
          ? Row(
              spacing: 12,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => _decide(context, requisition, approved: false),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Reject'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.danger(context),
                    ),
                  ),
                ),
                Expanded(
                  child: ShimmerButton(
                    onPressed: busy
                        ? null
                        : () => _decide(context, requisition, approved: true),
                    icon: Icons.check_rounded,
                    label: 'Approve',
                  ),
                ),
              ],
            )
          : canApprove &&
                requisition.canConvert &&
                pageIsOpen(context, AppRoutes.purchaseOrders)
          ? ShimmerButton(
              onPressed: busy ? null : () => _convert(context, requisition),
              icon: Icons.shopping_cart_rounded,
              label: 'Put it on the list to buy',
            )
          : null,
      more: [
        if (requisition.canCancel)
          OutlinedButton.icon(
            onPressed: busy ? null : () => _cancel(context, requisition),
            icon: const Icon(Icons.cancel_rounded),
            label: const Text('Cancel request'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.danger(context),
            ),
          ),
      ],
    );
  }

  Future<void> _decide(
    BuildContext context,
    RequisitionModel requisition, {
    required bool approved,
  }) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    // Rejections need a note: being told no without being told why is what makes
    // an approval queue resented.
    final note = await showDialog<String>(
      context: context,
      builder: (_) => OrderNoteDialog(
        title: approved ? 'Approve this request' : 'Reject this request',
        label: approved ? 'Note (optional)' : 'Reason',
        hint: approved
            ? 'Anything they should know'
            : 'Why this cannot go ahead',
        confirmLabel: approved ? 'Approve' : 'Reject',
        needed: !approved,
      ),
    );
    if (note == null || !context.mounted) return;

    final provider = context.read<RequisitionProvider>();
    final ok = await provider.decide(
      requisition: requisition,
      approved: approved,
      note: note,
      userId: user.uid,
      userName: user.name,
    );
    if (!context.mounted) return;
    if (ok) {
      showSuccessSnackBar(context, approved ? 'Approved.' : 'Rejected.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Decision failed.');
    }
  }

  Future<void> _convert(
    BuildContext context,
    RequisitionModel requisition,
  ) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final wanted = requisition.neededBy;
    final supplier = context.read<VendorProvider>().getVendorById(
      requisition.vendorId,
    );
    final provider = context.read<RequisitionProvider>();
    final orderId = await provider.convertToPurchaseOrder(
      requisition: requisition,
      expectedDate: wanted != null && !AppDates.isOver(wanted)
          ? wanted
          : dayTheyCome(supplier),
      userId: user.uid,
      userName: user.name,
    );
    if (!context.mounted) return;
    if (orderId == null) {
      showErrorSnackBar(
        context,
        provider.errorMessage ?? 'Could not make the order.',
      );
      return;
    }
    showSuccessSnackBar(context, 'It is on the list to buy.');
    context.pushAppRoute(
      supplier == null ? AppRoutes.purchaseOrders : AppRoutes.buySlip,
      extra: supplier?.id,
    );
  }

  Future<void> _submit(
    BuildContext context,
    RequisitionModel requisition,
  ) async {
    final provider = context.read<RequisitionProvider>();
    final ok = await provider.submit(requisition);
    if (!context.mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Sent for approval.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Could not send.');
    }
  }

  Future<void> _cancel(
    BuildContext context,
    RequisitionModel requisition,
  ) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Cancel this request?',
      message: 'It stays on file, marked cancelled.',
      confirmLabel: 'Cancel request',
    );
    if (!confirmed || !context.mounted) return;
    final provider = context.read<RequisitionProvider>();
    final ok = await provider.cancel(requisition);
    if (!context.mounted) return;
    if (ok) {
      showSuccessSnackBar(context, 'Request cancelled.');
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Cancel failed.');
    }
  }
}
