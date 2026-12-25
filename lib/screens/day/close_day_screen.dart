import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/day_closing_model.dart';
import '../../models/invoice_model.dart';
import '../../models/register_session_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/expense_provider.dart';
import '../../providers/register_session_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/shop_day_provider.dart';
import '../../services/asked_for.dart';
import '../../services/cash_drawer.dart';
import '../../services/cash_gap.dart';
import '../../services/day_end.dart';
import '../../services/nova_voice_service.dart';
import '../../services/nova_voices.dart';
import '../../services/register_tally_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/money_input.dart';
import '../../utils/product_look.dart';
import '../../utils/report_range.dart';
import '../../utils/shop_bills.dart';
import '../../utils/shop_clock.dart';
import '../../utils/shop_drawer.dart';
import '../../utils/whatsapp_share.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../billing/widgets/row_amount.dart';
import '../pos/widgets/pos_ui.dart' show PosNotice;
import '../reports/widgets/share_day_sheet.dart';
import 'cash_out_sheet.dart';
import 'widgets/asked_for.dart';
import 'widgets/cash_count.dart';
import 'widgets/day_card_paper.dart';
import 'widgets/drawer_paper.dart' show gapWords;
import 'widgets/gap_card.dart';
import 'widgets/money_lines.dart';
import 'widgets/shop_front.dart';

/// The end of the day on one page: count the cash, say what stays for tomorrow,
/// pull the shutter.
///
/// Every part can be left out, and an evening without all of it is a normal
/// evening. What the app knows it does not ask.
class CloseDayScreen extends StatefulWidget {
  const CloseDayScreen({super.key});

  @override
  State<CloseDayScreen> createState() => _CloseDayScreenState();
}

class _CloseDayScreenState extends State<CloseDayScreen> {
  final DateTime _day = dayToClose(ShopClock.now());
  final _draft = CountDraft();
  final _staysField = TextEditingController();
  final _note = TextEditingController();
  final _scroll = ScrollController();
  late final _voice = NovaVoiceService();
  bool _spoke = false;

  /// What stays for tomorrow, once somebody has said it.
  double? _stays;

  /// Small notes to bring, once somebody has changed what was suggested.
  Set<int>? _bring;

  /// The day is closed already, and is counted once more.
  bool _again = false;
  bool _saving = false;

  /// Just closed here, until the list of closed days brings it.
  DayClosing? _done;

  @override
  void initState() {
    super.initState();
    loadDrawer(context);
    unawaited(
      AskedFor.instance.load(context.read<SettingsProvider>().companyId),
    );
    _draft.addListener(_redraw);
  }

  @override
  void dispose() {
    _draft.dispose();
    _staysField.dispose();
    _note.dispose();
    _scroll.dispose();
    if (_spoke) _voice.dispose();
    super.dispose();
  }

  void _redraw() {
    if (!mounted) return;
    setState(() {
      // Counted again, what was said about the old sum does not hold.
      if (_draft.counted == null) {
        _stays = null;
        _staysField.clear();
      }
    });
  }

  bool get _isToday => _day == ShopClock.today;

  Future<void> _close(_Evening e) async {
    if (_saving) return;
    setState(() => _saving = true);
    final user = context.read<AuthProvider>().currentUser;
    final by = user?.uid ?? '', byName = user?.name ?? '';
    final days = context.read<ShopDayProvider>();
    final counted = _draft.counted;
    final drawer = e.drawer;

    if ((e.shift, e.tally) case (
      final shift?,
      final tally?,
    ) when counted != null) {
      final shifts = context.read<RegisterSessionProvider>();
      final ok = await shifts.closeSession(
        session: shift,
        countedCash: counted,
        tally: tally,
        pad: _draft.pad,
        userId: by,
        userName: byName,
        notes: _draft.why,
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _saving = false);
        showErrorSnackBar(
          context,
          shifts.errorMessage ?? 'Could not close the shift.',
        );
        return;
      }
    }

    // Counted this evening already, and not a second time: that count stands.
    final before = counted == null ? e.saved : null;
    final closing = DayClosing(
      day: _day,
      closedAt: ShopClock.now(),
      closedBy: by,
      closedByName: byName,
      countedSince: before?.countedSince ?? drawer?.since,
      start: before?.start ?? drawer?.start,
      counted: before?.counted ?? counted,
      shouldBe: before?.shouldBe ?? (counted == null ? null : drawer?.shouldBe),
      stays: before?.stays ?? (counted == null ? null : _staysOf(e, counted)),
      lines:
          before?.lines ??
          (counted == null ? const [] : drawer?.lines ?? const []),
      pad: before?.pad ?? _draft.pad,
      notHere:
          before?.notHere ??
          [for (final m in drawer?.leftOut ?? const []) m.id],
      why: before?.why ?? _draft.why,
      sold: e.facts.sold,
      bills: e.facts.bills,
      onCredit: e.facts.onCredit,
      creditPeople: e.facts.creditPeople,
      ways: e.facts.ways,
      bring: _bringing(e).toList()..sort(),
      note: _note.text.trim().isEmpty ? e.saved?.note ?? '' : _note.text.trim(),
      earlier: [...?e.saved?.earlier, if (counted != null) ?e.saved?.asEarlier],
    );
    final ok = await days.closeDay(closing);
    if (!mounted) return;
    if (!ok) {
      setState(() => _saving = false);
      showErrorSnackBar(
        context,
        days.errorMessage ?? 'Could not close the day.',
      );
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (_scroll.hasClients && _scroll.offset > 0 && !reduceMotion(context)) {
      // The shutter is at the top, and it should be seen.
      await _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _again = false;
      _done = closing;
    });
  }

  /// What stays for tomorrow: what was said, or as much as last time.
  double? _staysOf(_Evening e, double counted) {
    if (_stays case final said?) return said > counted ? counted : said;
    final last = e.lastStays;
    return last != null && last > 0 && last <= counted ? last : null;
  }

  Set<int> _bringing(_Evening e) =>
      _bring ??
      notesToBring(
        _draft.pad,
        before: context.read<ShopDayProvider>().closings,
      ).toSet();

  Future<void> _send(DayClosing closing, String shop, String symbol) async {
    final language = await whatsAppLanguage(context);
    if (language == null || !mounted) return;
    final ok = await WhatsAppShare.shareText(
      phone: '',
      message: dayMessage(
        closing,
        shop: shop,
        symbol: symbol,
        hindi: language == WhatsAppShareLanguage.hinglish,
      ),
    );
    if (!ok && mounted) showErrorSnackBar(context, 'Could not open WhatsApp.');
  }

  /// In the language messages are written in.
  Future<void> _say(DayClosing closing, String shop) async {
    _spoke = true;
    final hindi =
        await chosenWhatsAppLanguage() == WhatsAppShareLanguage.hinglish;
    if (!mounted) return;
    final words = daySpoken(closing, shop: shop, hindi: hindi);
    await _voice.speak(
      words,
      speech: NovaSpeech(words, hindi ? 'hi-IN' : 'en-IN'),
    );
    if (!mounted) return;
    if (_voice.quiet case final quiet?) showInfoSnackBar(context, quiet.words);
  }

  void _leave() {
    final navigator = Navigator.of(context);
    navigator.canPop()
        ? navigator.pop()
        : navigator.pushReplacementNamed(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.manageRegisterSessions,
    featureName: 'Close the day',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final evening = _Evening.watch(context, _day, _draft);
    final symbol = Money.symbolOf(context);
    final shop = _shopName(context);
    final saved =
        _done ??
        (_again || !(evening.saved?.isClosed ?? false) ? null : evening.saved);
    // What the bills of the day say now, as in the Day book: a bill made after
    // closing, or goods that came back, would else stand above the card and not
    // on it.
    final facts = evening.facts;
    final closing = saved?.withFacts(
      sold: facts.sold,
      bills: facts.bills,
      onCredit: facts.onCredit,
      creditPeople: facts.creditPeople,
      ways: facts.ways,
    );
    final scene = _scene(context, evening, closing, shop, symbol);
    final parts = closing != null
        ? _closed(context, evening, closing, shop, symbol)
        : null;
    final asking = closing == null ? _counting(context, evening, symbol) : null;
    final more = closing == null
        ? _tomorrow(context, evening, symbol)
        : const <Widget>[];
    final credit = closing == null ? _credit(context, evening, symbol) : null;
    final button = closing != null
        ? null
        : ShimmerButton(
            key: const Key('pull-shutter'),
            height: 58,
            icon: Icons.south_rounded,
            label: 'Pull the shutter',
            onPressed: _saving ? null : () => _close(evening),
          );

    const gap = SizedBox(height: 12);
    return AppScreenScaffold(
      icon: Icons.nights_stay_rounded,
      title: 'Close the day',
      maxWidth: FormSides.widest,
      actions: [
        if (closing == null &&
            mayWriteCashOut(context.watch<AuthProvider>().currentUser))
          TextButton.icon(
            key: const Key('cash-out'),
            onPressed: () => showCashOut(context),
            icon: const Icon(Icons.north_east_rounded, size: 18),
            label: const Text('Cash out'),
          ),
      ],
      body: FormSides(
        controller: _scroll,
        main: [
          scene,
          if (credit != null) ...[gap, credit],
          if (more.isNotEmpty) ...[gap, ...more],
        ],
        side: [
          ...?asking,
          ...?parts,
          if (button != null) ...[const SizedBox(height: 16), button],
        ],
        narrow: [
          scene,
          gap,
          ...?asking,
          ...?parts,
          if (credit != null) ...[gap, credit],
          if (more.isNotEmpty) ...[gap, ...more],
          if (button != null) ...[const SizedBox(height: 16), button],
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  static String _shopName(BuildContext context) {
    final bills = context.select<BillingSettingsProvider, String>(
      (b) => b.settings.businessName,
    );
    return bills.trim().isNotEmpty
        ? bills.trim()
        : context.select<AuthProvider, String>(
            (a) => a.currentUser?.companyName ?? '',
          );
  }

  Widget _scene(
    BuildContext context,
    _Evening e,
    DayClosing? closing,
    String shop,
    String symbol,
  ) {
    const quiet = TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppTheme.sceneQuiet,
    );
    final facts = e.facts;
    final toys = <String>[
      for (final name in facts.goods.take(6)) ?ProductLook.named(name).toy,
    ];
    return RepaintBoundary(
      child: AnimatedContainer(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 600),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: closing == null ? AppTheme.peacock : AppTheme.peacockDeep,
          borderRadius: BorderRadius.circular(AppTheme.radiusCardXL),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    closing == null
                        ? '${_isToday ? 'Sold today' : 'Sold on ${AppDates.of('EEEE').format(_day)}'}, '
                              '${AppDates.of('d MMM').format(_day)}'
                        : 'Closed at ${AppDates.time.format(closing.closedAt!)}'
                              '${closing.closedByName.isEmpty ? '' : ' by ${closing.closedByName}'}',
                    style: quiet.copyWith(fontWeight: FontWeight.w600),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      Money.short(symbol, facts.sold.round()),
                      style: AppTheme.display(38, color: Colors.white),
                    ),
                  ),
                  Text(
                    [
                      switch (facts.bills) {
                        0 => 'No bills',
                        1 => '1 bill',
                        final n => '$n bills',
                      },
                      if (facts.onCredit > .5)
                        '${Money.short(symbol, facts.onCredit.round())} on credit',
                    ].join(' · '),
                    style: quiet,
                  ),
                ],
              ),
            ),
            ShopFront(
              name: shop,
              isClosed: closing != null,
              goods: toys,
              onPulled: _saving ? null : () => _close(e),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _counting(BuildContext context, _Evening e, String symbol) {
    if (e.shifts.length > 1 || e.shift == null && e.shifts.isNotEmpty) {
      return [_counters(context, e, symbol)];
    }
    final drawer = e.drawer;
    if (drawer == null) return const [];
    final counted = _draft.counted;
    final shouldBe = drawer.shouldBe;
    final gap = counted == null || shouldBe == null ? 0.0 : counted - shouldBe;
    return [
      if (e.waiting > 0) ...[
        Text(
          e.waiting == 1
              ? '1 bill is still to be sent. It is counted already.'
              : '${e.waiting} bills are still to be sent. They are counted '
                    'already.',
          style: TextStyle(
            fontSize: 13.5,
            height: 1.4,
            color: AppTheme.warning(context),
          ),
        ),
        const SizedBox(height: 10),
      ],
      if (!seesExpenses(FeatureVisibility.watch(context)) &&
          !context.watch<ShopDayProvider>().knowsWhatWasPaidOut) ...[
        // Said before the count: else somebody looks for the tea all evening.
        PosNotice(missingMoney(context) ?? ''),
        const SizedBox(height: 10),
      ],
      CashCount(
        draft: _draft,
        drawer: drawer,
        symbol: symbol,
        startLabel: e.startLabel,
        onLine: (line) => showMoneyLine(
          context,
          line,
          symbol: symbol,
          onNotHere: (move) => _draft.tell(move.id, isHere: false),
        ),
        below: GapCard(
          gap: gap,
          draft: _draft,
          drawer: drawer,
          symbol: symbol,
          reasons: counted == null
              ? const []
              : gapReasons(
                  gap: gap,
                  counted: counted,
                  drawer: drawer,
                  money: watchShopMoney(context, from: drawer.since),
                  symbol: symbol,
                  // Counted after midnight, it is still the evening before.
                  now: _isToday
                      ? ShopClock.now()
                      : _day.add(const Duration(hours: 23, minutes: 59)),
                  bills: context.watch<BillingProvider>().invoices,
                  expenses: context.watch<ExpenseProvider>().expenses,
                ),
        ),
      ),
      if (counted != null && counted > 0)
        _staysCard(context, e, counted, symbol),
    ];
  }

  /// A shop with cashiers: one line for each counter, and none is waited for.
  Widget _counters(BuildContext context, _Evening e, String symbol) =>
      GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Counters', style: Theme.of(context).textTheme.titleLarge),
            for (final shift in e.shifts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shift.registerName,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textPri(context),
                            ),
                          ),
                          Text(
                            shift.isOpen
                                ? 'Not counted yet'
                                : isRight(shift.variance)
                                ? 'Right'
                                : gapWords(symbol, shift.variance),
                            style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.textSec(context),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (shift.isOpen)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(72, 44),
                        ),
                        onPressed: () => Navigator.pushNamed(
                          context,
                          AppRoutes.registerSessionDetail,
                          arguments: shift.id,
                        ),
                        child: const Text('Count'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );

  Widget _staysCard(
    BuildContext context,
    _Evening e,
    double counted,
    String symbol,
  ) {
    final stays = _staysOf(e, counted);
    final home = stays == null ? 0.0 : counted - stays;
    void pick(double? value) {
      HapticFeedback.selectionClick();
      _staysField.clear();
      setState(() => _stays = value);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'How much stays for tomorrow?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sum in staysToOffer(counted, last: e.lastStays))
                  ChoiceChip(
                    label: Text(Money.short(symbol, sum)),
                    selected: stays == sum,
                    onSelected: (_) => pick(sum),
                  ),
                ChoiceChip(
                  label: const Text('All of it'),
                  selected: stays == null || stays == counted,
                  onSelected: (_) => pick(counted),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('stays'),
              controller: _staysField,
              inputFormatters: amountInput,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Another amount',
                prefixText: '$symbol ',
              ),
              onChanged: (text) => setState(() => _stays = readAmount(text)),
            ),
            if (home > .5)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  '${Money.short(symbol, home)} goes home.',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget? _credit(BuildContext context, _Evening e, String symbol) {
    final credit = e.facts.credit;
    if (credit.isEmpty) return null;
    const most = 5;
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _isToday ? 'On credit today' : 'On credit',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final bill in credit.take(most))
            _CreditRow(bill, symbol: symbol),
          if (credit.length > most)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'And ${credit.length - most} more',
                style: TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSec(context),
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _tomorrow(BuildContext context, _Evening e, String symbol) {
    final bring = _bringing(e);
    return [
      GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Bring small notes tomorrow?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final note in const [10, 20, 50])
                  FilterChip(
                    label: Text(Money.short(symbol, note)),
                    selected: bring.contains(note),
                    onSelected: (on) => setState(
                      () => _bring = on
                          ? {...bring, note}
                          : ({...bring}..remove(note)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('day-note'),
              controller: _note,
              inputFormatters: [LengthLimitingTextInputFormatter(80)],
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'One line about the day',
                hintText: e.saved?.note.isNotEmpty ?? false
                    ? e.saved!.note
                    : 'Rain, fair, wedding season',
              ),
            ),
          ],
        ),
      ),
      const AskedForCard(topGap: 12),
    ];
  }

  List<Widget> _closed(
    BuildContext context,
    _Evening e,
    DayClosing closing,
    String shop,
    String symbol,
  ) {
    final (after, sum) = soldAfter(closing, e.bills);
    final back = cameBackAfter(closing, e.bills);
    final since = [
      if (after > 0)
        '${after == 1 ? '1 bill' : '$after bills'} after closing, '
            '${Money.short(symbol, sum)}',
      if (back > 0)
        '${Money.short(symbol, back)} of goods came back after closing',
    ];
    final vis = FeatureVisibility.watch(context);
    return [
      DayCardPaper(
        day: AppDates.of('EEEE, d MMMM').format(closing.day),
        lines: dayCard(closing, symbol: symbol),
        isRight: closing.gap != null && isRight(closing.gap!),
      ),
      if (since.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
          child: Text(
            '${since.join('. ')}. It is in the next count.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
        ),
      const SizedBox(height: 14),
      ShimmerButton(
        key: const Key('day-send'),
        icon: Icons.send_rounded,
        label: 'Send on WhatsApp',
        onPressed: () => _send(closing, shop, symbol),
      ),
      const SizedBox(height: 10),
      Row(
        spacing: 10,
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('day-hear'),
              onPressed: () => unawaited(_say(closing, shop)),
              icon: const Icon(Icons.volume_up_rounded, size: 20),
              label: const Text('Hear it'),
            ),
          ),
          Expanded(
            child: OutlinedButton(
              key: const Key('day-done'),
              onPressed: _leave,
              child: const Text('Done'),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            onPressed: () => setState(() {
              _again = true;
              _done = null;
              _draft.again();
            }),
            child: const Text('Count again'),
          ),
          if (vis.has(AppPermissions.viewReports))
            TextButton(
              onPressed: () => showShareDay(
                context,
                range: ReportRange.days(_day, _day, now: ShopClock.now()),
              ),
              child: Text(
                vis.has(AppPermissions.viewCosts)
                    ? 'With profit, PDF or Excel'
                    : 'PDF or Excel',
              ),
            ),
        ],
      ),
    ];
  }
}

/// What the page is worked out from, read once for each time it is drawn.
class _Evening {
  const _Evening({
    required this.facts,
    required this.bills,
    required this.saved,
    required this.shifts,
    required this.shift,
    required this.tally,
    required this.drawer,
    required this.startLabel,
    required this.lastStays,
    required this.waiting,
  });

  factory _Evening.watch(BuildContext context, DateTime day, CountDraft draft) {
    final bills = watchShopBills(context);
    final days = context.watch<ShopDayProvider>();
    final next = DateTime(day.year, day.month, day.day + 1);
    // Shifts that are open, and those that were counted on this day. Without any
    // the shop is one that counts its drawer in the evening and has no shifts.
    final shifts = [
      for (final s in context.watch<RegisterSessionProvider>().sessions)
        if (s.isOpen ||
            !(s.closedAt ?? s.openedAt).isBefore(day) &&
                s.openedAt.isBefore(next))
          s,
    ];
    final open = [
      for (final s in shifts)
        if (s.isOpen) s,
    ];
    final shift = shifts.length == 1 && open.length == 1 ? open.single : null;
    final tally = shift == null
        ? null
        : watchTally(context, shift, told: draft.told);
    final last = days.lastCount;
    return _Evening(
      facts: DayFacts.of(
        day,
        bills: bills,
        money: watchShopMoney(context, from: day, until: next),
      ),
      bills: bills,
      saved: days.closingOf(day),
      shifts: shifts,
      shift: shift,
      tally: tally,
      drawer: shifts.isEmpty
          ? watchDrawer(context, startTyped: draft.start, told: draft.told)
          : tally?.drawer,
      startLabel: shift != null || last == null
          ? 'At the start'
          : 'Stayed on ${AppDates.of('EEEE').format(last.day)}',
      lastStays: days.closings
          .where((c) => c.stays != null && c.day != day)
          .firstOrNull
          ?.stays,
      waiting: watchWaitingBills(context),
    );
  }

  final DayFacts facts;
  final List<InvoiceModel> bills;

  /// The paper of this day, when there is one.
  final DayClosing? saved;
  final List<RegisterSessionModel> shifts;

  /// The one shift that is counted on this page.
  final RegisterSessionModel? shift;
  final RegisterTally? tally;
  final CashDrawer? drawer;
  final String startLabel;
  final double? lastStays;
  final int waiting;
}

class _CreditRow extends StatelessWidget {
  const _CreditRow(this.bill, {required this.symbol});

  final InvoiceModel bill;
  final String symbol;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    onTap: bill.hasTemporaryNumber
        ? null
        : () => Navigator.pushNamed(
            context,
            AppRoutes.invoiceDetail,
            arguments: bill.id,
          ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Text(
              bill.customerName.trim().isEmpty
                  ? bill.invoiceNumber
                  : bill.customerName.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14.5,
                color: AppTheme.textPri(context),
              ),
            ),
          ),
          const SizedBox(width: 12),
          RowAmount(
            Money.short(symbol, bill.outstanding),
            style: AppTheme.display(
              15.5,
              weight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
        ],
      ),
    ),
  );
}
