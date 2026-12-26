import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../providers/auth_provider.dart';
import '../../providers/place_work.dart';
import '../../providers/settings_provider.dart';
import '../../services/place_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../utils/place_names.dart';
import 'place_sheets.dart';

/// Another name for a place, closing it, and opening it again: what the page
/// says about each, and the way back.
class PlaceActions {
  PlaceActions(this.context)
    : _settings = context.read<SettingsProvider>(),
      _work = context.read<PlaceWork>(),
      _userId = context.read<AuthProvider>().currentUser?.uid ?? '',
      _userName = context.read<AuthProvider>().currentUser?.name ?? '';

  final BuildContext context;
  final SettingsProvider _settings;
  final PlaceWork _work;
  final String _userId;
  final String _userName;

  /// The goods go along, so it takes both rights.
  static bool allowed(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    return user != null &&
        user.hasPermission(AppPermissions.manageCompanySettings) &&
        user.hasPermission(AppPermissions.transfer);
  }

  /// Gives back the place to go on with.
  Future<String?> rename(String place) async {
    final now = await renamePlace(context, place);
    if (now == null) return null;
    if (_isClosed(place)) return _closed(place, now);
    _say('$place is called $now now.', () => _renameBack(now, place));
    unawaited(_goOn());
    return now;
  }

  Future<String?> close(String place) async {
    final to = await closePlace(context, place);
    return to == null ? null : _closed(place, to);
  }

  /// A place that was closed some time ago. Its goods do not walk back by
  /// themselves, so that is asked.
  Future<void> openAgain(ClosedPlace place) async {
    final goods = place.pieces > 0
        ? await askGoodsBack(context, place.name, PlaceNames.now.of(place.to))
        : false;
    if (goods != null) await _open(place.name, goods: goods);
  }

  bool _isClosed(String place) =>
      _settings.closedPlaces.any((closed) => closed.name == place);

  String _closed(String place, String to) {
    final pieces = _settings.closedPlaces
        .where((closed) => closed.name == place)
        .firstOrNull
        ?.pieces;
    _say(
      pieces == null || pieces == 0
          ? '$place is closed.'
          : '$place is closed. ${piecesSaid(pieces)} '
                '${pieces == 1 ? 'is' : 'are'} in $to now.',
      () => _open(place),
    );
    unawaited(_goOn());
    return to;
  }

  Future<void> _renameBack(String now, String before) async {
    final ok = await _settings.renameLocation(
      now,
      before,
      userId: _userId,
      userName: _userName,
    );
    if (!ok) return _failed();
    unawaited(_goOn());
  }

  Future<void> _open(String place, {bool goods = true}) async {
    // What was closed a moment ago is still being written: that stops, and what
    // did not come to it yet is in its old place already.
    await _work.stop();
    if (!goods && _work.isNeeded) {
      await _goOn();
      if (_work.left > 0) return _failed('Try again when there is internet.');
    }
    final ok = await _settings.openPlaceAgain(
      place,
      goods: goods,
      userId: _userId,
      userName: _userName,
    );
    if (!ok) return _failed();
    final back = await _goOn();
    if (!context.mounted) return;
    showSuccessSnackBar(context, switch (back) {
      _ when !goods => '$place is open again.',
      null => '$place is open again. Its goods are on their way back.',
      (:final stayed, :final pieces, goods: _) when stayed > 0 =>
        '$place is open again with ${piecesSaid(pieces)}. Some were sold '
            'meanwhile.',
      _ => '$place is open again, with all that was in it.',
    });
  }

  Future<PlaceMoved?> _goOn() =>
      _work.run(userId: _userId, userName: _userName);

  void _say(String words, VoidCallback back) {
    if (context.mounted) showUndoSnackBar(context, words, back);
  }

  void _failed([String? why]) {
    if (!context.mounted) return;
    showErrorSnackBar(
      context,
      why ?? _settings.errorMessage ?? 'Could not save. Try again.',
    );
  }

  /// "Shop 2, closed today. Its goods are in Main Store."
  static String closedSaid(ClosedPlace place) {
    final day = switch (AppDates.daysUntil(place.at)) {
      0 => 'today',
      -1 => 'yesterday',
      _ => 'on ${AppDates.of('d MMM y').format(place.at)}',
    };
    return place.pieces == 0
        ? 'Closed $day.'
        : 'Closed $day. Its goods are in ${PlaceNames.now.of(place.to)}.';
  }
}
