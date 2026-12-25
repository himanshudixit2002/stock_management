import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../utils/app_news.dart';
import '../../utils/dialogs.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import 'roster.dart';

/// Asks, and then takes somebody out of the shop. True when they are out.
Future<bool> showRemoveSheet(BuildContext context, Person person) async {
  final removed = await showSheet<Removal>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: Responsive.sheetConstraints(context),
    backgroundColor: Colors.transparent,
    builder: (_) => _RemoveSheet(person: person),
  );
  if (removed == null || !context.mounted) return removed != null;
  if (removed == Removal.codeStillOld) {
    AppNews.done('${person.name} is out');
    showInfoSnackBar(
      context,
      '${person.name} is out. The shop code is still the one they know. The '
      'owner can make a new one under "Your shops".',
      duration: const Duration(seconds: 10),
    );
  } else {
    showSuccessSnackBar(context, '${person.name} is out of the shop');
  }
  return true;
}

class _RemoveSheet extends StatefulWidget {
  const _RemoveSheet({required this.person});

  final Person person;

  @override
  State<_RemoveSheet> createState() => _RemoveSheetState();
}

class _RemoveSheetState extends State<_RemoveSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _remove() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = context.read<AuthProvider>();
    final person = widget.person;
    final removal = await auth.removeMember(
      uid: person.uid,
      name: person.name,
      email: person.email,
    );
    if (!mounted) return;
    if (removal == Removal.failed) {
      setState(() {
        _busy = false;
        _error = auth.errorMessage ?? 'That did not work. Try again.';
      });
      auth.clearError();
      return;
    }
    Navigator.pop(context, removal);
  }

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final name = person.name.isEmpty ? 'this person' : person.name;
    return SlideUpSheet(
      title: person.hasKey ? 'Take the key back?' : 'Remove $name?',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              [
                if (person.hasKey)
                  '$name’s key opens nothing any more.'
                else
                  '$name does not see the shop any more. Their account and '
                      'their other shops stay as they are.',
                if (person.isHere)
                  'If the app is open there, it closes now and says why.',
                'What they sold and wrote down stays in your books.',
              ].join(' '),
              style: TextStyle(
                fontSize: 15,
                height: 1.5,
                color: AppTheme.textPri(context),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Your shop code changes too, so the one they know lets nobody in. '
              'To take them back, give a new key.',
              style: TextStyle(
                fontSize: 14,
                height: 1.5,
                color: AppTheme.textSec(context),
              ),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(fontSize: 14, color: AppTheme.danger(context)),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : _remove,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.danger(context),
                      side: BorderSide(color: AppTheme.danger(context)),
                    ),
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(person.hasKey ? 'Take it back' : 'Remove'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
