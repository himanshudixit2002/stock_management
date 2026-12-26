import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../config/feature_visibility.dart';
import '../../providers/notification_provider.dart';
import '../../services/evening_call.dart';
import '../../services/local_notification_service.dart';
import '../../services/notification_engine.dart';
import '../../services/notification_prefs.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/evening_call_row.dart';
import '../settings/settings_focus.dart';
import '../settings/settings_page_shell.dart';

/// Per-device notification preferences.
///
/// Device-local by design: whether this phone buzzes is a personal choice, so
/// two staff sharing a workspace do not overwrite each other.
class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key, this.focusId});

  /// Group to scroll to and flash, when arrived at from settings search.
  final String? focusId;

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState extends State<NotificationSettingsScreen>
    with SettingsFocusMixin {
  bool _systemPermitted = true;
  bool _checkedPermission = false;
  bool _resolvedFocus = false;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  static (IconData, Color) _lookOf(String type) => switch (type) {
    AlertType.outOfStock => (Icons.error_rounded, AppTheme.dangerColor),
    AlertType.lowStock => (Icons.trending_down_rounded, AppTheme.warningColor),
    AlertType.batchExpiring => (
      Icons.hourglass_bottom_rounded,
      AppTheme.indigoColor,
    ),
    AlertType.batchExpired => (Icons.event_busy_rounded, AppTheme.pinkColor),
    AlertType.invoiceOverdue => (
      Icons.receipt_long_rounded,
      AppTheme.successColor,
    ),
    AlertType.purchaseOrderOverdue => (
      Icons.local_shipping_rounded,
      AppTheme.infoColor,
    ),
    _ => (Icons.notifications_rounded, AppTheme.primaryColor),
  };

  Future<void> _checkPermission() async {
    final service = LocalNotificationService.instance;
    if (!service.isSupported) {
      setState(() => _checkedPermission = true);
      return;
    }
    // Reflects the OS switch, which is separate from the in-app one and can be
    // turned off in Android settings behind the app's back.
    final granted = await service.ensurePermission();
    if (!mounted) return;
    setState(() {
      _systemPermitted = granted;
      _checkedPermission = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_resolvedFocus) {
      _resolvedFocus = true;
      focusAfterLayout(widget.focusId ?? settingsAnchorOf(context));
    }
    final provider = context.watch<NotificationProvider>();
    final prefs = provider.prefs;
    final trayAvailable = LocalNotificationService.instance.isSupported;
    final vis = FeatureVisibility.watch(context);
    // The alerts can be switched off in super admin, and the evening message with them or
    // not.
    final alerts = vis.isOpen('alerts');
    final evening = hasEveningMessage(vis);

    return AppScreenScaffold(
      icon: Icons.tune_rounded,
      title: 'Alerts',
      subtitle: 'Only for this device',
      constrainWidth: false,
      maxWidth: settingsWidth,
      body: SettingsPageBody(
        children: [
          // Nothing leads here then, but an old address can.
          if (!alerts && !(trayAvailable && evening))
            const SettingsNote(text: 'The alerts are switched off for now.'),
          SettingsColumns(
            children: [
              if (trayAvailable && (alerts || evening))
                KeyedSubtree(
                  key: keyFor('notifications.delivery'),
                  child: SettingsGroup(
                    title: 'On this phone',
                    subtitle: alerts
                        ? 'I look a few times a day, when you open the app. You '
                              'always find the alerts under the bell, too.'
                        : null,
                    children: [
                      if (alerts)
                        AppSwitchRow(
                          icon: Icons.phonelink_ring_rounded,
                          title: 'Phone alerts',
                          subtitle: 'They show at the top of the screen',
                          value: prefs.systemEnabled,
                          onChanged: (v) async {
                            await provider.updatePrefs(
                              prefs.copyWith(systemEnabled: v),
                            );
                            return true;
                          },
                        ),
                      if (evening) const EveningCallRow(),
                      if (_checkedPermission &&
                          (prefs.systemEnabled ||
                              EveningCall.instance.minute != null) &&
                          !_systemPermitted)
                        _PermissionNotice(onRetry: _checkPermission),
                    ],
                  ),
                ),
              if (alerts)
                KeyedSubtree(
                  key: keyFor('notifications.types'),
                  child: SettingsGroup(
                    title: 'Alert me about',
                    subtitle: prefs.enabledTypes.isEmpty
                        ? 'All alerts are off, so nothing new will show.'
                        : null,
                    children: [
                      // Only kinds this member can act on: "Overdue invoices" was
                      // listed with billing switched off.
                      for (final type in AlertType.all)
                        if (provider.isTypeRelevant(type))
                          AppSwitchRow(
                            icon: _lookOf(type).$1,
                            accent: _lookOf(type).$2,
                            title: AlertType.label(type),
                            subtitle: AlertType.description(type),
                            value: prefs.isEnabled(type),
                            onChanged: (v) async {
                              final next = Set<String>.from(prefs.enabledTypes);
                              if (v) {
                                next.add(type);
                              } else {
                                next.remove(type);
                              }
                              await provider.updatePrefs(
                                prefs.copyWith(enabledTypes: next),
                              );
                              return true;
                            },
                          ),
                    ],
                  ),
                ),
              if (alerts && vis.isOpen('expiryAlerts'))
                KeyedSubtree(
                  key: keyFor('notifications.expiry'),
                  child: SettingsGroup(
                    title: 'How early to warn about expiry',
                    subtitle: 'So there is time to sell it.',
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final days in NotificationPrefs.expiryDayOptions)
                            ChoiceChip(
                              label: Text('$days days'),
                              selected: prefs.expiryWarningDays == days,
                              onSelected: (_) => provider.updatePrefs(
                                prefs.copyWith(expiryWarningDays: days),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PermissionNotice extends StatelessWidget {
  const _PermissionNotice({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.well(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.notifications_off_rounded,
            size: 18,
            color: AppTheme.warning(context),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Android is blocking notifications',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Turn them on for SmartShelfKart in your phone Settings > Apps > '
                  'Notifications. You still see alerts inside the app.',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSec(context),
                  ),
                ),
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 44),
                  ),
                  child: const Text('Check again'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
