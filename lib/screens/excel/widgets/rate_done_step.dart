import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../providers/brought_lists_provider.dart';
import '../../../widgets/animations.dart';
import 'list_shelf.dart' show StandingGood;

/// The prices of a supplier are written down: the tags on the shelf turn over to
/// the new price, and the paper ones can be printed.
class RateDoneStep extends StatelessWidget {
  const RateDoneStep({
    super.key,
    required this.run,
    required this.onDone,
    this.onLabels,
    this.onTakeBack,
  });

  final ListRun run;
  final VoidCallback onDone;

  /// Null where nobody prints labels.
  final VoidCallback? onLabels;
  final VoidCallback? onTakeBack;

  @override
  Widget build(BuildContext context) {
    final rates = run.rates!;
    // The last thing that ran may be the new goods.
    final fresh = run.isRates ? 0 : run.outcome?.made ?? 0;
    final prices = rates.costs.changed.values
        .where((f) => f.containsKey('costPrice'))
        .length;
    final old = rates.oldTags.length;
    final selling = rates.newSelling;
    final waiting = rates.waiting;
    final quiet = TextStyle(
      fontSize: 16,
      height: 1.45,
      color: AppTheme.textSec(context),
    );
    String many(int n, String one, String more) => n == 1 ? one : '$n $more';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (run.tags.isNotEmpty) ...[
          _Tags(run.tags),
          const SizedBox(height: 24),
        ],
        Semantics(
          liveRegion: true,
          child: Text(
            'The prices of ${rates.supplier} are in your shop',
            textAlign: TextAlign.center,
            style: AppTheme.display(
              26,
              height: 1.18,
              color: AppTheme.textPri(context),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          [
            if (prices > 0)
              many(
                prices,
                'One thing has a new buying price.',
                'things have a new buying price.',
              ),
            if (selling > 0)
              many(
                selling,
                'One has a new selling price.',
                'have a new selling price.',
              ),
            if (fresh > 0)
              many(
                fresh,
                'One new product is there, with nothing in stock yet.',
                'new products are there, with nothing in stock yet.',
              ),
            'Your stock is as it was.',
          ].join(' '),
          textAlign: TextAlign.center,
          style: quiet,
        ),
        if (waiting > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${many(waiting, 'One waits', 'wait')} until the old packs are '
              'sold. We ask you then.',
              textAlign: TextAlign.center,
              style: quiet,
            ),
          ),
        const SizedBox(height: 26),
        if (old > 0 && onLabels != null) ...[
          Text(
            old == 1
                ? 'One price tag on the shelf is old. Print a new one?'
                : '$old price tags on the shelf are old. Print new ones?',
            textAlign: TextAlign.center,
            style: quiet.copyWith(
              fontWeight: FontWeight.w700,
              color: AppTheme.textPri(context),
            ),
          ),
          const SizedBox(height: 12),
          ShimmerButton(
            key: const Key('rates-labels'),
            label: old == 1 ? 'Print the new tag' : 'Print $old new tags',
            icon: Icons.local_offer_rounded,
            onPressed: onLabels,
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            child: OutlinedButton(onPressed: onDone, child: const Text('Done')),
          ),
        ] else
          ShimmerButton(label: 'Done', onPressed: onDone),
        if (onTakeBack != null) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: onTakeBack,
            child: const Text('Put the old prices back'),
          ),
        ],
      ],
    );
  }
}

/// A few of the things on their board. The tags under them turn over, one after
/// the other.
class _Tags extends StatelessWidget {
  const _Tags(this.tags);

  final List<NewTag> tags;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
      final across = math.min(
        tags.length,
        math.max(2, box.maxWidth ~/ (96 * scale)),
      );
      return Container(
        height: 156 + 18 * scale,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: AppTheme.peacock,
          borderRadius: BorderRadius.circular(AppTheme.radiusXL),
        ),
        child: Column(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final tag in tags.take(across))
                    StandingGood(tag.look, scale: 1.25),
                ],
              ),
            ),
            Container(height: 7, color: AppTheme.peacockLit),
            Container(
              height: 48 + 18 * scale,
              color: AppTheme.peacockDeep,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final (i, tag) in tags.take(across).indexed)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _TurningTag(
                          key: ValueKey(i),
                          tag,
                          wait: Duration(milliseconds: 250 + i * 140),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _TurningTag extends StatefulWidget {
  const _TurningTag(this.tag, {super.key, required this.wait});

  final NewTag tag;
  final Duration wait;

  @override
  State<_TurningTag> createState() => _TurningTagState();
}

class _TurningTagState extends State<_TurningTag>
    with SingleTickerProviderStateMixin {
  static const _turn = Duration(milliseconds: 420);
  late final AnimationController _at = AnimationController(
    vsync: this,
    duration: widget.wait + _turn,
  );
  late final Animation<double> _half = CurvedAnimation(
    parent: _at,
    curve: Interval(
      widget.wait.inMilliseconds / _at.duration!.inMilliseconds,
      1,
      curve: Curves.easeInOut,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_at.value > 0) return;
    reduceMotion(context) ? _at.value = 1 : _at.forward();
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '${widget.tag.before}, now ${widget.tag.after}',
    excludeSemantics: true,
    child: AnimatedBuilder(
      animation: _half,
      builder: (context, _) {
        final t = _half.value;
        final isNew = t >= .5;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, .004)
            ..rotateX((isNew ? t - 1 : t) * math.pi),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 7, 12, 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(9),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                isNew ? widget.tag.after : widget.tag.before,
                style: AppTheme.display(
                  18,
                  weight: FontWeight.w700,
                  color: isNew ? AppTheme.toyInk : AppTheme.textTertiary,
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
