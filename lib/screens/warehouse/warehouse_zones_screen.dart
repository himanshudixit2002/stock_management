import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/warehouse_zone_model.dart';
import '../../providers/warehouse_zone_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/auth_provider.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/on_open.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../utils/dialogs.dart';
import '../../utils/goods_count.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/shimmer_loading.dart';
import '../../widgets/animations.dart';
import '../../widgets/success_overlay.dart';
import '../../widgets/show_sheet.dart';
import '../inventory/widgets/panel_table.dart';
import '../../widgets/form_sides.dart';

String _placeOf(WarehouseZoneModel zone) =>
    zone.locationName.isNotEmpty ? zone.locationName : 'No place';

String _zoneCount(int n) => n == 1 ? '1 rack' : '$n racks';

class WarehouseZonesScreen extends StatelessWidget {
  const WarehouseZonesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageWarehouseZones,
      featureName: 'Racks',
      child: OnOpen(
        action: _load,
        child: Builder(builder: _buildContent),
      ),
    );
  }

  static void _load(BuildContext context) => context
      .read<WarehouseZoneProvider>()
      .open(context.read<AuthProvider>().currentUser?.companyId ?? '');

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<WarehouseZoneProvider>();
    final zones = provider.zones;
    final error = zones.isEmpty ? provider.loadError : null;
    // Only while there is nothing to show: saving a zone took the whole list
    // away for a moment, and put it back at the top.
    final isLoading =
        zones.isEmpty &&
        error == null &&
        (provider.isLoading || !provider.hasLoaded);
    final locations = context.watch<SettingsProvider>().locations;

    final desk = Desk.of(context);
    final side = desk
        ? Responsive.horizontalPadding(context)
        : math.max(
            Responsive.horizontalPadding(context),
            (MediaQuery.sizeOf(context).width - 860) / 2,
          );

    final grouped = <String, List<WarehouseZoneModel>>{};
    for (final z in zones) {
      grouped.putIfAbsent(_placeOf(z), () => []).add(z);
    }

    return PageScaffold(
      backgroundColor: AppTheme.bg(context),
      appBar: AppBar(
        title: const AppBarTitleRow(
          icon: Icons.warehouse_rounded,
          color: AppTheme.indigoColor,
          title: 'Racks',
        ),
      ),
      floatingActionButton: zones.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _showZoneForm(context, locations: locations),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New rack'),
            ),
      body: Container(
        decoration: BoxDecoration(gradient: AppTheme.scaffoldGrad(context)),
        child: isLoading
            ? Padding(
                padding: EdgeInsets.symmetric(horizontal: side - 16),
                child: const ShimmerLoading(layout: ShimmerLayout.card),
              )
            : error != null
            ? EmptyStateWidget(
                icon: Icons.cloud_off_rounded,
                title: 'The racks did not load',
                subtitle: error,
                buttonText: 'Try again',
                onButtonPressed: () => _load(context),
              )
            : zones.isEmpty
            ? EmptyStateWidget(
                icon: Icons.warehouse_rounded,
                title: 'No racks yet',
                subtitle:
                    'Give each rack a name, and everybody finds what stands on it.',
                buttonText: 'New rack',
                onButtonPressed: () =>
                    _showZoneForm(context, locations: locations),
              )
            : RefreshIndicator(
                color: AppTheme.primary(context),
                onRefresh: () async {
                  context.read<WarehouseZoneProvider>().initialize(
                    companyId:
                        context.read<AuthProvider>().currentUser?.companyId ??
                        '',
                  );
                  await Future<void>.delayed(const Duration(milliseconds: 400));
                },
                child: desk
                    ? DeskBody(
                        child: Records<WarehouseZoneModel>(
                          top: 4,
                          head: _Places(zones: zones, places: grouped),
                          // The zones of one place stand together.
                          records: [
                            for (final zones in grouped.values) ...zones,
                          ],
                          idOf: (zone) => zone.id,
                          onOpen: (zone) => _editZone(context, zone, locations),
                          columns: _columns(zones, locations),
                          card: (_, zone) =>
                              _ZoneCard(zone: zone, locations: locations),
                        ),
                      )
                    : ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(side, 12, side, 88),
                        children: [
                          _WarehouseSummary(zones: zones),
                          for (final (i, entry) in grouped.entries.indexed)
                            FadeSlideIn(
                              index: i,
                              child: _buildLocationSection(
                                context,
                                entry.key,
                                entry.value,
                                locations,
                              ),
                            ),
                        ],
                      ),
              ),
      ),
    );
  }

  Widget _buildLocationSection(
    BuildContext context,
    String locationName,
    List<WarehouseZoneModel> zones,
    List<String> locations,
  ) {
    // How full this location is, so the one that needs attention is visible
    // without opening every zone.
    final use = warehouseCapacityOf(zones);
    // On a small phone, or with big letters, "Main Store" became "Main S...".
    // Then the figures stand under the name.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        330;
    final name = Text(
      locationName,
      maxLines: under ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleLarge,
    );
    final figures = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Text(
          _zoneCount(zones.length),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSec(context),
          ),
        ),
        if (use.capacity > 0 && use.used > 0)
          StatusBadge('${use.percent}% full', color: use.color),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
          child: under
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [name, figures],
                )
              : Row(
                  spacing: 8,
                  children: [
                    // A long name must not push the rest off the row.
                    Expanded(child: name),
                    figures,
                  ],
                ),
        ),
        for (final z in zones) _ZoneCard(zone: z, locations: locations),
      ],
    );
  }

  void _showZoneForm(
    BuildContext context, {
    WarehouseZoneModel? zone,
    required List<String> locations,
  }) {
    showSheet(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ZoneFormSheet(zone: zone, locations: locations),
    );
  }
}

void _editZone(
  BuildContext context,
  WarehouseZoneModel zone,
  List<String> locations,
) => showSheet(
  context: context,
  constraints: Responsive.sheetConstraints(context),
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (ctx) => _ZoneFormSheet(zone: zone, locations: locations),
);

Future<void> _deleteZone(BuildContext context, WarehouseZoneModel zone) async {
  final confirm = await showConfirmDialog(
    context,
    title: 'Delete "${zone.zoneName}"?',
    message: 'Only the rack is deleted. Your stock stays as it is.',
  );
  if (!confirm || !context.mounted) return;
  final provider = context.read<WarehouseZoneProvider>();
  final gone = await provider.deleteZone(zone.id);
  if (gone || !context.mounted) return;
  showErrorSnackBar(
    context,
    provider.errorMessage ?? 'Could not delete the rack.',
  );
}

class _ZoneMenu extends StatelessWidget {
  const _ZoneMenu({required this.zone, required this.locations});

  final WarehouseZoneModel zone;
  final List<String> locations;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    onSelected: (action) => switch (action) {
      'edit' => _editZone(context, zone, locations),
      _ => _deleteZone(context, zone),
    },
    itemBuilder: (ctx) => [
      const PopupMenuItem(
        value: 'edit',
        child: Row(
          children: [
            Icon(Icons.edit_rounded, size: 18),
            SizedBox(width: 8),
            Text('Edit'),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: Row(
          children: [
            Icon(Icons.delete_rounded, size: 18, color: AppTheme.danger(ctx)),
            const SizedBox(width: 8),
            Text('Delete', style: TextStyle(color: AppTheme.danger(ctx))),
          ],
        ),
      ),
    ],
  );
}

List<RecordColumn<WarehouseZoneModel>> _columns(
  List<WarehouseZoneModel> zones,
  List<String> locations,
) => [
  RecordColumn(
    'Rack',
    flex: 3,
    by: (z) => z.zoneName.trim().toLowerCase(),
    cell: (context, z) => NameCell(
      z.zoneName.trim().isEmpty ? 'No name' : z.zoneName,
      picture: ToyBlock(
        icon: Icons.shelves,
        color: z.isActive
            ? AppTheme.indigo(context)
            : AppTheme.textMute(context),
        size: 40,
      ),
      line: [
        if (!z.isActive) 'Not in use',
        if (!Records.roomFor(context, 640)) _placeOf(z),
        if (!Records.roomFor(context, 760) && z.binCode.isNotEmpty)
          'Number ${z.binCode}',
        if (!Records.roomFor(context, 1000)) z.description,
      ].where((w) => w.isNotEmpty).join(', '),
    ),
  ),
  RecordColumn(
    'Place',
    from: 640,
    by: (z) => _placeOf(z).toLowerCase(),
    cell: (_, z) => TextCell(_placeOf(z)),
  ),
  RecordColumn(
    'Number',
    width: 100,
    from: 760,
    by: (z) => z.binCode.isEmpty ? null : z.binCode.toLowerCase(),
    cell: (_, z) => TextCell(z.binCode),
  ),
  if (zones.any((z) => z.description.isNotEmpty))
    RecordColumn(
      'What it is for',
      flex: 3,
      from: 1000,
      cell: (_, z) => TextCell(z.description),
    ),
  RecordColumn(
    'How full',
    width: 150,
    by: (z) => z.capacity > 0 && z.currentStock > 0
        ? -z.currentStock / z.capacity
        : null,
    cell: (context, z) {
      final use = warehouseCapacityOf([z]);
      if (use.capacity <= 0 || use.used <= 0) return const TextCell('');
      final color = AppTheme.adaptiveAccent(context, use.color);
      return Row(
        spacing: 10,
        children: [
          Expanded(
            child: _FullBar(ratio: use.ratio, color: color),
          ),
          SizedBox(
            width: 38 * MediaQuery.textScalerOf(context).scale(1),
            child: FigureCell('${use.percent}%', color: color),
          ),
        ],
      );
    },
  ),
  RecordColumn(
    'Pieces',
    width: 84,
    end: true,
    from: 700,
    by: (z) => z.currentStock,
    cell: (_, z) => FigureCell(z.currentStock > 0 ? '${z.currentStock}' : null),
  ),
  RecordColumn(
    'Pieces that fit',
    width: 96,
    end: true,
    from: 860,
    by: (z) => z.capacity,
    cell: (_, z) =>
        FigureCell(z.capacity > 0 ? '${z.capacity}' : null, strong: false),
  ),
  RecordColumn(
    '',
    width: 40,
    cell: (_, z) => _ZoneMenu(zone: z, locations: locations),
  ),
];

/// The whole warehouse, and beside it each place of its own, so that the one
/// that is full is seen before the zones are read.
class _Places extends StatelessWidget {
  const _Places({required this.zones, required this.places});

  final List<WarehouseZoneModel> zones;
  final Map<String, List<WarehouseZoneModel>> places;

  @override
  Widget build(BuildContext context) {
    final all = _WarehouseSummary(zones: zones);
    if (places.length < 2) return all;
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 12.0;
        final cards = [
          for (final MapEntry(key: name, value: zones) in places.entries)
            _placeCard(context, name, zones),
        ];
        // Side by side while each can still be read.
        final each = (box.maxWidth - 380 - gap * cards.length) / cards.length;
        if (each >= 190) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: gap,
            children: [
              Expanded(flex: 3, child: all),
              for (final card in cards) Expanded(flex: 2, child: card),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: gap,
          children: [
            all,
            Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final card in cards) SizedBox(width: 230, child: card),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _placeCard(
    BuildContext context,
    String name,
    List<WarehouseZoneModel> zones,
  ) {
    final use = warehouseCapacityOf(zones);
    final filled = use.capacity > 0 && use.used > 0;
    final color = AppTheme.adaptiveAccent(context, use.color);
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(child: Text(_zoneCount(zones.length), style: quiet)),
              if (filled)
                Text(
                  '${use.percent}% full',
                  style: quiet.copyWith(
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
            ],
          ),
          if (filled) ...[
            const SizedBox(height: 12),
            _FullBar(ratio: use.ratio, color: color),
          ],
        ],
      ),
    );
  }
}

class _ZoneCard extends StatelessWidget {
  final WarehouseZoneModel zone;
  final List<String> locations;

  const _ZoneCard({required this.zone, required this.locations});

  @override
  Widget build(BuildContext context) {
    final use = warehouseCapacityOf([zone]);
    final filled = use.capacity > 0 && use.used > 0;
    final color = AppTheme.adaptiveAccent(context, use.color);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: RecordCard(
        leading: ToyBlock(
          icon: Icons.shelves,
          color: AppTheme.indigo(context),
          size: 40,
        ),
        title: zone.zoneName,
        subtitle: [
          if (zone.binCode.isNotEmpty) 'Number ${zone.binCode}',
          if (zone.description.isNotEmpty) zone.description,
        ].join(', '),
        badges: [
          if (!zone.isActive)
            StatusBadge('Not in use', color: AppTheme.textSec(context)),
        ],
        amount: filled ? '${zone.currentStock}' : null,
        amountColor: color,
        note: filled
            ? 'of ${zone.capacity}'
            : zone.capacity > 0
            ? 'Room for ${zone.capacity}'
            : null,
        trailing: _ZoneMenu(zone: zone, locations: locations),
        footer: filled
            ? Padding(
                padding: const EdgeInsets.only(right: 10),
                child: _FullBar(ratio: use.ratio, color: color),
              )
            : null,
      ),
    );
  }
}

class _ZoneFormSheet extends StatefulWidget {
  final WarehouseZoneModel? zone;
  final List<String> locations;

  const _ZoneFormSheet({this.zone, required this.locations});

  @override
  State<_ZoneFormSheet> createState() => _ZoneFormSheetState();
}

class _ZoneFormSheetState extends State<_ZoneFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late String? _selectedLocation;
  late final TextEditingController _zoneNameController;
  late final TextEditingController _binCodeController;
  late final TextEditingController _descriptionController;
  late final TextEditingController _capacityController;
  bool _isSubmitting = false;

  /// Why it was not saved. Told in the sheet: a message at the bottom of the
  /// page stands behind it, and the button seemed to do nothing.
  String? _problem;

  bool get _isEditing => widget.zone != null;
  bool get _hasLocation => _selectedLocation?.isNotEmpty ?? false;

  @override
  void initState() {
    super.initState();
    _selectedLocation = widget.zone?.locationName;
    _zoneNameController = TextEditingController(
      text: widget.zone?.zoneName ?? '',
    );
    _binCodeController = TextEditingController(
      text: widget.zone?.binCode ?? '',
    );
    _descriptionController = TextEditingController(
      text: widget.zone?.description ?? '',
    );
    _capacityController = TextEditingController(
      text: widget.zone != null && widget.zone!.capacity > 0
          ? widget.zone!.capacity.toString()
          : '',
    );
  }

  @override
  void dispose() {
    _zoneNameController.dispose();
    _binCodeController.dispose();
    _descriptionController.dispose();
    _capacityController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Also asks for the location, so there is one below.
    if (!checkForm(_formKey)) return;
    setState(() {
      _isSubmitting = true;
      _problem = null;
    });

    final now = DateTime.now();
    final zone = WarehouseZoneModel(
      id: widget.zone?.id ?? '',
      locationName: _selectedLocation!,
      zoneName: _zoneNameController.text.trim(),
      binCode: _binCodeController.text.trim(),
      description: _descriptionController.text.trim(),
      capacity: int.tryParse(_capacityController.text) ?? 0,
      currentStock: widget.zone?.currentStock ?? 0,
      isActive: widget.zone?.isActive ?? true,
      createdAt: widget.zone?.createdAt ?? now,
      updatedAt: now,
    );

    final provider = context.read<WarehouseZoneProvider>();
    bool success;
    if (_isEditing) {
      success = await provider.updateZone(zone);
    } else {
      success = (await provider.addZone(zone)) != null;
    }

    if (!mounted) return;
    setState(() {
      _isSubmitting = false;
      if (!success) {
        _problem = provider.errorMessage ?? 'Could not save. Try again.';
      }
    });

    if (success) {
      showSuccessOverlay(
        context,
        message: _isEditing ? 'Rack saved' : 'Rack added',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return SlideUpSheet(
      title: _isEditing ? 'Edit rack' : 'New rack',
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          16,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FormField<String>(
                validator: (_) =>
                    _selectedLocation == null || _selectedLocation!.isEmpty
                    ? 'Choose a place'
                    : null,
                builder: (field) => InkWell(
                  borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                  onTap: () async {
                    final result = await showSearchablePicker(
                      context: context,
                      title: 'Place',
                      selectedValue: _selectedLocation,
                      items: widget.locations
                          .map(
                            (l) => PickerItem(
                              value: l,
                              label: l,
                              icon: Icons.location_on_rounded,
                              iconColor: AppTheme.primary(context),
                            ),
                          )
                          .toList(),
                    );
                    if (result != null && mounted) {
                      setState(() => _selectedLocation = result);
                      field.didChange(result);
                    }
                  },
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Place',
                      prefixIcon: const Icon(Icons.location_on_rounded),
                      suffixIcon: const Icon(Icons.expand_more_rounded),
                      errorText: field.errorText,
                    ),
                    child: Text(
                      _hasLocation ? _selectedLocation! : 'Choose',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: _hasLocation ? null : AppTheme.textSec(context),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _zoneNameController,
                decoration: const InputDecoration(
                  labelText: 'Name of the rack',
                  prefixIcon: Icon(Icons.shelves),
                  hintText: 'Like: Rack A',
                ),
                validator: (v) => v == null || v.trim().isEmpty
                    ? 'Write the name of the rack'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _binCodeController,
                decoration: const InputDecoration(
                  labelText: 'Number on it (optional)',
                  prefixIcon: Icon(Icons.tag_rounded),
                  hintText: 'Like: A-01-01',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionController,
                decoration: const InputDecoration(
                  labelText: 'Description (optional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _capacityController,
                decoration: const InputDecoration(
                  labelText: 'Pieces that fit (optional)',
                  prefixIcon: Icon(Icons.all_inbox_rounded),
                  helperText: 'Leave it empty if you do not know.',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              if (_problem case final problem?) ...[
                const SizedBox(height: 14),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    problem,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.danger(context),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              _isSubmitting
                  ? SizedBox(
                      height: 54,
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppTheme.primary(context),
                          ),
                        ),
                      ),
                    )
                  : ShimmerButton(
                      label: _isEditing ? 'Save' : 'New rack',
                      onPressed: _save,
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Capacity across a set of zones, and the colour that describes it.
///
/// Same thresholds the individual zone cards use, so a location badge and the
/// cards inside it can never disagree about what "nearly full" means.
class WarehouseCapacity {
  const WarehouseCapacity({
    required this.capacity,
    required this.used,
    required this.overCapacity,
  });

  final int capacity;
  final int used;

  /// Zones holding more than they are rated for.
  final int overCapacity;

  double get ratio => capacity > 0 ? (used / capacity).clamp(0.0, 1.0) : 0.0;
  int get percent => (ratio * 100).round();
  int get free => capacity - used < 0 ? 0 : capacity - used;

  Color get color => ratio > 0.9
      ? AppTheme.dangerColor
      : ratio > 0.7
      ? AppTheme.warningColor
      : AppTheme.successColor;
}

WarehouseCapacity warehouseCapacityOf(List<WarehouseZoneModel> zones) {
  var capacity = 0;
  var used = 0;
  var over = 0;
  for (final z in zones) {
    capacity += z.capacity;
    used += z.currentStock;
    if (z.capacity > 0 && z.currentStock > z.capacity) over++;
  }
  return WarehouseCapacity(capacity: capacity, used: used, overCapacity: over);
}

/// The whole warehouse in a sentence: how full it is, how many zones there are,
/// and whether anything holds more than it is rated for.
class _WarehouseSummary extends StatelessWidget {
  const _WarehouseSummary({required this.zones});

  final List<WarehouseZoneModel> zones;

  @override
  Widget build(BuildContext context) {
    final use = warehouseCapacityOf(zones);
    final idle = zones.where((z) => !z.isActive).length;
    final places = zones.map(_placeOf).toSet().length;
    final count =
        '${_zoneCount(zones.length)} in '
        '${places == 1 ? '1 place' : '$places places'}'
        '${idle == 0 ? '' : ', $idle not in use'}';
    // Rated, but nothing written down as stored: "0% full" would say that the
    // warehouse is empty, which nobody told us.
    final filled = use.capacity > 0 && use.used > 0;

    return GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            filled
                ? '${use.percent}% full, room for ${use.free} more'
                : use.capacity > 0
                ? 'Room for ${use.capacity} pieces'
                : count,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            filled
                ? '${countText(use.used)} of ${piecesSaid(use.capacity)}. $count.'
                : use.capacity > 0
                ? '$count.'
                : 'Write how many pieces fit on a rack, and you see here how '
                      'much room there is.',
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppTheme.textSec(context),
            ),
          ),
          if (filled) ...[
            const SizedBox(height: 12),
            _FullBar(
              ratio: use.ratio,
              color: AppTheme.adaptiveAccent(context, use.color),
            ),
          ],
          if (use.overCapacity > 0) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: StatusBadge(
                use.overCapacity == 1
                    ? '1 rack is too full'
                    : '${use.overCapacity} racks are too full',
                color: AppTheme.danger(context),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// How full a zone or the warehouse is.
class _FullBar extends StatelessWidget {
  const _FullBar({required this.ratio, required this.color});

  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: ratio,
    minHeight: 8,
    borderRadius: BorderRadius.circular(AppTheme.radiusSM),
    backgroundColor: AppTheme.well(context),
    color: color,
  );
}
