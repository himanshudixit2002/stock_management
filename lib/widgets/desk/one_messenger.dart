import 'package:flutter/material.dart';

/// Hands every message on to the page around it.
///
/// A record beside its list, and Nova, are pages of their own next to another
/// one. The messenger of the app shows a message on each of them, so "Saved" stood
/// there twice. One of their own would take the message along when they close.
class OneMessenger extends ScaffoldMessenger {
  const OneMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _OneMessengerState();
}

class _OneMessengerState extends ScaffoldMessengerState {
  /// Kept, as "Undo" can come when the pane is closed already.
  late ScaffoldMessengerState _app;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = ScaffoldMessenger.of(context);
  }

  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) => _app.showSnackBar(
    snackBar,
    snackBarAnimationStyle: snackBarAnimationStyle,
  );

  @override
  void hideCurrentSnackBar({
    SnackBarClosedReason reason = SnackBarClosedReason.hide,
  }) => _app.hideCurrentSnackBar(reason: reason);

  @override
  void removeCurrentSnackBar({
    SnackBarClosedReason reason = SnackBarClosedReason.remove,
  }) => _app.removeCurrentSnackBar(reason: reason);

  @override
  void clearSnackBars() => _app.clearSnackBars();
}
