import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/khata_model.dart';
import '../../providers/khata_provider.dart';
import '../../providers/pos_sync_provider.dart';
import '../../screens/inventory/widgets/panel_table.dart' show openFromPage;
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/responsive.dart';
import '../animations.dart';
import '../brand/toy_block.dart';
import '../empty_state_widget.dart';
import '../form_sides.dart';
import '../glass_panel.dart';
import '../page_scaffold.dart';
import '../show_sheet.dart';
import 'khata_data.dart';
import 'khata_paper.dart';
import 'khata_picture.dart';
import 'khata_remind.dart';
import 'khata_sheets.dart';
import 'take_money_sheet.dart';

/// One more thing to do in the menu of a khata.
typedef KhataMenuItem = ({
  IconData icon,
  String label,
  VoidCallback onTap,
  bool danger,
});

/// The three dots, with [items] behind them.
class KhataMenu extends StatelessWidget {
  const KhataMenu({super.key, required this.items});

  final List<KhataMenuItem> items;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
    tooltip: 'More',
    icon: const Icon(Icons.more_vert_rounded),
    onSelected: (run) => run(),
    itemBuilder: (context) => [
      for (final item in items)
        PopupMenuItem(
          value: item.onTap,
          child: Row(
            children: [
              Icon(
                item.icon,
                size: 20,
                color: item.danger
                    ? AppTheme.danger(context)
                    : AppTheme.textSec(context),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  item.label,
                  style: item.danger
                      ? TextStyle(color: AppTheme.danger(context))
                      : null,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// The page of a person: their khata, open at the last page, and the one key to
/// take money.
///
/// The same for a customer and for a supplier. [party] says which, and the words
/// turn round by themselves; the caller brings what is different.
class KhataPageView extends StatefulWidget {
  const KhataPageView({
    super.key,
    required this.party,
    this.about = const [],
    this.menu = const [],
    this.notes = const [],
    this.onNewBill,
    this.newBill = 'New bill',
  });

  final KhataParty party;

  /// What else there is to say about them: address, credit, orders. Beside the
  /// khata on a computer, behind their name on a phone.
  final List<Widget> about;
  final List<KhataMenuItem> menu;

  /// Things to decide, above the keys.
  final List<Widget> notes;

  /// Null for somebody who may not make bills.
  final VoidCallback? onNewBill;
  final String newBill;

  @override
  State<KhataPageView> createState() => _KhataPageViewState();
}

class _KhataPageViewState extends State<KhataPageView> {
  /// The page of the book that is open. Null is the last one.
  int? _open;

  /// Which way it was turned, for the movement.
  int _turned = 0;

  /// It became clear while we looked: then the stamp comes down.
  bool _justCleared = false;

  KhataParty get _party => widget.party;
  bool get _customer => _party.side == KhataSide.customer;

  Future<void> _take({String first = ''}) async {
    final before = khataView(
      context,
      _party.id,
      side: _party.side,
      listen: false,
    ).owed;
    final slip = await showTakeMoney(context, _party, first: first);
    if (slip == null || !mounted) return;
    setState(() {
      _open = null;
      _justCleared = before >= 0.005 && slip.owedAfter.abs() < 0.005;
    });
  }

  void _openLine(KhataLine line, KhataView view) {
    HapticFeedback.selectionClick();
    final slip = line.receipt;
    if (slip != null) {
      showSlip(context, slip, isWaiting: view.waiting.contains(slip.id));
      return;
    }
    if (line.kind == KhataLineKind.old) {
      if (KhataRights.of(context, listen: false).writeOld(_party.side)) {
        showOldBalance(context, _party);
      } else {
        showInfoSnackBar(
          context,
          '${askOwner(context)} to change the old balance.',
        );
      }
      return;
    }
    final bill = line.bill;
    if (bill == null) return;
    if (bill.hasTemporaryNumber) {
      showInfoSnackBar(
        context,
        'This bill waits for the internet. Then you can open it.',
      );
      return;
    }
    openFromPage(
      context,
      AppRoutes.invoiceDetail,
      arguments: bill.id,
      id: bill.id,
    );
  }

  void _about() => showSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (context) => SlideUpSheet(
      title: _party.name,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          for (final (i, part) in widget.about.indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            part,
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final khatas = khatasOf(context);
    final rights = KhataRights.of(context);
    if (!rights.seeSide(_party.side)) {
      return PageScaffold(
        appBar: AppBar(title: Text(_party.name)),
        body: EmptyStateWidget(
          icon: Icons.lock_rounded,
          title: 'You may not see this',
          subtitle: '${askOwner(context)} to let you see it.',
        ),
      );
    }
    final view = khataView(context, _party.id, side: _party.side);
    final words = KhataWords(_party.side, Money.symbolOf(context));
    final lines = view.lines;
    final pages = khataPages(lines, matched: view.khata?.matchedOn);
    final number = (_open ?? pages.length).clamp(1, pages.length);
    final page = pages[number - 1];
    final last = number == pages.length;
    final owed = toPaise(view.owed);
    final late = owed > 0
        ? view.open.fold(0, (most, bill) => math.max(most, bill.daysLate()))
        : 0;
    final wide = FormSides.fitsIn(context);

    Widget paper(double fill) => KhataPaper(
      page: page,
      words: words,
      khata: view.khata,
      number: number,
      pages: pages.length,
      waiting: view.waiting,
      leastRows: wide ? 12 : 5,
      fill: fill,
      withHead: wide,
      stamp: owed == 0 && lines.isNotEmpty && last
          ? (_justCleared ? KhataStamp.now : KhataStamp.dry)
          : KhataStamp.none,
      onLine: (line) => _openLine(line, view),
      onTurn: (by) {
        HapticFeedback.selectionClick();
        setState(() {
          _turned = by;
          _open = number + by == pages.length ? null : number + by;
        });
      },
      onOldBalance:
          number == 1 &&
              !(view.khata?.hasOld ?? false) &&
              _party.id.isNotEmpty &&
              rights.writeOld(_party.side)
          ? () => showOldBalance(context, _party)
          : null,
    );
    Widget book(double fill) => GestureDetector(
      // A page is turned with the thumb, as in any book.
      onHorizontalDragEnd: pages.length < 2
          ? null
          : (drag) {
              final speed = drag.primaryVelocity ?? 0;
              final by = speed > 250
                  ? -1
                  : speed < -250
                  ? 1
                  : 0;
              final to = number + by;
              if (by == 0 || to < 1 || to > pages.length) return;
              setState(() {
                _turned = by;
                _open = to == pages.length ? null : to;
              });
            },
      child: KhataBook(
        flat: !wide,
        head: wide ? _head(context) : null,
        child: _Turning(number: number, by: _turned, child: paper(fill)),
      ),
    );

    final strips = [
      for (final w in khatas.waiting)
        if (w.ask.party.id == _party.id && w.error.isNotEmpty)
          _Refused(waiting: w, symbol: words.symbol),
      ...widget.notes,
      if ((view.khata?.freeKept ?? 0) >= 0.005 && rights.takeSide(_party.side))
        _Kept(
          party: _party,
          view: view,
          words: words,
          onUse: view.open.isEmpty && (view.khata?.oldLeft ?? 0) < 0.005
              ? null
              : () => _useKept(view),
        ),
      if (_customer) KhataAsked(party: _party, khata: view.khata, owed: owed),
    ];

    final notes = strips.where((s) => s is! KhataAsked || s.isShown).length;
    final newBill = widget.onNewBill;
    final takes = rights.takeSide(_party.side) && _party.name.trim().isNotEmpty;
    // Whoever owes nothing comes for goods, not to pay.
    final takeFirst = takes && (owed > 0 || newBill == null);
    final keys = _Keys([
      if (takeFirst && newBill != null)
        (Icons.receipt_long_rounded, widget.newBill, newBill),
      if (!takeFirst && takes)
        (Icons.payments_rounded, words.take, () => unawaited(_take())),
      if (_customer && owed > 0)
        (
          Icons.chat_rounded,
          'Remind',
          () => unawaited(remindParty(context, _party, fromPaise(owed))),
        ),
      if (_customer && lines.isNotEmpty)
        (
          Icons.photo_rounded,
          'Send page',
          () => unawaited(showKhataPicture(context, _party)),
        ),
    ]);
    final marigold = takeFirst
        ? ShimmerButton(
            key: const Key('khata-take'),
            label: words.take,
            icon: Icons.payments_rounded,
            onPressed: _take,
          )
        : newBill == null
        ? null
        : ShimmerButton(
            label: widget.newBill,
            icon: Icons.add_rounded,
            onPressed: newBill,
          );

    final menu = _menu(context, view, rights, owed);
    if (wide) {
      return PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(
          title: Text(_customer ? 'Customer' : 'Supplier'),
          actions: menu,
        ),
        body: FormSides(
          sideWidth: 360,
          main: [book(MediaQuery.sizeOf(context).height - 210)],
          side: [
            GlassPanel(
              useContentVariant: true,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Balance(
                    words: words,
                    owed: owed,
                    late: late,
                    size: 34,
                    isNew: lines.isEmpty,
                  ),
                  if (marigold != null) ...[
                    const SizedBox(height: 14),
                    marigold,
                  ],
                  const SizedBox(height: 12),
                  keys,
                ],
              ),
            ),
            for (final strip in strips) ...[const SizedBox(height: 12), strip],
            for (final part in widget.about) ...[
              const SizedBox(height: 12),
              part,
            ],
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: _redBar(context, menu, page, words),
      body: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          // Another page, another scroll: each opens at its foot, where the last
          // line and the balance are.
          key: ValueKey(number),
          reverse: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Cloth, room, and the keys.
                book(box.maxHeight - 16 - 26 - 60 - 92 * notes),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final strip in strips) ...[
                        strip,
                        const SizedBox(height: 10),
                      ],
                      keys,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: _bar(
        context,
        words,
        owed,
        marigold,
        late: late,
        isNew: lines.isEmpty,
      ),
    );
  }

  /// On a phone, and beside a list, the cloth cover itself is the bar: whose
  /// khata it is and what the columns are stays in view while the page is pulled.
  AppBar _redBar(
    BuildContext context,
    List<Widget> menu,
    KhataPage page,
    KhataWords words,
  ) {
    const cream = AppTheme.cream;
    final close = PaneFirstPage.isHere(context)
        ? PaneScope.maybeOf(context)?.close
        : null;
    return AppBar(
      backgroundColor: KhataPaint.cloth,
      foregroundColor: cream,
      iconTheme: const IconThemeData(color: cream),
      actionsIconTheme: const IconThemeData(color: cream),
      automaticallyImplyLeading: !PaneFirstPage.isHere(context),
      leading: close == null
          ? null
          : IconButton(
              tooltip: 'Close (Esc)',
              onPressed: close,
              icon: const Icon(Icons.close_rounded),
            ),
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      systemOverlayStyle: AppTheme.systemBars(true),
      titleSpacing: 0,
      title: InkWell(
        onTap: widget.about.isEmpty ? null : _about,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              LetterBlock(_party.name, size: 36),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _party.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.display(18, color: cream),
                    ),
                    if (_party.phone.trim().isNotEmpty)
                      Text(
                        _party.phone.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: MediaQuery.textScalerOf(
                          context,
                        ).clamp(maxScaleFactor: 1.2),
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: KhataPaint.stitch,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: menu,
      bottom: PreferredSize(
        preferredSize: Size.fromHeight(8 + KhataHead.heightOf(context)),
        child: Column(
          children: [
            const StitchedEdge(),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: KhataBook.side),
              child: KhataHead(page: page, words: words),
            ),
          ],
        ),
      ),
    );
  }

  /// The same on the cloth above the page, on a computer.
  Widget _head(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
    child: Row(
      children: [
        LetterBlock(_party.name, size: 44),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                container: true,
                header: true,
                child: Text(
                  _party.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.display(22, color: AppTheme.cream),
                ),
              ),
              if (_party.phone.trim().isNotEmpty)
                Text(
                  _party.phone.trim(),
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: KhataPaint.stitch,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _bar(
    BuildContext context,
    KhataWords words,
    int owed,
    Widget? marigold, {
    required int late,
    required bool isNew,
  }) => Material(
    color: AppTheme.surface(context),
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: AppTheme.dividerC(context))),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          child: LayoutBuilder(
            builder: (context, box) {
              final balance = _Balance(
                words: words,
                owed: owed,
                late: late,
                size: 24,
                isNew: isNew,
              );
              if (marigold == null) return balance;
              // Big letters: one under the other.
              if (MediaQuery.textScalerOf(context).scale(300) > box.maxWidth) {
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [balance, const SizedBox(height: 8), marigold],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 4, child: balance),
                  const SizedBox(width: 12),
                  Expanded(flex: 5, child: marigold),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );

  List<Widget> _menu(
    BuildContext context,
    KhataView view,
    KhataRights rights,
    int owed,
  ) {
    final items = <KhataMenuItem>[
      if (!FormSides.fitsIn(context) && widget.about.isNotEmpty)
        (
          icon: Icons.person_rounded,
          label: 'About ${_party.name}',
          onTap: _about,
          danger: false,
        ),
      if (rights.writeOld(_party.side) && _party.id.isNotEmpty)
        (
          icon: Icons.menu_book_rounded,
          label: 'Old balance',
          onTap: () => showOldBalance(context, _party),
          danger: false,
        ),
      if (_customer && rights.writeOld(_party.side) && view.lines.isNotEmpty)
        (
          icon: Icons.done_all_rounded,
          label: 'We matched it',
          onTap: () => _match(view),
          danger: false,
        ),
      ...widget.menu,
    ];
    final phone = _party.phone.trim();
    return [
      if (phone.isNotEmpty && !Desk.of(context))
        IconButton(
          tooltip: 'Call ${_party.name}',
          icon: const Icon(Icons.call_rounded),
          onPressed: () => launchUrl(Uri(scheme: 'tel', path: phone)),
        ),
      if (items.isNotEmpty) KhataMenu(items: items),
    ];
  }

  Future<void> _useKept(KhataView view) async {
    final khatas = khatasOf(context, listen: false);
    final problem = await khatas.useKept(
      TakeMoney(
        receiptId: khatas.newId(),
        party: _party,
        ways: const [],
        openBillIds: [for (final b in view.open) b.id],
        takenBy: khatas.actor,
        at: DateTime.now(),
      ),
    );
    if (!mounted) return;
    if (problem != null) {
      showErrorSnackBar(context, problem);
    } else {
      HapticFeedback.mediumImpact();
      showSuccessSnackBar(context, 'Used for the oldest bills.');
    }
  }

  Future<void> _match(KhataView view) => matchKhata(context, _party, view);
}

/// The other things one does with a khata, side by side, each with its picture
/// over its word.
class _Keys extends StatelessWidget {
  const _Keys(this.keys);

  final List<(IconData, String, VoidCallback)> keys;

  @override
  Widget build(BuildContext context) {
    if (keys.isEmpty) return const SizedBox.shrink();
    return Row(
      spacing: 8,
      children: [
        for (final (icon, label, onTap) in keys)
          Expanded(
            child: OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 58),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 3,
                children: [
                  Icon(icon, size: 20),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(label, style: const TextStyle(fontSize: 13.5)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Balance extends StatelessWidget {
  const _Balance({
    required this.words,
    required this.owed,
    required this.late,
    required this.size,
    required this.isNew,
  });

  final KhataWords words;
  final int owed;

  /// Days after the day that was agreed, of the bill that is latest.
  final int late;
  final double size;

  /// Not a line in the khata: nothing is clear, there was nothing.
  final bool isNew;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text.rich(
        TextSpan(
          text: isNew
              ? 'Nothing yet'
              : late > 0
              ? words.lateLabel
              : words.balanceLabel(owed),
          children: [
            if (late > 0)
              TextSpan(
                text: ', ${late == 1 ? '1 day' : '$late days'} late',
                style: TextStyle(color: AppTheme.danger(context)),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AppTheme.textSec(context),
        ),
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          words.money(owed.abs()),
          key: const Key('khata-owed'),
          style: AppTheme.display(
            size,
            color: owed > 0
                ? AppTheme.textPri(context)
                : AppTheme.success(context),
          ),
        ),
      ),
    ],
  );
}

/// A page of the book on its way over.
class _Turning extends StatelessWidget {
  const _Turning({required this.number, required this.by, required this.child});

  final int number;
  final int by;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (by == 0 || reduceMotion(context)) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(number),
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Transform(
        alignment: by > 0 ? Alignment.centerRight : Alignment.centerLeft,
        transform: Matrix4.identity()
          ..setEntry(3, 2, .0008)
          ..rotateY((by > 0 ? -.9 : .9) * t),
        child: child,
      ),
      child: child,
    );
  }
}

/// Money of theirs that the shop holds.
class _Kept extends StatelessWidget {
  const _Kept({
    required this.party,
    required this.view,
    required this.words,
    required this.onUse,
  });

  final KhataParty party;
  final KhataView view;
  final KhataWords words;

  /// Null when there is nothing to use it for.
  final VoidCallback? onUse;

  @override
  Widget build(BuildContext context) {
    final free = view.khata!.freeKept;
    final amount = Money.short(words.symbol, free);
    final customer = party.side == KhataSide.customer;
    final use = onUse;
    return KhataNote(
      icon: Icons.savings_rounded,
      text: customer
          ? '$amount of theirs is with you.'
          : '$amount of yours is with them.',
      actions: [
        if (use != null) ('Use it for the open bills', use),
        (
          customer ? 'Give it back' : 'They gave it back',
          () => showGiveBack(context, party, free),
        ),
      ],
    );
  }
}

/// Money that waited here and that the shop did not take.
class _Refused extends StatelessWidget {
  const _Refused({required this.waiting, required this.symbol});

  final WaitingMoney waiting;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final amount = waiting.ask.ways.fold(0.0, (a, w) => a + w.amount);
    return KhataNote(
      icon: Icons.error_outline_rounded,
      danger: true,
      text:
          '${Money.short(symbol, amount)} could not be sent: ${waiting.error}',
      actions: [
        ('Try again', () => context.read<PosSyncProvider?>()?.sendWaiting()),
        (
          'Throw it away',
          () => khatasOf(context, listen: false).forget(waiting.ask.receiptId),
        ),
      ],
    );
  }
}
