import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/place_work.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/place_names.dart';
import 'place_actions.dart';

class _Card extends StatelessWidget {
  const _Card({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: AppTheme.card(context),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      side: BorderSide(color: AppTheme.glassBorderCont(context)),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(children: children),
    ),
  );
}

/// How far the goods of a big shop are written anew, with a way to stop that and
/// to go on. Shows itself only when there is something to wait for.
class PlaceWorkCard extends StatelessWidget {
  const PlaceWorkCard({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsets padding;

  /// So few are done before anybody has read it.
  static const _few = 80;

  @override
  Widget build(BuildContext context) {
    final work = context.watch<PlaceWork>();
    final settings = context.watch<SettingsProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final progress = work.progress;
    final left = work.left;
    final runs = work.isRunning;
    final back = settings.placeComesBack?.place;
    if (user == null ||
        (runs ? (progress?.$2 ?? 0) < _few : left == 0 && back == null) ||
        !settings.isInitialized) {
      return const SizedBox.shrink();
    }
    final many = NumberFormat.decimalPattern('en_IN');
    return Padding(
      padding: padding,
      child: _Card(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (progress) {
                    (final done, final all) when runs =>
                      '${many.format(done)} of ${many.format(all)} products '
                          '${back == null ? 'written over' : 'are back in $back'}',
                    _ when back != null =>
                      'Some products are not back in $back yet',
                    _ =>
                      left == 1
                          ? '1 product still has the old name of its place'
                          : '${many.format(left)} products still have the old '
                                'name of their place',
                  },
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  runs
                      ? 'You can go on working.'
                      : work.isRefused
                      ? 'All numbers are right. '
                            '${context.read<AuthProvider>().askOwner} to open '
                            'the app: it goes on there by itself.'
                      : 'All numbers are right. It goes on by itself when the '
                            'app is opened again.',
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppTheme.textSec(context),
                  ),
                ),
                if (progress case (final done, final all) when runs) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: all == 0 ? 0 : done / all,
                      minHeight: 6,
                      color: AppTheme.primary(context),
                      backgroundColor: AppTheme.well(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (runs || !work.isRefused)
            TextButton(
              key: Key(runs ? 'place-work-stop' : 'place-work-go-on'),
              onPressed: () => unawaited(
                runs
                    ? work.stop()
                    : work.run(userId: user.uid, userName: user.name),
              ),
              child: Text(runs ? 'Stop' : 'Go on'),
            ),
        ],
      ),
    );
  }
}

/// A place that was closed: since when, where its goods are, and the way to open
/// it again.
class ClosedPlaceView extends StatelessWidget {
  const ClosedPlaceView({super.key, required this.place, required this.onOpen});

  final ClosedPlace place;

  /// Null for somebody who may not open it.
  final VoidCallback? onOpen;

  /// Those that stand on the street with their shutter down. One in which nothing
  /// lay is soon forgotten.
  static List<ClosedPlace> toShow(SettingsProvider settings) => [
    for (final place in settings.closedPlaces)
      if (place.pieces > 0 || AppDates.daysUntil(place.at) > -7) place,
  ];

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        place.name,
        style: AppTheme.display(22, color: AppTheme.textPri(context)),
      ),
      const SizedBox(height: 3),
      Text(
        PlaceActions.closedSaid(place),
        style: TextStyle(
          fontSize: 14.5,
          height: 1.35,
          color: AppTheme.textSec(context),
        ),
      ),
      const SizedBox(height: 8),
      if (onOpen != null)
        OutlinedButton(
          key: const Key('open-again'),
          onPressed: onOpen,
          child: const Text('Open it again'),
        )
      else
        Text(
          '${context.watch<AuthProvider>().askOwner} to open it again.',
          style: TextStyle(fontSize: 13.5, color: AppTheme.textSec(context)),
        ),
    ],
  );
}
