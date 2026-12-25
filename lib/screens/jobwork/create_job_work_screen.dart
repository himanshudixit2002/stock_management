import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/job_work_model.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bom_provider.dart';
import '../../providers/job_work_provider.dart';
import '../../providers/product_provider.dart';
import '../../providers/settings_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/default_location.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/goods_table.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import '../../widgets/records.dart' show FigureCell;
import '../../widgets/searchable_picker.dart';
import '../billing/widgets/desk_tools.dart';
import '../manufacturing/widgets/field_pair.dart';

/// "10" and not "10.0", with every decimal there is.
String _plain(double value) => '$value'.replaceFirst(RegExp(r'\.0$'), '');

/// One part on the form, told apart by itself and not by its product: a recipe
/// may name the same product twice.
class _Line {
  _Line(this.part);

  JobWorkComponent part;

  /// Where the cursor goes when the part has been picked on a computer.
  final focus = FocusNode(debugLabel: 'how many for one');
}

/// Raises a draft job work order.
class CreateJobWorkScreen extends StatefulWidget {
  const CreateJobWorkScreen({super.key, this.order});

  /// An existing draft being edited. Issued jobs are not editable.
  final JobWorkOrderModel? order;

  @override
  State<CreateJobWorkScreen> createState() => _CreateJobWorkScreenState();
}

class _CreateJobWorkScreenState extends State<CreateJobWorkScreen> {
  final _formKey = GlobalKey<FormState>();
  final _reference = TextEditingController();
  final _outputQuantity = TextEditingController(text: '1');
  final _chargePerUnit = TextEditingController();
  final _additional = TextEditingController();
  final _notes = TextEditingController();
  final _goodsFocus = FocusNode(debugLabel: 'goods search');

  String _vendorId = '';
  String _vendorName = '';
  String _bomId = '';
  String _outputProductId = '';
  String _outputProductName = '';
  String _outputUnit = '';
  String _issueLocation = '';
  String _receiveLocation = '';
  DateTime? _expectedAt;
  bool _updateOutputCost = true;
  List<_Line> _lines = [];

  bool get _isEditing => widget.order != null;

  @override
  void initState() {
    super.initState();
    final order = widget.order;
    if (order != null) {
      _reference.text = order.referenceNumber;
      _outputQuantity.text = '${order.outputQuantity}';
      _chargePerUnit.text = order.jobChargePerUnit == 0
          ? ''
          : _plain(order.jobChargePerUnit);
      _additional.text = order.additionalCharges == 0
          ? ''
          : _plain(order.additionalCharges);
      _notes.text = order.notes;
      _vendorId = order.vendorId;
      _vendorName = order.vendorName;
      _bomId = order.bomId;
      _outputProductId = order.outputProductId;
      _outputProductName = order.outputProductName;
      _outputUnit = order.outputUnit;
      _issueLocation = order.issueLocation;
      _receiveLocation = order.receiveLocation;
      _expectedAt = order.expectedAt;
      _updateOutputCost = order.updateOutputCost;
      _lines = [for (final part in order.components) _Line(part)];
    } else {
      _issueLocation = defaultStockLocation(context.read<SettingsProvider>());
      _receiveLocation = _issueLocation;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final companyId = context.read<SettingsProvider>().companyId;
      if (companyId.isEmpty) return;
      context.read<JobWorkProvider>().initialize(companyId: companyId);
      context.read<BomProvider>().initialize(companyId: companyId);
    });
  }

  @override
  void dispose() {
    _reference.dispose();
    _outputQuantity.dispose();
    _chargePerUnit.dispose();
    _additional.dispose();
    _notes.dispose();
    _goodsFocus.dispose();
    for (final line in _lines) {
      line.focus.dispose();
    }
    super.dispose();
  }

  Future<void> _pickVendor() async {
    final vendors = context.read<VendorProvider>().vendors;
    final selected = await showSearchablePicker(
      context: context,
      title: 'Who will do the work?',
      selectedValue: _vendorId.isEmpty ? null : _vendorId,
      items: [
        for (final v in vendors)
          PickerItem(
            value: v.id,
            label: v.name,
            subtitle: v.phone,
            leading: LetterBlock(v.name, size: 36),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final vendor = context.read<VendorProvider>().vendors.firstWhere(
      (v) => v.id == selected,
    );
    setState(() {
      _vendorId = vendor.id;
      _vendorName = vendor.name;
    });
  }

  /// Pre-fills the job from a bill of materials.
  ///
  /// The components are copied onto the order rather than referenced, so
  /// editing the recipe later cannot change what a vendor was already sent.
  Future<void> _pickBom() async {
    final boms = context.read<BomProvider>().boms;
    if (boms.isEmpty) {
      showInfoSnackBar(
        context,
        'You have no recipe yet. Add the parts yourself.',
      );
      return;
    }
    final selected = await showSearchablePicker(
      context: context,
      title: 'Start from a recipe',
      selectedValue: _bomId.isEmpty ? null : _bomId,
      items: [
        for (final bom in boms)
          PickerItem(
            value: bom.id,
            label: bom.name,
            subtitle:
                'Makes ${bom.outputProductName} from '
                '${bom.components.length} '
                '${bom.components.length == 1 ? 'part' : 'parts'}',
            leading: ProductAvatar(
              look: ProductLook.named(bom.outputProductName),
              size: 36,
            ),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    final bom = boms.firstWhere((b) => b.id == selected);
    final output = context
        .read<ProductProvider>()
        .analyticsProducts
        .where((p) => p.id == bom.outputProductId)
        .firstOrNull;
    setState(() {
      _bomId = bom.id;
      _outputProductId = bom.outputProductId;
      _outputProductName = bom.outputProductName;
      _outputUnit = output?.baseUnit ?? '';
      for (final line in _lines) {
        line.focus.dispose();
      }
      _lines = [
        for (final component in bom.components)
          _Line(
            JobWorkComponent(
              productId: component.productId,
              productName: component.productName,
              unit: component.unit,
              // A BOM states its components per run of outputQuantity units; a
              // job work order states them per finished unit, so the recipe is
              // divided down and rounded up. Rounding up rather than down keeps
              // a job from being issued short of what it physically needs.
              quantityPerOutput: bom.outputQuantity <= 1
                  ? component.quantity
                  : (component.quantity / bom.outputQuantity).ceil(),
            ),
          ),
      ];
    });
  }

  Future<void> _pickOutput() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'What comes back?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _outputProductId = picked.id;
      _outputProductName = picked.name;
      _outputUnit = picked.baseUnit;
    });
  }

  Future<void> _addComponent() async {
    final products = context.read<ProductProvider>().analyticsProducts;
    final picked = await showProductPicker(
      context: context,
      products: products,
      title: 'Which part goes out?',
    );
    if (picked == null || !mounted) return;
    _addPart(picked);
  }

  void _addPart(ProductModel picked) {
    if (_lines.any((line) => line.part.productId == picked.id)) {
      showInfoSnackBar(context, '${picked.name} is already on this job.');
      return;
    }
    setState(() {
      _lines = [
        ..._lines,
        _Line(
          JobWorkComponent(
            productId: picked.id,
            productName: picked.name,
            unit: picked.baseUnit,
            quantityPerOutput: 1,
          ),
        ),
      ];
    });
  }

  void _removeLine(_Line line) => setState(() {
    line.focus.dispose();
    _lines = [..._lines]..remove(line);
  });

  Future<void> _pickExpected() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expectedAt ?? now.add(const Duration(days: 7)),
      firstDate: now,
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null && mounted) setState(() => _expectedAt = picked);
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_vendorId.isEmpty) {
      showErrorSnackBar(context, 'Choose who will do the work.');
      return;
    }
    if (_outputProductId.isEmpty) {
      showErrorSnackBar(context, 'Choose what comes back.');
      return;
    }
    final components = [
      for (final line in _lines)
        if (line.part.quantityPerOutput > 0) line.part,
    ];
    if (components.isEmpty) {
      showErrorSnackBar(context, 'Add at least one part to send out.');
      return;
    }
    final outputQuantity = int.tryParse(_outputQuantity.text.trim()) ?? 0;
    if (outputQuantity <= 0) {
      showErrorSnackBar(context, 'How many finished units are expected?');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<JobWorkProvider>();
    final now = DateTime.now();
    final existing = widget.order;

    final order = JobWorkOrderModel(
      id: existing?.id ?? '',
      referenceNumber: _reference.text.trim(),
      vendorId: _vendorId,
      vendorName: _vendorName,
      bomId: _bomId,
      outputProductId: _outputProductId,
      outputProductName: _outputProductName,
      outputUnit: _outputUnit,
      outputQuantity: outputQuantity,
      receivedQuantity: existing?.receivedQuantity ?? 0,
      components: components,
      jobChargePerUnit: double.tryParse(_chargePerUnit.text.trim()) ?? 0,
      additionalCharges: double.tryParse(_additional.text.trim()) ?? 0,
      issueLocation: _issueLocation,
      receiveLocation: _receiveLocation,
      status: existing?.status ?? JobWorkStatus.draft,
      updateOutputCost: _updateOutputCost,
      expectedAt: _expectedAt,
      notes: _notes.text.trim(),
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.updateOrder(order)
        : (await provider.addOrder(order)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Job updated.' : 'Job saved. Open it to send the parts.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageJobWork,
      featureName: 'Job work',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final locations = context.watch<SettingsProvider>().locations;
    final busy = context.watch<JobWorkProvider>().isBusy;
    final products = context.watch<ProductProvider>().analyticsProducts;
    final symbol = Money.symbolOf(context);
    final seesCosts =
        context.watch<AuthProvider>().currentUser?.seesCosts ?? false;
    final outputQuantity = int.tryParse(_outputQuantity.text.trim()) ?? 0;

    // What the finished unit will cost: the components it consumes at today's
    // cost price, plus the conversion charge.
    var componentCost = 0.0;
    for (final _Line(:part) in _lines) {
      final idx = products.indexWhere((p) => p.id == part.productId);
      if (idx == -1) continue;
      componentCost += products[idx].costPrice * part.quantityPerOutput;
    }
    final charge = double.tryParse(_chargePerUnit.text.trim()) ?? 0;
    final additional = double.tryParse(_additional.text.trim()) ?? 0;
    final unitCost =
        componentCost +
        charge +
        (outputQuantity > 0 ? additional / outputQuantity : 0);

    final worker = EntityPickerField(
      label: 'Outside worker',
      icon: Icons.store_rounded,
      leading: LetterBlock(_vendorName, size: 36),
      value: _vendorName.isEmpty ? null : _vendorName,
      placeholder: 'Who will do the work?',
      onTap: _pickVendor,
    );
    final product = EntityPickerField(
      label: 'Finished product',
      icon: Icons.inventory_2_rounded,
      leading: ProductAvatar(
        look: ProductLook.named(_outputProductName),
        size: 36,
      ),
      value: _outputProductName.isEmpty ? null : _outputProductName,
      placeholder: 'What comes back?',
      onTap: _pickOutput,
    );
    final howMany = CustomTextField(
      controller: _outputQuantity,
      label: 'How many',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (_) => setState(() {}),
    );
    final reference = CustomTextField(
      controller: _reference,
      label: 'Job number',
      hint: 'Optional',
    );
    final recipe = OutlinedButton.icon(
      onPressed: _pickBom,
      icon: const Icon(Icons.account_tree_rounded, size: 18),
      label: const Text('Use a recipe'),
    );
    final money = FormSection(
      title: 'Charges and places',
      icon: Icons.payments_rounded,
      index: 2,
      children: [
        FieldPair(
          CustomTextField(
            controller: _chargePerUnit,
            label: 'Charge for one',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
          CustomTextField(
            controller: _additional,
            label: 'Other charges',
            helperText: 'Transport, packing',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
          ),
        ),
        FieldPair(
          _PlaceField(
            label: 'Send from',
            place: _issueLocation,
            places: locations,
            onChanged: (value) => setState(() => _issueLocation = value),
          ),
          _PlaceField(
            label: 'Bring back to',
            place: _receiveLocation,
            places: locations,
            onChanged: (value) => setState(() => _receiveLocation = value),
          ),
        ),
        _DateField(
          label: 'Due back (optional)',
          date: _expectedAt,
          onTap: _pickExpected,
          onClear: () => setState(() => _expectedAt = null),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _updateOutputCost,
          onChanged: (value) => setState(() => _updateOutputCost = value),
          title: const Text('Save this cost on the product'),
          subtitle: const Text(
            'The new cost goes in the price history when the goods '
            'come back.',
          ),
        ),
        CustomTextField(
          controller: _notes,
          label: 'Notes (optional)',
          maxLines: 2,
        ),
      ],
    );
    final cost = GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Each one will cost you',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 2),
                Text(
                  'Parts ${Money.short(symbol, componentCost)}, '
                  'work ${Money.short(symbol, unitCost - componentCost)}',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textSec(context),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            Money.short(symbol, unitCost),
            style: AppTheme.display(22, color: AppTheme.textPri(context)),
          ),
        ],
      ),
    );
    final save = [
      ShimmerButton(
        label: busy
            ? 'Saving…'
            : _isEditing
            ? 'Save changes'
            : 'Save job',
        icon: busy ? null : Icons.check_rounded,
        onPressed: busy ? null : _save,
      ),
      const SizedBox(height: 10),
      Text(
        'Saving does not change stock. Parts leave the shelf only '
        'when you send the job. They are still yours, shown as '
        '"With a worker", until finished goods come back.',
        style: TextStyle(
          fontSize: 13,
          height: 1.4,
          color: AppTheme.textSec(context),
        ),
      ),
    ];

    return AppScreenScaffold(
      icon: Icons.handyman_rounded,
      title: _isEditing ? 'Edit job work' : 'New job work',
      iconColor: AppTheme.violetColor,
      maxWidth: FormSides.widest,
      body: Form(
        key: _formKey,
        child: FormSides.fitsIn(context)
            ? FormSides(
                main: [
                  FormSection(
                    title: 'Who and what',
                    icon: Icons.handyman_rounded,
                    children: [
                      ResponsiveFormRow(children: [worker, product]),
                      ResponsiveFormRow(children: [howMany, reference]),
                    ],
                  ),
                  FormSection(
                    title: 'Parts',
                    subtitle: 'For one piece',
                    icon: Icons.outbox_rounded,
                    index: 1,
                    trailing: recipe,
                    children: [_buildPartsTable(products, outputQuantity)],
                  ),
                ],
                side: [
                  if (seesCosts) ...[cost, const SizedBox(height: 14)],
                  ...save,
                  const SizedBox(height: 16),
                  money,
                ],
              )
            : Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: Responsive.formMaxWidth(context),
                  ),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      FormSection(
                        title: 'Who and what',
                        icon: Icons.handyman_rounded,
                        index: 0,
                        children: [
                          worker,
                          product,
                          FieldPair(howMany, reference),
                        ],
                      ),
                      FormSection(
                        title: 'Parts',
                        subtitle: 'For one piece',
                        icon: Icons.outbox_rounded,
                        index: 1,
                        trailing: TextButton.icon(
                          onPressed: _addComponent,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Add', semanticsLabel: 'Add part'),
                        ),
                        children: [
                          if (_lines.isEmpty)
                            Text(
                              'Nothing to send yet. Add the parts, or take them from '
                              'a recipe.',
                              style: TextStyle(
                                fontSize: 14,
                                height: 1.4,
                                color: AppTheme.textSec(context),
                              ),
                            )
                          else
                            for (final (i, line) in _lines.indexed) ...[
                              if (i > 0) const Divider(),
                              _ComponentEditor(
                                key: ObjectKey(line),
                                component: line.part,
                                totalUnits: outputQuantity,
                                available: products
                                    .where((p) => p.id == line.part.productId)
                                    .map(
                                      (p) =>
                                          p.availableAtLocation(_issueLocation),
                                    )
                                    .firstOrNull,
                                onChanged: (part) =>
                                    setState(() => line.part = part),
                                onRemove: () => _removeLine(line),
                              ),
                            ],
                          recipe,
                        ],
                      ),
                      money,
                      if (seesCosts) cost,
                      const SizedBox(height: 20),
                      ...save,
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  /// The parts to type on a computer: a name, Enter, how many go into one,
  /// Enter, and the next.
  Widget _buildPartsTable(List<ProductModel> products, int outputQuantity) =>
      GoodsTable(
        empty:
            'Nothing to send yet. Type a part below, or take them from a '
            'recipe.',
        columns: const [
          GoodsColumn('Part'),
          GoodsColumn('For one', width: 110, end: true),
          GoodsColumn('Sends', width: 100, end: true),
          GoodsColumn('You have', width: 84, end: true),
        ],
        count: _lines.length,
        keyOf: (i) => ObjectKey(_lines[i]),
        onRemove: (i) => _removeLine(_lines[i]),
        cells: (context, i) {
          final line = _lines[i];
          final part = line.part;
          final needed = part.quantityPerOutput * outputQuantity;
          final available = products
              .where((p) => p.id == part.productId)
              .map((p) => p.availableAtLocation(_issueLocation))
              .firstOrNull;
          final short = available != null && needed > available;
          return [
            GoodsName(part.productName),
            DeskNumber(
              initial: '${part.quantityPerOutput}',
              label: 'For one',
              unit: part.unit,
              focusNode: line.focus,
              onChanged: (value) => setState(
                () => line.part = line.part.copyWith(
                  quantityPerOutput: int.tryParse(value) ?? 0,
                ),
              ),
              onDone: _goodsFocus.requestFocus,
            ),
            FigureCell('$needed ${part.unit}'.trim()),
            FigureCell(
              available == null ? null : '$available',
              strong: short,
              color: short ? AppTheme.danger(context) : null,
            ),
          ];
        },
        foot: GoodsSearch(
          focusNode: _goodsFocus,
          products: products,
          showPrice: false,
          hint: 'Add a part: type its name, or scan it',
          onPicked: (picked) {
            _addPart(picked);
            final line = _lines
                .where((l) => l.part.productId == picked.id)
                .firstOrNull;
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => line?.focus.requestFocus(),
            );
          },
        ),
      );
}

/// One of the shop's places.
class _PlaceField extends StatelessWidget {
  const _PlaceField({
    required this.label,
    required this.place,
    required this.places,
    required this.onChanged,
  });

  final String label;
  final String place;
  final List<String> places;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: places.contains(place) ? place : null,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final p in places)
        DropdownMenuItem(
          value: p,
          child: Text(p, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (value) {
      if (value != null) onChanged(value);
    },
  );
}

/// A date, looking like the text fields around it.
class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onTap,
    required this.onClear,
  });

  final String label;
  final DateTime? date;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppTheme.radiusMD),
    child: InputDecorator(
      isEmpty: date == null,
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: date == null
            ? const Icon(Icons.event_rounded, size: 20)
            : IconButton(
                tooltip: 'Clear',
                onPressed: onClear,
                icon: const Icon(Icons.close_rounded, size: 20),
              ),
      ),
      child: Text(
        date == null ? '' : AppDates.day.format(date!),
        style: TextStyle(fontSize: 16, color: AppTheme.textPri(context)),
      ),
    ),
  );
}

class _ComponentEditor extends StatefulWidget {
  const _ComponentEditor({
    super.key,
    required this.component,
    required this.totalUnits,
    required this.available,
    required this.onChanged,
    required this.onRemove,
  });

  final JobWorkComponent component;
  final int totalUnits;
  final int? available;
  final ValueChanged<JobWorkComponent> onChanged;
  final VoidCallback onRemove;

  @override
  State<_ComponentEditor> createState() => _ComponentEditorState();
}

class _ComponentEditorState extends State<_ComponentEditor> {
  /// So that one can go on typing when the phone is turned, and the box moves.
  final _box = GlobalKey();
  late final TextEditingController _perUnit = TextEditingController(
    text: '${widget.component.quantityPerOutput}',
  );

  @override
  void dispose() {
    _perUnit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final needed = widget.component.quantityPerOutput * widget.totalUnits;
    final available = widget.available;
    final short = available != null && needed > available;
    final forOne = TextField(
      key: _box,
      controller: _perUnit,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textAlign: TextAlign.center,
      decoration: const InputDecoration(labelText: 'For one', isDense: true),
      onChanged: (value) => widget.onChanged(
        widget.component.copyWith(quantityPerOutput: int.tryParse(value) ?? 0),
      ),
    );

    return LayoutBuilder(
      builder: (context, box) {
        // On a small phone, or with big letters, the box stands under the name.
        final under =
            box.maxWidth < MediaQuery.textScalerOf(context).scale(300);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ProductAvatar(
                  look: ProductLook.named(widget.component.productName),
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.component.productName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        [
                          'Sends ${'$needed ${widget.component.unit}'.trim()}',
                          if (available != null)
                            short
                                ? 'you have only $available'
                                : 'you have $available',
                        ].join(', '),
                        style: TextStyle(
                          fontSize: 13,
                          color: short
                              ? AppTheme.danger(context)
                              : AppTheme.textSec(context),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!under) ...[
                  const SizedBox(width: 10),
                  SizedBox(width: 84, child: forOne),
                ],
                IconButton(
                  onPressed: widget.onRemove,
                  icon: Icon(
                    Icons.close_rounded,
                    size: 20,
                    color: AppTheme.iconMute(context),
                  ),
                  tooltip: 'Remove',
                ),
              ],
            ),
            if (under)
              Padding(
                padding: const EdgeInsets.only(left: 52, top: 10),
                child: SizedBox(width: 120, child: forOne),
              ),
          ],
        );
      },
    );
  }
}
