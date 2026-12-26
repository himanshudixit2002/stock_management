import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../widgets/animations.dart';
import '../../widgets/show_sheet.dart';
import '../pos/widgets/pos_ui.dart';
import 'places_street.dart';

/// Asks where the shop's bills take goods from, and where this phone stands.
Future<void> showMainPlaceSheet(BuildContext context) => showSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => const MainPlaceSheet(),
);

class MainPlaceSheet extends StatefulWidget {
  const MainPlaceSheet({super.key});

  @override
  State<MainPlaceSheet> createState() => _MainPlaceSheetState();
}

class _MainPlaceSheetState extends State<MainPlaceSheet> {
  Future<void> _choose(String place) async {
    final settings = context.read<SettingsProvider>();
    if (place == settings.mainPlace) return;
    HapticFeedback.lightImpact();
    if (await settings.setMainPlace(place) || !mounted) return;
    showErrorSnackBar(
      context,
      settings.errorMessage ?? 'Could not save. Try again.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final pieces = context.watch<ProductProvider>().piecesByPlace;
    final mayChange =
        context.watch<AuthProvider>().currentUser?.hasPermission(
          AppPermissions.manageCompanySettings,
        ) ??
        false;
    final places = settings.locations;
    final main = settings.likelyMainPlace;
    final here = settings.phonePlace.isEmpty ? main : settings.phonePlace;
    return SlideUpSheet(
      title: 'Where do your bills take goods from?',
      subtitle: mayChange
          ? 'Tap the place. Goods that come in go there too, unless you say '
                'another one.'
          : 'Only the owner can change this.',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            PlacesStreet(
              places: places,
              main: main,
              onTap: mayChange ? _choose : null,
              below: (place) => piecesSaid(pieces[place] ?? 0),
            ),
            if (settings.asksForMainPlace && mayChange) ...[
              const SizedBox(height: 14),
              Center(
                child: ShimmerButton(
                  fullWidth: false,
                  label: 'Yes, from $main',
                  onPressed: () => _choose(main),
                ),
              ),
            ],
            if (places.length > 1) ...[
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Desk.of(context)
                          ? 'This computer is in'
                          : 'This phone is in',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'What you take in, take out and count on it starts there.',
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.35,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        // Always in the same order, also when the main place
                        // changes above.
                        for (final place in places)
                          PosChoice(
                            key: Key('phone-$place'),
                            label: place,
                            selected: place == here,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              settings.setPhonePlace(place);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
