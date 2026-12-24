import 'package:flutter/widgets.dart';

/// Runs [action] once, right after the page it stands in is first drawn.
///
/// For pages that load their own list. Two of them left that to pull-to-refresh
/// and so said "nothing yet" for ever: an empty page cannot be pulled.
class OnOpen extends StatefulWidget {
  const OnOpen({super.key, required this.action, required this.child});

  final void Function(BuildContext context) action;
  final Widget child;

  @override
  State<OnOpen> createState() => _OnOpenState();
}

class _OnOpenState extends State<OnOpen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.action(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
