import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/transfer_order_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/transfer_order_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/desk.dart';
import '../../utils/parcel_words.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/records.dart';
import '../orders/widgets/order_kit.dart';
import 'widgets/parcel_card.dart';

/// The parcels between the places of the shop: those on the way first, then those
/// that are packed, then those that have arrived.
class ParcelListScreen extends StatefulWidget {
  const ParcelListScreen({super.key});

  @override
  State<ParcelListScreen> createState() => _ParcelListScreenState();
}

class _ParcelListScreenState extends State<ParcelListScreen> {
  TransferOrderStatus? _only;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<TransferOrderProvider>().initialize(
        companyId: context.read<SettingsProvider>().companyId,
      );
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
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

  /// What waits for somebody comes first, and of that the late ones.
  static const _order = [
    TransferOrderStatus.dispatched,
    TransferOrderStatus.draft,
    TransferOrderStatus.received,
    TransferOrderStatus.cancelled,
  ];

  Widget _buildPage(BuildContext context) {
    final provider = context.watch<TransferOrderProvider>();
    final all = provider.orders;
    final desk = Desk.of(context);
    // Only a computer has the search, so only there it may leave something out.
    final typed = desk ? _search.text : '';
    final shown = [
      for (final status in _order)
        if (_only == null || _only == status)
          for (final parcel
              in status == TransferOrderStatus.dispatched
                  ? provider.inTransit
                  : all.where((p) => p.status == status))
            if (orderFound(typed, [
              parcel.code,
              parcel.way,
              parcel.carrier,
              parcel.referenceNumber,
              parcel.trackingReference,
              for (final line in parcel.lines) line.productName,
            ]))
              parcel,
    ];
    final maySend =
        context.select<AuthProvider, bool>(
          (a) => a.currentUser?.mayPackParcels ?? false,
        ) &&
        pageIsOpen(context, AppRoutes.stockTransfer);
    void send() => context.pushAppRoute(AppRoutes.stockTransfer);
    int count(TransferOrderStatus status) =>
        all.where((p) => p.status == status).length;

    return AppScreenScaffold(
      icon: Icons.local_shipping_rounded,
      title: 'On the way',
      isLoading: provider.isLoading && all.isEmpty,
      floatingActionButton: maySend && all.isNotEmpty
          ? FloatingActionButton.extended(
              onPressed: send,
              icon: const Icon(Icons.local_shipping_rounded),
              label: const Text('Send something'),
            )
          : null,
      isEmpty: all.isEmpty && !provider.isLoading,
      emptyState: provider.loadError != null
          ? EmptyStateWidget(
              icon: Icons.cloud_off_rounded,
              title: 'The parcels did not load',
              subtitle: provider.loadError,
              buttonText: 'Try again',
              onButtonPressed: () => provider.initialize(
                companyId: context.read<SettingsProvider>().companyId,
              ),
            )
          : EmptyStateWidget(
              icon: Icons.local_shipping_rounded,
              title: 'Nothing on the way',
              subtitle:
                  'Goods that go from one place of your shop to another show here '
                  'until somebody opens the parcel.',
              buttonText: maySend ? 'Send something' : null,
              onButtonPressed: maySend ? send : null,
            ),
      body: Column(
        children: [
          if (provider.loadError case final error?)
            ProviderErrorBanner(message: error, onDismiss: provider.clearError),
          OrderListTools(
            search: OrderSearch(
              controller: _search,
              hint: 'Search a thing, a place or a number',
              onChanged: (_) => setState(() {}),
            ),
            chips: [
              FilterChip(
                label: const Text('All'),
                selected: _only == null,
                onSelected: (_) => setState(() => _only = null),
              ),
              for (final status in _order)
                if (count(status) case final many when many > 0)
                  FilterChip(
                    label: Text(
                      status == TransferOrderStatus.dispatched ||
                              status == TransferOrderStatus.draft
                          ? '${TransferOrderModel.statusLabelOf(status)} $many'
                          : TransferOrderModel.statusLabelOf(status),
                    ),
                    selected: _only == status,
                    onSelected: (_) =>
                        setState(() => _only = _only == status ? null : status),
                  ),
            ],
          ),
          Expanded(
            child: shown.isEmpty
                ? EmptyStateWidget(
                    icon: Icons.search_off_rounded,
                    title: 'Nothing found',
                    subtitle: typed.isEmpty
                        ? 'There is none now. Tap All.'
                        : 'Try other words, or tap All.',
                  )
                : Records<TransferOrderModel>(
                    records: shown,
                    columns: _columns,
                    idOf: (p) => p.id,
                    opensFirst: true,
                    onOpen: _open,
                    top: 4,
                    groupOf: _only == null ? (p) => p.statusLabel : null,
                    card: (_, p) => ParcelCard(
                      parcel: p,
                      showState: false,
                      onTap: () => _open(p),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _open(TransferOrderModel parcel) => openRecord(
    context,
    AppRoutes.transferOrderDetail,
    arguments: parcel,
    id: parcel.id,
  );

  static final List<RecordColumn<TransferOrderModel>> _columns = [
    RecordColumn(
      'What is in it',
      flex: 3,
      by: (p) => p.goods.toLowerCase(),
      cell: (context, p) => NameCell(
        p.goods,
        picture: parcelPicture(p),
        line: Records.roomFor(context, 900) ? null : p.way,
      ),
    ),
    RecordColumn(
      'From',
      width: 124,
      from: 900,
      by: (p) => p.fromLocation.toLowerCase(),
      cell: (_, p) => TextCell(p.fromLocation),
    ),
    RecordColumn(
      'To',
      width: 124,
      from: 900,
      by: (p) => p.toLocation.toLowerCase(),
      cell: (_, p) => TextCell(p.toLocation),
    ),
    RecordColumn(
      'Number',
      width: 72,
      from: 1000,
      by: (p) => p.code,
      cell: (_, p) => TextCell(p.code),
    ),
    RecordColumn(
      'When',
      width: 158,
      from: 640,
      by: (p) => p.receivedAt ?? p.dispatchedAt ?? p.createdAt,
      cell: (_, p) => TextCell(p.whenOf()),
    ),
    RecordColumn(
      'Should be there',
      width: 112,
      from: 1180,
      by: (p) => p.expectedAt,
      cell: (context, p) => TextCell(
        p.expectedAt == null ? '' : AppDates.day.format(p.expectedAt!),
        color: p.isOverdue ? AppTheme.danger(context) : null,
      ),
    ),
    RecordColumn(
      'Who takes it',
      width: 130,
      from: 1300,
      by: (p) => p.carrier.isEmpty ? null : p.carrier.toLowerCase(),
      cell: (_, p) => TextCell(p.carrier),
    ),
    RecordColumn(
      'State',
      width: 128,
      by: (p) => p.status.index,
      // The one that says most: late, or what is missing.
      cell: (context, p) => parcelBadges(context, p).last,
    ),
    RecordColumn(
      'How many',
      width: 92,
      end: true,
      by: (p) => p.totalQuantity,
      cell: (_, p) => FigureCell(_howMany(p)),
    ),
  ];

  static String _howMany(TransferOrderModel parcel) {
    final units = {for (final line in parcel.lines) line.unit};
    return units.length == 1
        ? amountOf(parcel.totalQuantity, units.single)
        : howMany(parcel.lines.length, 'thing');
  }
}
