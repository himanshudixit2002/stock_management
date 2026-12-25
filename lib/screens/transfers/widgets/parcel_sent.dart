import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/transfer_order_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../providers/transfer_order_provider.dart';
import '../../../services/parcel_service.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/parcel_words.dart';
import '../../../utils/responsive.dart';
import '../../../utils/whatsapp_share_ui.dart';
import '../../../widgets/animations.dart';
import '../../orders/widgets/order_kit.dart';
import '../../pos/widgets/pos_ui.dart' show PosNotice;
import 'parcel_road.dart';

/// It has gone: the elephant rolls off with it, and what one does next stands
/// below. Tell them, send another one, or take it back.
class ParcelSent extends StatefulWidget {
  const ParcelSent({super.key, required this.parcel, required this.onAnother});

  final TransferOrderModel parcel;
  final VoidCallback onAnother;

  @override
  State<ParcelSent> createState() => _ParcelSentState();
}

class _ParcelSentState extends State<ParcelSent> {
  late TransferOrderModel _parcel = widget.parcel;

  Future<void> _back() async {
    final parcels = context.read<TransferOrderProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final result = await parcels.takeBack(
      _parcel.id,
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    if (result == null) {
      showErrorSnackBar(context, parcels.errorMessage ?? 'It did not work.');
      return;
    }
    showStockOf(result, context.read<ProductProvider>());
    setState(() => _parcel = result.parcel);
  }

  /// For whoever pressed "Send" for what was only carried next door.
  Future<void> _isThere() async {
    final parcels = context.read<TransferOrderProvider>();
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final result = await parcels.open(
      _parcel,
      openingId: parcels.newId(),
      answers: {
        for (final (i, line) in _parcel.lines.indexed)
          i: ParcelAnswer.all(line),
      },
      userId: user.uid,
      userName: user.name,
    );
    if (!mounted) return;
    if (result == null) {
      showErrorSnackBar(context, parcels.errorMessage ?? 'It did not work.');
      return;
    }
    showStockOf(result, context.read<ProductProvider>());
    setState(() => _parcel = result.parcel);
  }

  @override
  Widget build(BuildContext context) {
    final products = context.read<ProductProvider>();
    final parcels = context.watch<TransferOrderProvider>();
    final busy = parcels.isBusy;
    final waits = parcels.isWaiting(_parcel.id);
    final user = context.watch<AuthProvider>().currentUser;
    final to = _parcel.toLocation;
    final (there, back) = (
      _parcel.status == TransferOrderStatus.received,
      _parcel.status == TransferOrderStatus.cancelled,
    );
    final side = Responsive.horizontalPadding(context);
    final another = OutlinedButton(
      onPressed: widget.onAnother,
      child: const Text('Send more'),
    );
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 8, side, 32),
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppTheme.radiusLG),
          child: ParcelRoad(
            from: _parcel.fromLocation,
            to: to,
            startsAt: 0,
            at: back
                ? 0
                : there
                ? 1
                : .5,
            height: 156,
            goods: toysOf(_parcel, products.productById),
            happy: !back,
          ),
        ),
        const SizedBox(height: 20),
        FadeSlideIn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                container: true,
                header: true,
                child: Text(
                  back
                      ? 'It is back in ${_parcel.fromLocation}'
                      : there
                      ? 'It is in $to now'
                      : 'On the way to $to',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  '${_parcel.goods}: ${_parcel.size}',
                  if (_parcel.carrier.isNotEmpty) 'with ${_parcel.carrier}',
                ].join(', '),
                style: TextStyle(
                  fontSize: 14.5,
                  height: 1.4,
                  color: AppTheme.textSec(context),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (waits) ...[
          const PosNotice(
            'There is no internet now. It is kept on this phone and goes into '
            'the books by itself.',
          ),
          const SizedBox(height: 14),
        ],
        if (back || there) ...[
          ShimmerButton(
            label: 'Done',
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(height: 10),
          another,
        ] else ...[
          _Stamp(_parcel.code, to),
          const SizedBox(height: 18),
          ShimmerButton(
            icon: Icons.chat_rounded,
            label: 'Tell them on WhatsApp',
            onPressed: () => shareParcelOnWhatsApp(context, _parcel),
          ),
          const SizedBox(height: 10),
          OrderFieldRow(
            children: [
              another,
              OutlinedButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        if (!back)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              if (!there && !waits && (user?.mayOpenParcels ?? false))
                TextButton(
                  onPressed: busy ? null : _isThere,
                  child: const Text('It is there already'),
                ),
              if ((_parcel.direct || _parcel.canCancel) &&
                  (user?.maySendParcels ?? false))
                TextButton(
                  onPressed: busy ? null : _back,
                  child: const Text('Take it back'),
                ),
            ],
          ),
      ],
    );
  }
}

/// The number to write on the parcel, as large as one would write it.
class _Stamp extends StatelessWidget {
  const _Stamp(this.code, this.to);

  final String code;
  final String to;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
    decoration: BoxDecoration(
      color: AppTheme.card(context),
      borderRadius: BorderRadius.circular(AppTheme.radiusMD),
      border: Border.all(color: AppTheme.dividerStrongC(context)),
    ),
    child: Row(
      children: [
        Semantics(
          label: 'Number ${code.split('').join(' ')}',
          excludeSemantics: true,
          child: Text(
            code,
            style: AppTheme.display(
              34,
              height: 1.1,
              color: AppTheme.textPri(context),
            ).copyWith(letterSpacing: 2),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            'Write this number on it. Somebody in $to counts it and opens it in '
            'the app, under "On the way".',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
        ),
      ],
    ),
  );
}
