import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/promo_config_model.dart';
import '../../providers/promo_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/responsive.dart';
import 'console_widgets.dart';

/// Edits the founding-member offer shown on the signed-out screens.
///
/// The counter is advisory — nothing counts signups atomically — so the
/// "claimed" figure is synced from the live company count on demand rather
/// than incremented at registration. The dialog says so, because copy that
/// implied a hard cutoff would be a claim the system cannot keep.
Future<bool> showPromoEditor(BuildContext context, PromoConfig current) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _PromoEditorDialog(current: current),
  );
  return result ?? false;
}

class _PromoEditorDialog extends StatefulWidget {
  const _PromoEditorDialog({required this.current});

  final PromoConfig current;

  @override
  State<_PromoEditorDialog> createState() => _PromoEditorDialogState();
}

class _PromoEditorDialogState extends State<_PromoEditorDialog> {
  late bool _enabled = widget.current.enabled;
  late final TextEditingController _headline = TextEditingController(
    text: widget.current.headline,
  );
  late final TextEditingController _subtext = TextEditingController(
    text: widget.current.subtext,
  );
  late final TextEditingController _fullHeadline = TextEditingController(
    text: widget.current.fullHeadline,
  );
  late final TextEditingController _fullSubtext = TextEditingController(
    text: widget.current.fullSubtext,
  );
  late final TextEditingController _cap = TextEditingController(
    text: widget.current.capCount.toString(),
  );
  late final TextEditingController _claimed = TextEditingController(
    text: widget.current.claimedCount.toString(),
  );

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _headline.dispose();
    _subtext.dispose();
    _fullHeadline.dispose();
    _fullSubtext.dispose();
    _cap.dispose();
    _claimed.dispose();
    super.dispose();
  }

  /// Fills the claimed count from the live company total.
  ///
  /// This is what keeps the number honest without a Cloud Function: one
  /// company is one signup, and the console already has the list.
  void _syncClaimed() {
    final count = context.read<SuperAdminProvider>().companies.length;
    _claimed.text = count.toString();
    setState(() {});
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final config = widget.current.copyWith(
      enabled: _enabled,
      headline: _headline.text.trim(),
      subtext: _subtext.text.trim(),
      fullHeadline: _fullHeadline.text.trim(),
      fullSubtext: _fullSubtext.text.trim(),
      capCount: int.tryParse(_cap.text.trim()) ?? widget.current.capCount,
      claimedCount: int.tryParse(_claimed.text.trim()) ?? 0,
    );
    final ok = await context.read<PromoProvider>().save(config);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error =
            'Could not save the offer. Check the internet, and that you are '
            'allowed to change it.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12);
    return ConsoleEditor(
      title: 'Sign-up offer',
      saveLabel: 'Save offer',
      onSave: _save,
      saving: _saving,
      error: _error,
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _enabled,
          onChanged: _saving ? null : (v) => setState(() => _enabled = v),
          title: const Text('Show it to new people'),
          subtitle: const Text(
            'On the pages to sign up and to sign in. When it is off, nobody '
            'sees it.',
          ),
        ),
        gap,
        _words(_headline, label: 'Headline'),
        gap,
        _words(_subtext, label: 'Text', lines: 3),
        const ConsoleEditorPart('When all places are taken'),
        _words(_fullHeadline, label: 'Headline then'),
        gap,
        _words(_fullSubtext, label: 'Text then', lines: 2),
        const ConsoleEditorPart(
          'Places',
          hint:
              'They are only a guide. Nothing counts the sign-ups one by one, '
              'and every new company gets the MAX plan. When all places are '
              'taken, only the words change and not what people get. So do not '
              'promise that the offer ends.',
        ),
        ResponsiveFormRow(
          stackedSpacing: 12,
          children: [
            _count(_cap, label: 'All places'),
            _count(_claimed, label: 'Taken'),
          ],
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _saving ? null : _syncClaimed,
            icon: const Icon(Icons.sync_rounded, size: 20),
            label: const Text('Take the number of companies'),
          ),
        ),
      ],
    );
  }

  Widget _words(
    TextEditingController controller, {
    required String label,
    int lines = 1,
  }) => TextField(
    controller: controller,
    enabled: !_saving,
    maxLines: lines,
    decoration: InputDecoration(labelText: label),
  );

  Widget _count(TextEditingController controller, {required String label}) =>
      TextField(
        controller: controller,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: label),
      );
}
