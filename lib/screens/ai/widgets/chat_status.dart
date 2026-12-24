import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import '../../../models/nova_step.dart';
import '../../../utils/date_formats.dart';
import 'nova_orb.dart';

/// What Nova is doing right now, one line per real step.
///
/// While it works, every step is listed with the count that came out of it.
/// Once the answer starts arriving below ([answering]) it folds to the current
/// line, so the thinking never competes with the thing it was for.
class ChatStatusIndicator extends StatelessWidget {
  const ChatStatusIndicator({
    super.key,
    this.steps = const [],
    this.answering = false,
  });

  /// Steps reported by the backend, oldest first.
  final List<NovaStep> steps;
  final bool answering;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final current = steps.isEmpty ? null : steps.last;
    final listed = answering ? const <NovaStep>[] : steps;
    final title = answering && current != null ? current.label : 'Thinking…';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.spacingSM),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const NovaOrb(size: 22, mood: NovaMood.thinking, showAura: false),
              const SizedBox(width: AppTheme.spacingSM),
              Flexible(
                child: _Shimmer(
                  enabled: !reduce,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: AppTheme.textSec(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          // Read out as one changing line; a screen reader should not be handed
          // the whole list again on every step.
          if (current != null)
            Semantics(
              liveRegion: true,
              label: [current.label, ?current.detail].join(', '),
              child: const SizedBox(width: 1, height: 0),
            ),
          AnimatedSize(
            duration: reduce ? Duration.zero : kSlideTransitionDuration,
            curve: kEntranceCurve,
            alignment: Alignment.topLeft,
            child: listed.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: AppTheme.spacingSM),
                    child: ExcludeSemantics(
                      child: NovaStepList(steps: listed, animate: !reduce),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// How a finished answer was reached: one line, opening to the steps.
///
/// Renders nothing when [trace] is empty — never invents reasoning steps.
class ChatThoughtTrace extends StatefulWidget {
  const ChatThoughtTrace({
    super.key,
    required this.trace,
    this.answeredBy,
    this.latencyMs,
  });

  final List<Map<String, dynamic>> trace;
  final String? answeredBy;
  final int? latencyMs;

  @override
  State<ChatThoughtTrace> createState() => _ChatThoughtTraceState();
}

class _ChatThoughtTraceState extends State<ChatThoughtTrace> {
  bool _expanded = false;

  String get _latency {
    final ms = widget.latencyMs;
    if (ms == null || ms < 0) return '';
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  (String, IconData) get _mode => switch (widget.answeredBy) {
    'cache' => ('Cached', Icons.bolt_rounded),
    'deterministic' => ('Instant', Icons.bolt_rounded),
    'pending' => ('Checked', Icons.verified_outlined),
    'llm' => ('Thought about it', Icons.lightbulb_rounded),
    _ => ('Steps', Icons.timeline_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final steps = NovaStep.listFrom(widget.trace);
    if (steps.isEmpty) return const SizedBox.shrink();

    final (label, icon) = _mode;
    final summary = [
      label,
      if (_latency.isNotEmpty) _latency,
      '${steps.length} ${steps.length == 1 ? 'step' : 'steps'}',
    ].join(' · ');
    final reduce = reduceMotion(context);
    final ink = AppTheme.textSec(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          expanded: _expanded,
          label: '$summary. ${_expanded ? 'Hide' : 'Show'} how Nova answered',
          child: InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(AppTheme.radiusSM),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: NovaStepList.gutter,
                      child: Icon(icon, size: 15, color: ink),
                    ),
                    Flexible(
                      child: Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: ink,
                              fontFeatures: AppTheme.tabular,
                            ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: reduce ? Duration.zero : kHoverDuration,
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: ink,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: reduce ? Duration.zero : kSlideTransitionDuration,
          curve: kEntranceCurve,
          alignment: Alignment.topLeft,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
                  child: NovaStepList(steps: steps),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// The steps themselves, joined by a line down the side.
class NovaStepList extends StatelessWidget {
  const NovaStepList({super.key, required this.steps, this.animate = false});

  /// Width of the icon column, so headers above can line up with it.
  static const double gutter = 22;

  final List<NovaStep> steps;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < steps.length; i++)
          _Entrance(
            key: ValueKey(steps[i].id),
            enabled: animate,
            child: _StepRow(step: steps[i], isLast: i == steps.length - 1),
          ),
      ],
    );
  }
}

IconData _iconFor(String? kind) => switch (kind) {
  'data' => Icons.inventory_2_outlined,
  'route' => Icons.psychology_alt_outlined,
  'plan' => Icons.call_split_rounded,
  'link' => Icons.hub_outlined,
  'filter' => Icons.filter_alt_outlined,
  'compute' => Icons.calculate_outlined,
  'lookup' || 'instant' || 'tool' => Icons.manage_search_rounded,
  'think' => Icons.lightbulb_outline_rounded,
  'verify' => Icons.fact_check_outlined,
  'visual' => Icons.bar_chart_rounded,
  'cache' => Icons.bolt_rounded,
  'preview' => Icons.rule_rounded,
  'execute' => Icons.done_all_rounded,
  'fallback' => Icons.info_outline_rounded,
  _ => Icons.check_rounded,
};

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.isLast});

  final NovaStep step;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ms = step.ms;
    final detail = [
      ?step.detail,
      if (ms != null && ms >= 100) '${(ms / 1000).toStringAsFixed(1)}s',
    ].join(' · ');

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: NovaStepList.gutter,
            child: Column(
              children: [
                const SizedBox(height: 2),
                SizedBox.square(
                  dimension: 15,
                  child: step.active
                      ? Padding(
                          padding: const EdgeInsets.all(1.5),
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            // A still arc is the reduced-motion form.
                            value: reduceMotion(context) ? 0.7 : null,
                            color: AppTheme.primary(context),
                          ),
                        )
                      : Icon(
                          _iconFor(step.kind),
                          size: 15,
                          color: step.kind == 'fallback'
                              ? AppTheme.warning(context)
                              : AppTheme.primaryText(context),
                        ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: AppTheme.dividerStrongC(context),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: 4, bottom: isLast ? 0 : 10),
              // The result sits beside its step where there is room and drops
              // under it where there is not.
              child: Wrap(
                spacing: 8,
                runSpacing: 1,
                children: [
                  Text(
                    step.label,
                    style: text.bodySmall?.copyWith(
                      color: AppTheme.textPri(context),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: text.bodySmall?.copyWith(
                        color: AppTheme.textTer(context),
                        fontFeatures: AppTheme.tabular,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "From 3 products · 2 batches, as of 8:41 pm": what an answer rests on.
class ChatEvidenceLine extends StatelessWidget {
  const ChatEvidenceLine({super.key, required this.evidence});

  final Map<String, dynamic> evidence;

  static const _singular = {
    'products': 'product',
    'batches': 'batch',
    'invoices': 'invoice',
    'customers': 'customer',
  };

  @override
  Widget build(BuildContext context) {
    final raw = evidence['records'];
    final counted = [
      if (raw is List)
        for (final r in raw.whereType<Map>())
          if (r['count'] is num && (r['count'] as num) > 0)
            '${r['count']} ${r['count'] == 1 ? _singular[r['kind']] ?? r['kind'] : r['kind']}',
    ];
    if (counted.isEmpty) return const SizedBox.shrink();
    final asOf = DateTime.tryParse(evidence['as_of']?.toString() ?? '');
    final when = asOf == null
        ? ''
        : ', as of ${AppDates.time.format(asOf.toLocal())}';

    return Padding(
      padding: const EdgeInsets.only(top: AppTheme.spacingSM),
      child: Text(
        'From ${counted.join(' · ')}$when',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: AppTheme.textTer(context),
          fontFeatures: AppTheme.tabular,
        ),
      ),
    );
  }
}

/// Fades a step in as it is reached.
class _Entrance extends StatelessWidget {
  const _Entrance({super.key, required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: kSlideTransitionDuration,
      curve: kEntranceCurve,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 6 * (1 - t)),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// A soft highlight travelling across the text while work is under way.
class _Shimmer extends StatefulWidget {
  const _Shimmer({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<_Shimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _sweep.repeat();
  }

  @override
  void didUpdateWidget(_Shimmer old) {
    super.didUpdateWidget(old);
    if (widget.enabled == old.enabled) return;
    widget.enabled ? _sweep.repeat() : _sweep.stop();
  }

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final base = AppTheme.textSec(context);
    final light = AppTheme.primary(context);
    return AnimatedBuilder(
      animation: _sweep,
      child: widget.child,
      builder: (context, child) {
        final at = _sweep.value * 2 - 0.5;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: [base, light, base],
            stops: [
              (at - 0.25).clamp(0.0, 1.0),
              at.clamp(0.0, 1.0),
              (at + 0.25).clamp(0.0, 1.0),
            ],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }
}
