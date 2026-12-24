import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/pos_cart.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/toy_elephant.dart';
import '../pos_controller.dart';
import 'pos_ui.dart';
import 'product_panel.dart' show PosKeyCap;
import 'toy_flight.dart';

/// The open bill: who it is for, what is on it, and what it comes to.
class PosBillPanel extends StatefulWidget {
  const PosBillPanel({
    super.key,
    required this.pos,
    required this.symbol,
    required this.dues,
    required this.onPay,
    required this.onHold,
    required this.onShowHeld,
    required this.onCustomer,
    required this.onEditLine,
    required this.onDiscount,
    required this.onNote,
    required this.onQuantity,
    required this.onRemoved,
    this.selectedLine = '',
    this.showLocations = false,
    this.keyHints = false,
    this.inSheet = false,
    this.crateKey,
  });

  final PosController pos;
  final String symbol;

  /// What the chosen customer already owes.
  final double dues;
  final VoidCallback onPay;
  final VoidCallback onHold;
  final VoidCallback onShowHeld;
  final VoidCallback onCustomer;
  final ValueChanged<PosLine> onEditLine;
  final VoidCallback onDiscount;
  final VoidCallback onNote;
  final void Function(PosLine line, int by) onQuantity;

  /// After a line or the whole bill was taken off, so the caller can offer to
  /// put it back.
  final ValueChanged<String> onRemoved;
  final String selectedLine;
  final bool showLocations;
  final bool keyHints;
  final bool inSheet;

  /// Goes on the elephant, for toys to know where to fly.
  final GlobalKey? crateKey;

  @override
  State<PosBillPanel> createState() => _PosBillPanelState();
}

class _PosBillPanelState extends State<PosBillPanel> {
  final _scroll = ScrollController();
  final _touchedKey = GlobalKey();
  String _shown = '';

  PosController get pos => widget.pos;

  @override
  void initState() {
    super.initState();
    _shown = pos.lastTouched;
    pos.addListener(_follow);
  }

  @override
  void didUpdateWidget(PosBillPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pos != pos) {
      oldWidget.pos.removeListener(_follow);
      pos.addListener(_follow);
    }
  }

  @override
  void dispose() {
    pos.removeListener(_follow);
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps the item just rung up in view on a bill longer than the screen.
  void _follow() {
    if (pos.lastTouched == _shown) return;
    _shown = pos.lastTouched;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final duration = reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 180);
      final touched = _touchedKey.currentContext;
      if (touched != null) {
        Scrollable.ensureVisible(touched, duration: duration, alignment: 0.5);
        return;
      }
      // Not built yet, so it is off the end: a new line goes to the bottom.
      final end = _scroll.position.maxScrollExtent;
      if (duration == Duration.zero) {
        _scroll.jumpTo(end);
      } else {
        _scroll.animateTo(end, duration: duration, curve: Curves.easeOut);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pos,
      builder: (context, _) {
        final cart = pos.cart;
        return LayoutBuilder(
          builder: (context, constraints) {
            // A phone on its side has no room for the working, only for the
            // lines and the total.
            final short = constraints.maxHeight < 420;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, cart, short: short),
                _customer(context, cart),
                Divider(height: 1, color: AppTheme.dividerC(context)),
                Expanded(
                  child: cart.isEmpty
                      ? const _EmptyBill()
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          itemCount: cart.lines.length,
                          itemBuilder: (context, index) =>
                              _line(context, cart.lines[index]),
                        ),
                ),
                _footer(context, cart, short: short),
              ],
            );
          },
        );
      },
    );
  }

  /// The elephant with what is on the bill in its crate, and how much that is.
  /// It stands on the shop's own teal, by day and by night.
  Widget _header(BuildContext context, PosCart cart, {required bool short}) {
    final held = pos.held.length;
    const width = 84.0;
    return ColoredBox(
      color: AppTheme.peacock,
      child: SizedBox(
        height: short ? 56 : 88,
        child: Stack(
          children: [
            if (!short) ...[
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 14,
                child: ColoredBox(color: AppTheme.sceneFloor),
              ),
              Positioned(
                left: 12,
                bottom: 6,
                child: KeyedSubtree(
                  key: widget.crateKey,
                  child: ToyElephant(
                    width: width,
                    load: ElephantLoad.crate,
                    goods: goodsOnBill(pos),
                  ),
                ),
              ),
            ],
            Positioned.fill(
              left: short ? 16 : width + 26,
              right: 4,
              bottom: short ? 0 : 14,
              child: IconTheme.merge(
                data: const IconThemeData(color: Colors.white),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          cart.isEmpty
                              ? 'New bill'
                              : '${cart.unitCount} '
                                    '${cart.unitCount == 1 ? 'item' : 'items'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.display(
                            20,
                            weight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    if (held > 0)
                      TextButton.icon(
                        key: const Key('pos-held'),
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                        ),
                        onPressed: widget.onShowHeld,
                        icon: const Icon(Icons.receipt_long_rounded, size: 18),
                        label: Text('$held held'),
                      ),
                    if (cart.isNotEmpty)
                      IconButton(
                        key: const Key('pos-hold'),
                        color: Colors.white,
                        tooltip: widget.keyHints
                            ? 'Hold this bill (F8)'
                            : 'Hold bill',
                        onPressed: widget.onHold,
                        icon: const Icon(Icons.pause_circle_outline_rounded),
                      ),
                    if (cart.isNotEmpty) _more(cart),
                    if (widget.inSheet)
                      IconButton(
                        color: Colors.white,
                        tooltip: 'Back to products',
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _more(PosCart cart) => PopupMenuButton<String>(
    tooltip: 'More for this bill',
    iconColor: Colors.white,
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: (action) {
      switch (action) {
        case 'discount':
          widget.onDiscount();
        case 'note':
          widget.onNote();
        case 'clear':
          pos.clear();
          widget.onRemoved('Bill cleared');
      }
    },
    itemBuilder: (_) => [
      if (pos.settings().enableDiscounts)
        const PopupMenuItem(
          value: 'discount',
          child: Text('Discount on the bill'),
        ),
      PopupMenuItem(
        value: 'note',
        child: Text(cart.note.isEmpty ? 'Add a note' : 'Edit note'),
      ),
      const PopupMenuItem(value: 'clear', child: Text('Clear the bill')),
    ],
  );

  Widget _customer(BuildContext context, PosCart cart) {
    final named = cart.hasCustomer;
    return InkWell(
      key: const Key('pos-customer'),
      onTap: widget.onCustomer,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 6, 6),
          child: Row(
            children: [
              Icon(
                named ? Icons.person_rounded : Icons.person_add_alt_1_outlined,
                size: 20,
                color: AppTheme.primaryText(context),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      named ? cart.customerName : 'Walk-in customer',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    if (named && widget.dues > 0)
                      Text(
                        'Owes ${fullMoney(widget.symbol, widget.dues)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.warning(context),
                        ),
                      )
                    else if (named && cart.customerPhone.isNotEmpty)
                      Text(
                        cart.customerPhone,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.textTer(context),
                        ),
                      ),
                  ],
                ),
              ),
              if (named)
                IconButton(
                  tooltip: 'Remove customer',
                  onPressed: () => pos.setCustomer(null),
                  icon: const Icon(Icons.close_rounded, size: 18),
                )
              else if (widget.keyHints)
                const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: ExcludeSemantics(child: PosKeyCap('F4')),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.iconMute(context),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, PosLine line) {
    final touched = line.id == pos.lastTouched;
    return Dismissible(
      key: ValueKey(line.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: AppTheme.tint(context, AppTheme.danger(context)),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Icon(
          Icons.delete_outline_rounded,
          color: AppTheme.danger(context),
        ),
      ),
      onDismissed: (_) => _remove(line),
      child: KeyedSubtree(
        key: touched ? _touchedKey : null,
        child: _BillLine(
          line: line,
          symbol: widget.symbol,
          selected: line.id == widget.selectedLine,
          fresh: touched,
          showLocation: widget.showLocations && !line.isCustom,
          onTap: () => widget.onEditLine(line),
          onQuantity: (by) {
            if (line.quantity + by <= 0) {
              _remove(line);
            } else {
              widget.onQuantity(line, by);
            }
          },
        ),
      ),
    );
  }

  void _remove(PosLine line) {
    pos.removeLine(line.id);
    widget.onRemoved('${line.name} removed');
  }

  Widget _footer(BuildContext context, PosCart cart, {required bool short}) {
    final settings = pos.settings();
    final totals = cart.totals(settings);
    final symbol = widget.symbol;
    final problem = cart.isEmpty ? null : pos.discountProblem;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cart.isNotEmpty && !short) ...[
            PosAmountRow(
              label: 'Subtotal',
              value: fullMoney(symbol, totals.subtotal),
            ),
            if (totals.totalDiscount > 0)
              PosAmountRow(
                label: _discountLabel(cart),
                value: '- ${fullMoney(symbol, totals.totalDiscount)}',
                color: AppTheme.success(context),
                onTap: widget.onDiscount,
              ),
            if (totals.totalTax > 0)
              PosAmountRow(
                label: settings.taxInclusive
                    ? '${settings.taxLabel}, included'
                    : settings.taxLabel,
                value: fullMoney(symbol, totals.totalTax),
              ),
            if (totals.roundOff.abs() >= 0.005)
              PosAmountRow(
                label: 'Round off',
                value:
                    '${totals.roundOff > 0 ? '+' : '-'} '
                    '${fullMoney(symbol, totals.roundOff.abs())}',
              ),
            if (cart.note.isNotEmpty)
              InkWell(
                onTap: widget.onNote,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    cart.note,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontStyle: FontStyle.italic,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
          ],
          if (problem != null) ...[
            PosNotice(problem, tone: PosTone.warning),
            const SizedBox(height: 8),
          ],
          PosPayButton(
            amount: totals.grandTotal,
            symbol: symbol,
            keyHint: widget.keyHints,
            onPressed: cart.isEmpty ? null : widget.onPay,
          ),
        ],
      ),
    );
  }

  static String _discountLabel(PosCart cart) {
    final bill = cart.discount;
    if (bill.isNone || cart.lines.any((l) => !l.discount.isNone)) {
      return 'Discount';
    }
    return bill.isPercent ? 'Discount ${plainNumber(bill.value)}%' : 'Discount';
  }
}

/// The one button that matters most, with the amount on it.
class PosPayButton extends StatelessWidget {
  const PosPayButton({
    super.key,
    required this.amount,
    required this.symbol,
    required this.onPressed,
    this.keyHint = false,
  });

  final double amount;
  final String symbol;
  final VoidCallback? onPressed;
  final bool keyHint;

  @override
  Widget build(BuildContext context) => ShimmerButton.child(
    key: const Key('pos-pay'),
    height: 60,
    onPressed: onPressed,
    child: Row(
      children: [
        const Text('Pay'),
        if (keyHint && onPressed != null) ...[
          const SizedBox(width: 10),
          const ExcludeSemantics(
            child: PosKeyCap('F9', color: AppTheme.toyInk),
          ),
        ],
        const SizedBox(width: 12),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              fullMoney(symbol, amount),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    ),
  );
}

class _BillLine extends StatelessWidget {
  const _BillLine({
    required this.line,
    required this.symbol,
    required this.selected,
    required this.fresh,
    required this.showLocation,
    required this.onTap,
    required this.onQuantity,
  });

  final PosLine line;
  final String symbol;
  final bool selected;
  final bool fresh;
  final bool showLocation;
  final VoidCallback onTap;
  final ValueChanged<int> onQuantity;

  @override
  Widget build(BuildContext context) {
    final cut = line.gross - line.net;
    final details = [
      '${shortMoney(symbol, line.unitPrice)} each',
      if (showLocation) line.location,
    ].join(', ');
    return Material(
      color: selected
          ? AppTheme.primaryTint(context)
          : (fresh ? AppTheme.hoverTint(context) : Colors.transparent),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      line.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    shortMoney(symbol, line.net),
                    style: posFigures.copyWith(
                      fontSize: 15,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          details,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textTer(context),
                          ),
                        ),
                        if (cut > 0.004)
                          Text(
                            line.discount.isPercent
                                ? '${plainNumber(line.discount.value)}% off'
                                : '${shortMoney(symbol, cut)} off',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.success(context),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  PosStepper(
                    label: line.hasPack
                        ? line.quantityLabel
                        : '${line.quantity}',
                    itemName: line.name,
                    quantity: line.quantity,
                    onChange: onQuantity,
                    onTapCount: onTap,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyBill extends StatelessWidget {
  const _EmptyBill();

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Tap something on the shelf, or scan it.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            'The bill makes itself here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          ),
        ],
      ),
    ),
  );
}
