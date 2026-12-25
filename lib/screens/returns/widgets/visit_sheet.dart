import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../config/routes.dart';
import '../../../config/theme.dart';
import '../../../models/return_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/return_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/vendor_provider.dart';
import '../../../services/give_back_service.dart';
import '../../../utils/currency.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/default_location.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/give_back.dart';
import '../../../utils/back_rights.dart';
import '../../../utils/give_back_ui.dart';
import '../../../utils/needs_internet.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/khata/khata_data.dart' show openShiftOf;
import '../../../widgets/product_visuals.dart';
import '../../pos/widgets/pos_ui.dart';
import 'gave_form.dart';

/// Everything about what a supplier took along on one day: the goods, what they
/// gave for them, and the way back when it was wrong.
Future<void> showVisit(BuildContext context, ReturnModel visit) =>
    showPosPanel<void>(
      context,
      maxWidth: 480,
      builder: (_) => _VisitSheet(visitId: visit.id),
    );

/// What a page asks the database for, from the answer that was filled in.
TheyTook tookOf(
  BuildContext context, {
  required String id,
  required String supplierId,
  required GaveAnswer answer,
  required double worth,
  required List<ReturnItem> items,
}) {
  final supplier = context.read<VendorProvider>().getVendorById(supplierId);
  final rights = BackRights.of(context, listen: false);
  return TheyTook(
    id: id,
    supplierId: supplierId,
    supplierName: supplier?.name ?? '',
    supplierGstin: supplier?.gstin ?? '',
    pieces: {for (final item in items) item.lineId: item.quantity},
    gave: answer.gave,
    amount: answer.isMoney ? answer.amount(worth) : 0,
    method: answer.method,
    place: answer.gave != Gave.goods
        ? ''
        : answer.place.isNotEmpty
        ? answer.place
        : defaultStockLocation(context.read<SettingsProvider>()),
    bill: rights.money && rights.hasBills
        ? worthAt(context, supplierId, listen: false).billFor(items)
        : null,
    counter: answer.gave == Gave.money ? openShiftOf(context) : '',
    onPaper: rights.hasBills,
  );
}

class _VisitSheet extends StatefulWidget {
  const _VisitSheet({required this.visitId});

  final String visitId;

  @override
  State<_VisitSheet> createState() => _VisitSheetState();
}

class _VisitSheetState extends State<_VisitSheet> {
  GaveAnswer? _answer;
  bool _saving = false;
  String? _problem;

  Future<void> _do(Future<bool> Function(ReturnProvider returns) work) async {
    if (_saving || isWithoutInternet(context)) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final returns = context.read<ReturnProvider>();
    final done = await work(returns);
    if (!mounted) return;
    if (done) {
      unawaited(HapticFeedback.mediumImpact());
      showStockAfter(context);
    }
    setState(() {
      _saving = false;
      if (done) {
        _answer = null;
      } else {
        _problem = returns.errorMessage;
      }
    });
  }

  Future<void> _undo(ReturnModel visit) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    await _do(
      (returns) =>
          returns.undoVisit(visit.id, userId: user.uid, userName: user.name),
    );
    if (_problem == null && mounted) Navigator.pop(context);
  }

  Future<void> _settle(ReturnModel visit, double worth) async {
    final user = context.read<AuthProvider>().currentUser;
    final answer = _answer;
    if (user == null || answer == null) return;
    if (answer.gave == Gave.nothing && !await askLoss(context)) return;
    if (!mounted) return;
    final ask = tookOf(
      context,
      id: visit.id,
      supplierId: visit.vendorId,
      answer: answer,
      worth: worth,
      items: visit.items,
    );
    final start = mainStockLocation(context.read<SettingsProvider>());
    await _do(
      (returns) => returns.settle(
        visit.id,
        ask,
        startPlace: start,
        userId: user.uid,
        userName: user.name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visit = context.watch<ReturnProvider>().getReturnById(widget.visitId);
    if (visit == null) {
      return const PosPanel(
        title: 'They took them',
        child: Text('This is not here any more.'),
      );
    }
    final rights = BackRights.of(context);
    final symbol = Money.symbolOf(context);
    final products = context.watch<ProductProvider>();
    final worth = rights.seesCosts
        ? worthAt(context, visit.vendorId).sum(visit.items)
        : 0.0;
    final open = visit.isPile && visit.status == ReturnStatus.approved;
    final day = visit.takenAt ?? visit.updatedAt;
    final answer = _answer;
    return PopScope(
      canPop: !_saving,
      child: PosPanel(
        title: '${visit.vendorName} took ${pileThings(visit.items)}',
        footer: open && answer != null
            ? FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                onPressed: _saving ? null : () => _settle(visit, worth),
                child: Text(_saving ? 'Saving…' : 'Write it down'),
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                AppDates.day.format(day),
                if (visit.takenByName.isNotEmpty) visit.takenByName,
              ].join(', '),
              style: TextStyle(color: AppTheme.textSec(context)),
            ),
            const SizedBox(height: 10),
            for (final item in visit.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    if (products.productById(item.productId) case final p?)
                      ProductAvatar.of(p, size: 36)
                    else
                      ProductAvatar(
                        look: ProductLook.named(item.productName),
                        size: 36,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.productName,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            item.whyWords(),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      products
                              .productById(item.productId)
                              ?.formatQuantity(item.quantity) ??
                          '${item.quantity}',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            if (_problem case final problem?) ...[
              PosNotice(problem, tone: PosTone.danger),
              const SizedBox(height: 14),
            ],
            if (answer != null && open)
              GaveForm(
                supplierId: visit.vendorId,
                worth: worth,
                answer: answer,
                later: false,
                onChanged: (next) => setState(() => _answer = next),
              )
            else ...[
              Text(
                gaveWords(visit, symbol: symbol, seesCosts: rights.seesCosts),
                style: AppTheme.display(20, color: AppTheme.textPri(context)),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  if (open && rights.took)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: () => setState(
                        () => _answer = GaveAnswer.usual(rights, later: false),
                      ),
                      child: const Text('What did they give?'),
                    ),
                  if (visit.refundAmount > 0 &&
                      visit.isPile &&
                      rights.money &&
                      rights.hasBills)
                    OutlinedButton(
                      onPressed: () => Navigator.pushNamed(
                        context,
                        AppRoutes.invoiceDetail,
                        arguments: visit.id,
                      ),
                      child: const Text('See the note'),
                    ),
                  if (visit.isPile && rights.mayUndo(visit))
                    OutlinedButton(
                      onPressed: _saving ? null : () => _undo(visit),
                      child: const Text('They did not take it'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The one step here that has no way back.
Future<bool> askLoss(BuildContext context) => showConfirmDialog(
  context,
  title: 'They give nothing for it?',
  message:
      'Then it is written down as your loss. You cannot take this back later.',
  confirmLabel: 'It is a loss',
  cancelLabel: 'No',
);
