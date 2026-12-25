import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/transfer_order_model.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../services/parcel_service.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/parcel_count.dart';
import '../../utils/parcel_words.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/not_found_state.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/records.dart' show FigureCell;
import '../orders/widgets/order_kit.dart';
import '../pos/widgets/pos_ui.dart' hide plainNumber;
import 'widgets/parcel_card.dart';
import 'widgets/parcel_opening.dart';
import 'widgets/parcel_road.dart';

/// One parcel: where it is, what is in it, and at the other end the count.
class ParcelScreen extends StatefulWidget {
  const ParcelScreen({super.key, required this.parcelId});

  final String parcelId;

  @override
  State<ParcelScreen> createState() => _ParcelScreenState();
}

class _ParcelScreenState extends State<ParcelScreen> {
  /// What is not as it was written on it, by the number of the line.
  Map<int, LineCount> _counts = const {};

  /// Made before the first try, so that a second press opens it once.
  String? _openingId;
  String? _problem;

  /// A part was just taken in. The big button must not take in the rest with one
  /// tap too many.
  bool _partDone = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final parcels = context.read<TransferOrderProvider>()
        ..watchOpen(companyId: context.read<SettingsProvider>().companyId);
      parcels.look(widget.parcelId);
    });
  }

  @override
  void didUpdateWidget(ParcelScreen old) {
    super.didUpdateWidget(old);
    if (old.parcelId == widget.parcelId) return;
    _counts = const {};
    _openingId = _problem = null;
    _partDone = false;
  }

  @override
  Widget build(BuildContext context) => AnyPermissionGate(
    permissions: const [
      AppPermissions.transfer,
      AppPermissions.viewTransferOrders,
      AppPermissions.receiveTransferOrders,
    ],
    featureName: 'On the way',
    child: Builder(builder: _buildPage),
  );

  Widget _buildPage(BuildContext context) {
    final parcels = context.watch<TransferOrderProvider>();
    // From the list that stays fresh, and not as it was when the page opened:
    // the same parcel could be taken in twice.
    final parcel = parcels.byId(widget.parcelId);
    if (parcel == null) {
      return AppScreenScaffold(
        icon: Icons.local_shipping_rounded,
        title: 'Parcel',
        isLoading: parcels.isLoading,
        body: const NotFoundState(
          title: 'This parcel is not here',
          message: 'It may belong to another shop.',
        ),
      );
    }
    final user = context.watch<AuthProvider>().currentUser;
    return user == null
        ? const SizedBox.shrink()
        : _buildParcel(context, parcel, user, busy: parcels.isBusy);
  }

  Widget _buildParcel(
    BuildContext context,
    TransferOrderModel parcel,
    UserModel user, {
    required bool busy,
  }) {
    final onTheWay = parcel.status == TransferOrderStatus.dispatched;
    final packed = parcel.status == TransferOrderStatus.draft;
    // One that is only on this phone yet can be opened when the books know it.
    final waits = context.read<TransferOrderProvider>().isWaiting(parcel.id);
    final trouble = context.read<TransferOrderProvider>().problemOf(parcel.id);
    final mayOpen = onTheWay && user.mayOpenParcels && !waits;
    final opens = mayOpen && !_partDone;
    return OrderPage(
      icon: Icons.local_shipping_rounded,
      title: parcel.title,
      number: parcel.referenceNumber,
      actions: [
        if (packed && user.mayPackParcels)
          IconButton(
            onPressed: () => context.pushAppRoute(
              AppRoutes.createTransferOrder,
              extra: parcel,
            ),
            icon: const Icon(Icons.edit_rounded),
            tooltip: 'Change it',
          ),
        if (onTheWay)
          IconButton(
            onPressed: () => shareParcelOnWhatsApp(context, parcel),
            icon: const Icon(Icons.chat_rounded),
            tooltip: 'Tell them on WhatsApp',
          ),
      ],
      head: _head(context, parcel),
      goods: opens
          ? OpenParcelLines(
              key: ValueKey(parcel.openings.length),
              parcel: parcel,
              counts: _stillRight(parcel),
              productById: context.read<ProductProvider>().productById,
              onCount: (line, count) => setState(() {
                _problem = null;
                _counts = {..._counts, line: count};
              }),
            )
          : _goods(context, parcel),
      facts: _facts(parcel),
      next: opens
          ? _button(context, parcel, busy)
          : mayOpen
          ? OutlinedButton(
              onPressed: () => setState(() => _partDone = false),
              child: const Text('Count the rest'),
            )
          : packed && user.maySendParcels
          ? _withProblem(
              ShimmerButton(
                icon: Icons.local_shipping_rounded,
                label: busy ? 'One moment…' : 'Send it to ${parcel.toLocation}',
                onPressed: busy ? null : () => _send(parcel),
              ),
            )
          // Somebody else was first. That must be said, also when there is nothing
          // left to press.
          : _problem == null
          ? null
          : _withProblem(),
      more: [
        if (waits)
          PosNotice(
            trouble.isEmpty
                ? 'It waits on this phone for the internet, and goes into the '
                      'books by itself.'
                : trouble,
            tone: trouble.isEmpty ? PosTone.info : PosTone.warning,
            actionLabel: trouble.isEmpty ? null : 'Try again',
            onAction: () => context.read<TransferOrderProvider>().tryWaiting(),
          ),
        if (onTheWay && !user.mayOpenParcels)
          const OrderSmallPrint(
            'Whoever may move goods can open it. Ask the owner of the shop.',
          ),
        if ((parcel.canCancel || _direct(parcel)) && user.maySendParcels)
          TextButton.icon(
            onPressed: busy ? null : () => _takeBack(parcel),
            icon: const Icon(Icons.undo_rounded, size: 20),
            label: Text(
              packed ? 'Unpack it' : 'Take it back to ${parcel.fromLocation}',
            ),
          ),
      ],
    );
  }

  static bool _direct(TransferOrderModel parcel) =>
      parcel.direct && parcel.status == TransferOrderStatus.received;

  /// Somebody else may have opened a part of it since a line was counted. What
  /// was typed for that line means nothing now.
  Map<int, LineCount> _stillRight(TransferOrderModel parcel) => {
    for (final MapEntry(key: i, value: count) in _counts.entries)
      if (i < parcel.lines.length &&
          parcel.lines[i].inTransitQuantity == count.onTheWay)
        i: count,
  };

  Widget _head(BuildContext context, TransferOrderModel parcel) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(AppTheme.radiusLG),
        child: ParcelRoad(
          from: parcel.fromLocation,
          to: parcel.toLocation,
          at: placeOnRoad(parcel),
          goods: toysOf(parcel, context.read<ProductProvider>().productById),
          happy: parcel.status == TransferOrderStatus.received,
          height: FormSides.fitsIn(context) ? 116 : 128,
        ),
      ),
      const SizedBox(height: 12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(parcel.size, style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 2),
            OrderSmallPrint(
              [
                parcel.whenOf(),
                if (parcel.carrier.isNotEmpty) 'with ${parcel.carrier}',
                ?parcel.due,
              ].join(', '),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: parcelBadges(context, parcel),
            ),
          ],
        ),
      ),
    ],
  );

  /// The list of what is in it, for one that nobody opens here now.
  Widget _goods(BuildContext context, TransferOrderModel parcel) {
    final byId = context.read<ProductProvider>().productById;
    String amount(TransferOrderLine line, int many) =>
        parcelAmount(many, line.unit, byId(line.productId));
    final gone = parcel.lines.any((l) => l.dispatchedQuantity > 0);
    final onTheWay = parcel.status == TransferOrderStatus.dispatched;
    return OrderGoods(
      lines: [
        for (final line in parcel.lines)
          OrderLine(
            name: line.productName,
            words: gone && line.sentQuantity != line.quantity
                ? '${amount(line, line.sentQuantity)} were sent'
                : '',
            note: _becameOf(parcel, line),
            noteColor: onTheWay && line.inTransitQuantity > 0
                ? AppTheme.info(context)
                : AppTheme.warning(context),
            amount: amount(line, line.quantity),
          ),
      ],
      columns: [
        const OrderColumn.name(),
        const OrderColumn('Packed', width: 104),
        if (gone) ...[
          const OrderColumn('Came', width: 104),
          const OrderColumn('The others', width: 170),
        ],
      ],
      rows: [
        for (final line in parcel.lines)
          [
            OrderName(line.productName),
            FigureCell(amount(line, line.quantity)),
            if (gone) ...[
              FigureCell(amount(line, line.receivedQuantity), strong: false),
              OrderSmallPrint(_becameOf(parcel, line) ?? ''),
            ],
          ],
      ],
    );
  }

  static String? _becameOf(TransferOrderModel parcel, TransferOrderLine line) {
    final open = line.inTransitQuantity;
    final words = [
      if (line.backQuantity > 0)
        '${line.backQuantity} stayed in ${parcel.fromLocation}',
      if (line.brokenQuantity > 0) '${line.brokenQuantity} broken',
      if (line.lostQuantity > 0) '${line.lostQuantity} lost',
      if (open > 0 && parcel.status == TransferOrderStatus.dispatched)
        '$open on the way',
      if (open > 0 && parcel.status == TransferOrderStatus.received)
        '$open did not come',
    ];
    return words.isEmpty ? null : words.join(', ');
  }

  static List<(String, String)> _facts(TransferOrderModel parcel) {
    final time = AppDates.of('d MMM, h:mm a');
    String by(DateTime at, String name) =>
        name.isEmpty ? time.format(at) : '${time.format(at)}, $name';
    return [
      if (parcel.dispatchedAt case final at?)
        (parcel.direct ? 'Moved' : 'Sent', by(at, parcel.dispatchedByName)),
      for (final opening in parcel.openings)
        ('Opened', by(opening.at, opening.byName)),
      // One that an app from before took in has no list of openings.
      if (parcel.openings.isEmpty && !parcel.direct)
        if (parcel.receivedAt case final at?)
          ('Taken in', by(at, parcel.receivedByName)),
      ('Who takes it', parcel.carrier),
      ('Vehicle', parcel.trackingReference),
      if (parcel.expectedAt case final day?)
        ('Should be there', AppDates.day.format(day)),
      if (parcel.createdByName != parcel.dispatchedByName)
        ('Packed by', parcel.createdByName),
      ('Your number', parcel.referenceNumber),
      ('Note', parcel.notes),
    ];
  }

  Widget _withProblem([Widget? button]) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      if (_problem case final problem?)
        PosNotice(problem, tone: PosTone.warning),
      ?button,
    ],
  );

  Widget _button(BuildContext context, TransferOrderModel parcel, bool busy) {
    final counts = _stillRight(parcel);
    final all = counts.values.every((count) => count.isAll);
    final came = _came(parcel, counts);
    return _withProblem(
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          ShimmerButton(
            key: const Key('open-parcel'),
            icon: Icons.inventory_rounded,
            label: busy
                ? 'One moment…'
                : all
                ? 'All of it is there'
                : came == 0
                ? 'Save it'
                : 'Put what came on the shelf',
            onPressed: busy ? null : () => _open(parcel),
          ),
          OrderSmallPrint('It goes on the shelf in ${parcel.toLocation}.'),
        ],
      ),
    );
  }

  static int _came(TransferOrderModel parcel, Map<int, LineCount> counts) {
    var came = 0;
    for (final (i, line) in parcel.lines.indexed) {
      came += counts[i]?.came ?? line.inTransitQuantity;
    }
    return came;
  }

  // --- What people do -------------------------------------------------------

  bool _offline() {
    if (context.read<TransferOrderProvider>().isOnline) return false;
    setState(
      () => _problem =
          'There is no internet now. Press it again when it is back.',
    );
    return true;
  }

  /// [needsNet] is false for what can also be done on this phone alone.
  Future<ParcelResult?> _do(
    Future<ParcelResult?> Function(
      TransferOrderProvider parcels,
      UserModel user,
    )
    what, {
    bool needsNet = true,
  }) async {
    final parcels = context.read<TransferOrderProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null || parcels.isBusy || needsNet && _offline()) return null;
    setState(() => _problem = null);
    final result = await what(parcels, user);
    if (!mounted) return null;
    if (result == null) {
      setState(() => _problem = parcels.errorMessage ?? 'It did not work.');
      return null;
    }
    showStockOf(result, context.read<ProductProvider>());
    return result;
  }

  Future<void> _open(TransferOrderModel parcel) async {
    final counts = _stillRight(parcel);
    final result = await _do(
      (parcels, user) => parcels.open(
        parcel,
        openingId: _openingId ??= parcels.newId(),
        answers: {
          for (final (i, line) in parcel.lines.indexed)
            if (line.inTransitQuantity > 0)
              i: (counts[i] ?? LineCount.all(line.inTransitQuantity)).answer,
        },
        userId: user.uid,
        userName: user.name,
      ),
    );
    if (result == null || !mounted) return;
    HapticFeedback.mediumImpact();
    final id = _openingId!;
    setState(() {
      _counts = const {};
      _openingId = null;
      _partDone = true;
    });
    final now = result.parcel;
    final still = now.totalInTransit;
    final said = [
      if (_came(parcel, counts) > 0)
        'It is on the shelf in ${now.toLocation}.'
      else
        'Saved.',
      if (now.status == TransferOrderStatus.dispatched && still > 0)
        still == 1 ? '1 still comes.' : '$still still come.',
    ].join(' ');
    final opening = now.openings.where((o) => o.id == id).firstOrNull;
    if (opening == null || opening.settled) {
      showSuccessSnackBar(context, said);
    } else {
      showUndoSnackBar(context, said, () => _closeAgain(now.id, id));
    }
  }

  Future<void> _closeAgain(String parcelId, String openingId) async {
    if (!mounted) return;
    setState(() => _partDone = false);
    await _do(
      (parcels, user) => parcels.closeAgain(
        parcelId,
        openingId,
        userId: user.uid,
        userName: user.name,
      ),
    );
  }

  Future<void> _send(TransferOrderModel parcel) async {
    final products = context.read<ProductProvider>();
    final result = await _do(
      (parcels, user) => parcels.send(
        parcel,
        userId: user.uid,
        userName: user.name,
        stockNow: (id) => products.productById(id)?.locationQuantities,
      ),
      needsNet: false,
    );
    if (result == null || !mounted) return;
    HapticFeedback.mediumImpact();
    showUndoSnackBar(
      context,
      'On the way to ${parcel.toLocation}.',
      () => _backNow(parcel.id),
    );
  }

  Future<void> _backNow(String parcelId) async {
    if (!mounted) return;
    await _do(
      (parcels, user) =>
          parcels.takeBack(parcelId, userId: user.uid, userName: user.name),
      needsNet: !context.read<TransferOrderProvider>().isWaiting(parcelId),
    );
  }

  Future<void> _takeBack(TransferOrderModel parcel) async {
    final packed = parcel.status == TransferOrderStatus.draft;
    // It cannot be sent again under the same number, so this one is asked.
    final sure = await showConfirmDialog(
      context,
      title: packed ? 'Unpack it?' : 'Take it back?',
      message: packed
          ? 'Nothing has left ${parcel.fromLocation}. The parcel is gone from '
                'the list of packed ones.'
          : '${parcel.goods}: ${parcel.size} go back on the shelf in '
                '${parcel.fromLocation}.',
      confirmLabel: packed ? 'Unpack it' : 'Take it back',
      icon: Icons.undo_rounded,
      iconColor: AppTheme.primaryColor,
    );
    if (!sure || !mounted) return;
    final result = await _do(
      (parcels, user) =>
          parcels.takeBack(parcel.id, userId: user.uid, userName: user.name),
      needsNet: !context.read<TransferOrderProvider>().isWaiting(parcel.id),
    );
    if (result == null || !mounted) return;
    showSuccessSnackBar(
      context,
      packed ? 'Unpacked.' : 'It is back in ${parcel.fromLocation}.',
    );
  }
}
