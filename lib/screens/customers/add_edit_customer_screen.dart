import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/motion.dart';
import '../../config/permissions.dart';
import '../../config/theme.dart';
import '../../models/customer_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/customer_provider.dart';
import '../../services/phone_book.dart';
import '../../utils/currency.dart';
import '../../utils/dialogs.dart';
import '../../utils/gst_helpers.dart';
import '../../utils/responsive.dart';
import '../../utils/same_person.dart';
import '../../utils/validators.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_bar_title_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/form_section.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/khata/khata_data.dart';
import '../../widgets/page_scaffold.dart';
import '../../widgets/permission_gate.dart';
import 'form_check.dart';

/// Name and phone, and it is done. Everything else is behind "More".
///
/// Closes with the id of the customer: the new one, or the one who was here
/// already.
class AddEditCustomerScreen extends StatefulWidget {
  const AddEditCustomerScreen({super.key, this.customer});

  final CustomerModel? customer;

  @override
  State<AddEditCustomerScreen> createState() => _AddEditCustomerScreenState();
}

class _AddEditCustomerScreenState extends State<AddEditCustomerScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: _was?.name);
  late final _phone = TextEditingController(text: _was?.phone);
  late final _company = TextEditingController(text: _was?.company);
  late final _email = TextEditingController(text: _was?.email);
  late final _address = TextEditingController(text: _was?.address);
  late final _gstin = TextEditingController(text: _was?.gstin);
  late final _notes = TextEditingController(text: _was?.notes);
  late String _state = GstHelpers.stateCodeOf(_was?.state ?? '');
  late bool _isActive = _was?.isActive ?? true;

  /// Who has more than a name and a number opens with all of it.
  late bool _more = [
    _was?.company,
    _was?.email,
    _was?.address,
    _was?.gstin,
    _was?.notes,
  ].any((s) => (s ?? '').trim().isNotEmpty);
  bool _saving = false;

  /// "No, somebody else" was pressed for this one.
  String _notThis = '';

  static const double _width = 640;

  CustomerModel? get _was => widget.customer;
  bool get _isNew => _was == null;

  @override
  void initState() {
    super.initState();
    _name.addListener(_typed);
    _phone.addListener(_typed);
  }

  void _typed() => setState(() {});

  @override
  void dispose() {
    for (final c in [
      _name,
      _phone,
      _company,
      _email,
      _address,
      _gstin,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _fromPhoneBook() async {
    try {
      final person = await pickFromPhoneBook();
      if (person == null || !mounted) return;
      if (person.name.trim().isNotEmpty) _name.text = person.name.trim();
      _phone.text = cleanPhone(person.phone);
      unawaited(HapticFeedback.selectionClick());
    } catch (_) {
      if (mounted) showErrorSnackBar(context, 'Could not open the phone book.');
    }
  }

  Future<void> _save() async {
    if (_saving || !checkForm(_form)) return;
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    setState(() => _saving = true);
    final now = DateTime.now();
    final was = _was;
    final customer =
        (was ??
                CustomerModel(
                  id: '',
                  name: '',
                  createdAt: now,
                  updatedAt: now,
                  createdBy: user.uid,
                  createdByName: user.name,
                ))
            .copyWith(
              name: _name.text.trim(),
              // An untouched number stays as it was written.
              phone: _phone.text.trim() == was?.phone.trim()
                  ? was!.phone
                  : cleanPhone(_phone.text),
              company: _company.text.trim(),
              email: _email.text.trim(),
              address: _address.text.trim(),
              gstin: _gstin.text.trim().toUpperCase().replaceAll(' ', ''),
              state: _state,
              notes: _notes.text.trim(),
              isActive: _isActive,
              updatedAt: now,
            );
    final customers = context.read<CustomerProvider>();
    final id = _isNew
        ? (await customers.addCustomer(customer))?.id
        : await customers.updateCustomer(customer)
        ? customer.id
        : null;
    if (!mounted) return;
    if (id == null) {
      setState(() => _saving = false);
      showErrorSnackBar(
        context,
        customers.errorMessage ?? 'This customer could not be saved.',
      );
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) => PermissionGate(
    permission: _isNew
        ? AppPermissions.addCustomers
        : AppPermissions.editCustomers,
    featureName: _isNew ? 'Add Customer' : 'Edit Customer',
    child: Builder(builder: _page),
  );

  Widget _page(BuildContext context) {
    final side = Responsive.horizontalPadding(context);
    final user = context.watch<AuthProvider>().currentUser;
    // Whoever may only add gives a name and a number. The rest is for those who
    // look after the customers.
    final seesMore = user?.hasPermission(AppPermissions.editCustomers) ?? false;
    final same = _isNew
        ? sameCustomer(
            context.watch<CustomerProvider>().customers,
            name: _name.text,
            phone: _phone.text,
          )
        : null;
    final save = ShimmerButton(
      key: const Key('save-customer'),
      label: _saving
          ? 'Saving'
          : _isNew
          ? 'Add Customer'
          : 'Save',
      icon: _saving ? null : Icons.check_rounded,
      onPressed: _saving ? null : _save,
    );
    return PageScaffold(
      maxWidth: _width + 2 * side,
      appBar: AppBar(
        title: AppBarTitleRow(
          icon: _isNew ? Icons.person_add_rounded : Icons.edit_rounded,
          color: AppTheme.primaryColor,
          title: _isNew ? 'Add Customer' : 'Edit Customer',
        ),
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: _width + 2 * side),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(side, 8, side, 32),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _who(),
                  if (same != null && same.id != _notThis) ...[
                    const SizedBox(height: 12),
                    _Here(
                      customer: same,
                      sameNumber:
                          lastTen(same.phone).isNotEmpty &&
                          lastTen(same.phone) == lastTen(_phone.text),
                      onTake: () {
                        if (!same.isActive && seesMore) {
                          unawaited(
                            context.read<CustomerProvider>().setHidden(
                              same.id,
                              hidden: false,
                            ),
                          );
                        }
                        Navigator.pop(context, same.id);
                      },
                      onOther: () => setState(() => _notThis = same.id),
                    ),
                  ],
                  const SizedBox(height: 14),
                  save,
                  if (seesMore) ...[
                    const SizedBox(height: 10),
                    if (_more)
                      ..._rest()
                    else
                      Center(
                        child: TextButton.icon(
                          key: const Key('customer-more'),
                          onPressed: () => setState(() => _more = true),
                          icon: const Icon(Icons.expand_more_rounded),
                          label: const Text('More: shop, address, GST, notes'),
                        ),
                      ),
                    if (!_isNew)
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _who() => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const Key('customer-name'),
          controller: _name,
          autofocus: _isNew,
          decoration: InputDecoration(
            labelText: 'Name',
            suffixIcon: _isNew && hasPhoneBook
                ? IconButton(
                    tooltip: 'From the phone book',
                    icon: const Icon(Icons.contacts_rounded),
                    onPressed: _fromPhoneBook,
                  )
                : null,
          ),
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Write their name' : null,
        ),
        const SizedBox(height: AppTheme.spacingMD),
        TextFormField(
          key: const Key('customer-phone'),
          controller: _phone,
          decoration: InputDecoration(
            labelText: 'Phone number',
            helperText: _phone.text.trim().isEmpty
                ? 'Without a number you cannot send them a bill.'
                : null,
            helperMaxLines: 2,
          ),
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _save(),
          validator: validatePhone,
        ),
      ],
    ),
  );

  List<Widget> _rest() {
    final gst =
        context.watch<BillingSettingsProvider>().settings.enableTax ||
        (_was?.gstin ?? '').isNotEmpty;
    final fromNumber = GstHelpers.gstinProblem(_gstin.text) == null
        ? GstHelpers.stateCodeOf(_gstin.text)
        : '';
    return [
      FormSection(
        title: 'More about them',
        icon: Icons.storefront_rounded,
        accent: AppTheme.infoColor,
        children: [
          _row([
            TextFormField(
              controller: _company,
              decoration: const InputDecoration(labelText: 'Shop or company'),
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
            ),
            TextFormField(
              controller: _email,
              decoration: const InputDecoration(labelText: 'Email'),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              validator: validateOptionalEmail,
            ),
          ]),
          TextFormField(
            controller: _address,
            decoration: const InputDecoration(labelText: 'Address'),
            minLines: 1,
            maxLines: 3,
          ),
          if (gst)
            _row([
              TextFormField(
                key: const Key('customer-gstin'),
                controller: _gstin,
                decoration: const InputDecoration(labelText: 'GST number'),
                textCapitalization: TextCapitalization.characters,
                // The first two figures are the state.
                onChanged: (v) => setState(() {
                  if (GstHelpers.gstinProblem(v) == null) {
                    final code = GstHelpers.stateCodeOf(v);
                    if (code.isNotEmpty) _state = code;
                  }
                }),
                validator: (v) => GstHelpers.gstinProblem(v ?? ''),
              ),
              DropdownButtonFormField<String>(
                key: ValueKey(_state),
                initialValue: GstHelpers.stateCodes.containsKey(_state)
                    ? _state
                    : '',
                // Some state names are wider than a phone.
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'State (for GST)',
                  helperText: fromNumber.isEmpty ? null : 'From the GST number',
                ),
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
                onChanged: fromNumber.isEmpty
                    ? (v) => setState(() => _state = v ?? '')
                    : null,
              ),
            ]),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(
              labelText: 'Anything to remember about them',
            ),
            minLines: 1,
            maxLines: 3,
          ),
        ],
      ),
    ];
  }

  Widget _row(List<Widget> fields) =>
      ResponsiveFormRow(stackedSpacing: AppTheme.spacingMD, children: fields);
}

/// They are here already. The same person twice is how a debt is split and missed.
class _Here extends StatelessWidget {
  const _Here({
    required this.customer,
    required this.sameNumber,
    required this.onTake,
    required this.onOther,
  });

  final CustomerModel customer;

  /// The number says it. By the name alone it is only a question.
  final bool sameNumber;
  final VoidCallback onTake;
  final VoidCallback onOther;

  @override
  Widget build(BuildContext context) {
    final owed = KhataRights.of(context).see
        ? oweBook(context).of(customer.id)
        : 0.0;
    final symbol = Money.symbolOf(context);
    final facts = [
      if (customer.phone.trim().isNotEmpty) customer.phone.trim(),
      if (owed >= 0.005) 'Owes ${Money.short(symbol, owed)}',
      if (!customer.isActive) 'Hidden',
    ].join(', ');
    return ScaleFadeIn(
      key: ValueKey(customer.id),
      duration: reduceMotion(context) ? Duration.zero : kEntranceDuration,
      child: GlassPanel(
        useContentVariant: true,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                LetterBlock(customer.name, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        sameNumber
                            ? '${customer.name} is here already'
                            : 'Is it this ${customer.name}?',
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPri(context),
                        ),
                      ),
                      if (facts.isNotEmpty)
                        Text(
                          facts,
                          style: TextStyle(
                            fontSize: 13,
                            color: AppTheme.textSec(context),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: onOther,
                  child: const Text('No, somebody else'),
                ),
                TextButton(
                  key: const Key('take-them'),
                  onPressed: onTake,
                  child: const Text('Yes, take them'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
