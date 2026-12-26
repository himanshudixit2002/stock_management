import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/business_needs.dart';
import '../../../config/theme.dart';
import '../../../models/workspace_setup_plan.dart';
import '../../../providers/settings_provider.dart';
import '../../../services/setup_talk.dart';
import '../../../services/shop_settings.dart';
import '../../../utils/currency.dart';
import '../../../utils/gst_helpers.dart';
import '../../../utils/upi_payment_helper.dart';
import '../../../widgets/animations.dart';
import '../../../widgets/glass_panel.dart';

/// Shows a proposed setup and lets the owner change any of it.
///
/// Most owners should be able to glance at this and press the button, so what
/// matters is on top (a question or two, what they will see, the business
/// name) and everything else is folded away behind a line saying what it is.
class SetupReviewStep extends StatefulWidget {
  const SetupReviewStep({
    super.key,
    required this.plan,
    required this.isExisting,
    required this.onChanged,
    required this.onRefine,
    this.onLook,
    this.settings = const [],
  });

  final WorkspaceSetupPlan plan;

  /// Shows what one of the things the app will do looks like.
  final ValueChanged<BusinessNeed>? onLook;

  /// Other settings they mentioned, checked and in words.
  final List<SetupChange> settings;
  final bool isExisting;
  final ValueChanged<WorkspaceSetupPlan> onChanged;

  /// Sends a correction in the owner's own words.
  final ValueChanged<String> onRefine;

  @override
  State<SetupReviewStep> createState() => _SetupReviewStepState();
}

class _SetupReviewStepState extends State<SetupReviewStep> {
  late final _details = widget.plan.details;
  late final _name = TextEditingController(text: _details.businessName);
  late final _gstin = TextEditingController(text: _details.gstin);
  late final _taxRate = TextEditingController(
    text: switch (widget.plan.taxRate) {
      final rate? when rate > 0 => _plain(rate),
      _ => '',
    },
  );
  late final _phone = TextEditingController(text: _details.phone);
  late final _address = TextEditingController(text: _details.address);
  late final _upi = TextEditingController(text: _details.upiId);
  final _change = TextEditingController();

  WorkspaceSetupPlan get _plan => widget.plan;

  @override
  void dispose() {
    for (final c in [
      _name,
      _gstin,
      _taxRate,
      _phone,
      _address,
      _upi,
      _change,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _plain(double n) =>
      n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();

  void _saveDetails() {
    final gstin = _gstin.text.replaceAll(' ', '').toUpperCase();
    final valid = gstin.isNotEmpty && GstHelpers.gstinProblem(gstin) == null;
    var details = _plan.details.copyWith(
      businessName: _name.text.trim(),
      phone: _phone.text.trim(),
      address: _address.text.trim(),
      // Nor half a UPI ID: nobody could pay to it.
      upiId: UpiPaymentHelper.isValidVpa(_upi.text) ? _upi.text.trim() : '',
      // Half a GSTIN must never reach an invoice.
      gstin: valid ? gstin : '',
    );
    if (valid && gstin != _plan.details.gstin) {
      details = details.copyWith(state: '').withStateFromGstin();
    }
    final rate = double.tryParse(_taxRate.text.trim());
    widget.onChanged(
      _plan
          .copyWith(details: details)
          .withTaxRate(rate == null || rate > 100 ? null : rate),
    );
  }

  void _setNeed(String id, bool on) => widget.onChanged(_plan.withNeed(id, on));

  void _dropQuestion(String id) => widget.onChanged(
    _plan.copyWith(
      ask: [
        for (final q in _plan.ask)
          if (q != id) q,
      ],
    ),
  );

  void _sendChange() {
    final text = _change.text.trim();
    if (text.length < 3) return;
    FocusScope.of(context).unfocus();
    widget.onRefine(text);
  }

  @override
  Widget build(BuildContext context) {
    final note = switch (_plan.source) {
      SetupSource.words =>
        'I could not connect, so I read your words myself. Please check it.',
      SetupSource.records => 'This is what your records show you use.',
      SetupSource.preset || SetupSource.ai => _plan.summary,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Here is your setup',
          style: AppTheme.display(28, color: AppTheme.textPri(context)),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Text(
          note.isEmpty ? _plan.label : note,
          style: TextStyle(
            fontSize: 15,
            color: AppTheme.textSec(context),
            height: 1.4,
          ),
        ),
        const SizedBox(height: AppTheme.spacingLG),
        if (_asked(context) case final asked?) _question(asked),
        // Before the long list, so it is seen without scrolling. Below it, most
        // new shops never got to their own name and were called "My Shop".
        _business(context),
        _whatYouSee(context),
        if (widget.settings.isNotEmpty) _alsoSaid(context),
        if (_plan.items.isNotEmpty) _products(context),
        if (!widget.isExisting) _lists(context),
        _somethingElse(context),
      ],
    );
  }

  /// Whether the shop can have [need], or it is switched off in super admin. Nobody is asked
  /// about that, and nothing is promised. It stays in the plan, for when it is switched on.
  bool _can(BuildContext context, BusinessNeed need) =>
      need.isOpenIn(context.watch<SettingsProvider?>()?.plan);

  /// What to ask next. One at a time: three at once reads as a form.
  BusinessNeed? _asked(BuildContext context) => [
    for (final id in _plan.ask)
      if (BusinessNeeds.byId(id) case final need? when _can(context, need))
        need,
  ].firstOrNull;

  Widget _question(BusinessNeed need) => _Card(
    title: 'Quick question',
    children: [
      Text(
        need.question,
        style: TextStyle(fontSize: 15, color: AppTheme.textPri(context)),
      ),
      const SizedBox(height: AppTheme.spacingMD),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => _dropQuestion(need.id),
              child: const Text('No'),
            ),
          ),
          const SizedBox(width: AppTheme.spacingSM),
          Expanded(
            child: ShimmerButton(
              label: 'Yes',
              fullWidth: false,
              onPressed: () => _setNeed(need.id, true),
            ),
          ),
        ],
      ),
    ],
  );

  VoidCallback? _lookAt(BusinessNeed need) =>
      widget.onLook == null ? null : () => widget.onLook!(need);

  Widget _whatYouSee(BuildContext context) {
    final can = [
      for (final need in BusinessNeeds.all)
        if (_can(context, need)) need,
    ];
    final on = can.where((need) => _plan.needs.contains(need.id));
    final off = can.where((need) => !_plan.needs.contains(need.id));
    return _Card(
      title: 'What the app will do for you',
      children: [
        if (widget.onLook != null) ...[
          Text(
            'Tap any line to see how it looks.',
            style: TextStyle(fontSize: 14, color: AppTheme.textSec(context)),
          ),
          const SizedBox(height: AppTheme.spacingSM),
        ],
        const _NeedLine(
          icon: Icons.inventory_2_rounded,
          title: 'Keep count of your stock',
        ),
        for (final need in on)
          _NeedLine(
            icon: need.icon,
            title: need.title,
            onTap: _lookAt(need),
            onRemove: () => _setNeed(need.id, false),
          ),
        if (off.isNotEmpty)
          _Fold(
            title: 'Add something else',
            subtitle: '${off.length} more things it can do',
            children: [
              for (final need in off)
                _NeedLine(
                  icon: need.icon,
                  title: need.title,
                  onTap: _lookAt(need),
                  onAdd: () => _setNeed(need.id, true),
                ),
            ],
          ),
        const SizedBox(height: AppTheme.spacingXS),
        Text(
          'The rest is hidden. You can turn it on any time in Settings.',
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
      ],
    );
  }

  Widget _business(BuildContext context) {
    final gst = _plan.needs.contains('gst');
    final typed = _gstin.text.replaceAll(' ', '');
    return _Card(
      title: 'Your business',
      children: [
        TextField(
          controller: _name,
          onChanged: (_) => _saveDetails(),
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Business name'),
        ),
        if (gst) ...[
          const SizedBox(height: AppTheme.spacingMD),
          TextField(
            controller: _gstin,
            onChanged: (_) => _saveDetails(),
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'GST number (optional)',
              errorText: typed.length >= 15
                  ? GstHelpers.gstinProblem(typed)
                  : null,
              errorMaxLines: 2,
              helperText: _plan.details.state.isEmpty
                  ? null
                  : 'State: ${_plan.details.state}',
            ),
          ),
          const SizedBox(height: AppTheme.spacingMD),
          TextField(
            controller: _taxRate,
            onChanged: (_) => _saveDetails(),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Usual GST rate (optional)',
              suffixText: '%',
            ),
          ),
        ],
        _Fold(
          title: 'Phone, address and UPI',
          subtitle: 'Printed on your bills. You can add them later.',
          initiallyOpen: [_phone, _address, _upi].any((c) => c.text.isNotEmpty),
          children: [
            TextField(
              controller: _phone,
              onChanged: (_) => _saveDetails(),
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone (optional)'),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            TextField(
              controller: _address,
              onChanged: (_) => _saveDetails(),
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Address (optional)',
              ),
            ),
            const SizedBox(height: AppTheme.spacingMD),
            TextField(
              controller: _upi,
              onChanged: (_) => _saveDetails(),
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: 'UPI ID (optional)',
                hintText: 'yourshop@okaxis',
                errorText:
                    _upi.text.trim().length >= 5 &&
                        !UpiPaymentHelper.isBlankOrValidVpa(_upi.text)
                    ? 'A UPI ID looks like yourshop@okaxis'
                    : null,
              ),
            ),
            const SizedBox(height: AppTheme.spacingSM),
          ],
        ),
      ],
    );
  }

  Widget _alsoSaid(BuildContext context) => _Card(
    title: 'You also told me',
    children: [
      for (final change in widget.settings)
        _NeedLine(
          icon: change.option.icon,
          title: change.option.title,
          subtitle: change.option.say(change.value, ShopSettings.read(context)),
          onRemove: () => widget.onChanged(
            _plan.copyWith(
              settings: {
                for (final MapEntry(:key, :value) in _plan.settings.entries)
                  if (key != change.option.id) key: value,
              },
            ),
          ),
        ),
    ],
  );

  Widget _products(BuildContext context) => _Card(
    title: 'Products you named',
    children: [
      for (final item in _plan.items)
        _NeedLine(
          icon: Icons.sell_outlined,
          title: item.name,
          subtitle: [
            if (item.quantity case final q?) '$q ${item.unit}'.trim(),
            if (item.price case final p?)
              'sells at ${Money.short(Money.fallbackSymbol, p)}',
            if (item.cost case final c?)
              'costs ${Money.short(Money.fallbackSymbol, c)}',
          ].join(' · '),
          onRemove: () => widget.onChanged(
            _plan.copyWith(
              items: [
                for (final other in _plan.items)
                  if (!identical(other, item)) other,
              ],
            ),
          ),
        ),
    ],
  );

  Widget _lists(BuildContext context) => _Card(
    children: [
      _Fold(
        title: 'Starter lists',
        subtitle: [
          '${_plan.categories.length} categories',
          '${_plan.units.length} units',
          _plan.locations.length == 1
              ? _plan.locations.first
              : '${_plan.locations.length} places',
        ].join(' · '),
        children: [
          _LabelEditor(
            title: 'Product categories',
            labels: _plan.categories,
            onChanged: (v) => widget.onChanged(_plan.copyWith(categories: v)),
          ),
          _LabelEditor(
            title: 'Units you count in',
            labels: _plan.units,
            onChanged: (v) => widget.onChanged(_plan.copyWith(units: v)),
          ),
          _LabelEditor(
            title: 'Where you keep stock',
            labels: _plan.locations,
            onChanged: (v) => widget.onChanged(_plan.copyWith(locations: v)),
          ),
          if (_plan.sizes.isNotEmpty)
            _LabelEditor(
              title: 'Sizes or types',
              labels: _plan.sizes,
              onChanged: (v) => widget.onChanged(_plan.copyWith(sizes: v)),
            ),
          if (_plan.brands.isNotEmpty)
            _LabelEditor(
              title: 'Companies',
              labels: _plan.brands,
              onChanged: (v) => widget.onChanged(_plan.copyWith(brands: v)),
            ),
        ],
      ),
    ],
  );

  Widget _somethingElse(BuildContext context) => _Card(
    title: 'Something wrong or missing?',
    children: [
      TextField(
        controller: _change,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.send,
        onSubmitted: (_) => _sendChange(),
        decoration: InputDecoration(
          hintText: 'Example: we also repair phones',
          suffixIcon: IconButton(
            tooltip: 'Send',
            onPressed: _sendChange,
            icon: const Icon(Icons.arrow_upward_rounded),
          ),
        ),
      ),
    ],
  );
}

class _Card extends StatelessWidget {
  const _Card({this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppTheme.spacingMD),
    child: GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(AppTheme.spacingLG),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title case final title?) ...[
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: AppTheme.spacingMD),
            ],
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// One line of the setup, with a way to take it out or put it in.
class _NeedLine extends StatelessWidget {
  const _NeedLine({
    required this.icon,
    required this.title,
    this.subtitle = '',
    this.onTap,
    this.onRemove,
    this.onAdd,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final line = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 46),
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: onAdd == null
                ? AppTheme.primary(context)
                : AppTheme.iconMute(context),
          ),
          const SizedBox(width: AppTheme.spacingMD),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    color: AppTheme.textPri(context),
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppTheme.textSec(context),
                    ),
                  ),
              ],
            ),
          ),
          if (onRemove case final remove?)
            IconButton(
              tooltip: 'Remove $title',
              onPressed: remove,
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: AppTheme.iconMute(context),
              ),
            ),
          if (onAdd case final add?)
            IconButton(
              tooltip: 'Add $title',
              onPressed: add,
              icon: Icon(
                Icons.add_circle_outline_rounded,
                size: 24,
                color: AppTheme.primary(context),
              ),
            ),
        ],
      ),
    );
    return onTap == null
        ? line
        : Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.radiusSM),
              onTap: onTap,
              child: line,
            ),
          );
  }
}

/// A line that opens onto more. Closed, it costs one row.
class _Fold extends StatelessWidget {
  const _Fold({
    required this.title,
    required this.subtitle,
    required this.children,
    this.initiallyOpen = false,
  });

  final String title;
  final String subtitle;
  final List<Widget> children;
  final bool initiallyOpen;

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      initiallyExpanded: initiallyOpen,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: AppTheme.spacingXS),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text(
        title,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: AppTheme.textPri(context),
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
      ),
      children: children,
    ),
  );
}

class _LabelEditor extends StatefulWidget {
  const _LabelEditor({
    required this.title,
    required this.labels,
    required this.onChanged,
  });

  final String title;
  final List<String> labels;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_LabelEditor> createState() => _LabelEditorState();
}

class _LabelEditorState extends State<_LabelEditor> {
  final _new = TextEditingController();

  @override
  void dispose() {
    _new.dispose();
    super.dispose();
  }

  void _add() {
    final label = _new.text.trim();
    if (label.isEmpty) return;
    _new.clear();
    final known = widget.labels.any(
      (l) => l.toLowerCase() == label.toLowerCase(),
    );
    if (!known) widget.onChanged([...widget.labels, label]);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppTheme.spacingLG),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          style: TextStyle(fontSize: 13, color: AppTheme.textSec(context)),
        ),
        const SizedBox(height: AppTheme.spacingSM),
        Wrap(
          spacing: AppTheme.spacingSM,
          runSpacing: AppTheme.spacingXS,
          children: [
            for (final label in widget.labels)
              InputChip(
                label: Text(label),
                deleteButtonTooltipMessage: 'Remove $label',
                onDeleted: () => widget.onChanged([
                  for (final other in widget.labels)
                    if (other != label) other,
                ]),
              ),
          ],
        ),
        const SizedBox(height: AppTheme.spacingSM),
        TextField(
          controller: _new,
          onSubmitted: (_) => _add(),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Add another',
            suffixIcon: IconButton(
              tooltip: 'Add',
              onPressed: _add,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ),
      ],
    ),
  );
}
