import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../config/permissions.dart';
import '../../widgets/permission_gate.dart';
import '../../config/theme.dart';
import '../../models/vendor_model.dart';
import '../../widgets/animations.dart';
import '../../widgets/form_section.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/page_scaffold.dart';
import '../../providers/auth_provider.dart';
import '../../providers/vendor_provider.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/validators.dart';
import '../../utils/responsive.dart';
import '../../widgets/success_overlay.dart';
import '../customers/form_check.dart';

class AddEditVendorScreen extends StatefulWidget {
  final VendorModel? vendor;
  const AddEditVendorScreen({super.key, this.vendor});

  @override
  State<AddEditVendorScreen> createState() => _AddEditVendorScreenState();
}

class _AddEditVendorScreenState extends State<AddEditVendorScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _submitted = false;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _contactNameCtrl;
  late final TextEditingController _emailCtrl;
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _gstinCtrl;
  late final TextEditingController _leadTimeCtrl;
  late final TextEditingController _notesCtrl;
  late String _stateCode;
  late double _rating;
  late bool _isActive;
  bool _saving = false;
  bool _saved = false;

  bool get _isEditing => widget.vendor != null;

  bool get _hasUnsavedChanges {
    if (_saved) return false;
    if (_isEditing) {
      final v = widget.vendor!;
      final origLeadTime = v.leadTimeDays > 0 ? v.leadTimeDays.toString() : '';
      return _nameCtrl.text.trim() != v.name ||
          _contactNameCtrl.text.trim() != v.contactName ||
          _emailCtrl.text.trim() != v.email ||
          _phoneCtrl.text.trim() != v.phone ||
          _addressCtrl.text.trim() != v.address ||
          _gstinCtrl.text.trim().toUpperCase() != v.gstin ||
          _stateCode != GstHelpers.stateCodeOf(v.state) ||
          _leadTimeCtrl.text.trim() != origLeadTime ||
          _notesCtrl.text.trim() != v.notes ||
          _rating != v.rating ||
          _isActive != v.isActive;
    }
    return _nameCtrl.text.trim().isNotEmpty ||
        _contactNameCtrl.text.trim().isNotEmpty ||
        _emailCtrl.text.trim().isNotEmpty ||
        _phoneCtrl.text.trim().isNotEmpty ||
        _addressCtrl.text.trim().isNotEmpty ||
        _gstinCtrl.text.trim().isNotEmpty ||
        _stateCode.isNotEmpty ||
        _leadTimeCtrl.text.trim().isNotEmpty ||
        _notesCtrl.text.trim().isNotEmpty ||
        _rating != 0;
  }

  @override
  void initState() {
    super.initState();
    final v = widget.vendor;
    _nameCtrl = TextEditingController(text: v?.name ?? '');
    _contactNameCtrl = TextEditingController(text: v?.contactName ?? '');
    _emailCtrl = TextEditingController(text: v?.email ?? '');
    _phoneCtrl = TextEditingController(text: v?.phone ?? '');
    _addressCtrl = TextEditingController(text: v?.address ?? '');
    _gstinCtrl = TextEditingController(text: v?.gstin ?? '');
    _stateCode = GstHelpers.stateCodeOf(v?.state ?? '');
    _leadTimeCtrl = TextEditingController(
      text: v != null && v.leadTimeDays > 0 ? v.leadTimeDays.toString() : '',
    );
    _notesCtrl = TextEditingController(text: v?.notes ?? '');
    _rating = v?.rating ?? 0;
    _isActive = v?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _contactNameCtrl.dispose();
    _emailCtrl.dispose();
    _phoneCtrl.dispose();
    _addressCtrl.dispose();
    _gstinCtrl.dispose();
    _leadTimeCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _submitted = true);
    if (!checkForm(_formKey)) return;
    setState(() => _saving = true);

    final auth = context.read<AuthProvider>();
    final user = auth.currentUser;
    if (user == null) {
      setState(() => _saving = false);
      return;
    }

    final now = DateTime.now();
    final vendor = VendorModel(
      id: widget.vendor?.id ?? '',
      name: _nameCtrl.text.trim(),
      contactName: _contactNameCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      address: _addressCtrl.text.trim(),
      gstin: _gstinCtrl.text.trim().toUpperCase(),
      state: _stateCode,
      leadTimeDays: int.tryParse(_leadTimeCtrl.text.trim()) ?? 0,
      rating: _rating,
      notes: _notesCtrl.text.trim(),
      isActive: _isActive,
      createdAt: widget.vendor?.createdAt ?? now,
      updatedAt: now,
      createdBy: widget.vendor?.createdBy ?? user.uid,
      createdByName: widget.vendor?.createdByName ?? user.name,
    );

    final vendorProvider = context.read<VendorProvider>();
    String? newId;
    bool success = false;
    if (_isEditing) {
      success = await vendorProvider.updateVendorAndPropagate(
        vendor,
        oldName: widget.vendor?.name,
      );
    } else {
      final result = await vendorProvider.addVendor(vendor);
      success = result != null;
      newId = result?.id;
    }

    if (!mounted) return;
    setState(() => _saving = false);

    if (success) {
      _saved = true;
      HapticFeedback.mediumImpact();
      if (mounted) {
        showSuccessOverlay(
          context,
          message: _isEditing ? 'Supplier updated!' : 'Supplier added!',
          popResult: newId,
        );
      }
    } else if (mounted) {
      showErrorSnackBar(
        context,
        vendorProvider.errorMessage ?? 'Could not save supplier',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PermissionGate(
      permission: _isEditing
          ? AppPermissions.editVendors
          : AppPermissions.addVendors,
      featureName: _isEditing ? 'Edit Supplier' : 'Add Supplier',
      child: Builder(builder: _buildContent),
    );
  }

  Widget _buildContent(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final canLeave = await confirmDiscardChanges(
          context,
          hasChanges: _hasUnsavedChanges,
        );
        if (canLeave && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: GestureDetector(
        onTap: () {
          FocusScope.of(context).unfocus();
          if (_submitted) {
            // Not with a new key: that builds the whole form again, and it
            // would fade in from nothing under the finger.
            setState(() => _submitted = false);
            _formKey.currentState?.clearError();
          }
        },
        child: PageScaffold(
          maxWidth: FormSides.widest,
          backgroundColor: AppTheme.bg(context),
          appBar: AppBar(
            title: Text(_isEditing ? 'Edit Supplier' : 'Add Supplier'),
          ),
          body: FormSides.fitsIn(context)
              ? _twoHalves()
              : Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: Responsive.formMaxWidth(context),
                    ),
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.fromLTRB(side, 8, side, 32),
                      child: Form(
                        key: _formKey,
                        autovalidateMode: _submitted
                            ? AutovalidateMode.onUserInteraction
                            : AutovalidateMode.disabled,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _whoSection(),
                            _addressSection(),
                            _buyingSection(),
                            _moreSection(),
                            const SizedBox(height: 8),
                            _saveButton(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _saveButton() => ShimmerButton(
    label: _saving
        ? 'Saving…'
        : _isEditing
        ? 'Save Changes'
        : 'Add Supplier',
    icon: _saving ? null : Icons.check_rounded,
    onPressed: _saving ? null : _save,
  );

  /// Each half in one piece: a field that scrolled out of a list would not be
  /// looked at when it is saved.
  Widget _twoHalves() => Form(
    key: _formKey,
    autovalidateMode: _submitted
        ? AutovalidateMode.onUserInteraction
        : AutovalidateMode.disabled,
    child: FormSides(
      main: [
        Column(children: [_whoSection(), _addressSection()]),
      ],
      side: [
        _saveButton(),
        const SizedBox(height: 18),
        Column(children: [_buyingSection(), _moreSection()]),
      ],
    ),
  );

  Widget _whoSection() => FormSection(
    title: 'Who',
    icon: Icons.local_shipping_rounded,
    children: [
      _row([
        TextFormField(
          controller: _nameCtrl,
          // On a phone the keyboard would jump up over the page.
          autofocus: !_isEditing && FormSides.fitsIn(context),
          decoration: const InputDecoration(labelText: 'Name *'),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Name is required' : null,
        ),
        TextFormField(
          controller: _phoneCtrl,
          decoration: const InputDecoration(labelText: 'Phone *'),
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          validator: validateRequiredPhone,
        ),
      ]),
      _row([
        TextFormField(
          controller: _contactNameCtrl,
          decoration: const InputDecoration(labelText: 'Who you talk to'),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
        ),
        TextFormField(
          controller: _emailCtrl,
          decoration: const InputDecoration(labelText: 'Email'),
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          validator: (v) {
            if (v != null && v.trim().isNotEmpty) {
              final email = v.trim();
              if (!RegExp(r'^[\w\-.+]+@[\w\-]+\.[\w\-.]+$').hasMatch(email)) {
                return 'Enter a valid email address';
              }
            }
            return null;
          },
        ),
      ]),
    ],
  );

  Widget _addressSection() => FormSection(
    title: 'Address and GST',
    icon: Icons.location_on_rounded,
    accent: AppTheme.infoColor,
    index: 1,
    children: [
      TextFormField(
        controller: _addressCtrl,
        decoration: const InputDecoration(labelText: 'Address'),
        maxLines: 2,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
      ),
      _row([
        TextFormField(
          controller: _gstinCtrl,
          decoration: const InputDecoration(labelText: 'GST number'),
          textCapitalization: TextCapitalization.characters,
          textInputAction: TextInputAction.next,
          onChanged: (v) {
            final code = GstHelpers.stateCodeOf(v);
            if (code.isNotEmpty && _stateCode.isEmpty) {
              setState(() => _stateCode = code);
            }
          },
          validator: (v) {
            final trimmed = v?.trim().toUpperCase() ?? '';
            if (trimmed.isEmpty) return null;
            return GstHelpers.isValidGstin(trimmed)
                ? null
                : 'Enter a valid 15-character GSTIN';
          },
        ),
        DropdownButtonFormField<String>(
          initialValue: GstHelpers.stateCodes.containsKey(_stateCode)
              ? _stateCode
              : '',
          // Some state names are wider than a phone.
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'State (for GST)'),
          items: [
            const DropdownMenuItem(value: '', child: Text('Not set')),
            for (final entry in GstHelpers.stateCodes.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(
                  '${entry.key} - ${entry.value}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => setState(() => _stateCode = v ?? ''),
        ),
      ]),
    ],
  );

  Widget _buyingSection() => FormSection(
    title: 'Buying',
    icon: Icons.shopping_cart_rounded,
    accent: AppTheme.successColor,
    index: 2,
    children: [
      TextFormField(
        controller: _leadTimeCtrl,
        decoration: const InputDecoration(labelText: 'Days to deliver'),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        textInputAction: TextInputAction.next,
      ),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            'How good are they?',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppTheme.textPri(context),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var star = 1; star <= 5; star++)
                IconButton(
                  tooltip: star == 1 ? '1 star' : '$star stars',
                  onPressed: () => setState(
                    () => _rating = _rating == star ? 0 : star.toDouble(),
                  ),
                  icon: Icon(
                    star <= _rating.round()
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    size: 30,
                    color: star <= _rating.round()
                        ? AppTheme.warning(context)
                        : AppTheme.iconMute(context),
                  ),
                ),
            ],
          ),
        ],
      ),
    ],
  );

  Widget _moreSection() => FormSection(
    title: 'Notes',
    icon: Icons.sticky_note_2_rounded,
    accent: AppTheme.warningColor,
    index: 3,
    children: [
      TextFormField(
        controller: _notesCtrl,
        decoration: const InputDecoration(
          labelText: 'Anything to remember about them',
        ),
        maxLines: 2,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.done,
      ),
      if (widget.vendor != null)
        SwitchListTile(
          title: const Text('In the lists'),
          subtitle: const Text(
            'When this is off they are hidden. Their khata stays',
          ),
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
          contentPadding: EdgeInsets.zero,
        ),
    ],
  );

  Widget _row(List<Widget> fields) =>
      ResponsiveFormRow(stackedSpacing: AppTheme.spacingMD, children: fields);
}
