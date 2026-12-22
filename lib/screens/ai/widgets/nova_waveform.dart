import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../config/motion.dart';
import '../../../config/theme.dart';

/// Compact reactive audio waveform bars for listening and speaking states.
class NovaWaveform extends StatefulWidget {
  const NovaWaveform({
    super.key,
    this.active = true,
    this.soundLevel = 0.4,
    this.barCount = 9,
    this.height = 24,
    this.barWidth = 3.2,
    this.spacing = 3.5,
    this.color,
  });

  final bool active;
  final double soundLevel;
  final int barCount;
  final double height;
  final double barWidth;
  final double spacing;
  final Color? color;

  @override
  State<NovaWaveform> createState() => _NovaWaveformState();
}

class _NovaWaveformState extends State<NovaWaveform>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  );

  bool _running = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NovaWaveform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    final shouldRun = widget.active && !reduceMotion(context);
    if (shouldRun && !_running) {
      _controller.repeat();
      _running = true;
    } else if (!shouldRun && _running) {
      _controller.stop();
      _running = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final barColor = widget.color ?? AppTheme.primary(context);
    final level = reduce ? 0.55 : widget.soundLevel.clamp(0.15, 1.0);
    final mid = (widget.barCount - 1) / 2;

    return ExcludeSemantics(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value * 2 * math.pi;
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: List.generate(widget.barCount, (i) {
                final edgeFade = 1.0 - ((i - mid).abs() / (mid + 1)) * 0.55;
                final wave = widget.active && !reduce
                    ? 0.3 + 0.7 * (0.5 + 0.5 * math.sin(t * 2 + i * 0.75))
                    : 0.45;
                final barH = (widget.height * wave * level * edgeFade).clamp(
                  widget.barWidth,
                  widget.height,
                );
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: widget.spacing / 2),
                  child: Container(
                    width: widget.barWidth,
                    height: barH,
                    decoration: BoxDecoration(
                      color: barColor.withValues(alpha: 0.45 + 0.55 * edgeFade),
                      borderRadius: BorderRadius.circular(widget.barWidth),
                    ),
                  ),
                );
              }),
            );
          },
        ),
      ),
    );
  }
}
