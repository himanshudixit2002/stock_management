import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/feature_visibility.dart';
import '../config/theme.dart';
import '../services/day_end.dart';
import '../services/evening_call.dart';
import '../utils/date_formats.dart';
import '../utils/dialogs.dart';
import '../utils/shop_bills.dart';
import '../utils/shop_clock.dart';
import '../providers/billing_provider.dart';
import 'app_list_row.dart';
import 'glass_panel.dart';

/// Whether this person can have the message at all: it ends with "Close the day?".
bool hasEveningMessage(FeatureVisibility vis) =>
    vis.allowsId('closeDay') && vis.isOpen('eveningMessage');

String _clock(int minute) =>
    AppDates.time.format(DateTime(2026, 1, 1, minute ~/ 60, minute % 60));

/// When the shop closes, to the next quarter of an hour: learned from its bills.
int _usual(BuildContext context) {
  final from = closingFrom(readShopBills(context), now: ShopClock.now()) + 30;
  return (from / 15).ceil() * 15 % (24 * 60);
}

Future<void> _choose(BuildContext context, int minute) async {
  final chosen = await showTimePicker(
    context: context,
    helpText: 'When shall I tell you?',
    initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
  );
  if (chosen == null || !context.mounted) return;
  await _set(context, chosen.hour * 60 + chosen.minute);
}

Future<void> _set(BuildContext context, int? minute) async {
  final may = await EveningCall.instance.set(minute);
  if (!context.mounted || may) return;
  showInfoSnackBar(
    context,
    'Android does not let me show messages. Allow it in the settings of your '
    'phone.',
  );
}

/// The evening message in the settings: on or off, and its time.
class EveningCallRow extends StatelessWidget {
  const EveningCallRow({super.key});

  @override
  Widget build(BuildContext context) {
    unawaited(EveningCall.instance.load());
    return ListenableBuilder(
      listenable: EveningCall.instance,
      builder: (context, _) {
        final at = EveningCall.instance.minute;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSwitchRow(
              icon: Icons.nights_stay_rounded,
              title: 'Message in the evening',
              subtitle:
                  'Once, when the shop closes: what came in today, and '
                  '"Close the day?"',
              value: at != null,
              onChanged: (on) async {
                await _set(context, on ? _usual(context) : null);
                return true;
              },
            ),
            if (at != null)
              AppListRow(
                key: const Key('evening-time'),
                icon: Icons.schedule_rounded,
                title: 'At ${_clock(at)}',
                subtitle: 'Tap to choose another time',
                onTap: () => _choose(context, at),
              ),
          ],
        );
      },
    );
  }
}

/// Asked once, right after somebody closed the day: that is when they know whether
/// they would have forgotten it.
class EveningCallOffer extends StatelessWidget {
  const EveningCallOffer({super.key});

  @override
  Widget build(BuildContext context) {
    final call = EveningCall.instance;
    if (!call.isSupported ||
        !hasEveningMessage(FeatureVisibility.watch(context))) {
      return const SizedBox.shrink();
    }
    unawaited(call.load());
    // The bills say when this shop closes.
    context.watch<BillingProvider>();
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        if (!call.isRead || call.wasAsked) return const SizedBox.shrink();
        final at = _usual(context);
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: GlassPanel(
            useContentVariant: true,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Shall I remind you each evening?',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'One message at ${_clock(at)}, with what came in. You can change '
                  'the time in Settings.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => _set(context, null),
                      child: const Text('No, thanks'),
                    ),
                    TextButton(
                      key: const Key('evening-yes'),
                      onPressed: () => _set(context, at),
                      child: const Text('Yes, please'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
