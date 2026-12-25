import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../models/unit_conversion_rule.dart';
import '../../providers/audit_log_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../services/unit_conversion_planner.dart';
import '../../utils/desk.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/unit_conversion.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/show_sheet.dart';
import 'settings_context.dart';
import 'settings_page_shell.dart';
import 'unit_conversion_review_sheet.dart';

/// Settings › Unit conversions: "1 box = 10 pcs", said once for a category, a
/// brand or a sub-category instead of on every product.
///
/// Saving a rule changes no product by itself. It opens the review, which says
/// exactly what will change — and what has to wait — before anything is
/// written, and the same review is one tap away whenever products have
/// drifted from their rules (an import, the assistant, a cancelled review).
class UnitConversionsScreen extends StatefulWidget {
  const UnitConversionsScreen({super.key});

  @override
  State<UnitConversionsScreen> createState() => _UnitConversionsScreenState();
}

class _UnitConversionsScreenState extends State<UnitConversionsScreen> {
  List<ProductModel>? _catalog;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Fresh rules and a fresh catalog. A stock conversion refuses to run on a
  /// product that has moved since it was reviewed, so planning from a cached
  /// catalog would only produce refusals.
  Future<void> _load() async {
    final settings = context.read<SettingsProvider>();
    final products = context.read<ProductProvider>();
    await Future.wait([
      settings.reloadUnitSettings(),
      products.loadAnalytics(force: true),
    ]);
    if (!mounted) return;
    setState(() => _catalog = products.analyticsProducts);
  }

  Future<void> _review() async {
    final catalog = _catalog;
    if (catalog == null) return;
    final wrote = await showUnitConversionReview(context, catalog: catalog);
    if (wrote == true && mounted) {
      setState(() => _catalog = null);
      await _load();
    }
  }

  void _logRuleChange(String action, UnitConversionRule rule, String scope) {
    final user = context.read<AuthProvider>().currentUser;
    unawaited(
      context.read<AuditLogProvider>().logAction(
        action: action,
        entityType: 'Settings',
        entityId: rule.id,
        entityName: 'Unit conversion',
        userId: user?.uid ?? '',
        userName: user?.name ?? '',
        changes: {'scope': scope, 'conversion': rule.label},
      ),
    );
  }

  Future<void> _editRule(UnitConversionRule? rule) async {
    final catalog = _catalog;
    if (catalog == null) return;
    final saved = await showSheet<UnitConversionRule>(
      context: context,
      constraints: Responsive.sheetConstraints(context),
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RuleSheet(rule: rule, catalog: catalog),
    );
    if (saved == null || !mounted) return;
    _logRuleChange(
      rule == null ? 'unit_conversion_added' : 'unit_conversion_changed',
      saved,
      _scopeLabel(saved, context.read<CategoryProvider>().categories),
    );
    await _review();
  }

  Future<void> _deleteRule(UnitConversionRule rule, String scope) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this conversion?',
      message:
          'The products in it ($scope) keep ${rule.label}, unless another conversion has '
          'them. Stock does not change.',
    );
    if (!confirmed || !mounted) return;
    final settings = context.read<SettingsProvider>();
    if (!await settings.deleteUnitConversion(rule.id)) {
      if (mounted) {
        showErrorSnackBar(
          context,
          settings.errorMessage ?? 'Could not delete the conversion',
        );
      }
      return;
    }
    if (!mounted) return;
    _logRuleChange('unit_conversion_deleted', rule, scope);
    // Products it covered may now fall to a broader conversion.
    final catalog = _catalog;
    if (catalog != null &&
        planUnitChanges(
          catalog,
          settings.unitConversions,
        ).any((c) => c.writes)) {
      await _review();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageCompanySettings,
      featureName: 'Unit conversions',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    final readOnly = isInspectingWorkspace(context);
    final catalog = _catalog;
    final rules = [...settings.unitConversions]..sort(_mostSpecificFirst);

    final covers = <String, int>{};
    var pending = 0;
    if (catalog != null) {
      for (final product in catalog) {
        final rule = resolveUnitConversionFor(rules, product);
        if (rule == null) continue;
        covers[rule.id] = (covers[rule.id] ?? 0) + 1;
        if (planUnitChange(product, rule).writes) pending++;
      }
    }

    return AppScreenScaffold(
      icon: Icons.autorenew_rounded,
      title: 'Unit conversions',
      subtitle: 'Say "1 box = 10 pcs" once',
      iconColor: AppTheme.violetColor,
      maxWidth: settingsWidth,
      constrainWidth: !Desk.of(context),
      isLoading: catalog == null,
      isEmpty: rules.isEmpty,
      emptyState: EmptyStateWidget(
        icon: Icons.autorenew_rounded,
        title: 'No conversions yet',
        subtitle:
            'Say once that a box of tiles has 10 pieces. Every product in that '
            'category, brand or sub-category follows it when you count, buy or '
            'sell.',
        buttonText: readOnly ? null : 'Add a conversion',
        onButtonPressed: readOnly ? null : () => _editRule(null),
      ),
      floatingActionButton: readOnly || rules.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _editRule(null),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add conversion'),
            ),
      body: Desk.of(context)
          ? _table(
              rules: rules,
              categories: categories,
              covers: covers,
              pending: pending,
              readOnly: readOnly,
            )
          : SettingsPageBody(
              children: [
                if (readOnly) _readOnlyNote,
                if (pending > 0)
                  _PendingBanner(
                    count: pending,
                    onReview: readOnly ? null : _review,
                  ),
                SettingsGroup(
                  title: 'Conversions',
                  subtitle: _whichWins,
                  children: [
                    for (final rule in rules)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppTheme.spacingSM,
                        ),
                        child: _card(rule, categories, covers, readOnly),
                      ),
                  ],
                ),
              ],
            ),
    );
  }

  static const _readOnlyNote = SettingsNote(
    text: kInspectionReadOnlyNote,
    icon: Icons.visibility_rounded,
    color: AppTheme.warningColor,
  );

  static const _whichWins =
      'If two conversions fit one product, the more exact one is used. '
      'Sub-category comes first, then brand, then category.';

  static bool _categoryMissing(
    UnitConversionRule rule,
    List<CategoryModel> categories,
  ) =>
      rule.categoryId.isNotEmpty &&
      !categories.any((c) => c.id == rule.categoryId);

  Widget _card(
    UnitConversionRule rule,
    List<CategoryModel> categories,
    Map<String, int> covers,
    bool readOnly,
  ) => _RuleCard(
    rule: rule,
    scope: _scopeLabel(rule, categories),
    categoryMissing: _categoryMissing(rule, categories),
    covers: covers[rule.id] ?? 0,
    onEdit: readOnly ? null : () => _editRule(rule),
    onDelete: readOnly
        ? null
        : () => _deleteRule(rule, _scopeLabel(rule, categories)),
  );

  Widget _table({
    required List<UnitConversionRule> rules,
    required List<CategoryModel> categories,
    required Map<String, int> covers,
    required int pending,
    required bool readOnly,
  }) => PageWidth(
    child: Records<UnitConversionRule>(
      records: rules,
      idOf: (rule) => rule.id,
      onOpen: readOnly ? null : _editRule,
      card: (context, rule) => _card(rule, categories, covers, readOnly),
      head: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (readOnly) _readOnlyNote,
          if (pending > 0)
            _PendingBanner(count: pending, onReview: readOnly ? null : _review),
          Text(
            _whichWins,
            style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
          ),
        ],
      ),
      columns: [
        RecordColumn(
          'Conversion',
          by: (rule) => rule.unitsPerPack,
          cell: (context, rule) => NameCell(
            rule.label,
            picture: _ruleLook(
              context,
              rule,
              _scopeLabel(rule, categories),
              36,
            ),
          ),
        ),
        RecordColumn(
          'For',
          flex: 3,
          by: (rule) => _scopeLabel(rule, categories).toLowerCase(),
          cell: (context, rule) => Row(
            spacing: 10,
            children: [
              Flexible(child: TextCell(_scopeLabel(rule, categories))),
              if (_categoryMissing(rule, categories))
                StatusBadge(
                  'Its category was deleted',
                  color: AppTheme.warning(context),
                ),
            ],
          ),
        ),
        RecordColumn(
          'Products',
          width: 90,
          end: true,
          by: (rule) => covers[rule.id] ?? 0,
          cell: (_, rule) => FigureCell('${covers[rule.id] ?? 0}'),
        ),
        if (!readOnly)
          RecordColumn(
            '',
            width: 44,
            cell: (_, rule) => _RuleMenu(
              onEdit: () => _editRule(rule),
              onDelete: () => _deleteRule(rule, _scopeLabel(rule, categories)),
            ),
          ),
      ],
    ),
  );
}

/// The toy of what a conversion is for: a cup for tea, a bottle for cold drinks.
Widget _ruleLook(
  BuildContext context,
  UnitConversionRule rule,
  String scope, [
  double size = 44,
]) => rule.coversEverything
    ? ToyBlock(
        icon: Icons.autorenew_rounded,
        color: AppTheme.violet(context),
        size: size,
      )
    : ProductAvatar(look: ProductLook.named(scope), size: size);

int _mostSpecificFirst(UnitConversionRule a, UnitConversionRule b) {
  final bySpecificity = b.specificity.compareTo(a.specificity);
  if (bySpecificity != 0) return bySpecificity;
  return b.precedence.compareTo(a.precedence);
}

/// "Tiles · Kajaria · 600x600", or "All products" for a rule with no scope.
String _scopeLabel(UnitConversionRule rule, List<CategoryModel> categories) {
  if (rule.coversEverything) return 'All products';
  final category = rule.categoryId.isEmpty
      ? null
      : categories.where((c) => c.id == rule.categoryId).firstOrNull?.name ??
            'Deleted category';
  return [
    ?category,
    if (rule.company.trim().isNotEmpty) rule.company.trim(),
    if (rule.size.trim().isNotEmpty) rule.size.trim(),
  ].join(' · ');
}

class _PendingBanner extends StatelessWidget {
  const _PendingBanner({required this.count, required this.onReview});

  final int count;
  final VoidCallback? onReview;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
    child: RecordCard(
      leading: ToyBlock(
        icon: Icons.pending_actions_rounded,
        color: AppTheme.warning(context),
        size: 44,
      ),
      title: count == 1
          ? '1 product does not follow these yet'
          : '$count products do not follow these yet',
      trailing: onReview == null
          ? null
          : TextButton(onPressed: onReview, child: const Text('Review')),
      onTap: onReview,
    ),
  );
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({
    required this.rule,
    required this.scope,
    required this.categoryMissing,
    required this.covers,
    required this.onEdit,
    required this.onDelete,
  });

  final UnitConversionRule rule;
  final String scope;
  final bool categoryMissing;
  final int covers;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => RecordCard(
    leading: _ruleLook(context, rule, scope),
    title: rule.label,
    subtitle: scope,
    badges: [
      if (categoryMissing)
        StatusBadge(
          'Its category was deleted',
          color: AppTheme.warning(context),
        ),
    ],
    note: covers == 1 ? '1 product' : '$covers products',
    trailing: onEdit == null && onDelete == null
        ? null
        : _RuleMenu(onEdit: onEdit, onDelete: onDelete),
    onTap: onEdit,
  );
}

class _RuleMenu extends StatelessWidget {
  const _RuleMenu({required this.onEdit, required this.onDelete});

  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'More',
    icon: Icon(Icons.more_vert_rounded, color: AppTheme.iconMute(context)),
    onSelected: (value) =>
        value == 'delete' ? onDelete?.call() : onEdit?.call(),
    itemBuilder: (context) => [
      const PopupMenuItem(value: 'edit', child: Text('Edit')),
      PopupMenuItem(
        value: 'delete',
        child: Text(
          'Delete',
          style: TextStyle(color: AppTheme.danger(context)),
        ),
      ),
    ],
  );
}

/// Adds or edits one rule. Pops with the saved rule.
class _RuleSheet extends StatefulWidget {
  const _RuleSheet({required this.rule, required this.catalog});

  final UnitConversionRule? rule;
  final List<ProductModel> catalog;

  @override
  State<_RuleSheet> createState() => _RuleSheetState();
}

class _RuleSheetState extends State<_RuleSheet> {
  static const _newUnit = '__new_unit__';

  late final String _id;
  late String _categoryId;
  late String _company;
  late String _size;
  late String _packUnit;
  late String _baseUnit;
  late final TextEditingController _countController;

  /// So that one can go on typing when the phone is turned, and the box moves.
  final _countBox = GlobalKey();
  bool _saving = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _id = rule?.id ?? 'uc${DateTime.now().microsecondsSinceEpoch}';
    _categoryId = rule?.categoryId ?? '';
    _company = rule?.company ?? '';
    _size = rule?.size ?? '';
    _packUnit = rule?.packUnit ?? 'box';
    _baseUnit = rule?.baseUnit ?? 'pcs';
    _countController = TextEditingController(
      text: rule == null ? '' : '${rule.unitsPerPack}',
    );
    _countController.addListener(() => setState(() => _saveError = null));
  }

  @override
  void dispose() {
    _countController.dispose();
    super.dispose();
  }

  UnitConversionRule get _draft => UnitConversionRule(
    id: _id,
    categoryId: _categoryId,
    company: _company,
    size: _size,
    packUnit: _packUnit,
    unitsPerPack: int.tryParse(_countController.text.trim()) ?? 0,
    baseUnit: _baseUnit,
  );

  String? _problem(UnitConversionRule draft, List<UnitConversionRule> rules) {
    if (_countController.text.trim().isEmpty) return null;
    if (draft.validationError case final error?) return error;
    if (rules.any((r) => r.id != draft.id && r.sameScopeAs(draft))) {
      return 'Another conversion already covers exactly these products';
    }
    return null;
  }

  /// What saving would do: how many products this rule would cover, and how
  /// many of those need a pack change or a stock conversion to follow it.
  ({int covers, int repack, int convert}) _preview(
    UnitConversionRule draft,
    List<UnitConversionRule> rules,
  ) {
    final withDraft = [
      for (final rule in rules)
        if (rule.id != draft.id) rule,
      draft,
    ];
    var covers = 0, repack = 0, convert = 0;
    for (final product in widget.catalog) {
      final rule = resolveUnitConversionFor(withDraft, product);
      if (rule?.id != draft.id) continue;
      covers++;
      switch (planUnitChange(product, rule).kind) {
        case UnitChangeKind.repack:
          repack++;
        case UnitChangeKind.convertStock:
          convert++;
        case UnitChangeKind.none ||
            UnitChangeKind.keptCustom ||
            UnitChangeKind.unitMismatch:
          break;
      }
    }
    return (covers: covers, repack: repack, convert: convert);
  }

  static String _products(int count) =>
      count == 1 ? '1 product' : '$count products';

  Future<void> _pick({
    required String title,
    required List<PickerItem> items,
    required String selected,
    required ValueChanged<String> onPicked,
    bool canAddUnit = false,
  }) async {
    final settings = context.read<SettingsProvider>();
    final result = await showSearchablePicker(
      context: context,
      title: title,
      selectedValue: selected,
      items: items,
      addNewLabel: canAddUnit ? 'Add a unit' : null,
      addNewValue: canAddUnit ? _newUnit : null,
    );
    if (result == null || !mounted) return;
    if (result != _newUnit) {
      setState(() => onPicked(result));
      return;
    }
    final added = await showAddNameDialog(
      context,
      title: 'Add a unit',
      labelText: 'Unit name',
      hint: 'e.g. carton, strip, roll',
      onAdd: settings.addUnit,
    );
    if (added != null && mounted) setState(() => onPicked(added));
  }

  Future<void> _save() async {
    final settings = context.read<SettingsProvider>();
    final user = context.read<AuthProvider>().currentUser;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final draft = _draft;
    final ok = await settings.saveUnitConversion(
      draft,
      userId: user?.uid ?? '',
      userName: user?.name ?? '',
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, draft);
      return;
    }
    setState(() {
      _saving = false;
      _saveError = settings.errorMessage ?? 'Could not save the conversion';
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    final rules = settings.unitConversions;
    final draft = _draft;
    final problem = _problem(draft, rules);
    final complete = _countController.text.trim().isNotEmpty && problem == null;
    final preview = complete ? _preview(draft, rules) : null;

    List<PickerItem> unitItems(String current) => [
      for (final unit in {
        ...settings.units,
        if (current.trim().isNotEmpty &&
            !settings.units.any((u) => sameLabel(u, current)))
          current,
      })
        PickerItem(value: unit, label: unit, icon: Icons.straighten_rounded),
    ];

    final categoryName = _categoryId.isEmpty
        ? 'Any category'
        : categories.where((c) => c.id == _categoryId).firstOrNull?.name ??
              'Deleted category';

    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surface(context),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(child: const SheetHandle(width: 40)),
            const SizedBox(height: 16),
            Text(
              widget.rule == null ? 'Add conversion' : 'Edit conversion',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Leave "Any" to use it for everything.',
              style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
            ),
            const SizedBox(height: 20),
            _PickerField(
              label: 'Category',
              icon: Icons.category_rounded,
              value: categoryName,
              isAny: _categoryId.isEmpty,
              onTap: () => _pick(
                title: 'Category',
                selected: _categoryId,
                items: [
                  const PickerItem(value: '', label: 'Any category'),
                  for (final c in categories)
                    PickerItem(
                      value: c.id,
                      label: c.name,
                      leading: ProductAvatar(
                        look: ProductLook.named(c.name),
                        size: 36,
                      ),
                    ),
                ],
                onPicked: (v) => _categoryId = v,
              ),
            ),
            _PickerField(
              label: 'Brand',
              icon: Icons.business_rounded,
              value: _company.isEmpty ? 'Any brand' : _company,
              isAny: _company.isEmpty,
              onTap: () => _pick(
                title: 'Brand',
                selected: _company,
                items: [
                  const PickerItem(value: '', label: 'Any brand'),
                  for (final c in settings.companies)
                    PickerItem(
                      value: c,
                      label: c,
                      leading: LetterBlock(c, size: 36),
                    ),
                ],
                onPicked: (v) => _company = v,
              ),
            ),
            _PickerField(
              label: 'Sub-category',
              icon: Icons.label_rounded,
              value: _size.isEmpty ? 'Any sub-category' : _size,
              isAny: _size.isEmpty,
              onTap: () => _pick(
                title: 'Sub-category',
                selected: _size,
                items: [
                  const PickerItem(value: '', label: 'Any sub-category'),
                  for (final s in settings.sizes)
                    PickerItem(value: s, label: s, icon: Icons.label_rounded),
                ],
                onPicked: (v) => _size = v,
              ),
            ),
            const SizedBox(height: 8),
            Text('Conversion', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) {
                final pack = [
                  const _Glyph('1'),
                  Expanded(
                    child: _PickerField(
                      label: 'Pack',
                      value: _packUnit,
                      onTap: () => _pick(
                        title: 'Pack unit',
                        selected: _packUnit,
                        items: unitItems(_packUnit),
                        canAddUnit: true,
                        onPicked: (v) => _packUnit = v,
                      ),
                    ),
                  ),
                ];
                final inside = [
                  const _Glyph('='),
                  SizedBox(
                    width: MediaQuery.textScalerOf(context).scale(84),
                    child: TextField(
                      key: _countBox,
                      controller: _countController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      textAlign: TextAlign.center,
                      decoration: const InputDecoration(
                        // Short enough to fit: "How many" was cut to "Ho…".
                        labelText: 'Count',
                        hintText: '10',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _PickerField(
                      label: 'Unit inside',
                      value: _baseUnit,
                      onTap: () => _pick(
                        title: 'Unit inside the pack',
                        selected: _baseUnit,
                        items: unitItems(_baseUnit),
                        canAddUnit: true,
                        onPicked: (v) => _baseUnit = v,
                      ),
                    ),
                  ),
                ];
                Widget line(List<Widget> children) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children,
                );
                // On one line there was no room left for "box" and "pcs" on a
                // small phone, or with big letters.
                return box.maxWidth <
                        MediaQuery.textScalerOf(context).scale(340)
                    ? Column(children: [line(pack), line(inside)])
                    : line([...pack, ...inside]);
              },
            ),
            const SizedBox(height: 8),
            if (problem != null || _saveError != null)
              Text(
                problem ?? _saveError!,
                style: TextStyle(color: AppTheme.danger(context)),
              )
            else if (preview != null)
              Text(
                [
                  'It is for ${_products(preview.covers)}.',
                  if (preview.repack > 0)
                    'The pack size changes on ${_products(preview.repack)}.',
                  if (preview.convert > 0)
                    '${_products(preview.convert)} counted in $_packUnit will '
                        'be counted in $_baseUnit.',
                ].join(' '),
                style: TextStyle(color: AppTheme.textSec(context)),
              ),
            const SizedBox(height: 20),
            ShimmerButton(
              label: _saving ? 'Saving…' : 'Save and review',
              onPressed: complete && !_saving ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// The "1" and "=" in "1 box = 10 pcs", sized to sit level with the fields.
class _Glyph extends StatelessWidget {
  const _Glyph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 8, 0),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: AppTheme.textPri(context),
      ),
    ),
  );
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.onTap,
    this.icon,
    this.isAny = false,
  });

  final String label;
  final String value;
  final VoidCallback onTap;
  final IconData? icon;
  final bool isAny;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppTheme.radiusMD),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: icon == null ? null : Icon(icon),
            suffixIcon: const Icon(Icons.arrow_drop_down),
            // The two units share a line, so they leave more room for the word.
            suffixIconConstraints: icon == null
                ? const BoxConstraints(minWidth: 30, minHeight: 44)
                : null,
          ),
          child: Text(
            value,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isAny
                  ? AppTheme.textSec(context)
                  : AppTheme.textPri(context),
            ),
          ),
        ),
      ),
    );
  }
}
