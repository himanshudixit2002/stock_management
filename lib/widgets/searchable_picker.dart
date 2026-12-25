import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/theme.dart';
import '../guide/guide_parts.dart';
import '../utils/responsive.dart';
import 'animations.dart';
import 'show_sheet.dart';

class PickerItem {
  final String value;
  final String label;
  final String? subtitle;
  final IconData? icon;
  final Color? iconColor;

  /// A picture of its own, in place of [icon].
  final Widget? leading;
  final bool isAction;

  const PickerItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.iconColor,
    this.leading,
    this.isAction = false,
  });
}

/// [find] looks for what was typed in a way of its own, best first.
Future<String?> showSearchablePicker({
  required BuildContext context,
  required List<PickerItem> items,
  String? selectedValue,
  String title = 'Select',
  String searchHint = 'Type to narrow list',
  String? addNewLabel,
  String? addNewValue,
  List<PickerItem> Function(String words)? find,
}) {
  return showSheet<String>(
    context: context,
    constraints: Responsive.sheetConstraints(context),
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppTheme.surface(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppTheme.radiusXL),
      ),
    ),
    builder: (_) => _SearchablePickerSheet(
      items: items,
      selectedValue: selectedValue,
      title: title,
      searchHint: searchHint,
      addNewLabel: addNewLabel,
      addNewValue: addNewValue,
      find: find,
    ),
  );
}

class _SearchablePickerSheet extends StatefulWidget {
  const _SearchablePickerSheet({
    required this.items,
    required this.selectedValue,
    required this.title,
    required this.searchHint,
    required this.addNewLabel,
    required this.addNewValue,
    required this.find,
  });

  /// What fits the words that were typed, best first. Without it, whatever has
  /// them in its name.
  final List<PickerItem> Function(String words)? find;

  final List<PickerItem> items;
  final String? selectedValue;
  final String title;
  final String searchHint;
  final String? addNewLabel;
  final String? addNewValue;

  @override
  State<_SearchablePickerSheet> createState() => _SearchablePickerSheetState();
}

class _SearchablePickerSheetState extends State<_SearchablePickerSheet> {
  final _searchCtrl = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectableItems = widget.items.where((i) => !i.isAction).toList();
    final filtered = _search.trim().isEmpty
        ? selectableItems
        : widget.find != null
        ? widget.find!(_search)
        : selectableItems.where((item) {
            final q = _search.toLowerCase();
            if (item.label.toLowerCase().contains(q)) return true;
            if (item.subtitle != null &&
                item.subtitle!.toLowerCase().contains(q)) {
              return true;
            }
            return false;
          }).toList();

    final keyboardHeight = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;
    final primary = AppTheme.primary(context);
    final inMiddle = SheetInMiddle.isHere(context);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardHeight),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 10),
              Center(child: const SheetHandle(width: 40)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.textPri(context),
                                ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            '${filtered.length} ${filtered.length == 1 ? 'option' : 'options'}',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: AppTheme.textTer(context),
                                  fontFeatures: AppTheme.tabular,
                                ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppTheme.textSec(context),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: TextField(
                  controller: _searchCtrl,
                  // On a computer the keys are there already. On a phone the
                  // keyboard would cover the list.
                  autofocus: inMiddle,
                  onSubmitted: inMiddle && filtered.isNotEmpty
                      ? (_) => Navigator.pop(context, filtered.first.value)
                      : null,
                  keyboardType: TextInputType.text,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: widget.searchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: _search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _search = '');
                            },
                          ),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _search.isEmpty
                                ? 'No options available'
                                : 'No matches for "$_search"',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: AppTheme.textSec(context)),
                          ),
                        ),
                      )
                    : ListView.builder(
                        key: GuidePart.picker,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                        itemCount: filtered.length,
                        itemBuilder: (_, i) {
                          final item = filtered[i];
                          final isSelected = item.value == widget.selectedValue;
                          final tile = Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: ListTile(
                              dense: true,
                              // Painted, as it is the one that Enter takes.
                              selected:
                                  isSelected ||
                                  inMiddle && _search.isNotEmpty && i == 0,
                              selectedTileColor: AppTheme.tint(
                                context,
                                primary,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppTheme.radiusSM + 2,
                                ),
                              ),
                              leading: item.leading != null
                                  ? item.leading
                                  : item.icon != null
                                  ? Icon(
                                      item.icon,
                                      size: 20,
                                      color: item.iconColor == null
                                          ? (isSelected
                                                ? primary
                                                : AppTheme.textSec(context))
                                          : AppTheme.adaptiveAccent(
                                              context,
                                              item.iconColor!,
                                            ),
                                    )
                                  : null,
                              title: Text(
                                item.label,
                                style: TextStyle(
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  fontSize: 14.5,
                                  color: isSelected
                                      ? AppTheme.primaryText(context)
                                      : AppTheme.textPri(context),
                                ),
                              ),
                              subtitle: item.subtitle != null
                                  ? Text(
                                      item.subtitle!,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: AppTheme.textSec(context),
                                      ),
                                    )
                                  : null,
                              trailing: isSelected
                                  ? Icon(
                                      Icons.check_circle_rounded,
                                      color: primary,
                                      size: 20,
                                    )
                                  : null,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                Navigator.pop(context, item.value);
                              },
                            ),
                          );
                          return i < 12
                              ? FadeSlideIn(index: i, child: tile)
                              : tile;
                        },
                      ),
              ),
              if (widget.addNewLabel != null && widget.addNewValue != null)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    color: AppTheme.surface(context),
                    border: Border(
                      top: BorderSide(color: AppTheme.dividerC(context)),
                    ),
                  ),
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context, widget.addNewValue),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(widget.addNewLabel!),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
