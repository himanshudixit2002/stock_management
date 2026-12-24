import 'package:flutter/material.dart';

/// Whether all of [form] is filled in right. If not, the first wrong field
/// comes into view.
///
/// The button that saves is at the end of a long page. Without this, somebody
/// who left out the name pressed it and nothing seemed to happen.
bool checkForm(GlobalKey<FormState> form) {
  final wrong = form.currentState!.validateGranularly();
  if (wrong.isEmpty) return true;
  Scrollable.ensureVisible(
    wrong.first.context,
    duration: const Duration(milliseconds: 280),
    alignment: 0.12,
  );
  return false;
}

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
