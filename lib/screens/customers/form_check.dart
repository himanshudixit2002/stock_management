import 'package:flutter/material.dart';

export '../../widgets/form_sides.dart' show checkForm;

/// Lets go of what a sheet was typed into, once the sheet is gone.
///
/// Not when it closes: it is still on its way down then, with its fields.
class DisposeWith extends StatefulWidget {
  const DisposeWith({super.key, required this.these, required this.child});

  final List<ChangeNotifier> these;
  final Widget child;

  @override
  State<DisposeWith> createState() => _DisposeWithState();
}

class _DisposeWithState extends State<DisposeWith> {
  @override
  void dispose() {
    for (final one in widget.these) {
      one.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
