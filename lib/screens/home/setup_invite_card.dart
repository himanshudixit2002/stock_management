import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../config/routes.dart';
import '../../providers/settings_provider.dart';
import '../../widgets/brand/nova_says.dart';

/// Offers to fit the app to the business, on workspaces that have not said
/// what they do: ones created before setup existed, or whose owner skipped it.
///
/// Goes away once setup is done, or for good on this device when closed; it
/// stays available from All features and Settings.
class SetupInviteCard extends StatefulWidget {
  const SetupInviteCard({super.key, this.bottomGap = 0});

  /// Space below the card, applied only when it shows.
  final double bottomGap;

  @override
  State<SetupInviteCard> createState() => _SetupInviteCardState();
}

class _SetupInviteCardState extends State<SetupInviteCard> {
  /// Null until the saved choice has been read.
  bool? _closed;
  String _companyId = '';

  static String _key(String companyId) => 'setup_invite_closed_$companyId';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final companyId = Provider.of<SettingsProvider>(context).companyId;
    if (companyId == _companyId) return;
    _companyId = companyId;
    _closed = null;
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted || companyId != _companyId) return;
      setState(() => _closed = prefs.getBool(_key(companyId)) ?? false);
    });
  }

  Future<void> _close() async {
    setState(() => _closed = true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key(_companyId), true);
  }

  @override
  Widget build(BuildContext context) {
    final ready = context.select<SettingsProvider, bool>(
      (s) => s.isInitialized && s.errorMessage == null,
    );
    if (!ready || _closed != false) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: widget.bottomGap),
      child: NovaSays(
        title: 'Make this app fit your shop',
        text:
            'Tell me what you sell. I will show what you need and hide the '
            'rest.',
        onClose: _close,
        action: ElevatedButton(
          onPressed: () => Navigator.pushNamed(context, AppRoutes.onboarding),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 20),
          ),
          child: const Text('Set it up for me'),
        ),
      ),
    );
  }
}
