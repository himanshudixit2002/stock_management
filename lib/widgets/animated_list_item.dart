import 'dart:async';

import 'package:flutter/material.dart';

import '../config/motion.dart';

class AnimatedListItem extends StatefulWidget {
  final int index;
  final Widget child;
  final Duration duration;
  final Duration staggerDelay;

  const AnimatedListItem({
    super.key,
    required this.index,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
    this.staggerDelay = kStaggerInterval,
  });

  /// Skip animation overhead for items likely below the initial fold so deep
  /// scrolls never allocate controllers/timers or flash blank gaps.
  static const int maxAnimatedIndex = 7;

  @override
  State<AnimatedListItem> createState() => _AnimatedListItemState();
}

class _AnimatedListItemState extends State<AnimatedListItem>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Animation<double>? _opacity;
  Animation<Offset>? _slide;
  Timer? _delayTimer;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    if (widget.index > AnimatedListItem.maxAnimatedIndex ||
        reduceMotion(context)) {
      return;
    }

    final controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    final curved = CurvedAnimation(
      parent: controller,
      curve: Curves.easeOutCubic,
    );
    _controller = controller;
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.04),
      end: Offset.zero,
    ).animate(curved);

    final delay = widget.staggerDelay * widget.index;
    final cappedDelay = delay > kStaggerMaxDelay ? kStaggerMaxDelay : delay;
    if (cappedDelay == Duration.zero) {
      controller.forward();
    } else {
      _delayTimer = Timer(cappedDelay, () {
        if (mounted) controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = _opacity;
    final slide = _slide;
    if (opacity == null || slide == null || reduceMotion(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: opacity,
      child: SlideTransition(position: slide, child: widget.child),
    );
  }
}
