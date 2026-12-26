import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../providers/brought_lists_provider.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/tied_bundle.dart';
import '../../../widgets/brand/toy_elephant.dart';

/// The goods go into the shop: the elephant rolls, and its crate fills with what
/// is really in. Taking a list back, the crate empties.
///
/// The same page when it has stopped, and when it is done.
class ListRunStep extends StatefulWidget {
  const ListRunStep({
    super.key,
    required this.run,
    required this.onCarryOn,
    required this.onDone,
    required this.onTakeBack,
    this.onSeeKhata,
    this.onlyChanges = false,
  });

  final ListRun run;
  final VoidCallback onCarryOn;

  /// "See my products"
  final VoidCallback onDone;
  final VoidCallback onTakeBack;

  /// "See who owes", after a list of people with old balances.
  final VoidCallback? onSeeKhata;

  /// It was a file of ours, with things the shop has.
  final bool onlyChanges;

  @override
  State<ListRunStep> createState() => _ListRunStepState();
}

class _ListRunStepState extends State<ListRunStep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _count = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..addListener(() => setState(() {}));
  late double _from = widget.run.done.toDouble();

  ListRun get _run => widget.run;

  /// What the page says is in: it catches up with what is really in, and is
  /// never ahead of it.
  int get _shown =>
      (_from + (_run.done - _from) * Curves.easeOut.transform(_count.value))
          .floor();

  @override
  void didUpdateWidget(ListRunStep old) {
    super.didUpdateWidget(old);
    if (_run.done == old.run.done) return;
    _from = old.run.done > _run.done ? 0 : _shownOf(old.run);
    if (reduceMotion(context)) {
      _count.value = 1;
    } else {
      _count.forward(from: 0);
    }
  }

  double _shownOf(ListRun run) =>
      _from + (run.done - _from) * Curves.easeOut.transform(_count.value);

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  /// One toy in the crate for each sixth that is in.
  List<String> get _goods {
    final toys = _run.toys.isEmpty
        ? const ['box', 'cartons', 'box', 'parcel', 'box', 'cartons']
        : _run.toys;
    if (_run.all == 0) return const [];
    final share = (_run.isBack ? _run.all - _shown : _shown) / _run.all;
    return toys.take((share * toys.length).ceil()).toList();
  }

  @override
  Widget build(BuildContext context) {
    final over = _run.isOver;
    final stopped = _run.error.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          height: 236,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppTheme.peacock,
            borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          ),
          child: Stack(
            children: [
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 34,
                child: ColoredBox(color: AppTheme.sceneFloor),
              ),
              Positioned.fill(
                bottom: 18,
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: ToyElephant(
                    width: 190,
                    load: ElephantLoad.crate,
                    goods: _goods,
                    rolled: _run.all == 0 ? 0 : _shown / _run.all * 1.6,
                    happy: over,
                  ),
                ),
              ),
              if (over)
                Positioned(
                  left: 18,
                  bottom: 20,
                  child: TiedBundle(
                    width: 64,
                    tied: !_run.isBack,
                    ties: !_run.isBack,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Semantics(
          liveRegion: true,
          child: Text(
            _headline(over, stopped),
            textAlign: TextAlign.center,
            style: AppTheme.display(
              28,
              height: 1.18,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _below(over, stopped),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            height: 1.45,
            color: stopped
                ? AppTheme.warning(context)
                : AppTheme.textSec(context),
          ),
        ),
        for (final note in _notes(over))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              note,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppTheme.textSec(context),
              ),
            ),
          ),
        const SizedBox(height: 26),
        if (stopped)
          ShimmerButton(
            label: !_run.isBack
                ? 'Carry on'
                : _run.isRates
                ? 'Go on putting them back'
                : 'Go on taking it back',
            onPressed: widget.onCarryOn,
          )
        else if (over) ...[
          if (widget.onSeeKhata case final see?) ...[
            ShimmerButton(label: 'See who owes', onPressed: see),
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                onPressed: widget.onDone,
                child: const Text('Done'),
              ),
            ),
          ] else
            ShimmerButton(
              label: _run.isPeople || _run.isRates ? 'Done' : 'See my products',
              onPressed: widget.onDone,
            ),
          if (!_run.isBack && _run.list != null) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: widget.onTakeBack,
              child: const Text('Take it back'),
            ),
          ],
        ],
      ],
    );
  }

  String _things(int n) => _run.isPeople
      ? n == 1
            ? '1 person'
            : '$n people'
      : n == 1
      ? '1 product'
      : '$n products';

  String _headline(bool over, bool stopped) {
    if (!over) {
      return _run.isBack
          ? '$_shown of ${_run.all} looked at'
          : '$_shown of ${_run.all}';
    }
    final o = _run.outcome!;
    if (_run.isBack) {
      return _run.isRates ? 'The old prices are back' : 'The list is out again';
    }
    final all = o.made + o.changed + o.same;
    if (widget.onlyChanges) {
      return o.made > 0
          ? 'The changes are in your shop'
          : '${_things(all)} ${all == 1 ? 'is' : 'are'} changed';
    }
    return all == 1 && !_run.isPeople
        ? 'It is in your shop'
        : '${_things(all)} ${all == 1 ? 'is' : 'are'} in your shop';
  }

  String _below(bool over, bool stopped) {
    if (stopped) {
      return _run.done > 0 ? '${_run.error} ${_run.done} are in.' : _run.error;
    }
    if (!over) {
      return _run.isBack
          ? _run.isRates
                ? 'What was changed since stays.'
                : _run.isPeople
                ? 'Money that came since stays.'
                : 'What was sold since stays true.'
          : 'You can go on with something else. It does not stop.';
    }
    final o = _run.outcome!;
    if (_run.isBack) {
      return [
        if (o.removed > 0)
          o.removed == 1
              ? '1 new one went out'
              : '${o.removed} new ones went out',
        if (o.putBack > 0)
          o.putBack == 1 ? '1 is as before' : '${o.putBack} are as before',
      ].join(', ').ifEmpty('Nothing had to be changed.');
    }
    final seconds = _run.took.inSeconds;
    return seconds < 1
        ? 'It took less than a second.'
        : seconds < 90
        ? 'It took $seconds ${seconds == 1 ? 'second' : 'seconds'}.'
        : 'It took ${(seconds / 60).round()} minutes.';
  }

  List<String> _notes(bool over) {
    final o = _run.outcome;
    if (!over || o == null) return const [];
    String names(List<String> all) => [
      ...all.take(4),
      if (all.length > 4) '${all.length - 4} more',
    ].join(', ');
    return [
      if (_run.isPeople && !_run.isBack && o.stayed.isNotEmpty)
        'Their old balance could not be written, so look at their khata: '
            '${names(o.stayed)}.',
      if (_run.isPeople && _run.isBack && o.stayed.isNotEmpty)
        'Money came since, so their khata stays: ${names(o.stayed)}.',
      if (o.needed.isNotEmpty)
        'A bill or something else has their name by now, so they stay in your '
            'shop: ${names(o.needed)}.',
      if (!_run.isPeople && _run.isBack && o.stayed.isNotEmpty)
        _run.isRates
            ? 'Changed again since, and that stays: ${names(o.stayed)}.'
            : 'Sold or changed since, so what is left of them stays: '
                  '${names(o.stayed)}.',
      if (o.keptAside.isNotEmpty)
        'Kept aside for somebody, so more of them had to stay: '
            '${names(o.keptAside)}.',
      if (o.gone > 0)
        o.gone == 1
            ? 'One was deleted in the meantime and was left out.'
            : '${o.gone} were deleted in the meantime and were left out.',
    ];
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
