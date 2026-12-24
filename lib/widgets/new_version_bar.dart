import 'package:flutter/material.dart';

import '../config/theme.dart';
import '../utils/web_device.dart';

/// Web only: says a newer release is on this computer. It starts by itself the
/// next time the app is opened; this is for a counter that stays open all day.
///
/// Never by itself while somebody is working: starting it loads the page again.
class NewVersionBar extends StatefulWidget {
  const NewVersionBar({super.key});

  @override
  State<NewVersionBar> createState() => _NewVersionBarState();
}

class _NewVersionBarState extends State<NewVersionBar> {
  static bool _later = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        WebDevice.newVersionReady,
        WebDevice.closeOtherTabs,
      ]),
      builder: (context, _) {
        if (!WebDevice.newVersionReady.value || _later) {
          return const SizedBox.shrink();
        }
        final color = AppTheme.primary(context);
        return Material(
          color: color.withValues(alpha: 0.12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 8, 2),
            child: Row(
              children: [
                Icon(Icons.system_update_alt_rounded, size: 18, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    WebDevice.closeOtherTabs.value
                        ? 'Close the other tabs of this app first. Then press '
                              'Update.'
                        : 'A new version is ready.',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() => _later = true),
                  child: const Text('Later'),
                ),
                TextButton(
                  onPressed: WebDevice.useNewVersion,
                  child: const Text('Update'),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
