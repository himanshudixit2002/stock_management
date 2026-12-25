import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/theme.dart';
import '../../providers/customer_provider.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata.dart';
import '../../utils/khata_words.dart';
import '../../utils/owe_round.dart';
import '../../utils/responsive.dart';
import '../animations.dart';
import '../brand/toy_block.dart';
import '../brand/toy_elephant.dart';
import '../show_sheet.dart';
import 'khata_data.dart';
import 'khata_remind.dart';
import 'take_money_sheet.dart';

/// Whom an [Owed] is, with the number they have today.
KhataParty partyOfOwed(BuildContext context, Owed owed) {
  final customer = context.read<CustomerProvider>().getCustomerById(
    owed.partyId,
  );
  return customer != null
      ? KhataParty.ofCustomer(customer)
      : KhataParty(
          // A name that was only typed on a bill has no record.
          id: owed.bills.any((b) => b.partyId.isNotEmpty) || owed.khata != null
              ? owed.partyId
              : '',
          name: owed.name,
          phone: owed.phone,
        );
}

/// Goes through [people] one after the other: the chat opens with the words
/// ready, and when one comes back the next one is there.
Future<void> showRound(BuildContext context, List<RoundRow> people) async {
  final hour = DateTime.now().hour;
  if (hour >= 21 || hour < 8) {
    final go = await showConfirmDialog(
      context,
      title: 'It is late',
      message: 'Messages about money now may wake people.',
      confirmLabel: 'Start now',
      cancelLabel: 'Tomorrow',
      icon: Icons.bedtime_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!go || !context.mounted) return;
  }
  await showSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (_) => KhataRound(people: people),
  );
}

enum _Did { asked, named, paid, skipped }

class KhataRound extends StatefulWidget {
  const KhataRound({super.key, required this.people});

  /// As they stood when the round began. The order must not change under the
  /// thumb because somebody was asked.
  final List<RoundRow> people;

  @override
  State<KhataRound> createState() => _KhataRoundState();
}

class _KhataRoundState extends State<KhataRound> {
  int _at = 0;
  bool _busy = false;
  final _did = <int, _Did>{};
  double _paid = 0;
  final _train = ScrollController();

  bool get _over => _at >= widget.people.length;

  @override
  void dispose() {
    _train.dispose();
    super.dispose();
  }

  void _next(_Did did) {
    HapticFeedback.selectionClick();
    setState(() {
      _did[_at] = did;
      _at++;
    });
    if (!_train.hasClients) return;
    final to = (_at * 42.0 - 60).clamp(0.0, _train.position.maxScrollExtent);
    reduceMotion(context)
        ? _train.jumpTo(to)
        : unawaited(
            _train.animateTo(
              to,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
            ),
          );
  }

  Future<void> _do(Future<_Did?> Function() act) async {
    if (_busy) return;
    setState(() => _busy = true);
    final did = await act();
    if (!mounted) return;
    setState(() => _busy = false);
    if (did != null) _next(did);
  }

  @override
  Widget build(BuildContext context) => SlideUpSheet(
    title: _over ? null : '${_at + 1} of ${widget.people.length}',
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_over) ...[_road(context), const SizedBox(height: 14)],
          AnimatedSwitcher(
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            switchInCurve: Curves.easeOutCubic,
            // The one before is gone at once: two amounts on one place cannot be
            // read.
            switchOutCurve: const Threshold(1),
            transitionBuilder: (child, t) => SlideTransition(
              position: Tween(
                begin: const Offset(.18, 0),
                end: Offset.zero,
              ).animate(t),
              child: FadeTransition(opacity: t, child: child),
            ),
            layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
            child: KeyedSubtree(
              key: ValueKey(_at),
              child: _over
                  ? _end(context)
                  : _person(context, widget.people[_at]),
            ),
          ),
        ],
      ),
    ),
  );

  /// The elephant pulls everybody's letter along a rope. Whoever is done has a
  /// tick.
  Widget _road(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: 52,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ToyElephant(width: 56, rolled: _at * .6),
          Expanded(
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 12,
                  child: Container(
                    height: 2,
                    color: AppTheme.dividerStrongC(context),
                  ),
                ),
                ListView.separated(
                  controller: _train,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                  itemCount: widget.people.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (context, i) => _Wagon(
                    name: widget.people[i].owed.name,
                    isHere: i == _at,
                    isDone: _did[i] != null && _did[i] != _Did.skipped,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _person(BuildContext context, RoundRow row) {
    final symbol = Money.symbolOf(context);
    final party = partyOfOwed(context, row.owed);
    // What they owe now: part of it may have been paid a moment ago.
    final owed = oweBook(context).of(row.owed.partyId);
    final last = row.owed.bills.lastOrNull;
    final goods = last == null ? '' : whatWasIn(last);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          header: true,
          child: Text(
            row.owed.name.isEmpty ? 'No name' : row.owed.name,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(22, color: AppTheme.textPri(context)),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              Money.short(symbol, owed),
              style: AppTheme.display(40, color: AppTheme.textPri(context)),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          roundWords(row),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.4,
            fontWeight: FontWeight.w600,
            color: row.late > 0
                ? AppTheme.danger(context)
                : AppTheme.textSec(context),
          ),
        ),
        if (goods.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Last: $goods, ${shortDay(last!.invoiceDate)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTheme.textTer(context),
              ),
            ),
          ),
        const SizedBox(height: 16),
        ShimmerButton(
          key: const Key('round-ask'),
          label: 'Ask on WhatsApp',
          icon: Icons.chat_rounded,
          onPressed: _busy
              ? null
              : () => _do(
                  () async =>
                      await remindParty(context, party, owed, sure: true)
                      ? _Did.asked
                      : null,
                ),
        ),
        if (party.phone.trim().isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'No number is written down. Choose the chat yourself.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 4,
          children: [
            _small(
              'They said a day',
              () async => await askPromise(context, party) ? _Did.named : null,
            ),
            if (KhataRights.of(context).take)
              _small('They paid', () async {
                final slip = await showTakeMoney(
                  context,
                  party,
                  first: party.id.isEmpty ? row.owed.bills.first.id : '',
                );
                if (slip == null) return null;
                _paid += slip.amount;
                return _Did.paid;
              }),
            _small('Not today', () async => _Did.skipped),
          ],
        ),
      ],
    );
  }

  Widget _small(String label, Future<_Did?> Function() act) => TextButton(
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    onPressed: _busy ? null : () => _do(act),
    child: Text(label),
  );

  Widget _end(BuildContext context) {
    int many(_Did did) => _did.values.where((d) => d == did).length;
    final asked = many(_Did.asked);
    final named = many(_Did.named);
    final paid = many(_Did.paid);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        const Center(child: ToyElephant(width: 132, happy: true)),
        const SizedBox(height: 8),
        Text(
          'That was everybody',
          textAlign: TextAlign.center,
          style: AppTheme.display(22, color: AppTheme.textPri(context)),
        ),
        const SizedBox(height: 6),
        Text(
          [
            if (paid > 0)
              '${Money.short(Money.symbolOf(context), _paid)} from $paid',
            if (asked > 0) '$asked asked',
            if (named > 0) '$named said a day',
          ].join(', ').ifEmpty('Nobody was asked today.'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: 18),
        ShimmerButton(
          key: const Key('round-done'),
          label: 'Done',
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

class _Wagon extends StatelessWidget {
  const _Wagon({
    required this.name,
    required this.isHere,
    required this.isDone,
  });

  final String name;
  final bool isHere;
  final bool isDone;

  @override
  Widget build(BuildContext context) => AnimatedScale(
    scale: isHere ? 1.12 : .92,
    duration: reduceMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 220),
    child: Opacity(
      opacity: isHere || isDone ? 1 : .55,
      child: isDone
          ? const ToyBlock(
              icon: Icons.check_rounded,
              color: AppTheme.leaf,
              size: 34,
            )
          : LetterBlock(name, size: 34),
    ),
  );
}

/// `They said today`, `12 days late`, `40 days old. Asked on Friday`.
String roundWords(RoundRow row, {DateTime? now}) {
  final khata = row.khata;
  final since = row.owed.ageWords(now: now);
  return switch (row.turn) {
    RoundTurn.promised => 'They said ${dayWord(khata!.promisedOn!, now: now)}',
    RoundTurn.later => 'They said ${dayWord(khata!.promisedOn!, now: now)}',
    RoundTurn.asked => '$since. Asked ${dayWord(khata!.askedAt!, now: now)}',
    RoundTurn.ask when khata?.askedAt != null =>
      '$since. Asked ${dayWord(khata!.askedAt!, now: now)}',
    RoundTurn.ask => since,
  };
}
