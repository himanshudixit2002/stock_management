import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/customer_model.dart';
import '../../../providers/customer_provider.dart';
import '../../../utils/validators.dart';
import 'pos_ui.dart';

/// Finds a customer by phone or name, or adds one without leaving the bill.
///
/// Pops with the customer, or with [walkIn] to take one off.
class PosCustomerSheet extends StatefulWidget {
  const PosCustomerSheet({
    super.key,
    required this.customers,
    required this.symbol,
    required this.duesOf,
    required this.canAdd,
    required this.online,
    required this.createdBy,
    required this.createdByName,
    this.selectedId = '',
  });

  /// Popped when the bill should go back to having no customer.
  static const walkIn = Object();

  final CustomerProvider customers;
  final String symbol;
  final double Function(String customerId) duesOf;
  final bool canAdd;
  final bool online;
  final String createdBy;
  final String createdByName;
  final String selectedId;

  @override
  State<PosCustomerSheet> createState() => _PosCustomerSheetState();
}

class _PosCustomerSheetState extends State<PosCustomerSheet> {
  final _search = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _adding = false;
  bool _saving = false;
  String? _problem;

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  static String _digits(String text) => text.replaceAll(RegExp(r'\D'), '');

  List<CustomerModel> _matches() {
    final all = widget.customers.activeCustomers;
    final text = _search.text.trim().toLowerCase();
    if (text.isEmpty) return all.take(50).toList();
    final digits = _digits(text);
    bool byPhone(CustomerModel c) =>
        digits.length >= 3 && _digits(c.phone).contains(digits);
    return all
        .where(
          (c) =>
              byPhone(c) ||
              c.name.toLowerCase().contains(text) ||
              c.company.toLowerCase().contains(text),
        )
        .take(50)
        .toList();
  }

  void _startAdding() {
    final typed = _search.text.trim();
    final isPhone = _digits(typed).length >= 5;
    setState(() {
      _adding = true;
      _problem = null;
      _phone.text = isPhone ? typed : '';
      _name.text = isPhone ? '' : typed;
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    final problem = name.isEmpty
        ? 'Enter the customer\'s name.'
        : validateRequiredPhone(phone);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    // The same person under a second record is how dues get split and missed.
    final digits = _digits(phone);
    final same = widget.customers.activeCustomers
        .where((c) => _digits(c.phone) == digits)
        .firstOrNull;
    if (same != null) {
      Navigator.pop(context, same);
      return;
    }
    setState(() {
      _saving = true;
      _problem = null;
    });
    final now = DateTime.now();
    CustomerModel? added;
    try {
      added = await widget.customers
          .addCustomer(
            CustomerModel(
              id: '',
              name: name,
              phone: phone,
              createdAt: now,
              updatedAt: now,
              createdBy: widget.createdBy,
              createdByName: widget.createdByName,
            ),
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      added = null;
    }
    if (!mounted) return;
    if (added == null) {
      setState(() {
        _saving = false;
        _problem =
            widget.customers.errorMessage ??
            'Could not save the customer. Check your connection and try again.';
      });
      return;
    }
    Navigator.pop(context, added);
  }

  @override
  Widget build(BuildContext context) =>
      _adding ? _addForm(context) : _picker(context);

  Widget _picker(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_search, widget.customers]),
    builder: (context, _) {
      final matches = _matches();
      final typed = _search.text.trim();
      return PosPanel(
        title: 'Customer',
        scrolls: false,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: TextField(
                key: const Key('pos-customer-search'),
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (matches.isNotEmpty) {
                    Navigator.pop(context, matches.first);
                  } else if (widget.canAdd && widget.online) {
                    _startAdding();
                  }
                },
                decoration: const InputDecoration(
                  hintText: 'Phone number or name',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (widget.canAdd)
                    ListTile(
                      key: const Key('pos-customer-new'),
                      enabled: widget.online,
                      leading: const Icon(Icons.person_add_alt_1_rounded),
                      title: Text(
                        typed.isEmpty ? 'New customer' : 'Add "$typed"',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: widget.online
                          ? null
                          : const Text('Available when you are back online'),
                      onTap: _startAdding,
                    ),
                  if (widget.selectedId.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.person_off_outlined),
                      title: const Text('Walk-in customer'),
                      onTap: () =>
                          Navigator.pop(context, PosCustomerSheet.walkIn),
                    ),
                  for (final customer in matches) _row(context, customer),
                  if (matches.isEmpty && !widget.canAdd)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        typed.isEmpty
                            ? 'No customers yet.'
                            : 'No customer matches "$typed".',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSec(context)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _row(BuildContext context, CustomerModel customer) {
    final dues = widget.duesOf(customer.id);
    return ListTile(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      leading: CircleAvatar(
        radius: 18,
        backgroundColor: AppTheme.primaryTint(context),
        child: Text(
          customer.name.isEmpty
              ? '?'
              : customer.name.characters.first.toUpperCase(),
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: AppTheme.primaryText(context),
          ),
        ),
      ),
      title: Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: customer.phone.isEmpty ? null : Text(customer.phone),
      trailing: customer.id == widget.selectedId
          ? Icon(Icons.check_rounded, color: AppTheme.primary(context))
          : (dues > 0
                ? Text(
                    'Owes ${shortMoney(widget.symbol, dues)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.warning(context),
                    ),
                  )
                : null),
      onTap: () => Navigator.pop(context, customer),
    );
  }

  Widget _addForm(BuildContext context) => PosPanel(
    title: 'New customer',
    footer: Row(
      children: [
        TextButton(
          onPressed: _saving ? null : () => setState(() => _adding = false),
          child: const Text('Back'),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            key: const Key('pos-customer-save'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving' : 'Save and use'),
          ),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_problem != null) ...[
          PosNotice(_problem!, tone: PosTone.danger),
          const SizedBox(height: 12),
        ],
        TextField(
          key: const Key('pos-customer-name'),
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('pos-customer-phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(labelText: 'Phone number'),
        ),
      ],
    ),
  );
}
