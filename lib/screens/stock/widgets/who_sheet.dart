import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/permissions.dart';
import '../../../config/theme.dart';
import '../../../models/customer_model.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/customer_provider.dart';
import '../../../utils/same_person.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../orders/widgets/order_kit.dart';
import '../../pos/widgets/pos_ui.dart' hide plainNumber;

/// Whose bundle it is. Without an [id] only a name on a paper: the shop has no
/// record of this person, and can keep no money for them.
typedef SlipWho = ({String id, String name, String phone});

Future<SlipWho?> askWho(BuildContext context, {SlipWho? now}) =>
    showPosPanel<SlipWho>(
      context,
      maxWidth: 460,
      builder: (_) => _WhoSheet(now: now),
    );

/// Finds a person by name or phone, or writes a new name down.
class _WhoSheet extends StatefulWidget {
  const _WhoSheet({this.now});

  final SlipWho? now;

  @override
  State<_WhoSheet> createState() => _WhoSheetState();
}

class _WhoSheetState extends State<_WhoSheet> {
  final _search = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _writing = false;
  bool _busy = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    if (widget.now case final now? when now.id.isEmpty) {
      _writing = true;
      _name.text = now.name;
      _phone.text = now.phone;
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  static String _digits(String text) => text.replaceAll(RegExp(r'\D'), '');

  static SlipWho _of(CustomerModel c) =>
      (id: c.id, name: c.name, phone: c.phone);

  List<CustomerModel> _found(List<CustomerModel> all) {
    final text = _search.text.trim().toLowerCase();
    if (text.isEmpty) return all.take(30).toList();
    final digits = _digits(text);
    return all
        .where(
          (c) =>
              c.name.toLowerCase().contains(text) ||
              c.company.toLowerCase().contains(text) ||
              digits.length >= 3 && _digits(c.phone).contains(digits),
        )
        .take(30)
        .toList();
  }

  void _write() => setState(() {
    final typed = _search.text.trim();
    final isPhone = _digits(typed).length >= 5;
    _writing = true;
    _name.text = isPhone ? '' : typed;
    _phone.text = isPhone ? typed : '';
  });

  Future<void> _done() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty) {
      setState(() => _problem = 'Write a name.');
      return;
    }
    if (phone.isNotEmpty && _digits(phone).length < 10) {
      setState(() => _problem = 'This phone number is too short.');
      return;
    }
    final customers = context.read<CustomerProvider>();
    // The same person under a second record is how money gets lost.
    final same = phone.isEmpty
        ? null
        : customers.customers
              .where((c) => lastTen(c.phone) == lastTen(phone))
              .firstOrNull;
    if (same != null) return Navigator.pop(context, _of(same));
    final user = context.read<AuthProvider>().currentUser;
    final may = user?.hasPermission(AppPermissions.addCustomers) ?? false;
    if (phone.isEmpty || !may) {
      return Navigator.pop(context, (id: '', name: name, phone: phone));
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    final now = DateTime.now();
    CustomerModel? added;
    try {
      added = await customers
          .addCustomer(
            CustomerModel(
              id: '',
              name: name,
              phone: phone,
              createdAt: now,
              updatedAt: now,
              createdBy: user!.uid,
              createdByName: user.name,
            ),
          )
          .timeout(const Duration(seconds: 12));
    } on TimeoutException {
      added = null;
    }
    if (!mounted) return;
    // A name on the paper is enough to go on. The record can be made later.
    Navigator.pop(
      context,
      added == null ? (id: '', name: name, phone: phone) : _of(added),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _writing ? _form(context) : _list(context);

  Widget _form(BuildContext context) => PosPanel(
    title: 'Whose is it?',
    footer: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (_problem case final problem?)
          PosNotice(problem, tone: PosTone.warning),
        ShimmerButton(
          label: _busy ? 'One moment…' : 'Write it on the tag',
          onPressed: _busy ? null : _done,
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        TextField(
          controller: _name,
          autofocus: _name.text.isEmpty,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        TextField(
          controller: _phone,
          autofocus: _name.text.isNotEmpty,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _done(),
          decoration: const InputDecoration(
            labelText: 'Phone, if they give it',
          ),
        ),
        const OrderSmallPrint(
          'With the phone number you can remind them, and take money before.',
        ),
      ],
    ),
  );

  Widget _list(BuildContext context) {
    final found = _found(
      context.watch<CustomerProvider>().toChoose(_search.text),
    );
    final typed = _search.text.trim();
    return PosPanel(
      title: 'Whose is it?',
      scrolls: false,
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _search,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => found.length == 1
                ? Navigator.pop(context, _of(found.single))
                : _write(),
            decoration: const InputDecoration(
              hintText: 'Name or phone number',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in found)
                  _tile(
                    context,
                    picture: LetterBlock(c.name, size: 40),
                    name: c.name,
                    line: c.phone,
                    onTap: () => Navigator.pop(context, _of(c)),
                  ),
              ],
            ),
          ),
          // Below those the shop knows: on top of them it was tapped for
          // somebody who is in the list, and there were two of them.
          _tile(
            context,
            picture: const ToyBlock(
              icon: Icons.person_add_alt_1_rounded,
              color: AppTheme.warningColor,
            ),
            name: typed.isEmpty ? 'Somebody new' : 'New: $typed',
            onTap: _write,
          ),
        ],
      ),
    );
  }

  Widget _tile(
    BuildContext context, {
    required Widget picture,
    required String name,
    required VoidCallback onTap,
    String line = '',
  }) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTheme.radiusSM),
      ),
      leading: picture,
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: line.isEmpty ? null : Text(line),
      onTap: onTap,
    ),
  );
}
