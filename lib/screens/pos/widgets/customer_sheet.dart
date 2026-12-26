import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/customer_model.dart';
import '../../../providers/customer_provider.dart';
import '../../../services/phone_book.dart';
import '../../../utils/bill_words.dart';
import '../../../utils/same_person.dart';
import '../../../utils/validators.dart';
import '../../../widgets/animations.dart';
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
    this.canEdit = false,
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

  /// Then somebody who was hidden is in the lists again once they are chosen.
  final bool canEdit;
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
    final text = _search.text.trim().toLowerCase();
    final all = widget.customers.toChoose(text);
    if (text.isEmpty) return all.take(50).toList();
    // With +91 or a nought before it, it is the same number.
    final digits = _digits(cleanPhone(text));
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

  /// Hidden people who come again are no longer hidden.
  void _choose(CustomerModel customer) {
    if (!customer.isActive && widget.canEdit) {
      unawaited(widget.customers.setHidden(customer.id, hidden: false));
    }
    Navigator.pop(context, customer);
  }

  Future<void> _fromPhoneBook() async {
    try {
      final person = await pickFromPhoneBook();
      if (person == null || !mounted) return;
      setState(() {
        if (person.name.trim().isNotEmpty) _name.text = person.name.trim();
        _phone.text = cleanPhone(person.phone);
        _problem = null;
      });
    } catch (_) {
      if (mounted) setState(() => _problem = 'Could not open the phone book.');
    }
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
    final phone = cleanPhone(_phone.text);
    final problem = name.isEmpty
        ? 'Enter the customer\'s name.'
        : validatePhone(phone);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    // The same person under a second record is how dues get split and missed.
    final number = lastTen(phone);
    final same = number.isEmpty
        ? null
        : widget.customers.customers
              .where((c) => lastTen(c.phone) == number)
              .firstOrNull;
    if (same != null) return _choose(same);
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
            'Could not save the customer. Check your internet and try again.';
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
                    _choose(matches.first);
                  } else if (widget.canAdd) {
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
                      leading: const Icon(Icons.person_add_alt_1_rounded),
                      title: Text(
                        typed.isEmpty ? 'New customer' : 'Add "$typed"',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: _startAdding,
                    ),
                  if (widget.selectedId.isNotEmpty)
                    ListTile(
                      leading: const Icon(Icons.person_off_outlined),
                      title: const Text(walkInName),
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
            fontWeight: FontWeight.w600,
            color: AppTheme.primaryText(context),
          ),
        ),
      ),
      title: Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: customer.phone.isEmpty && customer.isActive
          ? null
          : Text(
              [
                if (customer.phone.isNotEmpty) customer.phone,
                if (!customer.isActive) 'Hidden',
              ].join(', '),
            ),
      trailing: customer.id == widget.selectedId
          ? Icon(Icons.check_rounded, color: AppTheme.primary(context))
          : (dues.abs() >= 0.005
                ? Text(
                    dues > 0
                        ? 'Owes ${shortMoney(widget.symbol, dues)}'
                        : '${shortMoney(widget.symbol, -dues)} with you',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: dues > 0
                          ? AppTheme.warning(context)
                          : AppTheme.success(context),
                    ),
                  )
                : null),
      onTap: () => _choose(customer),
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
          child: ShimmerButton(
            key: const Key('pos-customer-save'),
            label: _saving ? 'Saving' : 'Save and use',
            fullWidth: false,
            onPressed: _saving ? null : _save,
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
          decoration: InputDecoration(
            labelText: 'Name',
            suffixIcon: hasPhoneBook
                ? IconButton(
                    tooltip: 'From the phone book',
                    icon: const Icon(Icons.contacts_rounded),
                    onPressed: _fromPhoneBook,
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('pos-customer-phone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          onSubmitted: (_) => _save(),
          decoration: const InputDecoration(
            labelText: 'Phone number',
            helperText: 'Without it you cannot send them a bill.',
          ),
        ),
      ],
    ),
  );
}
