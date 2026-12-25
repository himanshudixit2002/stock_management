import '../config/permissions.dart';
import '../config/routes.dart';
import '../models/product_model.dart';
import '../models/transfer_order_model.dart';
import '../models/user_model.dart';
import 'date_formats.dart';
import 'whatsapp_share.dart';

/// Who may do what with goods between two places.
///
/// Whoever may move goods may do all of it. The four finer rights are from the
/// time when a parcel was a form of its own: one who may only receive opens
/// parcels, and does not send any.
extension ParcelRights on UserModel {
  bool get maySeeParcels => hasAnyPermission(const [
    AppPermissions.transfer,
    AppPermissions.viewTransferOrders,
    AppPermissions.receiveTransferOrders,
  ]);
  bool get mayPackParcels => hasAnyPermission(const [
    AppPermissions.transfer,
    AppPermissions.createTransferOrders,
  ]);
  bool get maySendParcels => hasAnyPermission(const [
    AppPermissions.transfer,
    AppPermissions.dispatchTransferOrders,
  ]);
  bool get mayOpenParcels => hasAnyPermission(const [
    AppPermissions.transfer,
    AppPermissions.receiveTransferOrders,
  ]);
}

/// The words for a parcel, the same in every list and on every page.
extension ParcelWords on TransferOrderModel {
  /// "Parcel 4821": what stands on it, and what one says on the phone.
  String get title => 'Parcel $code';

  /// "Godown to Shop". In words: not every letter has an arrow.
  String get way => '$fromLocation to $toLocation';

  /// "Masala Chai 250g and 2 more".
  String get goods {
    if (lines.isEmpty) return 'Nothing in it';
    final others = lines.length - 1;
    return '${lines.first.productName}${others > 0 ? ' and $others more' : ''}';
  }

  /// "10 pcs", or "6 things" when pieces, kilos and boxes cannot be added up.
  String get size => sizeOf(lines, (line) => line.quantity);

  static String sizeOf(
    List<TransferOrderLine> lines,
    int Function(TransferOrderLine line) many,
  ) {
    final all = lines.fold(0, (sum, line) => sum + many(line));
    final units = {for (final line in lines) line.unit};
    final things = lines.length == 1 ? '1 thing' : '${lines.length} things';
    if (units.length != 1) return things;
    final amount = units.single.isEmpty ? '$all' : '$all ${units.single}';
    return lines.length == 1 ? amount : '$amount of $things';
  }

  /// "Sent today, 11:20", "Gone 3 days", "Came yesterday".
  String whenOf({DateTime? now}) {
    String since(String said, DateTime day) =>
        switch (AppDates.daysUntil(day, now: now)) {
          0 => '$said today, ${AppDates.time.format(day)}',
          -1 => '$said yesterday',
          final days when days > -7 => '$said ${-days} days ago',
          _ => '$said on ${AppDates.shortDay.format(day)}',
        };
    return switch (status) {
      TransferOrderStatus.draft => 'Packed by ${_or(createdByName, 'you')}',
      TransferOrderStatus.dispatched => since(
        'Sent',
        dispatchedAt ?? createdAt,
      ),
      TransferOrderStatus.received => since(
        direct ? 'Moved' : 'Came',
        receivedAt ?? updatedAt,
      ),
      TransferOrderStatus.cancelled => since('Taken back', updatedAt),
    };
  }

  static String _or(String said, String otherwise) =>
      said.trim().isEmpty ? otherwise : said.trim();

  /// "due 26 Dec", for what is on the way and has a day.
  String? get due =>
      status == TransferOrderStatus.dispatched && expectedAt != null
      ? 'due ${AppDates.shortDay.format(expectedAt!)}'
      : null;

  /// What became of the pieces that did not come: "1 broken, 2 lost". Empty when
  /// all of them came. Of a parcel that an app from before closed nobody asked.
  String get missing {
    final unsaid = status == TransferOrderStatus.received ? totalInTransit : 0;
    return [
      if (totalBroken > 0) '$totalBroken broken',
      if (totalLost > 0) '$totalLost lost',
      if (totalBack > 0) '$totalBack stayed in $fromLocation',
      if (unsaid > 0) '$unsaid did not come',
    ].join(', ');
  }

  /// To send to whoever waits at the other end: what is in it, to count along.
  String message({
    required String Function(TransferOrderLine line) amountOf,
    WhatsAppShareLanguage language = WhatsAppShareLanguage.english,
  }) {
    final hinglish = language == WhatsAppShareLanguage.hinglish;
    final there = status == TransferOrderStatus.received;
    final day = expectedAt == null
        ? null
        : AppDates.shortDay.format(expectedAt!);
    return [
      if (there)
        hinglish
            ? '*$title*: $fromLocation se $toLocation aa gaya.'
            : '*$title* from $fromLocation is in $toLocation.'
      else
        hinglish
            ? '*$title*: $fromLocation se $toLocation ke liye nikal gaya.'
            : '*$title* has left $fromLocation for $toLocation.',
      '',
      for (final (i, line) in lines.indexed)
        '${i + 1}. ${line.productName}: ${amountOf(line)}',
      if (carrier.trim().isNotEmpty || day != null) '',
      if (carrier.trim().isNotEmpty)
        hinglish ? 'Le ja rahe hain: $carrier' : 'With: $carrier',
      if (day != null)
        hinglish ? '$day tak pahunch jaayega.' : 'It should be there on $day.',
      if (!there) ...[
        '',
        hinglish
            ? 'Aane par gin lein, aur app mein kholein: On the way.'
            : 'Count it when it comes, and open it in the app: On the way.',
      ],
    ].join('\n');
  }
}

/// Something that waits for somebody, in plain words, and where to go for it.
typedef Waiting = ({String words, String route, Object? arguments});

/// What waits with the parcels: those that should be opened, those that are late,
/// and those that were packed and never left. For Home and for the evening.
///
/// [here] is where this phone stands, when that is known: then only what comes to
/// it has to be opened here.
List<Waiting> waitingParcels(
  Iterable<TransferOrderModel> parcels, {
  String here = '',
  DateTime? now,
}) {
  Waiting one(TransferOrderModel parcel, String words) =>
      (words: words, route: AppRoutes.transferOrderDetail, arguments: parcel);
  Waiting all(String words) =>
      (words: words, route: AppRoutes.transferOrders, arguments: null);

  bool comes(TransferOrderModel p) =>
      p.status == TransferOrderStatus.dispatched &&
      (here.isEmpty || p.toLocation == here);
  bool isLate(TransferOrderModel p) =>
      p.expectedAt != null && AppDates.isOver(p.expectedAt!, now: now);
  final late = [
    for (final p in parcels)
      if (comes(p) && isLate(p)) p,
  ];
  final coming = [
    for (final p in parcels)
      if (comes(p) && !isLate(p)) p,
  ];
  final packed = [
    for (final p in parcels)
      if (p.status == TransferOrderStatus.draft &&
          (here.isEmpty || p.fromLocation == here))
        p,
  ];
  return [
    if (late case [final p])
      one(p, 'The parcel from ${p.fromLocation} is late.')
    else if (late.isNotEmpty)
      all('${late.length} parcels are late.'),
    if (coming case [final p])
      one(p, 'A parcel from ${p.fromLocation} is not opened yet.')
    else if (coming.isNotEmpty)
      all('${coming.length} parcels are not opened yet.'),
    if (packed case [final p])
      one(p, 'A parcel for ${p.toLocation} is packed and not sent.')
    else if (packed.isNotEmpty)
      all('${packed.length} parcels are packed and not sent.'),
  ];
}

/// "2 box 4 pcs" while the product is known, else what the parcel says.
String parcelAmount(int many, String unit, ProductModel? product) =>
    product != null
    ? product.formatQuantity(many)
    : unit.isEmpty
    ? '$many'
    : '$many $unit';
