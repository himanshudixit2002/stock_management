import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/serial_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/serial_provider.dart';
import '../../providers/service_job_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/provider_error_banner.dart';
import '../../widgets/record_card.dart';
import 'register_serials_sheet.dart';
import 'serial_detail_sheet.dart';

/// The serial register: search, filter and act on individual tracked units.
class SerialRegisterScreen extends StatefulWidget {
  const SerialRegisterScreen({super.key});

  @override
  State<SerialRegisterScreen> createState() => _SerialRegisterScreenState();
}

class _SerialRegisterScreenState extends State<SerialRegisterScreen> {
  final TextEditingController _search = TextEditingController();
  SerialStatus? _statusFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  void _load() {
    final companyId = context.read<SettingsProvider>().companyId;
    if (companyId.isEmpty) return;
    // An old problem would outlive the list that arrives now.
    context.read<SerialProvider>()
      ..clearError()
      ..initialize(companyId: companyId);
    // The detail sheet shows each unit's repair history, which is the
    // point of identifying a unit after it has been sold.
    context.read<ServiceJobProvider>().initialize(companyId: companyId);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<SerialModel> _filtered(List<SerialModel> serials) {
    final query = SerialModel.normalizeSerial(_search.text);
    return serials.where((serial) {
      if (_statusFilter != null && serial.status != _statusFilter) return false;
      if (query.isEmpty) return true;
      return serial.serialKey.contains(query) ||
          serial.productName.toUpperCase().contains(query);
    }).toList();
  }

  /// Looks a serial up on the server when the register's loaded page does not
  /// contain it — the page is capped, so a catalog of thousands would otherwise
  /// make search look broken for older units.
  Future<void> _searchRemote() async {
    final raw = _search.text.trim();
    if (raw.isEmpty) return;
    final provider = context.read<SerialProvider>()..clearError();
    final found = await provider.lookup(raw);
    if (!mounted) return;
    if (found == null) {
      // When nobody could look, the strip above the list says so.
      if (provider.errorMessage == null) {
        showInfoSnackBar(context, 'No unit has the number "$raw".');
      }
      return;
    }
    _open(found);
  }

  Future<void> _open(SerialModel serial) async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    await showResponsiveBottomSheet<void>(
      context: context,
      maxHeightFactor: 0.9,
      builder: (_) => SerialDetailSheet(
        serial: serial,
        userId: user.uid,
        userName: user.name,
      ),
    );
    _sheetClosed();
  }

  Future<void> _register() async {
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    await showResponsiveBottomSheet<void>(
      context: context,
      maxHeightFactor: 0.9,
      builder: (_) => RegisterSerialsSheet(
        products: context.read<ProductProvider>().analyticsProducts,
        userId: user.uid,
        userName: user.name,
      ),
    );
    _sheetClosed();
  }

  /// A sheet tells itself what went wrong in it. The page would take that for a
  /// list that did not load.
  void _sheetClosed() {
    if (mounted) context.read<SerialProvider>().clearError();
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.viewSerials,
      featureName: 'Serial Numbers',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final provider = context.watch<SerialProvider>();
    final canManage = context.select<AuthProvider, bool>(
      (a) =>
          a.currentUser?.hasPermission(AppPermissions.manageSerials) ?? false,
    );
    final serials = _filtered(provider.serials);
    final counts = provider.statusCounts;
    final loaded = provider.serials.length;
    final side = Responsive.sideInPage(context, 860);

    return AppScreenScaffold(
      icon: Icons.qr_code_2_rounded,
      title: 'Serial Numbers',
      // Only the newest 500 are loaded; the rest are found by their number.
      subtitle: switch (loaded) {
        0 => null,
        1 => '1 unit',
        >= 500 => '$loaded+ units',
        _ => '$loaded units',
      },
      iconColor: AppTheme.indigoColor,
      isLoading: provider.isLoading && provider.serials.isEmpty,
      // Left out where the page itself has a button.
      floatingActionButton:
          canManage &&
              loaded > 0 &&
              (serials.isNotEmpty || _search.text.trim().isEmpty)
          ? FloatingActionButton.extended(
              onPressed: _register,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add units'),
            )
          : null,
      isEmpty: provider.serials.isEmpty && !provider.isLoading,
      emptyState: provider.errorMessage != null
          ? EmptyStateWidget(
              icon: Icons.cloud_off_rounded,
              title: 'The units did not load',
              subtitle: provider.errorMessage,
              buttonText: 'Try again',
              onButtonPressed: _load,
            )
          : EmptyStateWidget(
              icon: Icons.qr_code_2_rounded,
              title: 'No units with serial numbers yet',
              subtitle:
                  'Save each unit with its own number, for warranty, returns and recalls.',
              buttonText: canManage ? 'Add units' : null,
              onButtonPressed: canManage ? _register : null,
            ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (provider.errorMessage != null)
            ProviderErrorBanner(
              message: provider.errorMessage!,
              onDismiss: provider.clearError,
            ),
          Padding(
            padding: EdgeInsets.fromLTRB(side, 8, side, 4),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _searchRemote(),
              decoration: InputDecoration(
                hintText: 'Search serial or product',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () => setState(_search.clear),
                      ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side, vertical: 6),
            child: Row(
              spacing: 8,
              children: [
                FilterChip(
                  label: const Text('All'),
                  selected: _statusFilter == null,
                  onSelected: (_) => setState(() => _statusFilter = null),
                ),
                for (final status in SerialStatus.values)
                  if ((counts[status] ?? 0) > 0)
                    FilterChip(
                      label: Text(
                        '${SerialModel.statusLabelOf(status)} '
                        '(${counts[status]})',
                      ),
                      selected: _statusFilter == status,
                      onSelected: (_) => setState(
                        () => _statusFilter = _statusFilter == status
                            ? null
                            : status,
                      ),
                    ),
              ],
            ),
          ),
          Expanded(
            child: serials.isEmpty
                ? _NoMatches(
                    query: _search.text.trim(),
                    onSearchRemote: _searchRemote,
                  )
                : ListView.builder(
                    padding: EdgeInsets.fromLTRB(side, 4, side, 96),
                    itemCount: serials.length,
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _SerialCard(
                        serial: serials[i],
                        index: i,
                        onTap: () => _open(serials[i]),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.query, required this.onSearchRemote});

  final String query;
  final VoidCallback onSearchRemote;

  @override
  Widget build(BuildContext context) => query.isEmpty
      ? const EmptyStateWidget(
          icon: Icons.qr_code_2_rounded,
          title: 'Nothing here',
          subtitle: 'Tap "All" to see every unit.',
        )
      // The register shows a capped page, so a miss here is not proof the unit
      // does not exist.
      : EmptyStateWidget(
          icon: Icons.search_off_rounded,
          title: 'Not in this list',
          subtitle: 'Older units are not shown here. Look for the full number.',
          buttonText: 'Look in all units',
          onButtonPressed: onSearchRemote,
        );
}

class _SerialCard extends StatelessWidget {
  const _SerialCard({
    required this.serial,
    required this.index,
    required this.onTap,
  });

  final SerialModel serial;
  final int index;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final warranty = serial.isUnderWarranty
        ? 'Warranty until ${AppDates.day.format(serial.warrantyUntil!)}'
        : null;
    // On a phone it stands under the words. At the side the date was broken in
    // two, or lost its year, and the name of the product its end.
    final under =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        600;
    return AnimatedListItem(
      index: index,
      child: RecordCard(
        leading: ProductAvatar(look: ProductLook.named(serial.productName)),
        title: serial.serialNumber,
        subtitle: [
          if (serial.productName.isNotEmpty) serial.productName,
          if (serial.location.isNotEmpty) serial.location,
          if (serial.batchNumber.isNotEmpty) 'batch ${serial.batchNumber}',
        ].join(', '),
        badges: [
          StatusBadge(
            serial.statusLabel,
            color: serialStatusColor(serial.status),
          ),
          if (under && warranty != null)
            Text(
              warranty,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSec(context),
              ),
            ),
        ],
        note: under ? null : warranty,
        onTap: onTap,
      ),
    );
  }
}
