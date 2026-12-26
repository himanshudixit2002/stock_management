import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../models/customer_model.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/customer_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/credit_control_service.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/desk.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/owe_round.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/khata/khata_remind.dart';
import '../../widgets/khata/khata_round.dart';
import '../../widgets/khata/take_money_sheet.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../billing/widgets/desk_tools.dart';
import '../reports/widgets/report_kit.dart' show SplitBar;

/// Who has to pay, whom to ask this evening, and what the shop itself owes.
///
/// One page for what were three: late payments, credit control and the dues on the
/// list of customers all answered the same question, each with its own number.
class WhoOwesScreen extends StatefulWidget {
  const WhoOwesScreen({super.key});

  @override
  State<WhoOwesScreen> createState() => _WhoOwesScreenState();
}

enum _Show { all, stopped, limits }

/// One line: somebody who owes, or who has a limit and owes nothing.
class _Line {
  const _Line(this.row, this.exposure);

  final RoundRow row;
  final CreditExposure? exposure;

  Owed get owed => row.owed;
  bool get isStopped => exposure?.isBlocked ?? false;
}

class _WhoOwesScreenState extends State<WhoOwesScreen> {
  bool _suppliers = false;
  _Show _show = _Show.all;
  String _search = '';
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KhataSide get _side => _suppliers ? KhataSide.supplier : KhataSide.customer;

  // --- What is on the page -------------------------------------------------------

  /// Those who owe in the order one asks them, and after them who has a limit and
  /// owes nothing.
  List<_Line> _lines(BuildContext context, OweBook book, String symbol) {
    if (_suppliers) {
      final rows = [
        for (final owed in book.people)
          if (owed.owesUs)
            RoundRow(
              owed,
              RoundTurn.ask,
              late: owed.daysLate,
              old: owed.daysOld(),
            ),
      ]..sort((a, b) => Owed.longestFirst(a.owed, b.owed));
      return [for (final row in rows) _Line(row, null)];
    }
    final khatas = khatasOf(context);
    final customers = {
      for (final c in context.watch<CustomerProvider>().customers) c.id: c,
    };
    CreditExposure? exposure(CustomerModel? c, List<InvoiceModel> bills) =>
        c == null || (!c.hasCreditLimit && !c.creditHold)
        ? null
        : CreditControlService.exposureFor(
            customer: c,
            invoices: bills,
            khata: khatas.khataOf(c.id),
            symbol: symbol,
          );
    final round = roundOf(book);
    final seen = {for (final row in round) row.owed.partyId};
    return [
      for (final row in round)
        _Line(row, exposure(customers[row.owed.partyId], row.owed.bills)),
      for (final c in customers.values)
        if (!seen.contains(c.id) && (c.hasCreditLimit || c.creditHold))
          _Line(
            RoundRow(
              book[c.id] ??
                  Owed(
                    partyId: c.id,
                    name: c.name,
                    phone: c.phone,
                    bills: const [],
                    khata: khatas.khataOf(c.id),
                  ),
              RoundTurn.asked,
            ),
            exposure(c, const []),
          ),
    ];
  }

  bool _isShown(_Line line) {
    if (_search.isNotEmpty &&
        !deskFinds(_search, [line.owed.name, _phoneOf(line.owed)])) {
      return false;
    }
    return switch (_show) {
      _Show.all => line.owed.owesUs,
      _Show.stopped => line.isStopped,
      _Show.limits => line.exposure != null,
    };
  }

  String _phoneOf(Owed owed) {
    if (_suppliers) {
      return context
              .read<VendorProvider>()
              .getVendorById(owed.partyId)
              ?.phone ??
          '';
    }
    final now = context.read<CustomerProvider>().getCustomerById(owed.partyId);
    return now?.phone ?? owed.phone;
  }

  static String _heading(RoundTurn turn) => switch (turn) {
    RoundTurn.promised => 'Their day has come',
    RoundTurn.ask => 'To ask',
    RoundTurn.later => 'They said another day',
    RoundTurn.asked => 'Asked already',
  };

  // --- What one can do --------------------------------------------------------------

  void _open(_Line line) {
    final owed = line.owed;
    if (_suppliers) {
      if (context.read<VendorProvider>().getVendorById(owed.partyId) != null) {
        openRecord(
          context,
          AppRoutes.vendorKhata,
          arguments: owed.partyId,
          id: owed.partyId,
        );
        return;
      }
    } else if (context.read<CustomerProvider>().getCustomerById(owed.partyId) !=
        null) {
      openRecord(
        context,
        AppRoutes.customerDetail,
        arguments: owed.partyId,
        id: owed.partyId,
      );
      return;
    }
    // A name without a record: their bill is all there is.
    final bill = owed.bills.firstOrNull;
    if (bill == null) return;
    openRecord(
      context,
      AppRoutes.invoiceDetail,
      arguments: bill.id,
      id: owed.partyId,
    );
  }

  KhataParty _party(Owed owed) {
    if (!_suppliers) return partyOfOwed(context, owed);
    final vendor = context.read<VendorProvider>().getVendorById(owed.partyId);
    return KhataParty(
      id: vendor?.id ?? owed.bills.firstOrNull?.partyId ?? '',
      name: vendor?.name ?? owed.name,
      phone: vendor?.phone ?? '',
      side: KhataSide.supplier,
    );
  }

  Future<void> _ask(_Line line) =>
      remindParty(context, _party(line.owed), line.owed.total);

  Future<void> _take(_Line line) {
    final party = _party(line.owed);
    return showTakeMoney(
      context,
      party,
      first: party.id.isEmpty ? line.owed.bills.first.id : '',
    );
  }

  Future<void> _round(List<_Line> lines) async {
    unawaited(HapticFeedback.selectionClick());
    await showRound(context, [
      for (final line in lines)
        if (line.row.isTurn && line.owed.owesUs) line.row,
    ]);
  }

  // --- The page ---------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final rights = KhataRights.of(context);
    final user = context.watch<AuthProvider>().currentUser;
    if (!rights.seeWhoOwes) {
      return AppScreenScaffold(
        icon: Icons.hourglass_bottom_rounded,
        title: 'Who owes',
        body: EmptyStateWidget(
          icon: Icons.lock_rounded,
          title: 'You may not see who owes',
          subtitle: '${askOwner(context)} to let you see it.',
        ),
      );
    }
    final billing = context.watch<BillingProvider>();
    final symbol = Money.symbolOf(context);
    final book = oweBook(context, side: _side);
    final lines = _lines(context, book, symbol);
    final shown = lines.where(_isShown).toList();
    final desk = Desk.of(context);
    final stopped = lines.where((l) => l.isStopped).length;
    final limits = lines.where((l) => l.exposure != null).length;
    // What the whole shop is owed is for those who may see its numbers.
    final seesSums = user?.hasPermission(AppPermissions.viewReports) ?? false;
    final toAsk = _suppliers
        ? 0
        : lines.where((l) => l.row.isTurn && l.owed.owesUs).length;
    final nobody = lines.isEmpty && _search.isEmpty;

    final chips = [
      if (rights.seeSide(KhataSide.supplier)) ...[
        GuideMark(
          part: GuidePart.theirSide,
          when: _suppliers,
          child: ChoiceChip(
            label: const Text('They owe you'),
            selected: !_suppliers,
            onSelected: (_) => _turnTo(suppliers: false),
          ),
        ),
        GuideMark(
          part: GuidePart.yourSide,
          when: !_suppliers,
          child: ChoiceChip(
            key: const Key('you-owe'),
            label: const Text('You owe'),
            selected: _suppliers,
            onSelected: (_) => _turnTo(suppliers: true),
          ),
        ),
      ] else if (stopped > 0 || limits > 0)
        ChoiceChip(
          label: const Text('All'),
          selected: _show == _Show.all,
          onSelected: (_) => setState(() => _show = _Show.all),
        ),
      if (stopped > 0 || _show == _Show.stopped)
        FilterChip(
          label: Text('No more udhaar ($stopped)'),
          selected: _show == _Show.stopped,
          onSelected: (on) =>
              setState(() => _show = on ? _Show.stopped : _Show.all),
        ),
      if (limits > 0 || _show == _Show.limits)
        FilterChip(
          label: Text('Have a limit ($limits)'),
          selected: _show == _Show.limits,
          onSelected: (on) =>
              setState(() => _show = on ? _Show.limits : _Show.all),
        ),
    ];
    final head = Padding(
      padding: EdgeInsets.only(bottom: desk ? 8 : 4),
      child: _Head(
        book: book,
        suppliers: _suppliers,
        symbol: symbol,
        seesSums: seesSums,
        toAsk: toAsk,
        onRound: toAsk == 0 ? null : () => _round(lines),
      ),
    );

    return AppScreenScaffold(
      icon: Icons.hourglass_bottom_rounded,
      title: 'Who owes',
      toTop: _scroll,
      // Until the bills have come, "Nobody owes you" may not be true.
      isLoading: nobody && !billing.hasLoaded && billing.errorMessage == null,
      body: Column(
        children: [
          ListTools(
            search: desk
                ? DeskSearch(
                    hint: 'Search name or phone',
                    onChanged: (words) => setState(() => _search = words),
                  )
                : null,
            chips: chips,
          ),
          Expanded(
            child: shown.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.verified_rounded,
                    title: _search.isNotEmpty
                        ? 'Nobody found'
                        : _show != _Show.all
                        ? 'Nobody in this group'
                        : _suppliers
                        ? 'You owe nobody'
                        : 'Nobody owes you',
                    subtitle: _search.isNotEmpty || _show != _Show.all
                        ? null
                        : _suppliers
                        ? 'Every supplier is paid.'
                        : 'When somebody takes goods and pays later, you see it '
                              'here.',
                  )
                : GuideMark(
                    part: _suppliers ? GuidePart.whomYouOwe : GuidePart.whoOwes,
                    child: Records<_Line>(
                      key: ValueKey((_side, _show)),
                      controller: _scroll,
                      records: shown,
                      idOf: (line) => line.owed.partyId,
                      opensFirst: true,
                      onOpen: _open,
                      top: 4,
                      head: _show == _Show.all && _search.isEmpty ? head : null,
                      groupOf: _suppliers || _show != _Show.all
                          ? null
                          : (line) => _heading(line.row.turn),
                      card: (context, line) => _card(line, symbol, rights),
                      columns: _columns(symbol, rights),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _turnTo({required bool suppliers}) {
    HapticFeedback.selectionClick();
    setState(() {
      _suppliers = suppliers;
      _show = _Show.all;
    });
  }

  // --- One of them -------------------------------------------------------------------

  Widget _card(_Line line, String symbol, KhataRights rights) {
    final owed = line.owed;
    final name = owed.name.isEmpty ? 'No name' : owed.name;
    final exposure = line.exposure;
    return RecordCard(
      leading: LetterBlock(owed.name),
      title: name,
      subtitle: owed.owesUs ? roundWords(line.row) : 'Owes nothing',
      badges: [if (exposure != null) ..._badges(context, exposure)],
      amount: owed.owesUs ? Money.short(symbol, owed.total) : null,
      amountColor: line.row.late > 0
          ? AppTheme.danger(context)
          : AppTheme.textPri(context),
      note: exposure != null && exposure.hasLimit
          ? 'of ${Money.short(symbol, exposure.creditLimit)}'
          : null,
      trailing: !owed.owesUs || (_suppliers && !rights.take)
          ? null
          : _actKey(line, name),
      onTap: () => _open(line),
    );
  }

  Widget _actKey(_Line line, String name) => IconButton(
    tooltip: _suppliers ? 'Pay $name' : 'Ask $name on WhatsApp',
    icon: Icon(
      _suppliers ? Icons.payments_rounded : Icons.chat_rounded,
      size: 24,
      color: _suppliers ? AppTheme.primary(context) : AppTheme.success(context),
    ),
    onPressed: () => _suppliers ? _take(line) : _ask(line),
  );

  static List<Widget> _badges(BuildContext context, CreditExposure exposure) =>
      [
        if (exposure.onHold)
          StatusBadge('No more udhaar', color: AppTheme.danger(context))
        else if (exposure.overLimitBy > 0 ||
            (exposure.hasLimit && exposure.outstanding >= exposure.creditLimit))
          StatusBadge('Limit is full', color: AppTheme.danger(context))
        else if (exposure.verdict == CreditVerdict.warning &&
            exposure.hasLimit &&
            exposure.outstanding >=
                exposure.creditLimit * CreditControlService.warnAtUtilisation)
          StatusBadge('Limit nearly full', color: AppTheme.warning(context)),
      ];

  List<RecordColumn<_Line>> _columns(String symbol, KhataRights rights) => [
    RecordColumn(
      _suppliers ? 'Supplier' : 'Customer',
      flex: 3,
      by: (l) => l.owed.name.toLowerCase(),
      cell: (context, l) => NameCell(
        l.owed.name.isEmpty ? 'No name' : l.owed.name,
        picture: LetterBlock(l.owed.name, size: 40),
        line: [
          if (!Records.roomFor(context, 760)) roundWords(l.row),
          if (Records.roomFor(context, 760)) _phoneOf(l.owed),
        ].where((s) => s.isNotEmpty).join(', '),
      ),
    ),
    RecordColumn(
      'Bills',
      width: 48,
      end: true,
      from: 900,
      by: (l) => l.owed.bills.length,
      cell: (_, l) => FigureCell(
        l.owed.bills.isEmpty ? null : '${l.owed.bills.length}',
        strong: false,
      ),
    ),
    RecordColumn(
      'Since',
      width: 104,
      from: 760,
      by: (l) => l.owed.since == null ? -1 << 30 : -l.row.old,
      cell: (context, l) => l.row.late > 0
          ? StatusBadge(
              l.row.late == 1 ? '1 day late' : '${l.row.late} days late',
              color: AppTheme.danger(context),
            )
          : TextCell(switch (l.row.old) {
              0 when l.owed.since == null && l.owed.owesUs => 'Old book',
              0 => '',
              1 => '1 day',
              final n => '$n days',
            }),
    ),
    if (!_suppliers)
      RecordColumn(
        'Asked',
        width: 124,
        from: 1000,
        cell: (_, l) => TextCell(switch (l.row.khata) {
          final k? when k.promisedOn != null =>
            'They said ${dayWord(k.promisedOn!)}',
          final k? when k.askedAt != null => _upper(dayWord(k.askedAt!)),
          _ => '',
        }),
      ),
    if (!_suppliers)
      RecordColumn(
        'Limit',
        width: 128,
        from: 1120,
        by: (l) => l.exposure?.utilisation,
        cell: (context, l) => _Limit(l.exposure, symbol),
      ),
    RecordColumn(
      _suppliers ? 'You owe' : 'Owes',
      width: 112,
      end: true,
      by: (l) => l.owed.total,
      cell: (context, l) => FigureCell(
        l.owed.owesUs ? Money.short(symbol, l.owed.total) : null,
        color: l.row.late > 0 ? AppTheme.danger(context) : null,
      ),
    ),
    RecordColumn(
      '',
      width: _suppliers || !rights.take ? 44 : 88,
      cell: (context, l) => !l.owed.owesUs
          ? const SizedBox.shrink()
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!_suppliers && rights.take)
                  IconButton(
                    tooltip: 'Take money',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.payments_rounded,
                      size: 20,
                      color: AppTheme.primary(context),
                    ),
                    onPressed: () => _take(l),
                  ),
                if (!_suppliers || rights.take)
                  IconButtonTheme(
                    data: const IconButtonThemeData(
                      style: ButtonStyle(visualDensity: VisualDensity.compact),
                    ),
                    child: _actKey(l, l.owed.name),
                  ),
              ],
            ),
    ),
  ];

  static String _upper(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

/// How much is out, how old it is, and the key that begins the round.
class _Head extends StatelessWidget {
  const _Head({
    required this.book,
    required this.suppliers,
    required this.symbol,
    required this.seesSums,
    required this.toAsk,
    required this.onRound,
  });

  final OweBook book;
  final bool suppliers;
  final String symbol;
  final bool seesSums;
  final int toAsk;
  final VoidCallback? onRound;

  @override
  Widget build(BuildContext context) {
    final people = book.people.where((p) => p.owesUs).toList();
    final ages = agesOf(people);
    final old = (ages[DebtAge.threeMonths] ?? 0) + (ages[DebtAge.older] ?? 0);
    final count = people.length;
    final from = suppliers
        ? (count == 1 ? 'to 1 supplier' : 'to $count suppliers')
        : (count == 1 ? 'from 1 person' : 'from $count people');
    final desk = Desk.of(context);
    final sum = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          suppliers ? 'You have to pay' : 'To collect',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
          ),
        ),
        if (seesSums)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              // The sum of what stands below it, to the paisa.
              Money.short(symbol, book.total),
              style: AppTheme.display(44, color: AppTheme.textPri(context)),
            ),
          ),
        Text(
          seesSums
              ? from
              : (count == 1 ? '1 person owes' : '$count people owe'),
          style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
        ),
        if (seesSums && old >= 0.5 && !desk)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${Money.withSymbol(symbol, old, decimals: 0)} of it is older '
              'than 2 months.',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppTheme.warning(context),
              ),
            ),
          ),
      ],
    );
    final round = onRound == null
        ? null
        : ShimmerButton(
            key: const Key('round'),
            label: toAsk == 1 ? 'Ask 1 person' : 'Ask $toAsk, one by one',
            icon: Icons.chat_rounded,
            onPressed: onRound,
          );
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 640;
          if (!wide) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sum,
                if (round != null) ...[const SizedBox(height: 14), round],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            spacing: 28,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .32),
                child: sum,
              ),
              Expanded(
                child: seesSums
                    ? SplitBar(symbol: symbol, parts: ageParts(context, ages))
                    : const SizedBox.shrink(),
              ),
              if (round != null) SizedBox(width: 230, child: round),
            ],
          );
        },
      ),
    );
  }
}

/// How much of the limit is used.
class _Limit extends StatelessWidget {
  const _Limit(this.exposure, this.symbol);

  final CreditExposure? exposure;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final e = exposure;
    if (e == null) return const TextCell('');
    final color = switch (e.verdict) {
      CreditVerdict.ok => AppTheme.success(context),
      CreditVerdict.warning => AppTheme.warning(context),
      CreditVerdict.blocked => AppTheme.danger(context),
    };
    if (e.onHold) return TextCell('No more', color: color);
    final used = (e.utilisation ?? 0).clamp(0.0, 1.0);
    return Tooltip(
      message: e.reason,
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: used,
                minHeight: 7,
                color: color,
                backgroundColor: AppTheme.well(context),
              ),
            ),
          ),
          TextCell(Money.short(symbol, e.creditLimit)),
        ],
      ),
    );
  }
}
