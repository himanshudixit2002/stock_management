import 'package:flutter/widgets.dart';

/// Stands around a sheet or a dialog with text fields, and throws their
/// [controllers] away when it has really gone.
///
/// The answer is there as soon as a button is pressed. The sheet is still on
/// its way out then and draws its fields, so they must not lose their
/// controllers at that moment.
class SheetFields extends StatefulWidget {
  const SheetFields({
    super.key,
    required this.controllers,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<SheetFields> createState() => _SheetFieldsState();
}

class _SheetFieldsState extends State<SheetFields> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
