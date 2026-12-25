import 'package:flutter/material.dart';

import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import '../auth/widgets/auth_frame.dart';

/// Asks the owner for their own password before a key is made that opens what is
/// only theirs. A helper could have found the phone lying open. Null when they
/// changed their mind.
Future<String?> askOwnPassword(
  BuildContext context, {
  required String why,
  String button = 'Make the key',
}) => showSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: Responsive.sheetConstraints(context),
  backgroundColor: Colors.transparent,
  builder: (_) => _OwnPasswordSheet(why: why, button: button),
);

class _OwnPasswordSheet extends StatefulWidget {
  const _OwnPasswordSheet({required this.why, required this.button});

  final String why;
  final String button;

  @override
  State<_OwnPasswordSheet> createState() => _OwnPasswordSheetState();
}

class _OwnPasswordSheetState extends State<_OwnPasswordSheet> {
  final _password = TextEditingController();
  bool _shown = false;
  bool _missing = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  void _done() {
    if (_password.text.isEmpty) return setState(() => _missing = true);
    Navigator.pop(context, _password.text);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SlideUpSheet(
      title: 'Is it you?',
      subtitle: widget.why,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _password,
              autofocus: true,
              obscureText: !_shown,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _done(),
              decoration: InputDecoration(
                labelText: 'Your own password',
                helperText: 'The one you sign in with',
                errorText: _missing ? 'Type your password' : null,
                suffixIcon: PasswordEye(
                  shown: _shown,
                  onPressed: () => setState(() => _shown = !_shown),
                ),
              ),
            ),
            const SizedBox(height: 18),
            ShimmerButton(label: widget.button, onPressed: _done),
          ],
        ),
      ),
    ),
  );
}
