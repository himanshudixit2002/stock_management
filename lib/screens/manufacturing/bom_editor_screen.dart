import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/bom_model.dart';
import '../../models/product_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/bom_provider.dart';
import '../../providers/product_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/product_look.dart';
import '../../utils/responsive.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/entity_picker_field.dart';
import '../../widgets/form_section.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/product_picker.dart';
import '../../widgets/product_visuals.dart';
import 'widgets/field_pair.dart';

/// One part on the form, told apart by itself and not by its product: an old
/// recipe may name the same product twice.
class _Line {
  _Line(this.part);

  BomComponent part;
}

/// Creates or edits an assembly recipe.
class BomEditorScreen extends StatefulWidget {
  const BomEditorScreen({super.key, this.bom});

  final BomModel? bom;

  @override
  State<BomEditorScreen> createState() => _BomEditorScreenState();
}

class _BomEditorScreenState extends State<BomEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _outputQuantity = TextEditingController(text: '1');
  final _notes = TextEditingController();

  String _outputProductId = '';
  String _outputProductName = '';
  BomStatus _status = BomStatus.draft;
  List<_Line> _lines = [];

  bool get _isEditing => widget.bom != null;

  @override
  void initState() {
    super.initState();
    final bom = widget.bom;
    if (bom != null) {
      _name.text = bom.name;
      _outputQuantity.text = '${bom.outputQuantity}';
      _notes.text = bom.notes;
      _outputProductId = bom.outputProductId;
      _outputProductName = bom.outputProductName;
      _status = bom.status;
      _lines = [for (final part in bom.components) _Line(part)];
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _outputQuantity.dispose();
    _notes.dispose();
    super.dispose();
  }

  List<ProductModel> get _products =>
      context.read<ProductProvider>().analyticsProducts;

  Future<void> _pickOutput() async {
    final picked = await showProductPicker(
      context: context,
      products: _products,
      selectedProductId: _outputProductId.isEmpty ? null : _outputProductId,
      title: 'What does this make?',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _outputProductId = picked.id;
      _outputProductName = picked.name;
    });
  }

  Future<void> _addComponent() async {
    final picked = await showProductPicker(
      context: context,
      products: _products,
      title: 'Add a part',
    );
    if (picked == null || !mounted) return;
    if (picked.id == _outputProductId) {
      showErrorSnackBar(context, 'A product cannot be a part of itself.');
      return;
    }
    if (_lines.any((line) => line.part.productId == picked.id)) {
      showInfoSnackBar(context, '${picked.name} is already a part.');
      return;
    }
    setState(() {
      _lines = [
        ..._lines,
        _Line(
          BomComponent(
            productId: picked.id,
            productName: picked.name,
            quantity: 1,
            unit: picked.unit,
          ),
        ),
      ];
    });
  }

  Future<void> _save() async {
    final wrong = _formKey.currentState?.validateGranularly() ?? const {};
    if (wrong.isNotEmpty) {
      // With many parts it is far above the button.
      Scrollable.ensureVisible(wrong.first.context, alignment: .3);
      return;
    }
    if (_outputProductId.isEmpty) {
      showErrorSnackBar(context, 'Choose the product this recipe makes.');
      return;
    }
    final components = [for (final line in _lines) line.part];
    if (components.isEmpty) {
      showErrorSnackBar(context, 'Add at least one part.');
      return;
    }
    if (components.any((c) => c.quantity <= 0)) {
      showErrorSnackBar(context, 'Every part needs a number more than zero.');
      return;
    }

    final user = context.read<AuthProvider>().currentUser;
    final provider = context.read<BomProvider>();
    final now = DateTime.now();
    final existing = widget.bom;

    final bom = BomModel(
      id: existing?.id ?? '',
      name: _name.text.trim(),
      outputProductId: _outputProductId,
      outputProductName: _outputProductName,
      outputQuantity: int.tryParse(_outputQuantity.text.trim()) ?? 1,
      components: components,
      status: _status,
      notes: _notes.text.trim(),
      totalBuilt: existing?.totalBuilt ?? 0,
      lastBuiltAt: existing?.lastBuiltAt,
      createdBy: existing?.createdBy ?? user?.uid ?? '',
      createdByName: existing?.createdByName ?? user?.name ?? '',
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
    );

    final ok = _isEditing
        ? await provider.updateBom(bom)
        : (await provider.addBom(bom)) != null;

    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
      showSuccessSnackBar(
        context,
        _isEditing ? 'Recipe saved.' : 'Recipe added.',
      );
    } else {
      showErrorSnackBar(context, provider.errorMessage ?? 'Save failed.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: AppPermissions.manageBoms,
      featureName: 'Recipes',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final busy = context.watch<BomProvider>().isBusy;
    final makes = int.tryParse(_outputQuantity.text.trim()) ?? 0;

    return AppScreenScaffold(
      icon: Icons.account_tree_rounded,
      title: _isEditing ? 'Edit recipe' : 'New recipe',
      iconColor: AppTheme.violetColor,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: Responsive.formMaxWidth(context),
          ),
          child: Form(
            key: _formKey,
            // Not a ListView: with many parts that lets go of the name at the
            // top, and an empty one would no longer be noticed when saving.
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FormSection(
                    title: 'What you make',
                    icon: Icons.inventory_2_rounded,
                    index: 0,
                    children: [
                      EntityPickerField(
                        label: 'Finished product',
                        icon: Icons.inventory_2_rounded,
                        leading: ProductAvatar(
                          look: ProductLook.named(_outputProductName),
                          size: 36,
                        ),
                        value: _outputProductName.isEmpty
                            ? null
                            : _outputProductName,
                        placeholder: 'Choose the product',
                        onTap: _pickOutput,
                      ),
                      CustomTextField(
                        controller: _name,
                        label: 'Name of the recipe',
                        hint: 'Gift hamper for Diwali',
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Give this recipe a name'
                            : null,
                      ),
                      CustomTextField(
                        controller: _outputQuantity,
                        label: 'How many you get each time',
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onChanged: (_) => setState(() {}),
                        validator: (value) {
                          final parsed =
                              int.tryParse((value ?? '').trim()) ?? 0;
                          return parsed <= 0 ? 'Must be at least 1' : null;
                        },
                      ),
                      _StatusChoice(
                        status: _status,
                        onChanged: (status) => setState(() => _status = status),
                      ),
                    ],
                  ),
                  FormSection(
                    title: 'Parts',
                    subtitle: makes > 0 ? 'To make $makes' : null,
                    icon: Icons.category_rounded,
                    index: 1,
                    trailing: TextButton.icon(
                      onPressed: _addComponent,
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add', semanticsLabel: 'Add part'),
                    ),
                    children: [
                      if (_lines.isEmpty)
                        Text(
                          'No parts yet. Add at least one.',
                          style: TextStyle(
                            fontSize: 14,
                            color: AppTheme.textSec(context),
                          ),
                        )
                      else
                        for (final (i, line) in _lines.indexed) ...[
                          if (i > 0) const Divider(),
                          _ComponentEditor(
                            // The number boxes keep what was typed, so each has
                            // to stay with its own part when another is taken
                            // out.
                            key: ObjectKey(line),
                            component: line.part,
                            onChanged: (part) =>
                                setState(() => line.part = part),
                            onRemove: () => setState(
                              () => _lines = [..._lines]..remove(line),
                            ),
                          ),
                        ],
                    ],
                  ),
                  FormSection(
                    title: 'How to make it',
                    icon: Icons.sticky_note_2_rounded,
                    index: 2,
                    children: [
                      CustomTextField(
                        controller: _notes,
                        label: 'Notes (optional)',
                        hint: 'The steps, or anything useful',
                        maxLines: 3,
                      ),
                    ],
                  ),
                  ShimmerButton(
                    label: busy
                        ? 'Saving…'
                        : _isEditing
                        ? 'Save changes'
                        : 'Save recipe',
                    icon: busy ? null : Icons.check_rounded,
                    onPressed: busy ? null : _save,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether the recipe can be used now, with what each choice means under it.
class _StatusChoice extends StatelessWidget {
  const _StatusChoice({required this.status, required this.onChanged});

  final BomStatus status;
  final ValueChanged<BomStatus> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'Can it be made now?',
        style: Theme.of(context).textTheme.labelMedium,
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (value, label) in const [
            (BomStatus.draft, 'Draft'),
            (BomStatus.active, 'Active'),
            (BomStatus.archived, 'Archived'),
          ])
            ChoiceChip(
              label: Text(label),
              selected: status == value,
              onSelected: (_) => onChanged(value),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Text(switch (status) {
        BomStatus.draft => 'Not yet. You are still writing it.',
        BomStatus.active => 'Yes. It is ready to make from your stock.',
        BomStatus.archived => 'No. It is only kept for old records.',
      }, style: TextStyle(fontSize: 13, color: AppTheme.textSec(context))),
    ],
  );
}

class _ComponentEditor extends StatelessWidget {
  const _ComponentEditor({
    super.key,
    required this.component,
    required this.onChanged,
    required this.onRemove,
  });

  final BomComponent component;
  final ValueChanged<BomComponent> onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ProductAvatar(
              look: ProductLook.named(component.productName),
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                component.productName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            IconButton(
              onPressed: onRemove,
              icon: Icon(
                Icons.close_rounded,
                size: 20,
                color: AppTheme.iconMute(context),
              ),
              tooltip: 'Remove',
            ),
          ],
        ),
        const SizedBox(height: 10),
        FieldPair(
          _NumberField(
            label: component.unit.isEmpty
                ? 'How many'
                : 'How many (${component.unit})',
            initial: '${component.quantity}',
            onChanged: (value) => onChanged(
              component.copyWith(quantity: int.tryParse(value) ?? 0),
            ),
          ),
          _NumberField(
            label: 'Waste %',
            initial: component.wastagePercent == 0
                ? ''
                : '${component.wastagePercent}',
            allowDecimal: true,
            onChanged: (value) => onChanged(
              component.copyWith(wastagePercent: double.tryParse(value) ?? 0),
            ),
          ),
          // A long unit, "square feet", needs a line of its own.
          room: component.unit.length > 6 ? 440 : 280,
        ),
        if (component.wastagePercent > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'With waste it uses ${component.consumptionFor(1)} '
              '${component.unit} each time',
              style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
            ),
          ),
      ],
    );
  }
}

/// A small numeric field that keeps its own controller, so editing one
/// component's quantity does not rebuild and reset the others.
class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.label,
    required this.initial,
    required this.onChanged,
    this.allowDecimal = false,
  });

  final String label;
  final String initial;
  final ValueChanged<String> onChanged;
  final bool allowDecimal;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      keyboardType: TextInputType.numberWithOptions(
        decimal: widget.allowDecimal,
      ),
      inputFormatters: [
        if (widget.allowDecimal)
          FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))
        else
          FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: InputDecoration(labelText: widget.label, isDense: true),
      onChanged: widget.onChanged,
    );
  }
}
