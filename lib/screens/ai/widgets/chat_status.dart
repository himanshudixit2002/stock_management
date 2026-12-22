import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';
import 'nova_orb.dart';

/// Shows what Nova is actually doing from the backend's `status` stream.
///
/// Only renders frames received from the backend (falling back to a neutral
/// `'Thinking…'` line when none arrive), paired with the living thinking orb.
class ChatStatusIndicator extends StatelessWidget {
  const ChatStatusIndicator({super.key, this.steps = const []});

  /// Backend status lines, oldest first.
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final done = steps.length > 1
        ? steps.sublist(0, steps.length - 1)
        : const <String>[];
    final current = steps.isEmpty ? null : steps.last;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTheme.spacingSM),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.spacingMD,
          vertical: AppTheme.spacingSM + 2,
        ),
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          border: Border.all(
            color: AppTheme.primary(context).withValues(alpha: 0.22),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final step in done)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _StepRow(
                  label: step,
                  icon: Icons.check_rounded,
                  color: AppTheme.success(context),
                  muted: true,
                ),
              ),
            _ActiveStep(label: current),
          ],
        ),
      ),
    );
  }
}

/// Collapsible trace of real execution steps reported by the backend.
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

  String _formatLatency(int? ms) {
    if (ms == null || ms < 0) return '';
    if (ms < 1000) return '${ms}ms';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  (String, IconData) _modeMeta(String? answeredBy) {
    return switch (answeredBy) {
      'cache' => ('Cached', Icons.bolt_rounded),
      'deterministic' => ('Instant', Icons.bolt_rounded),
      'pending' => ('Verified', Icons.verified_outlined),
      'llm' => ('Reasoned', Icons.auto_awesome_rounded),
      _ => ('Steps', Icons.timeline_rounded),
    };
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.trace
        .where((e) => (e['step']?.toString() ?? '').trim().isNotEmpty)
        .toList();
    if (steps.isEmpty) return const SizedBox.shrink();

    final (modeLabel, modeIcon) = _modeMeta(widget.answeredBy);
    final latency = _formatLatency(widget.latencyMs);
    final countText = '${steps.length} ${steps.length == 1 ? 'step' : 'steps'}';
    final summary = [
      modeLabel,
      if (latency.isNotEmpty) latency,
      countText,
    ].join(' · ');
    final reduce = reduceMotion(context);
    final accent = AppTheme.primaryText(context);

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
            borderRadius: BorderRadius.circular(AppTheme.radiusPill),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: 1,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.tint(context, AppTheme.primary(context)),
                      borderRadius: BorderRadius.circular(AppTheme.radiusPill),
                      border: Border.all(
                        color: AppTheme.primary(
                          context,
                        ).withValues(alpha: 0.2),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(modeIcon, size: 13, color: accent),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: AppTheme.tabular,
                                ),
                          ),
                        ),
                        const SizedBox(width: 3),
                        Icon(
                          _expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: accent,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: reduce
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topLeft,
          child: !_expanded
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 8),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.surface(context),
                      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                      border: Border.all(color: AppTheme.dividerC(context)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < steps.length; i++)
                          _TraceRow(
                            step: steps[i]['step']?.toString() ?? '',
                            detail: steps[i]['detail']?.toString(),
                            isLast: i == steps.length - 1,
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class _TraceRow extends StatelessWidget {
  const _TraceRow({required this.step, this.detail, required this.isLast});

  final String step;
  final String? detail;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final success = AppTheme.success(context);
    final line = AppTheme.dividerC(context);

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 3),
                Icon(Icons.check_circle_rounded, size: 13, color: success),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: line,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    step,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppTheme.textPri(context),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (detail != null && detail!.trim().isNotEmpty)
                    Text(
                      detail!,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: AppTheme.textTer(context),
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

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.label,
    required this.icon,
    required this.color,
    this.muted = false,
  });

  final String label;
  final IconData icon;
  final Color color;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 20, child: Icon(icon, size: 14, color: color)),
        const SizedBox(width: AppTheme.spacingSM),
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: muted
                  ? AppTheme.textTer(context)
                  : AppTheme.textSec(context),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActiveStep extends StatelessWidget {
  const _ActiveStep({required this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const NovaOrb(size: 20, mood: NovaMood.thinking, showAura: false),
        const SizedBox(width: AppTheme.spacingSM),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: AnimatedSwitcher(
              duration: reduce
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              child: Align(
                key: ValueKey(label ?? ''),
                alignment: Alignment.centerLeft,
                child: Text(
                  label ?? 'Thinking…',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppTheme.textSec(context),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
