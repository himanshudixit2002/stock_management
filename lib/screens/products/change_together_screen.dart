import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/app_navigation.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/theme.dart';
import '../../models/category_model.dart';
import '../../models/product_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/category_provider.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../services/change_book.dart';
import '../../services/stock_plan.dart';
import '../../utils/dialogs.dart';
import '../../utils/name_order.dart';
import '../../utils/new_names.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../utils/shop_plan.dart';
import '../../utils/together_change.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/searchable_picker.dart';
import '../../widgets/show_sheet.dart';
import '../inventory/widgets/panel_table.dart' show DeskBody;
import 'widgets/prices_changed.dart' show putBackWords;
import 'widgets/which_products.dart';

/// The same new kind, company, supplier or low stock limit for many products,
/// with what each one had and what it gets.
///
/// It was four steps on a phone, wrote over what somebody had changed in the
/// meantime, and could not be taken back.
class ChangeTogetherScreen extends StatefulWidget {
  const ChangeTogetherScreen({super.key, this.productIds = const {}});

  /// Without any, the page asks which ones.
  final Set<String> productIds;

  @override
  State<ChangeTogetherScreen> createState() => _ChangeTogetherScreenState();
}

class _ChangeTogetherScreenState extends State<ChangeTogetherScreen> {
  late Set<String> _ids = widget.productIds;
  CategoryModel? _category;
  String? _company;
  String? _subCategory;
  VendorModel? _supplier;
  int? _limit;
  int? _days;
  final _leftOut = <String>{};

  bool _saving = false;
  (int, int)? _step;
  String? _changeId;

  /// Kept while saving and shown after: the lists behind it are read again.
  StockPlan? _plan;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readAgain());
    });
  }

  /// What they have now. The list can be minutes old.
  Future<void> _readAgain() {
    final products = context.read<ProductProvider>();
    return _ids.length > 60
        ? products.loadAnalytics(force: true)
        : products.refreshProductsByIds(_ids);
  }

  TogetherChange get _change => TogetherChange(
    category: _category,
    company: _company,
    subCategory: _subCategory,
    supplier: _supplier,
    limit: _limit,
    days: _days,
    plan: _plan,
    rules: context.read<SettingsProvider>().unitConversions,
  );

  void _set(VoidCallback change) => setState(() {
    change();
    _changeId = null;
  });

  // -- Choosing ---------------------------------------------------------------

  static const _stays = '__stays__';
  static const _new = '__new__';

  /// One out of a list, a new one, or that it stays. Null when nothing was
  /// chosen. [addLabel] only for those who may put a new name on that list.
  Future<String?> _pick(
    String title,
    String? now,
    List<PickerItem> options, {
    String? addLabel,
  }) => options.isEmpty && addLabel != null
      ? Future.value(_new)
      : showSearchablePicker(
          context: context,
          title: title,
          selectedValue: now ?? _stays,
          addNewLabel: addLabel,
          addNewValue: addLabel == null ? null : _new,
          items: [
            const PickerItem(
              value: _stays,
              label: 'Stays as it is',
              icon: Icons.remove_rounded,
            ),
            ...options,
          ],
        );

  Future<void> _pickCategory(List<CategoryModel> all) async {
    final id = await _pick('Category', _category?.id, [
      for (final c in all)
        PickerItem(
          value: c.id,
          label: c.name,
          leading: ProductAvatar(look: ProductLook.named(c.name), size: 36),
        ),
    ], addLabel: mayAddCategory(context) ? 'Add a new category' : null);
    if (id == null || !mounted) return;
    if (id == _new) {
      final made = await askNewCategory(context);
      if (made != null && mounted) _set(() => _category = made);
      return;
    }
    _set(() => _category = all.where((c) => c.id == id).firstOrNull);
  }

  Future<void> _pickName(
    String title,
    String? now,
    List<String> all, {
    required String addLabel,
    required Future<String?> Function(BuildContext context) ask,
    required ValueChanged<String?> onPicked,
  }) async {
    var name = await _pick(title, now, [
      for (final name in all.toList()..sort(compareNames))
        PickerItem(
          value: name,
          label: name,
          leading: LetterBlock(name, size: 36),
        ),
    ], addLabel: mayAddMakerOrSize(context) ? addLabel : null);
    if (name == _new && mounted) name = await ask(context);
    if (name == null || !mounted) return;
    _set(() => onPicked(name == _stays ? null : name));
  }

  Future<void> _pickSupplier(List<VendorModel> all) async {
    if (all.isEmpty) {
      await context.pushAppRoute(AppRoutes.vendors);
      return;
    }
    final id = await _pick('Supplier', _supplier?.id, [
      for (final v in all)
        PickerItem(
          value: v.id,
          label: v.name,
          leading: LetterBlock(v.name, size: 36),
        ),
    ]);
    if (id == null || !mounted) return;
    _set(() => _supplier = all.where((v) => v.id == id).firstOrNull);
  }

  Future<void> _pickLimit() async {
    final chosen = await showSheet<(int?, int?)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 460),
      builder: (_) => _LimitSheet(limit: _limit, days: _days),
    );
    if (chosen == null || !mounted) return;
    _set(() {
      _limit = chosen.$1;
      _days = chosen.$2;
    });
  }

  // -- Saving -----------------------------------------------------------------

  Future<void> _save(List<ProductModel> products) async {
    final change = _change;
    final changing = [
      for (final p in products)
        if (!_leftOut.contains(p.id) && change.of(p).changes) p,
    ];
    if (_saving || changing.isEmpty) return;
    if (context.read<ConnectivityProvider?>()?.isOffline ?? false) {
      showInfoSnackBar(
        context,
        'No internet. This can be changed when it is back.',
      );
      return;
    }
    final provider = context.read<ProductProvider>();
    final user = context.read<AuthProvider>().currentUser;
    final uid = user?.uid ?? '';
    final name = user?.name ?? '';
    setState(() {
      _saving = true;
      _step = null;
    });
    final outcome = await provider.changeMany(
      kind: ChangeKind.together,
      title: change.title,
      productIds: [for (final p in changing) p.id],
      next: (id, now) => change.of(ProductModel.fromMap(now, id)).fields,
      userId: uid,
      userName: name,
      changeId: _changeId ??= provider.changeBook.newId(),
      onStep: (done, all) {
        if (mounted) setState(() => _step = (done, all));
      },
    );
    if (!mounted) return;
    setState(() => _saving = false);
    final n = outcome?.changed.length ?? 0;
    if (outcome == null || outcome.interrupted != null) {
      showErrorSnackBar(
        context,
        n == 0
            ? provider.errorMessage ?? 'Could not save. Try again.'
            : '$n products are changed. Press once more for the other '
                  '${changing.length - n}.',
      );
      return;
    }
    HapticFeedback.mediumImpact();
    // The message and its way back stay when this page is gone.
    final page = Navigator.of(context);
    final list = page.context;
    showUndoSnackBar(
      context,
      '${n == 1 ? '1 product' : '$n products'}: ${change.title}',
      () async {
        final id = outcome.id;
        if (id == null) return;
        final back = await provider.putBackChange(
          id,
          userId: uid,
          userName: name,
        );
        if (!list.mounted) return;
        back == null
            ? showErrorSnackBar(
                list,
                provider.errorMessage ?? 'Could not put it back.',
              )
            : showInfoSnackBar(
                list,
                putBackWords(back, 'It is as it was before.'),
              );
      },
    );
    page.pop(true);
  }

  // -- Build ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: AppPermissions.bulkEdit,
    featureName: 'Change together',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final provider = context.watch<ProductProvider>();
    if (!_saving) _plan = shopPlan(context);
    final products = [for (final id in _ids) ?provider.productById(id)]
      ..sort((a, b) => compareNames(a.name, b.name));
    final desk = FormSides.fitsIn(context);
    final asked = !_change.isEmpty;
    return PopScope(
      canPop: !_saving && !asked,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _saving) return;
        final leave = await confirmDiscardChanges(context, hasChanges: true);
        if (leave && context.mounted) Navigator.of(context).pop();
      },
      child: PageScaffold(
        maxWidth: FormSides.widest,
        appBar: AppBar(title: const Text('Change together')),
        bottomNavigationBar: desk || products.isEmpty
            ? null
            : SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    _side(context),
                    10,
                    _side(context),
                    14,
                  ),
                  child: _button(products),
                ),
              ),
        body: products.isEmpty
            ? WhichProducts(
                title: 'Which products belong together?',
                onChosen: (ids) {
                  setState(() => _ids = ids);
                  unawaited(_readAgain());
                },
              )
            : desk
            ? _onDesk(context, products)
            : _onPhone(context, products),
      ),
    );
  }

  double _side(BuildContext context) => math.max(
    Responsive.horizontalPadding(context),
    (MediaQuery.sizeOf(context).width - 760) / 2,
  );

  Widget _fields(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final categories = context.watch<CategoryProvider>().categories;
    final user = context.watch<AuthProvider>().currentUser;
    final suppliers =
        settings.vendorsEnabled &&
            (user?.hasPermission(AppPermissions.viewVendors) ?? false)
        ? context.watch<VendorProvider>().activeVendors
        : null;
    Widget field(
      String label,
      IconData icon,
      Color color,
      String? value,
      VoidCallback onTap, {
      bool none = false,
    }) => AppListRow(
      title: label,
      subtitle: value ?? (none ? 'None yet. Tap to add one' : 'Stays as it is'),
      icon: icon,
      accent: color,
      onTap: _saving ? null : onTap,
      trailing: value == null
          ? const Icon(Icons.expand_more_rounded)
          : Icon(
              Icons.edit_rounded,
              size: 20,
              color: AppTheme.primary(context),
            ),
    );
    return RowPanel(
      children: [
        field(
          'Category',
          Icons.category_rounded,
          AppTheme.primaryColor,
          _category?.name,
          () => _pickCategory(categories),
          none: categories.isEmpty,
        ),
        field(
          'Company',
          Icons.business_rounded,
          AppTheme.indigoColor,
          _company,
          () => _pickName(
            'Company',
            _company,
            settings.companies,
            addLabel: 'Add a new company',
            ask: askNewCompany,
            onPicked: (name) => _company = name,
          ),
          none: settings.companies.isEmpty,
        ),
        field(
          'Size or type',
          Icons.label_rounded,
          AppTheme.infoColor,
          _subCategory,
          () => _pickName(
            'Size or type',
            _subCategory,
            settings.sizes,
            addLabel: 'Add a new size or type',
            ask: askNewSize,
            onPicked: (name) => _subCategory = name,
          ),
          none: settings.sizes.isEmpty,
        ),
        if (suppliers != null)
          field(
            'Supplier',
            Icons.storefront_rounded,
            AppTheme.successColor,
            _supplier?.name,
            () => _pickSupplier(suppliers),
            none: suppliers.isEmpty,
          ),
        field(
          'Low stock limit',
          Icons.notifications_active_rounded,
          AppTheme.warningColor,
          switch ((_limit, _days)) {
            (final limit?, _) => '$limit for each',
            (_, final days?) => 'Enough for $days days',
            _ => null,
          },
          _pickLimit,
        ),
      ],
    );
  }

  /// How many change, and why the others do not.
  String _summary(List<ProductModel> products, TogetherChange change) {
    final n = products.length;
    final all = n == 1 ? '1 product.' : '$n products.';
    if (change.isEmpty) return '$all Choose above what is new for all of them.';
    final lines = [for (final p in products) change.of(p)];
    final same = lines.where((l) => !l.changes && l.keeps.isEmpty).length;
    final keeps = lines.where((l) => l.keeps.isNotEmpty).length;
    final boxes = lines.where((l) => l.warns.isNotEmpty).length;
    return [
      all,
      if (same > 0) '$same ${same == 1 ? 'is' : 'are'} like that already.',
      if (keeps > 0)
        '$keeps ${keeps == 1 ? 'keeps its limit' : 'keep their limit'}.',
      if (boxes > 0)
        'The box of $boxes ${boxes == 1 ? 'needs' : 'need'} a look.',
    ].join(' ');
  }

  Widget _button(List<ProductModel> products) {
    final change = _change;
    final n = products
        .where((p) => !_leftOut.contains(p.id) && change.of(p).changes)
        .length;
    return ShimmerButton(
      key: const Key('together-save'),
      label: _saving
          ? switch (_step) {
              (final done, final all) when all > ChangeBook.perStep =>
                '$done of $all',
              _ => 'Saving...',
            }
          : change.isEmpty
          ? 'Choose what is new'
          : n == 0
          ? 'Nothing changes'
          : n == 1
          ? 'Change 1 product'
          : 'Change $n products',
      onPressed: _saving || n == 0 ? null : () => _save(products),
    );
  }

  Widget _line(
    BuildContext context,
    ProductModel p,
    TogetherChange change,
    bool last,
  ) => _TogetherRow(
    product: p,
    line: change.of(p),
    asked: !change.isEmpty,
    out: _leftOut.contains(p.id),
    last: last,
    onTap: _saving
        ? null
        : () => _set(() {
            if (!_leftOut.remove(p.id)) _leftOut.add(p.id);
          }),
  );

  Widget _onPhone(BuildContext context, List<ProductModel> products) {
    final side = _side(context);
    final change = _change;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 10, side, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _fields(context),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 14, 2, 10),
                  child: Text(
                    _summary(products, change),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 24),
          sliver: DecoratedSliver(
            decoration: AppTheme.glassContentDeco(context),
            sliver: SliverList.builder(
              itemCount: products.length,
              itemBuilder: (context, i) =>
                  _line(context, products[i], change, i == products.length - 1),
            ),
          ),
        ),
      ],
    );
  }

  Widget _onDesk(BuildContext context, List<ProductModel> products) {
    final side = Responsive.horizontalPadding(context);
    final change = _change;
    return DeskBody(
      maxWidth: FormSides.widest,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(side, 4, 10, 24),
              child: Align(
                alignment: Alignment.topCenter,
                child: GlassPanel(
                  useContentVariant: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListView.builder(
                      shrinkWrap: products.length < 30,
                      itemCount: products.length,
                      itemBuilder: (context, i) => _line(
                        context,
                        products[i],
                        change,
                        i == products.length - 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 360 + side,
            child: ListView(
              primary: false,
              padding: EdgeInsets.fromLTRB(10, 4, side, 24),
              children: [
                _fields(context),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 14, 2, 14),
                  child: Text(
                    _summary(products, change),
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: AppTheme.textSec(context),
                    ),
                  ),
                ),
                _button(products),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One product: what it has, and what it gets. A tap leaves it out.
class _TogetherRow extends StatelessWidget {
  const _TogetherRow({
    required this.product,
    required this.line,
    required this.asked,
    required this.out,
    required this.last,
    required this.onTap,
  });

  final ProductModel product;
  final TogetherLine line;

  /// Something is to change at all.
  final bool asked;
  final bool out;
  final bool last;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    final now = [
      product.kindLabel,
      if (product.company.isNotEmpty) product.company,
      'limit ${product.lowStockThreshold}',
    ].join(', ');
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 8, 14, 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: last
                  ? BorderSide.none
                  : BorderSide(color: AppTheme.dividerC(context)),
            ),
          ),
          child: Row(
            children: [
              Checkbox(
                value: !out,
                onChanged: onTap == null ? null : (_) => onTap!(),
              ),
              ProductAvatar.of(product, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPri(context),
                      ),
                    ),
                    const SizedBox(height: 1),
                    if (out)
                      Text('Stays as it is', style: quiet)
                    else if (!asked)
                      Text(now, style: quiet)
                    else if (line.words.isEmpty && line.keeps.isEmpty)
                      Text('Is like that already', style: quiet)
                    else ...[
                      for (final (before, after) in line.words)
                        Text.rich(
                          TextSpan(
                            text: '$before → ',
                            children: [
                              TextSpan(
                                text: after,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryText(context),
                                ),
                              ),
                            ],
                          ),
                          style: quiet,
                        ),
                      if (line.keeps.isNotEmpty) Text(line.keeps, style: quiet),
                      if (line.warns.isNotEmpty)
                        Text(
                          line.warns,
                          style: quiet.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppTheme.warning(context),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One number for all, or as much for each as sells in so many days.
class _LimitSheet extends StatefulWidget {
  const _LimitSheet({required this.limit, required this.days});

  final int? limit;
  final int? days;

  @override
  State<_LimitSheet> createState() => _LimitSheetState();
}

class _LimitSheetState extends State<_LimitSheet> {
  late final _number = TextEditingController(
    text: widget.limit?.toString() ?? '',
  );

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _take() {
    final limit = int.tryParse(_number.text);
    if (limit != null) Navigator.pop(context, (limit, null));
  }

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(
      fontSize: 13.5,
      height: 1.4,
      color: AppTheme.textSec(context),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Center(child: SheetHandle()),
          const SizedBox(height: 10),
          Text(
            'Low stock limit',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text('We tell you when only this many are left.', style: quiet),
          const SizedBox(height: 16),
          Text('Enough for', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final days in const [3, 5, 7, 10, 14, 30])
                ChoiceChip(
                  label: Text('$days days'),
                  selected: widget.days == days,
                  onSelected: (_) => Navigator.pop(context, (null, days)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text('Each product gets its own, by how much sells.', style: quiet),
          const SizedBox(height: 20),
          Text(
            'Or one number for all',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Row(
            spacing: 10,
            children: [
              Expanded(
                child: TextField(
                  key: const Key('together-limit'),
                  controller: _number,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(7),
                  ],
                  onSubmitted: (_) => _take(),
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(hintText: 'Like 12'),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(84, 50)),
                onPressed: int.tryParse(_number.text) == null ? null : _take,
                child: const Text('Take it'),
              ),
            ],
          ),
          if (widget.limit != null || widget.days != null) ...[
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.pop(context, (null, null)),
              child: const Text('Leave the limits as they are'),
            ),
          ],
        ],
      ),
    );
  }
}
