import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/motion.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/sales_order_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/stock_provider.dart';
import '../../providers/stock_take_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../utils/goods_count.dart';
import '../../utils/place_in_use.dart';
import '../../utils/same_name.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/tied_bundle.dart';
import '../../widgets/brand/toy_house.dart';
import '../../widgets/brand/toys.dart';
import '../../widgets/show_sheet.dart';
import 'places_street.dart';
import 'shelf_actions.dart';

/// Asks for another name for [place], and gives back the one it has now. A name
/// that another place has already leads to closing one of the two.
Future<String?> renamePlace(BuildContext context, String place) async {
  final said = await showSheet<_Said>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _RenamePlace(place: place),
  );
  if (said == null) return null;
  if (!said.isThere) return said.name;
  return context.mounted ? closePlace(context, place, to: said.name) : null;
}

typedef _Said = ({String name, bool isThere});

/// Closes [place], after saying what lies there and where that goes. Gives back
/// where it went.
Future<String?> closePlace(BuildContext context, String place, {String? to}) =>
    showSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => ClosePlaceSheet(place: place, to: to),
    );

/// Asks whether the goods of a closed place are back, for one that opens after
/// some time. Null when it stays closed.
Future<bool?> askGoodsBack(BuildContext context, String place, String now) =>
    showSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SlideUpSheet(
        title: 'Do the goods go back to $place?',
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _said(
                context,
                'They are in $now since it was closed. What was sold meanwhile '
                'stays sold.',
              ),
              const SizedBox(height: 18),
              ShimmerButton(
                key: const Key('goods-back'),
                label: 'Yes, they are there again',
                onPressed: () => Navigator.pop(context, true),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const Key('goods-stay'),
                onPressed: () => Navigator.pop(context, false),
                child: const Text('No, it starts empty'),
              ),
            ],
          ),
        ),
      ),
    );

/// Under the title, and with the rest when that has to be scrolled: in big
/// letters it takes half of a small phone.
Widget _said(BuildContext context, String words) => Text(
  words,
  style: TextStyle(
    fontSize: 15,
    height: 1.35,
    color: AppTheme.textSec(context),
  ),
);

Widget _why(BuildContext context, String? why) => why == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          why,
          style: TextStyle(
            fontSize: 15,
            height: 1.35,
            color: AppTheme.danger(context),
          ),
        ),
      );

class _RenamePlace extends StatefulWidget {
  const _RenamePlace({required this.place});

  final String place;

  @override
  State<_RenamePlace> createState() => _RenamePlaceState();
}

class _RenamePlaceState extends State<_RenamePlace> {
  late final _name = TextEditingController(text: widget.place)
    ..selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.place.length,
    );

  /// Another place that is called so already.
  String? _there;
  String? _problem;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final name = _name.text.trim();
    if (name.isEmpty || name == widget.place) {
      Navigator.pop(context);
      return;
    }
    final settings = context.read<SettingsProvider>();
    final there = settings.locations
        .where((p) => p != widget.place && sameLetters(p, name))
        .firstOrNull;
    if (there != null) {
      setState(() => _there = there);
      return;
    }
    final user = context.read<AuthProvider>().currentUser;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final ok = await settings.renameLocation(
      widget.place,
      name,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      HapticFeedback.lightImpact();
      Navigator.pop<_Said>(context, (name: name, isThere: false));
      return;
    }
    setState(() {
      _busy = false;
      _problem = settings.errorMessage ?? 'Could not save. Try again.';
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SlideUpSheet(
      title: 'What do you call it?',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 2, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _said(
              context,
              'All that lies in ${widget.place} stays there. Only the name is '
              'new, on every phone.',
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('place-new-name'),
              controller: _name,
              enabled: !_busy,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_there != null || _problem != null) {
                  setState(() => _there = _problem = null);
                }
              },
              onSubmitted: (_) => _save(),
            ),
            if (_there case final there?) ...[
              const SizedBox(height: 16),
              Text(
                'You have $there already. Are the two one place?',
                style: TextStyle(
                  fontSize: 15,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPri(context),
                ),
              ),
            ],
            _why(context, _problem),
            const SizedBox(height: 16),
            ShimmerButton(
              key: const Key('place-save'),
              label: _busy
                  ? 'Saving…'
                  : _there == null
                  ? 'Save'
                  : 'Yes, put them together',
              onPressed: _busy
                  ? null
                  : _there == null
                  ? _save
                  : () => Navigator.pop<_Said>(context, (
                      name: _there!,
                      isThere: true,
                    )),
            ),
          ],
        ),
      ),
    ),
  );
}

/// What lies in a place, where it goes, and what is still going on there. The
/// shutter comes down when it closes.
class ClosePlaceSheet extends StatefulWidget {
  const ClosePlaceSheet({super.key, required this.place, this.to});

  final String place;

  /// Where the goods go, when that was said already.
  final String? to;

  @override
  State<ClosePlaceSheet> createState() => _ClosePlaceSheetState();
}

class _ClosePlaceSheetState extends State<ClosePlaceSheet> {
  static const _shutter = Duration(milliseconds: 420);

  late String _to;

  /// What lay there when it was closed. The words stay while the shutter comes
  /// down.
  PlaceInUse? _was;

  /// About the parcels that are packed, with the names from before: once it is
  /// closed, both ends would be called the same.
  String? _packed;
  bool _busy = false;
  bool _closed = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsProvider>();
    final others = _others(settings);
    final main = settings.likelyMainPlace;
    _to =
        widget.to ?? (others.contains(main) ? main : others.firstOrNull ?? '');
  }

  List<String> _others(SettingsProvider settings) => [
    for (final place in settings.locations)
      if (place != widget.place) place,
  ];

  Future<void> _close(PlaceInUse use) async {
    if (_busy) return;
    final settings = context.read<SettingsProvider>();
    final user = context.read<AuthProvider>().currentUser;
    setState(() {
      _busy = true;
      _was = use;
      _packed = _packedSaid(use.packed);
      _problem = null;
    });
    final ok = await settings.closePlace(
      widget.place,
      _to,
      pieces: use.pieces,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _was = _packed = null;
        _problem = settings.errorMessage ?? 'Could not save. Try again.';
      });
      return;
    }
    HapticFeedback.mediumImpact();
    if (!reduceMotion(context)) {
      setState(() => _closed = true);
      await Future<void>.delayed(_shutter + const Duration(milliseconds: 160));
    }
    if (mounted) Navigator.pop(context, _to);
  }

  /// Leaves the sheet for the page where the thing can be done.
  void _look(String route, [Object? arguments]) {
    final navigator = Navigator.of(context)..pop();
    navigator.pushNamed(route, arguments: arguments);
  }

  /// To a page with all of them, when it is not switched off.
  VoidCallback? _lookAtAll(String route) =>
      pageIsOpen(context, route) ? () => _look(route) : null;

  PlaceInUse _use(BuildContext context) => PlaceInUse.of(
    widget.place,
    to: _to,
    products: context.watch<ProductProvider>().analyticsProducts,
    holds: context.watch<StockProvider>().activeHolds,
    parcels: context.watch<TransferOrderProvider>().orders,
    counts: context.watch<StockTakeProvider>().stockTakes,
    nameOfOrder: (id) =>
        context
            .read<SalesOrderProvider>()
            .orders
            .where((order) => order.id == id)
            .firstOrNull
            ?.customerName ??
        '',
  );

  static String _packedSaid(List<TransferOrderModel> packed) =>
      packed.length == 1
      ? 'A parcel between ${packed.single.fromLocation} and '
            '${packed.single.toLocation} is packed and not sent.'
      : '${packed.length} parcels from or to it are packed and not sent.';

  /// What is on [parcel], for one or for several.
  static int _pieces(List<TransferOrderModel> parcels) => parcels.fold(
    0,
    (all, parcel) =>
        all + parcel.lines.fold(0, (n, line) => n + line.inTransitQuantity),
  );

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final use = _was ?? _use(context);
    final others = _others(settings);
    final count = use.count;
    final kept = use.kept;
    return PopScope(
      canPop: !_busy,
      child: SlideUpSheet(
        title: 'Close ${widget.place}?',
        showCloseButton: !_busy,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              _said(
                context,
                use.products == 0
                    ? 'Nothing lies there.'
                    : '${piecesSaid(use.pieces)} of '
                          '${ShelfActions.goodsSaid(use.products)} '
                          '${use.pieces == 1 ? 'lies there. It goes' : 'lie there. They go'} '
                          'to $_to.',
              ),
              const SizedBox(height: 14),
              Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: _closed ? 0 : 1),
                  duration: reduceMotion(context) ? Duration.zero : _shutter,
                  curve: Curves.easeInCubic,
                  builder: (_, open, _) =>
                      ToyHouse(widget.place, width: 104, open: open),
                ),
              ),
              if (others.length > 1) ...[
                const SizedBox(height: 14),
                Text(
                  use.products > 0
                      ? 'Where do they go?'
                      : 'Which one takes its place?',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                PlacesStreet(
                  places: others,
                  main: '',
                  chosen: _to,
                  onTap: _busy ? null : (to) => setState(() => _to = to),
                ),
              ],
              if (count != null)
                _Going(
                  key: const Key('close-count'),
                  picture: const ToyView('book', height: 34),
                  stops: true,
                  words:
                      'A count of ${widget.place} is not finished: '
                      '${count.countedItems} of ${count.items.length} counted. '
                      'Finish it first, or delete it.',
                  button: 'Open it',
                  onTap: () => _look(AppRoutes.stockTakeCount, count),
                ),
              if (use.countThere case final there?)
                _Going(
                  key: const Key('close-count-there'),
                  picture: const ToyView('book', height: 34),
                  words:
                      'A count of $_to is not finished. Carry the goods there '
                      'before anybody goes on with it.',
                  button: 'Look',
                  onTap: () => _look(AppRoutes.stockTakeCount, there),
                ),
              if (use.coming.isNotEmpty)
                _Going(
                  key: const Key('close-parcel'),
                  picture: const ToyView('parcel', height: 34),
                  words: use.coming.length == 1
                      ? 'A parcel with ${piecesSaid(_pieces(use.coming))} is on '
                            'its way there. Tell whoever carries it: it goes to '
                            '$_to now.'
                      : '${use.coming.length} parcels with '
                            '${piecesSaid(_pieces(use.coming))} are on their way '
                            'there. Tell whoever carries them: they go to $_to '
                            'now.',
                  button: 'Look',
                  onTap: use.coming.length == 1
                      ? () => _look(
                          AppRoutes.transferOrderDetail,
                          use.coming.single,
                        )
                      : _lookAtAll(AppRoutes.transferOrders),
                ),
              if (use.packed.isNotEmpty)
                _Going(
                  key: const Key('close-packed'),
                  picture: const ToyView('box', height: 34),
                  words: _packed ?? _packedSaid(use.packed),
                  button: 'Look',
                  onTap: use.packed.length == 1
                      ? () => _look(
                          AppRoutes.transferOrderDetail,
                          use.packed.single,
                        )
                      : _lookAtAll(AppRoutes.transferOrders),
                ),
              if (kept.isNotEmpty)
                _Going(
                  key: const Key('close-kept'),
                  picture: const TiedBundle(width: 40),
                  words: kept.length == 1
                      ? '${piecesSaid(use.keptPieces)} '
                            '${use.keptPieces == 1 ? 'is' : 'are'} kept aside '
                            'there${kept.single.hasName ? ' for ${kept.single.name}' : ''}. '
                            'The bundle goes to $_to too, with its slip.'
                      : '${piecesSaid(use.keptPieces)} are kept aside there, on '
                            '${kept.length} slips. The bundles go to $_to too, '
                            'with their slips.',
                  button: 'Look',
                  onTap: _lookAtAll(AppRoutes.stockHolds),
                ),
              _why(context, _problem),
              const SizedBox(height: 18),
              ShimmerButton(
                key: const Key('close-place'),
                label: _closed
                    ? 'Closed'
                    : _busy
                    ? 'Closing…'
                    : 'Close it',
                onPressed: _busy || count != null || _to.isEmpty
                    ? null
                    : () => _close(use),
              ),
              TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Keep it open'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One thing that is still going on in a place, with the way to it.
class _Going extends StatelessWidget {
  const _Going({
    super.key,
    required this.picture,
    required this.words,
    required this.button,
    required this.onTap,
    this.stops = false,
  });

  final Widget picture;
  final String words;
  final String button;

  /// Null while the page behind it is switched off.
  final VoidCallback? onTap;

  /// It has to be done before the place can close.
  final bool stops;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.card(context),
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        border: Border.all(
          color: stops
              ? AppTheme.danger(context)
              : AppTheme.glassBorderCont(context),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        child: Row(
          children: [
            SizedBox(width: 42, child: Center(child: picture)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                words,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: stops ? FontWeight.w600 : null,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
            if (onTap != null)
              TextButton(onPressed: onTap, child: Text(button)),
          ],
        ),
      ),
    ),
  );
}
