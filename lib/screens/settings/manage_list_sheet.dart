/// The "manage this list" editor behind Categories, Companies, Sub-categories
/// and Locations.
///
/// Extracted from the Settings screen because it has a second, independent
/// entry point: Stock In, Stock Transfer and Stock Adjustment all send someone
/// here when a product has no locations to pick from. That path used to depend
/// on the whole 3000-line Settings screen being built just to open a sheet.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';

String _newLabel(String addLabel) =>
    addLabel.trim().isEmpty ? 'New name' : 'New ${addLabel.trim()} name';

/// "6 companies", "1 unit".
String _countOf(String addLabel, int count) {
  final one = addLabel.trim().isEmpty ? 'item' : addLabel.trim();
  if (count == 1) return '1 $one';
  return one.endsWith('y')
      ? '$count ${one.substring(0, one.length - 1)}ies'
      : '$count ${one}s';
}

void showManageListSheet(
  BuildContext context, {
  required String title,
  required IconData icon,
  required List<String> Function() getItems,
  required Future<bool> Function(String) onAdd,
  required Future<bool> Function(String) onRemove,
  Future<bool> Function(String oldName, String newName)? onRename,
  String addLabel = '',
}) {
  final textCtrl = TextEditingController();
  final focusNode = FocusNode();
  final sheetController = DraggableScrollableController();
  String? errorText;

  showModalBottomSheet<void>(
    context: context,
    constraints: Responsive.sheetConstraints(context),
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetCtx) => MediaQuery.removeViewInsets(
      removeBottom: true,
      context: sheetCtx,
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final items = getItems();

          Future<void> handleAdd() async {
            final name = textCtrl.text.trim();
            if (name.isEmpty) return;
            final ok = await onAdd(name);
            // Closed while it was being saved.
            if (!ctx.mounted) return;
            if (ok) {
              textCtrl.clear();
              HapticFeedback.lightImpact();
              setSheetState(() => errorText = null);
              focusNode.requestFocus();
            } else {
              setSheetState(() => errorText = '"$name" is already there');
            }
          }

          return DraggableScrollableSheet(
            controller: sheetController,
            initialChildSize: 0.7,
            minChildSize: 0.35,
            maxChildSize: 0.95,
            snap: true,
            snapSizes: const [0.7, 0.95],
            builder: (sheetContext, scrollController) {
              final keyboardHeight = MediaQuery.viewInsetsOf(sheetCtx).bottom;
              if (keyboardHeight > 0 && sheetController.isAttached) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (sheetController.isAttached &&
                      sheetController.size < 0.9) {
                    sheetController.animateTo(
                      0.95,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOut,
                    );
                  }
                });
              }
              return Container(
                decoration: BoxDecoration(
                  color: AppTheme.surface(context),
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppTheme.radiusXL),
                  ),
                ),
                // For the ripples, which this colour would hide.
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppTheme.dividerStrongC(context),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: Theme.of(
                                      context,
                                    ).textTheme.headlineSmall,
                                  ),
                                  Text(
                                    _countOf(addLabel, items.length),
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.textSec(context),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Close',
                              onPressed: () => Navigator.pop(sheetCtx),
                              icon: const Icon(Icons.close_rounded),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: textCtrl,
                                focusNode: focusNode,
                                decoration: InputDecoration(
                                  labelText: _newLabel(addLabel),
                                  errorText: errorText,
                                ),
                                textCapitalization: TextCapitalization.words,
                                onChanged: (_) {
                                  if (errorText != null) {
                                    setSheetState(() => errorText = null);
                                  }
                                },
                                onSubmitted: (_) => handleAdd(),
                              ),
                            ),
                            const SizedBox(width: 10),
                            ShimmerButton(
                              label: 'Add',
                              fullWidth: false,
                              onPressed: handleAdd,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: items.isEmpty
                            ? Padding(
                                padding: EdgeInsets.only(
                                  bottom: keyboardHeight,
                                ),
                                child: EmptyStateWidget(
                                  icon: icon,
                                  title: 'Nothing here yet',
                                  subtitle: 'Write a name above and tap Add.',
                                ),
                              )
                            : ListView.separated(
                                controller: scrollController,
                                padding: EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  8,
                                  keyboardHeight + 16,
                                ),
                                itemCount: items.length,
                                // From where the names begin, past the block.
                                separatorBuilder: (_, _) =>
                                    const Divider(indent: 48, endIndent: 12),
                                itemBuilder: (_, i) {
                                  final renameCb = onRename;
                                  return _ManageListItem(
                                    name: items[i],
                                    onEdit: renameCb != null
                                        ? () => _showRenameSheet(
                                            ctx,
                                            title: title,
                                            currentName: items[i],
                                            onRename: renameCb,
                                            onSuccess: () {
                                              setSheetState(() {});
                                            },
                                          )
                                        : null,
                                    onRemove: () async {
                                      final confirmed =
                                          await _showRemoveConfirmation(
                                            ctx,
                                            items[i],
                                          );
                                      if (confirmed) {
                                        await onRemove(items[i]);
                                        if (!ctx.mounted) return;
                                        HapticFeedback.lightImpact();
                                        setSheetState(() {});
                                      }
                                    },
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  ).whenComplete(() {
    textCtrl.dispose();
    focusNode.dispose();
    // The sheet controller was created alongside the other two and never
    // released, so every visit to this sheet leaked one.
    sheetController.dispose();
  });
}

Future<void> _showRenameSheet(
  BuildContext context, {
  required String title,
  required String currentName,
  required Future<bool> Function(String oldName, String newName) onRename,
  required VoidCallback onSuccess,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    constraints: Responsive.sheetConstraints(context),
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _RenameItemSheet(
      currentName: currentName,
      onRename: onRename,
      onSuccess: onSuccess,
    ),
  );
}

class _RenameItemSheet extends StatefulWidget {
  final String currentName;
  final Future<bool> Function(String oldName, String newName) onRename;
  final VoidCallback onSuccess;

  const _RenameItemSheet({
    required this.currentName,
    required this.onRename,
    required this.onSuccess,
  });

  @override
  State<_RenameItemSheet> createState() => _RenameItemSheetState();
}

class _RenameItemSheetState extends State<_RenameItemSheet> {
  late final TextEditingController _nameCtrl;
  String? _errorText;
  var _isLoading = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.currentName)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.currentName.length,
      );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isLoading) return;
    final newName = _nameCtrl.text.trim();
    if (newName.isEmpty) {
      setState(() => _errorText = 'Enter a name');
      return;
    }
    if (newName == widget.currentName) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _errorText = null;
      _isLoading = true;
    });
    final ok = await widget.onRename(widget.currentName, newName);
    if (!mounted) return;
    setState(() => _isLoading = false);
    if (ok) {
      Navigator.pop(context);
      widget.onSuccess();
    } else {
      final msg =
          context.read<SettingsProvider>().errorMessage ??
          'Name already exists or rename failed.';
      setState(() => _errorText = msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface(context),
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppTheme.radiusXL),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.dividerStrongC(context),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Change the name',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: _isLoading
                          ? null
                          : () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'It changes everywhere, also on your products and in the '
                  'stock history.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameCtrl,
                  enabled: !_isLoading,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  scrollPadding: const EdgeInsets.only(bottom: 100),
                  decoration: InputDecoration(
                    labelText: 'Name',
                    hintText: widget.currentName,
                    errorText: _errorText,
                  ),
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 20),
                ShimmerButton(
                  label: _isLoading ? 'Saving…' : 'Save',
                  onPressed: _isLoading ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<bool> _showRemoveConfirmation(
  BuildContext context,
  String itemName,
) async {
  return await showModalBottomSheet<bool>(
        context: context,
        constraints: Responsive.sheetConstraints(context),
        backgroundColor: Colors.transparent,
        builder: (ctx) => Container(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          decoration: BoxDecoration(
            color: AppTheme.surface(context),
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppTheme.radiusXL),
            ),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Remove "$itemName"?',
                  style: Theme.of(ctx).textTheme.headlineSmall,
                ),
                const SizedBox(height: 6),
                Text(
                  'Products that already have it will not change.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: AppTheme.textSec(context),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Keep it'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppTheme.danger(ctx),
                        ),
                        child: const Text('Remove'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ) ??
      false;
}

class _ManageListItem extends StatelessWidget {
  final String name;
  final VoidCallback? onEdit;
  final VoidCallback onRemove;

  const _ManageListItem({
    required this.name,
    this.onEdit,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          LetterBlock(name, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (onEdit != null)
            IconButton(
              tooltip: 'Change the name',
              onPressed: onEdit,
              icon: Icon(
                Icons.edit_rounded,
                size: 20,
                color: AppTheme.iconMute(context),
              ),
            ),
          IconButton(
            tooltip: 'Remove',
            onPressed: onRemove,
            icon: Icon(
              Icons.close_rounded,
              size: 20,
              color: AppTheme.iconMute(context),
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// The three product-attribute lists
// -----------------------------------------------------------------------------

/// The action ids a settings route may carry to open one of these directly.
class ManageListAction {
  ManageListAction._();

  static const String companies = 'companies';
  static const String sizes = 'sizes';
  static const String locations = 'locations';
  static const String units = 'units';

  static const List<String> all = [companies, sizes, locations, units];
}

/// Opens the editor named by [action], or does nothing for an unknown one.
///
/// Named openers rather than four call sites passing the same eight closures:
/// the Locations editor is reachable from Settings *and* from Stock In, Stock
/// Transfer and Stock Adjustment, and those copies had already drifted — the
/// deep-linked one skipped the product refresh a rename needs, so renaming a
/// location from a stock screen left every product still showing the old name
/// until the next reload.
void showManageListAction(BuildContext context, String action) {
  switch (action) {
    case ManageListAction.companies:
      showManageCompaniesSheet(context);
    case ManageListAction.sizes:
      showManageSizesSheet(context);
    case ManageListAction.locations:
      showManageLocationsSheet(context);
    case ManageListAction.units:
      showManageUnitsSheet(context);
  }
}

void showManageCompaniesSheet(BuildContext context) => showManageListSheet(
  context,
  title: 'Companies',
  icon: Icons.business_rounded,
  getItems: () => context.read<SettingsProvider>().companies,
  onAdd: (name) => context.read<SettingsProvider>().addCompany(name),
  onRemove: (name) => context.read<SettingsProvider>().removeCompany(name),
  onRename: (oldName, newName) =>
      _renameThenRefresh(context, (s) => s.renameCompany(oldName, newName)),
  addLabel: 'company',
);

void showManageSizesSheet(BuildContext context) => showManageListSheet(
  context,
  title: 'Sub-categories',
  icon: Icons.label_rounded,
  getItems: () => context.read<SettingsProvider>().sizes,
  onAdd: (name) => context.read<SettingsProvider>().addSize(name),
  onRemove: (name) => context.read<SettingsProvider>().removeSize(name),
  onRename: (oldName, newName) =>
      _renameThenRefresh(context, (s) => s.renameSize(oldName, newName)),
  addLabel: 'sub-category',
);

void showManageLocationsSheet(BuildContext context) => showManageListSheet(
  context,
  title: 'Locations',
  icon: Icons.location_on_rounded,
  getItems: () => context.read<SettingsProvider>().locations,
  onAdd: (name) => context.read<SettingsProvider>().addLocation(name),
  onRemove: (name) => context.read<SettingsProvider>().removeLocation(name),
  onRename: (oldName, newName) =>
      _renameThenRefresh(context, (s) => s.renameLocation(oldName, newName)),
  addLabel: 'location',
);

void showManageUnitsSheet(BuildContext context) => showManageListSheet(
  context,
  title: 'Units',
  icon: Icons.straighten_rounded,
  getItems: () => context.read<SettingsProvider>().units,
  onAdd: (name) => context.read<SettingsProvider>().addUnit(name),
  onRemove: (name) => context.read<SettingsProvider>().removeUnit(name),
  onRename: (oldName, newName) =>
      _renameThenRefresh(context, (s) => s.renameUnit(oldName, newName)),
  addLabel: 'unit',
);

/// A rename rewrites the value on every matching product, so the in-memory
/// product list has to be re-read or the old name lingers in the UI.
Future<bool> _renameThenRefresh(
  BuildContext context,
  Future<bool> Function(SettingsProvider) rename,
) async {
  final ok = await rename(context.read<SettingsProvider>());
  if (ok && context.mounted) {
    context.read<ProductProvider>().refreshProducts();
  }
  return ok;
}
