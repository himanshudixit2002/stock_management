import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/product_model.dart';
import '../../models/return_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/return_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/give_back.dart';
import '../../utils/back_rights.dart';
import '../../utils/give_back_ui.dart';
import '../../utils/needs_internet.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/stock_rights.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/bottom_action_bar.dart';
import '../../widgets/buying/slip_paper.dart';
import '../../widgets/buying/supplier_slip.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import 'widgets/gave_form.dart';
import 'widgets/lay_aside_sheet.dart';
import 'widgets/visit_sheet.dart';

/// To give back: what waits for the next van of one supplier, and the moment when
/// they take it.
///
/// Everything is ticked. Whoever stands there with the driver takes off what the
/// driver leaves, says what they give for it, and presses once.
class GiveBackScreen extends StatefulWidget {
  const GiveBackScreen({super.key, required this.supplierId});

  final String supplierId;

  /// One of these opens it: who looks after suppliers, and who moves goods.
  static const rights = [
    AppPermissions.viewReturns,
    AppPermissions.viewVendors,
    ...pileRights,
  ];

  @override
  State<GiveBackScreen> createState() => _GiveBackScreenState();
}

class _GiveBackScreenState extends State<GiveBackScreen> {
  /// Lines that stay here this time.
  final _stays = <String>{};

  /// How many of a line go along, when that is not all of it.
  final _some = <String, int>{};
  GaveAnswer? _answer;
  bool _saving = false;

  /// Made before the first press, so that a second one is the same visit.
  late String _visitId = context.read<ReturnProvider>().newVisitId();

  /// What they took a moment ago. The paper stays with its stamp until somebody
  /// has seen it.
  ReturnModel? _just;

  List<ReturnItem> _chosen(List<ReturnItem> pile) => [
    for (final item in pile)
      if (!_stays.contains(item.lineId))
        item.copyWith(
          quantity: (_some[item.lineId] ?? item.quantity).clamp(
            1,
            item.quantity,
          ),
        ),
  ];

  Future<void> _took(
    List<ReturnItem> chosen,
    GaveAnswer answer,
    double worth,
  ) async {
    final user = context.read<AuthProvider>().currentUser;
    if (_saving || user == null || chosen.isEmpty) return;
    if (answer.isMoney &&
        BackRights.of(context, listen: false).hasBills &&
        answer.amount(worth) <= 0) {
      showErrorSnackBar(context, 'Write how much they give.');
      return;
    }
    if (isWithoutInternet(context)) return;
    if (answer.gave == Gave.nothing && !await askLoss(context)) return;
    if (!mounted) return;
    setState(() => _saving = true);
    final returns = context.read<ReturnProvider>();
    final ask = tookOf(
      context,
      id: _visitId,
      supplierId: widget.supplierId,
      answer: answer,
      worth: worth,
      items: chosen,
    );
    final done = await returns.theyTook(
      ask,
      startPlace: mainStockLocation(context.read<SettingsProvider>()),
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!done) {
      if (returns.errorMessage case final why?) showErrorSnackBar(context, why);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    showStockAfter(context);
    final now = DateTime.now();
    setState(() {
      _just = ReturnModel(
        id: _visitId,
        type: ReturnType.vendorReturn,
        vendorId: ask.supplierId,
        vendorName: ask.supplierName,
        items: chosen,
        status: ask.gave == Gave.open
            ? ReturnStatus.approved
            : ReturnStatus.processed,
        refundAmount: ask.amount,
        isPile: true,
        gave: ask.gave,
        method: ask.method,
        place: ask.place,
        takenAt: now,
        createdAt: now,
        updatedAt: now,
      );
      _stays.clear();
      _some.clear();
      _answer = null;
      _visitId = returns.newVisitId();
    });
  }

  Future<void> _undo(ReturnModel visit) async {
    final user = context.read<AuthProvider>().currentUser;
    if (_saving || user == null || isWithoutInternet(context)) return;
    setState(() => _saving = true);
    final returns = context.read<ReturnProvider>();
    final back = await returns.undoVisit(
      visit.id,
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    if (back) showStockAfter(context);
    setState(() {
      _saving = false;
      if (back) _just = null;
    });
    if (!back) {
      showErrorSnackBar(
        context,
        returns.errorMessage ?? 'Could not take this back.',
      );
    }
  }

  Future<void> _howMany(ReturnItem item) async {
    final many = await showDialog<int>(
      context: context,
      builder: (_) => _HowMany(
        name: item.productName,
        most: item.quantity,
        now: _some[item.lineId] ?? item.quantity,
      ),
    );
    if (many != null && mounted) setState(() => _some[item.lineId] = many);
  }

  Future<void> _notBack(ReturnItem item, {required bool throwAway}) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null || isWithoutInternet(context)) return;
    if (throwAway) {
      final yes = await showConfirmDialog(
        context,
        title: 'Throw ${item.productName} away?',
        message:
            'It is written down as your loss. You cannot take this back later.',
        confirmLabel: 'Throw it away',
        cancelLabel: 'No',
      );
      if (!yes || !mounted) return;
    }
    final returns = context.read<ReturnProvider>();
    final supplier = context.read<VendorProvider>().getVendorById(
      widget.supplierId,
    );
    final done = await returns.takeOff(
      supplierId: widget.supplierId,
      supplierName: supplier?.name ?? '',
      lineId: item.lineId,
      pieces: item.quantity,
      startPlace: mainStockLocation(context.read<SettingsProvider>()),
      userId: user.uid,
      userName: user.name,
      throwAway: throwAway,
    );
    if (!mounted) return;
    if (done) {
      showStockAfter(context);
      showInfoSnackBar(
        context,
        throwAway
            ? '${item.productName} is gone.'
            : '${item.productName} is on the shelf again.',
      );
    } else if (returns.errorMessage case final why?) {
      showErrorSnackBar(context, why);
    }
  }

  // --- The page ------------------------------------------------------------

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: GiveBackScreen.rights,
    featureName: 'To give back',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final rights = BackRights.of(context);
    final returns = context.watch<ReturnProvider>();
    final supplier = context.watch<VendorProvider>().getVendorById(
      widget.supplierId,
    );
    final name = supplier?.name.trim() ?? '';
    final pile = returns.pileOf(widget.supplierId);
    final just = _just;
    final chosen = _chosen(pile);
    final worth = rights.seesCosts ? worthAt(context, widget.supplierId) : null;
    final sum = worth?.sum(chosen) ?? 0;
    final answer = _answer ?? GaveAnswer.usual(rights);
    final symbol = Money.symbolOf(context);
    final side = Responsive.horizontalPadding(context);
    final twoSides = FormSides.fitsIn(context);
    final open = just == null && pile.isNotEmpty;
    final next = just != null
        ? ShimmerButton(
            label: 'Done',
            onPressed: () => pile.isEmpty
                ? Navigator.maybePop(context)
                : setState(() => _just = null),
          )
        : open && rights.took && chosen.isNotEmpty
        ? ShimmerButton(
            label: _saving
                ? 'Saving…'
                : chosen.length == pile.length
                ? 'They took ${pile.length == 1 ? 'it' : 'them'}'
                : 'They took ${pileThings(chosen)}',
            icon: Icons.local_shipping_rounded,
            onPressed: _saving ? null : () => _took(chosen, answer, sum),
          )
        : null;
    final settled = returns.wentBackTo(widget.supplierId);

    return AppScreenScaffold(
      icon: Icons.assignment_return_rounded,
      title: 'To give back',
      maxWidth: twoSides ? FormSides.widest : 760,
      isLoading: returns.returns.isEmpty && returns.isLoading,
      body: FormSides(
        padding: EdgeInsets.fromLTRB(side, 10, side, 28),
        main: [
          if (just != null)
            _taken(context, just, symbol, rights)
          else if (pile.isEmpty)
            EmptyStateWidget(
              icon: Icons.assignment_return_rounded,
              title: 'Nothing waits for ${name.isEmpty ? 'them' : name}',
              subtitle:
                  'Broken, old or wrong goods wait here for their next van.',
              buttonText: rights.lay ? 'Put something here' : null,
              onButtonPressed: rights.lay ? _add : null,
            )
          else
            SlipPaper(
              seed: widget.supplierId.hashCode ^ 7,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SlipHead(
                    name: name.isEmpty ? 'Supplier' : name,
                    under: [
                      Text(
                        [
                          pileThings(pile),
                          if (worth != null && worth.sum(pile) > 0)
                            'about ${Money.short(symbol, worth.sum(pile))}',
                        ].join(', '),
                      ),
                    ],
                  ),
                  const Divider(height: 1, thickness: 1, color: SlipPaint.rule),
                  for (final item in pile)
                    _PileRow(
                      item: item,
                      product: context.watch<ProductProvider>().productById(
                        item.productId,
                      ),
                      goes: !_stays.contains(item.lineId),
                      many: _some[item.lineId] ?? item.quantity,
                      onTick: rights.took
                          ? (goes) => setState(
                              () => goes
                                  ? _stays.remove(item.lineId)
                                  : _stays.add(item.lineId),
                            )
                          : null,
                      onMany: rights.took && item.quantity > 1
                          ? () => _howMany(item)
                          : null,
                      onShelf: rights.lay && !item.isMissing
                          ? () => _notBack(item, throwAway: false)
                          : null,
                      onBin: rights.loss
                          ? () => _notBack(item, throwAway: true)
                          : null,
                    ),
                  if (rights.lay)
                    SlipLine(
                      height: 52,
                      onTap: _add,
                      child: const Row(
                        children: [
                          Icon(
                            Icons.add_rounded,
                            size: 22,
                            color: SlipPaint.pen,
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Put something here',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: SlipPaint.pen,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
        ],
        side: [
          const SizedBox(height: 18),
          if (open && rights.took && chosen.isNotEmpty) ...[
            GaveForm(
              supplierId: widget.supplierId,
              worth: sum,
              answer: answer,
              onChanged: (next) => setState(() => _answer = next),
            ),
            const SizedBox(height: 18),
          ],
          if (twoSides && next != null) ...[next, const SizedBox(height: 18)],
          if (open)
            RowPanel(
              children: [
                AppListRow(
                  icon: Icons.chat_rounded,
                  accent: AppTheme.successColor,
                  title: 'Tell them what waits',
                  subtitle: 'On WhatsApp, with numbers',
                  onTap: () =>
                      tellWhatWaits(context, widget.supplierId, items: pile),
                ),
              ],
            ),
          ..._before(context, returns, settled, symbol, rights),
        ],
      ),
      bottomNavigationBar: twoSides || next == null
          ? null
          : BottomActionBar(
              maxWidth: 760 - side * 2,
              minimum: EdgeInsets.fromLTRB(side, 8, side, 12),
              child: next,
            ),
    );
  }

  Future<void> _add() => showLayAside(context, supplierId: widget.supplierId);

  /// The paper as they took it, with its stamp.
  Widget _taken(
    BuildContext context,
    ReturnModel visit,
    String symbol,
    BackRights rights,
  ) {
    final products = context.watch<ProductProvider>();
    return SlipPaper(
      seed: widget.supplierId.hashCode ^ 7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SlipHead(
            name: visit.vendorName,
            stamp: SlipStamp(
              word: 'Taken',
              day: AppDates.of('d MMM').format(visit.takenAt!),
              color: SlipPaint.came,
              press: true,
            ),
            under: [Text(pileThings(visit.items))],
          ),
          const Divider(height: 1, thickness: 1, color: SlipPaint.rule),
          for (final item in visit.items)
            _PileRow(
              item: item,
              product: products.productById(item.productId),
              goes: true,
              many: item.quantity,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Text(
              gaveWords(visit, symbol: symbol, seesCosts: rights.seesCosts),
              style: AppTheme.display(19, color: SlipPaint.ink),
            ),
          ),
          if (rights.mayUndo(visit))
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
                child: TextButton(
                  style: TextButton.styleFrom(foregroundColor: SlipPaint.pen),
                  onPressed: _saving ? null : () => _undo(visit),
                  child: const Text('Undo'),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// What they have and gave nothing for yet, and what went back before.
  List<Widget> _before(
    BuildContext context,
    ReturnProvider returns,
    List<ReturnModel> settled,
    String symbol,
    BackRights rights,
  ) {
    // The one of a moment ago stands above, with its stamp.
    bool isNow(ReturnModel visit) => visit.id == _just?.id;
    final owing = [
      for (final visit in returns.notSettled(supplierId: widget.supplierId))
        if (!isNow(visit)) visit,
    ];
    final before = [
      for (final visit in settled)
        if (!isNow(visit)) visit,
    ];
    Widget heading(String words) => Padding(
      padding: const EdgeInsets.only(top: 22, bottom: 10),
      child: Text(words, style: Theme.of(context).textTheme.titleLarge),
    );
    AppListRow row(ReturnModel visit) => AppListRow(
      icon: visit.status == ReturnStatus.approved
          ? Icons.hourglass_bottom_rounded
          : Icons.assignment_return_rounded,
      accent: visit.status == ReturnStatus.approved
          ? AppTheme.warningColor
          : null,
      title: _goodsOf(visit),
      subtitle:
          '${AppDates.of('d MMM').format(visit.takenAt ?? visit.updatedAt)}. '
          '${gaveWords(visit, symbol: symbol, seesCosts: rights.seesCosts)}',
      onTap: () => showVisit(context, visit),
    );
    return [
      if (owing.isNotEmpty) ...[
        heading('They took this and still owe for it'),
        RowPanel(children: [for (final visit in owing) row(visit)]),
      ],
      if (before.isNotEmpty) ...[
        heading('Went back before'),
        RowPanel(children: [for (final visit in before.take(8)) row(visit)]),
      ],
    ];
  }

  static String _goodsOf(ReturnModel visit) => visit.items.length == 1
      ? '${visit.items.first.productName} ×${visit.items.first.quantity}'
      : pileThings(visit.items);
}

/// One thing on the pile: its tick, what it is, why it lies there, how many.
class _PileRow extends StatelessWidget {
  const _PileRow({
    required this.item,
    required this.product,
    required this.goes,
    required this.many,
    this.onTick,
    this.onMany,
    this.onShelf,
    this.onBin,
  });

  final ReturnItem item;
  final ProductModel? product;
  final bool goes;
  final int many;
  final ValueChanged<bool>? onTick;
  final VoidCallback? onMany;
  final VoidCallback? onShelf;
  final VoidCallback? onBin;

  @override
  Widget build(BuildContext context) {
    final quantity = product?.formatQuantity(many) ?? '$many ${item.unit}';
    final amount = Text(
      many < item.quantity ? '$many of ${item.quantity}' : quantity,
      style: TextStyle(
        fontSize: 14.5,
        fontWeight: FontWeight.w700,
        color: goes ? SlipPaint.pen : SlipPaint.quiet,
        decoration: onMany == null ? null : TextDecoration.underline,
        decorationColor: SlipPaint.rule,
        decorationThickness: 2,
      ),
    );
    return InkWell(
      onTap: onTick == null ? null : () => onTick!(!goes),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: SlipPaint.rule)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 6, 6),
          child: Row(
            children: [
              if (onTick != null)
                Checkbox(
                  value: goes,
                  semanticLabel: item.productName,
                  onChanged: (on) => onTick!(on ?? false),
                )
              else
                const SizedBox(width: 12),
              product == null
                  ? ProductAvatar(
                      look: ProductLook.named(item.productName),
                      size: 36,
                    )
                  : ProductAvatar.of(product!, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.productName,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: goes ? SlipPaint.ink : SlipPaint.quiet,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      goes ? item.whyWords() : 'Stays here this time',
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: SlipPaint.quiet,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (onMany != null)
                InkWell(
                  onTap: onMany,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: amount,
                    ),
                  ),
                )
              else
                amount,
              if (onShelf != null || onBin != null)
                PopupMenuButton<VoidCallback>(
                  tooltip: 'It does not go back',
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    size: 20,
                    color: SlipPaint.quiet,
                  ),
                  onSelected: (run) => run(),
                  itemBuilder: (_) => [
                    if (onShelf != null)
                      PopupMenuItem(
                        value: onShelf,
                        child: const Text('Back on the shelf'),
                      ),
                    if (onBin != null)
                      PopupMenuItem(
                        value: onBin,
                        child: Text(
                          item.isMissing
                              ? 'Do not wait for it'
                              : 'Throw it away',
                        ),
                      ),
                  ],
                )
              else
                const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many of a line go along.
class _HowMany extends StatefulWidget {
  const _HowMany({required this.name, required this.most, required this.now});

  final String name;
  final int most;
  final int now;

  @override
  State<_HowMany> createState() => _HowManyState();
}

class _HowManyState extends State<_HowMany> {
  late int _many = widget.now;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.name),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('How many of ${widget.most} do they take?'),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.outlined(
              tooltip: 'One less',
              onPressed: _many > 1 ? () => setState(() => _many--) : null,
              icon: const Icon(Icons.remove_rounded),
            ),
            SizedBox(
              width: 84,
              child: Text(
                '$_many',
                textAlign: TextAlign.center,
                style: AppTheme.display(30, color: AppTheme.textPri(context)),
              ),
            ),
            IconButton.outlined(
              tooltip: 'One more',
              onPressed: _many < widget.most
                  ? () => setState(() => _many++)
                  : null,
              icon: const Icon(Icons.add_rounded),
            ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _many),
        child: const Text('Done'),
      ),
    ],
  );
}
