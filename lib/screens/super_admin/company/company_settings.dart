import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/billing_settings_model.dart';
import '../../../models/company_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/platform_api.dart';
import '../../../utils/dialogs.dart';
import '../../../utils/parse_helpers.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/document_sheet.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import 'company_actions.dart';
import 'company_data.dart';

/// The settings of a company that support is asked about most. All the others
/// are on its own Settings pages, one step inside.
class CompanySettingsTab extends StatefulWidget {
  const CompanySettingsTab({
    super.key,
    required this.company,
    required this.data,
  });

  final CompanyModel company;
  final CompanyData data;

  @override
  State<CompanySettingsTab> createState() => _CompanySettingsTabState();
}

/// A switch, by its path under `settings`.
class _Switch {
  const _Switch(this.path, this.title, this.on, this.off, this.icon);

  final String path;
  final String title;

  /// What holds while it is on, and while it is off.
  final String on;
  final String off;
  final IconData icon;
}

class _CompanySettingsTabState extends State<CompanySettingsTab> {
  static const _switches = [
    _Switch(
      'billing.billingEnabled',
      'Billing',
      'They make bills',
      'Only stock, no bills',
      Icons.receipt_long_rounded,
    ),
    _Switch(
      'pricingEnabled',
      'Prices',
      'Products have prices',
      'Products have no prices',
      Icons.currency_rupee_rounded,
    ),
    _Switch(
      'vendorsEnabled',
      'Suppliers',
      'They keep suppliers and orders to them',
      'No suppliers',
      Icons.local_shipping_rounded,
    ),
    _Switch(
      'barcodeEnabled',
      'Barcodes',
      'They scan and print codes',
      'No codes',
      Icons.qr_code_rounded,
    ),
    _Switch(
      'billing.enableTax',
      'GST on bills',
      'Bills have GST',
      'Bills have no GST',
      Icons.percent_rounded,
    ),
    _Switch(
      'billing.allowSaleBeyondStock',
      'Sell more than there is',
      'A bill can take stock below zero',
      'A bill needs enough stock',
      Icons.trending_down_rounded,
    ),
  ];

  @override
  void initState() {
    super.initState();
    widget.data.document.start();
    widget.data.billCounters.start();
  }

  Map<String, dynamic> get _settings =>
      safeMap(widget.data.document.value?['settings']);

  bool _isOn(_Switch one) {
    final billing = BillingSettings.fromMap(safeMap(_settings['billing']));
    return switch (one.path) {
      'billing.billingEnabled' => billing.billingEnabled,
      'billing.enableTax' => billing.enableTax,
      'billing.allowSaleBeyondStock' => billing.allowSaleBeyondStock,
      // Absent is on, as the app reads them.
      _ => _settings[one.path] != false,
    };
  }

  @override
  Widget build(BuildContext context) {
    final mayChange = context.mayChange;
    final live = widget.data.document;
    return ListenableBuilder(
      listenable: Listenable.merge([live, widget.data.billCounters]),
      builder: (context, _) => ConsoleListState(
        isLoading: live.loading,
        error: live.value == null ? live.error : null,
        onRetry: live.again,
        isEmpty: false,
        emptyIcon: Icons.tune_rounded,
        emptyTitle: '',
        child: ConsolePageList(
          children: [
            ConsolePair(
              first: _business(context, mayChange),
              second: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  RowPanel(
                    children: [
                      for (final one in _switches)
                        AppSwitchRow(
                          key: ValueKey(one.path),
                          icon: one.icon,
                          title: one.title,
                          subtitle: _isOn(one) ? one.on : one.off,
                          value: _isOn(one),
                          enabled: mayChange,
                          onChanged: (on) => _flip(one, on),
                          errorText: () =>
                              whyNot(context.read<SuperAdminProvider>()),
                        ),
                    ],
                  ),
                  if (mayChange)
                    ConsoleNote(
                      'All other settings are on its own Settings pages.',
                      icon: Icons.handyman_rounded,
                      color: AppTheme.infoColor,
                      action: TextButton(
                        onPressed: () =>
                            goInside(context, widget.company, work: true),
                        child: const Text('Work inside'),
                      ),
                    ),
                  ConsoleNote(
                    'Everything as it is saved, for a closer look.',
                    icon: Icons.data_object_rounded,
                    color: AppTheme.infoColor,
                    action: TextButton(
                      onPressed: () => showDocumentSheet(
                        context,
                        title: 'Settings of ${widget.company.displayName}',
                        data: _settings,
                      ),
                      child: const Text('Show'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<bool> _flip(_Switch one, bool on) => context
      .read<SuperAdminProvider>()
      .saveSettings(widget.company, {one.path: on}, before: {one.path: !on});

  /// The number its next bill gets, as `BillNumbers` gives it: from the counters,
  /// and from the settings only while there are none. Null while that is not
  /// known.
  static String? _nextBill(
    BillingSettings billing,
    Map<String, dynamic>? counters,
  ) => counters == null
      ? null
      : billing.formatInvoiceNumber(
          counters.isEmpty
              ? billing.nextInvoiceNumber
              : safeInt(counters['nextInvoiceNumber'], 1),
        );

  Widget _business(BuildContext context, bool mayChange) {
    final billing = BillingSettings.fromMap(safeMap(_settings['billing']));
    final phone = safeString(widget.data.document.value?['phone']);
    String or(String text) => text.trim().isEmpty ? 'Nothing yet' : text;
    return ConsoleCard(
      title: 'On its bills',
      trailing: mayChange
          ? TextButton.icon(
              onPressed: () async {
                final saved = await showConsoleForm<bool>(
                  context,
                  _BusinessForm(
                    company: widget.company,
                    billing: billing,
                    phone: phone,
                  ),
                );
                if ((saved ?? false) && context.mounted) {
                  showSuccessSnackBar(context, 'Saved');
                }
              },
              icon: const Icon(Icons.edit_rounded, size: 20),
              label: const Text('Change'),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleFact(
            'Name',
            billing.businessName.trim().isEmpty
                ? widget.company.displayName
                : billing.businessName,
          ),
          ConsoleFact('Address', or(billing.businessAddress)),
          ConsoleFact('Phone', or(billing.businessPhone)),
          ConsoleFact('Email', or(billing.businessEmail)),
          ConsoleFact('GST number', or(billing.taxId)),
          ConsoleFact('State', or(billing.businessState)),
          ConsoleFact('UPI', or(billing.upiId)),
          ConsoleFact('Under the bill', or(billing.invoiceFooter)),
          if (_nextBill(billing, widget.data.billCounters.value)
              case final next?)
            ConsoleFact('Next bill', next),
          const Divider(height: 24),
          ConsoleFact('Contact', or(phone)),
        ],
      ),
    );
  }
}

/// What stands on the bills of a company.
class _BusinessForm extends StatefulWidget {
  const _BusinessForm({
    required this.company,
    required this.billing,
    required this.phone,
  });

  final CompanyModel company;
  final BillingSettings billing;

  /// Of the company itself, not of its bills.
  final String phone;

  @override
  State<_BusinessForm> createState() => _BusinessFormState();
}

class _BusinessFormState extends State<_BusinessForm> {
  late final Map<String, String> _was = {
    'billing.businessName': widget.billing.businessName,
    'billing.businessAddress': widget.billing.businessAddress,
    'billing.businessPhone': widget.billing.businessPhone,
    'billing.businessEmail': widget.billing.businessEmail,
    'billing.taxId': widget.billing.taxId,
    'billing.businessState': widget.billing.businessState,
    'billing.upiId': widget.billing.upiId,
    'billing.invoiceFooter': widget.billing.invoiceFooter,
  };
  late final _fields = {
    for (final MapEntry(:key, :value) in _was.entries)
      key: TextEditingController(text: value),
  };
  late final _phone = TextEditingController(text: widget.phone);
  bool _saving = false;
  String? _error;

  static const _labels = {
    'billing.businessName': 'Name on bills',
    'billing.businessAddress': 'Address',
    'billing.businessPhone': 'Phone on bills',
    'billing.businessEmail': 'Email on bills',
    'billing.taxId': 'GST number',
    'billing.businessState': 'State',
    'billing.upiId': 'UPI address for payments',
    'billing.invoiceFooter': 'Words under the bill',
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Only what is another now. Somebody in the shop may be changing the rest
    // at this moment.
    final changed = {
      for (final MapEntry(:key, value: field) in _fields.entries)
        if (field.text.trim() != _was[key]!.trim()) key: field.text.trim(),
    };
    final was = widget.phone.trim();
    // Empty is a change too: there is none any more.
    final phone = _phone.text.trim() == was ? null : _phone.text.trim();
    if (changed.isEmpty && phone == null) {
      Navigator.pop(context, false);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.read<SuperAdminProvider>();
    final ok = await admin.saveSettings(
      widget.company,
      changed,
      before: {
        for (final key in changed.keys) key: _was[key],
        if (phone != null) 'phone': was,
      },
      phone: phone,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: 'On the bills of ${widget.company.displayName}',
    saveLabel: 'Save',
    saving: _saving,
    error: _error,
    onSave: _save,
    children: [
      for (final MapEntry(:key, value: field) in _fields.entries)
        ConsoleField(
          field,
          label: _labels[key]!,
          hint: key == 'billing.businessName'
              ? widget.company.displayName
              : null,
          enabled: !_saving,
          lines: key.endsWith('Address') || key.endsWith('Footer') ? 2 : 1,
        ),
      const ConsoleEditorPart(
        'Contact',
        hint: 'How you reach them. It is not on their bills.',
      ),
      ConsoleField(
        _phone,
        label: 'Phone',
        enabled: !_saving,
        most: PlatformLengths.phone,
        keyboard: TextInputType.phone,
      ),
    ],
  );
}
