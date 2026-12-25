import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/transfer_order_model.dart';
import '../../../providers/transfer_order_provider.dart';
import '../../../utils/parcel_words.dart';
import '../../../utils/product_look.dart';
import '../../../widgets/brand/toys.dart';
import '../../../widgets/glass_panel.dart';
import '../../../widgets/product_visuals.dart';
import '../../../widgets/record_card.dart';

Color parcelColor(BuildContext context, TransferOrderStatus status) =>
    switch (status) {
      TransferOrderStatus.draft => AppTheme.textTer(context),
      TransferOrderStatus.dispatched => AppTheme.info(context),
      TransferOrderStatus.received => AppTheme.success(context),
      TransferOrderStatus.cancelled => AppTheme.textTer(context),
    };

/// Its state, and what one should know about it. Under a heading that says the
/// state already it is left out.
List<Widget> parcelBadges(
  BuildContext context,
  TransferOrderModel parcel, {
  bool state = true,
}) => [
  if (state)
    StatusBadge(parcel.statusLabel, color: parcelColor(context, parcel.status)),
  if (context.read<TransferOrderProvider>() case final parcels
      when parcels.isWaiting(parcel.id))
    parcels.problemOf(parcel.id).isEmpty
        ? StatusBadge('Waits for internet', color: AppTheme.warning(context))
        : StatusBadge('Look at it', color: AppTheme.danger(context)),
  if (parcel.isOverdue) StatusBadge('Late', color: AppTheme.danger(context)),
  if (parcel.status == TransferOrderStatus.dispatched &&
      parcel.openings.isNotEmpty)
    StatusBadge('A part is there', color: AppTheme.success(context)),
  if (parcel.missing.isNotEmpty)
    StatusBadge(parcel.missing, color: AppTheme.warning(context)),
];

/// The first of the goods, for the rows of a table.
Widget parcelPicture(TransferOrderModel parcel, {double size = 36}) =>
    ProductAvatar(
      look: ProductLook.named(
        parcel.lines.isEmpty ? 'Box' : parcel.lines.first.productName,
      ),
      size: size,
    );

/// One parcel, as it lies there: a tied box with the address on it.
///
/// Where it goes is written large, like on a parcel. Where it comes from is the
/// small line.
class ParcelCard extends StatelessWidget {
  const ParcelCard({
    super.key,
    required this.parcel,
    this.showState = true,
    this.onTap,
  });

  final TransferOrderModel parcel;
  final bool showState;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final badges = parcelBadges(context, parcel, state: showState);
    final small = TextStyle(
      fontSize: 12.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return GlassCard(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              // Once it is unpacked, or taken back, there are only the goods.
              child:
                  parcel.status == TransferOrderStatus.dispatched ||
                      parcel.status == TransferOrderStatus.draft
                  ? const ToyView('parcel', height: 44)
                  : parcelPicture(parcel, size: 48),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          'For ${parcel.toLocation}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.display(
                            17,
                            weight: FontWeight.w700,
                            height: 1.2,
                            color: AppTheme.textPri(context),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _Number(parcel.code),
                    ],
                  ),
                  Text('from ${parcel.fromLocation}', style: small),
                  const SizedBox(height: 6),
                  Text(
                    '${parcel.goods}: ${parcel.size}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPri(context),
                    ),
                  ),
                  Text(
                    [
                      parcel.whenOf(),
                      if (parcel.carrier.isNotEmpty) 'with ${parcel.carrier}',
                      ?parcel.due,
                    ].join(', '),
                    style: small,
                  ),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 5, children: badges),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The number that stands on it, small, as if stamped.
class _Number extends StatelessWidget {
  const _Number(this.code);

  final String code;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Parcel $code',
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppTheme.radiusXS),
        border: Border.all(color: AppTheme.dividerStrongC(context), width: 1.5),
      ),
      child: Text(
        code,
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
        style: AppTheme.display(
          13.5,
          weight: FontWeight.w700,
          height: 1.25,
          color: AppTheme.textSec(context),
        ).copyWith(letterSpacing: 1),
      ),
    ),
  );
}
