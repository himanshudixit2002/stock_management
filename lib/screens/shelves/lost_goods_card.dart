import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/place_service.dart';
import '../../utils/dialogs.dart';
import '../../utils/error_helpers.dart';
import '../../utils/goods_count.dart';
import '../../utils/main_place.dart';
import '../../widgets/brand/toys.dart';
import '../pos/widgets/pos_ui.dart';

/// "5 pieces lie in "Main", which is none of your places. Where are they?"
///
/// Shows itself only when there are such goods and the person may move them, so
/// it can stand on any page.
class LostGoodsCard extends StatefulWidget {
  const LostGoodsCard({
    super.key,
    this.padding = EdgeInsets.zero,
    this.serviceFor,
  });

  /// Around the card, when there is one.
  final EdgeInsets padding;

  @visibleForTesting
  final PlaceService Function(String companyId)? serviceFor;

  @override
  State<LostGoodsCard> createState() => _LostGoodsCardState();
}

class _LostGoodsCardState extends State<LostGoodsCard> {
  bool _busy = false;

  Future<void> _bring(String from, String to) async {
    if (_busy) return;
    setState(() => _busy = true);
    HapticFeedback.lightImpact();
    final settings = context.read<SettingsProvider>();
    final products = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final service =
        widget.serviceFor?.call(settings.companyId) ??
        PlaceService(companyId: settings.companyId);
    try {
      final moved = await service.moveAll(
        from: from,
        to: to,
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        reason: '"$from" was none of our places',
      );
      await products.loadAnalytics(force: true);
      if (!mounted) return;
      if (moved.stayed > 0) {
        showInfoSnackBar(
          context,
          'Some are kept aside for somebody. Ask the owner to bring them over.',
        );
      } else {
        showSuccessSnackBar(
          context,
          '${piecesSaid(moved.pieces)} ${moved.pieces == 1 ? 'is' : 'are'} in '
          '$to now.',
        );
      }
    } catch (e) {
      if (mounted) {
        showErrorSnackBar(
          context,
          friendlyError(e, fallback: 'Could not move them. Try again.'),
        );
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _keep(String name) async {
    if (_busy) return;
    setState(() => _busy = true);
    final settings = context.read<SettingsProvider>();
    final ok = await settings.addLocation(name);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      showErrorSnackBar(
        context,
        settings.errorMessage ?? 'Could not save. Try again.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    if (user == null ||
        !user.hasPermission(AppPermissions.manageCompanySettings) ||
        !user.hasPermission(AppPermissions.transfer)) {
      return const SizedBox.shrink();
    }
    final settings = context.watch<SettingsProvider>();
    final places = settings.locations;
    final lost = goodsInNoPlace(
      places,
      context.watch<ProductProvider>().piecesByPlace,
    );
    if (lost.isEmpty) return const SizedBox.shrink();
    final MapEntry(key: name, value: pieces) = lost.entries.first;
    // "godown" is their Godown, so that one is offered first.
    final same = placeAsWritten(name, places);
    final offered = [
      if (places.contains(same)) same,
      for (final place in places)
        if (place != same) place,
    ];
    return Padding(
      padding: widget.padding,
      child: Material(
        color: AppTheme.card(context),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          side: BorderSide(color: AppTheme.glassBorderCont(context)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const ToyView('cartons', height: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${piecesSaid(pieces)} '
                          '${pieces == 1 ? 'lies' : 'lie'} in "$name"',
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'That is none of your places, so bills do not find '
                          '${pieces == 1 ? 'it. Where is it' : 'them. Where are they'}?',
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final place in offered)
                    PosChoice(
                      key: Key('lost-to-$place'),
                      label: 'In $place',
                      selected: false,
                      onTap: () => unawaited(_bring(name, place)),
                    ),
                  TextButton(
                    onPressed: _busy ? null : () => unawaited(_keep(name)),
                    child: Text('"$name" is a place of mine'),
                  ),
                  if (_busy)
                    const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
