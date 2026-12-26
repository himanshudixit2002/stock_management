import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_map.dart';
import '../../config/theme.dart';
import '../../models/company_plan_model.dart';
import '../../models/promo_config_model.dart';
import '../../providers/plan_catalog_provider.dart';
import '../../providers/promo_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/responsive.dart';
import 'console_scope.dart';
import 'console_widgets.dart';

/// Makes a plan, or changes [plan] for everybody who is on it.
Future<bool> showPlanForm(BuildContext context, {PlanDefinition? plan}) async =>
    await showConsoleForm<bool>(context, _PlanForm(plan: plan)) ?? false;

/// The offer that people see before they sign up.
Future<bool> showOfferForm(BuildContext context, PromoConfig offer) async =>
    await showConsoleForm<bool>(context, _OfferForm(offer: offer)) ?? false;

class _PlanForm extends StatefulWidget {
  const _PlanForm({required this.plan});

  /// Null for a new one.
  final PlanDefinition? plan;

  @override
  State<_PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<_PlanForm> {
  late final PlanDefinition? _was = widget.plan;
  late final _name = TextEditingController(text: _was?.label ?? '');
  late final _about = TextEditingController(text: _was?.description ?? '');
  late final _price = TextEditingController(text: _text(_was?.nominalPrice));
  late final _now = TextEditingController(text: _text(_was?.promotionalPrice));
  late final _place = TextEditingController(
    text: _text(_was?.sortOrder ?? PlanCatalog.all.length),
  );
  late final Map<String, TextEditingController> _limits = {
    for (final key in PlanLimitKeys.all)
      key: TextEditingController(text: _text(_was?.limits[key])),
  };
  late final Set<String> _locked = {...?_was?.lockedFeatures};
  late bool _archived = _was?.archived ?? false;

  bool get _changed =>
      _archived != (_was?.archived ?? false) ||
      !setEquals(_locked, {...?_was?.lockedFeatures});

  bool _saving = false;
  String? _error;

  static String _text(int? number) => number?.toString() ?? '';

  @override
  void dispose() {
    for (final field in [
      _name,
      _about,
      _price,
      _now,
      _place,
      ..._limits.values,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  /// The id of a new plan, from its name. It is saved with every company on the
  /// plan, so it never changes after that, also when the name does.
  String get _id =>
      _was?.id ??
      _name.text
          .trim()
          .toLowerCase()
          .replaceAll(RegExp('[^a-z0-9]+'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '');

  Future<void> _save() async {
    final id = _id;
    final missing = _name.text.trim().isEmpty
        ? 'Give the plan a name.'
        : id.isEmpty
        ? 'The name needs a letter from A to Z, or a number.'
        : _was == null && PlanCatalog.all.any((p) => p.id == id)
        ? 'There is a plan with this name already.'
        // Every company without a plan of its own gets this one.
        : id == PlanCatalog.defaultId && _archived
        ? 'This plan cannot be archived. A company without a plan of its own '
              'gets it.'
        : null;
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final plan = PlanDefinition(
      id: id,
      label: _name.text.trim(),
      description: _about.text.trim(),
      nominalPrice: int.tryParse(_price.text.trim()),
      promotionalPrice: int.tryParse(_now.text.trim()),
      limits: {
        for (final MapEntry(:key, value: field) in _limits.entries)
          // Empty is no limit. It is not a 0, which would let them make none.
          key: ?int.tryParse(field.text.trim()),
      },
      lockedFeatures: _locked,
      sortOrder: int.tryParse(_place.text.trim()) ?? 0,
      archived: _archived,
    );
    final admin = context.read<SuperAdminProvider>();
    final catalog = context.read<PlanCatalogProvider>();
    final ok = await admin.change(
      (actor) => catalog.savePlan(plan, actor: actor, before: _was),
      'Could not save the plan.',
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

  void _lock(String id, bool lock) => setState(() {
    // A page that took over another one stands for both.
    lock
        ? _locked.addAll(FeatureMap.partsOf(id))
        : _locked.removeAll(FeatureMap.partsOf(id));
  });

  @override
  Widget build(BuildContext context) {
    final was = _was;
    final on = was == null
        ? 0
        : context
              .read<SuperAdminProvider>()
              .companies
              .where((c) => c.plan.definition.id == was.id)
              .length;
    return ConsoleEditor(
      title: was == null ? 'New plan' : 'Change ${was.label}',
      saveLabel: was == null ? 'Make plan' : 'Save',
      onSave: _save,
      saving: _saving,
      error: _error,
      changed: _changed,
      children: [
        if (on > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              '${companiesInWords(on)} ${on == 1 ? 'is' : 'are'} on this plan. '
              'What you change here counts for ${on == 1 ? 'it' : 'them'} at '
              'once.',
              style: consoleQuiet(context).copyWith(
                fontWeight: FontWeight.w600,
                color: AppTheme.warning(context),
              ),
            ),
          ),
        ConsoleField(
          _name,
          label: 'Name',
          enabled: !_saving,
          autofocus: was == null,
        ),
        ConsoleField(
          _about,
          label: 'What it is for',
          enabled: !_saving,
          lines: 2,
        ),
        ResponsiveFormRow(
          stackedSpacing: 0,
          children: [
            _number(_price, label: 'Price a month', hint: 'No price'),
            _number(
              _now,
              label: 'Price now',
              hint: 'No special price',
              helper: '0 is free.',
            ),
          ],
        ),
        const ConsoleEditorPart(
          'Limits',
          hint: 'Empty is no limit. 0 is none at all.',
        ),
        ConsoleLimitFields(
          field: (key) => _number(
            _limits[key]!,
            label: PlanLimitKeys.labelOf(key),
            hint: 'No limit',
          ),
        ),
        ConsoleEditorPart(
          'Locked features (${_locked.length})',
          hint:
              'Tap a feature to lock it. Companies on this plan cannot use '
              'what is locked.',
        ),
        for (final MapEntry(key: category, value: meta)
            in FeatureMap.categoryMeta.entries) ...[
          Text(
            meta.title,
            style: consoleQuiet(context).copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final feature in FeatureMap.lockable)
                if (feature.category == category) _feature(feature),
            ],
          ),
          const SizedBox(height: 16),
        ],
        const ConsoleEditorPart('In the list of plans'),
        _number(
          _place,
          label: 'Place in the list',
          helper: 'The smallest number comes first.',
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _archived,
          onChanged: _saving ? null : (on) => setState(() => _archived = on),
          title: const Text('Archived'),
          subtitle: const Text(
            'You cannot give it to more companies. The ones on it keep it.',
          ),
        ),
        if (was != null)
          Text(
            'Its id is "${was.id}" and never changes.',
            style: consoleQuiet(context),
          ),
      ],
    );
  }

  Widget _number(
    TextEditingController field, {
    required String label,
    String? hint,
    String? helper,
  }) => ConsoleField(
    field,
    label: label,
    hint: hint,
    helper: helper,
    enabled: !_saving,
    keyboard: TextInputType.number,
    only: ConsoleField.digits,
  );

  Widget _feature(FeatureEntry feature) {
    final locked = _locked.contains(feature.id);
    return FilterChip(
      avatar: locked
          ? Icon(
              Icons.lock_rounded,
              size: 16,
              color: Theme.of(context).colorScheme.onPrimary,
            )
          : null,
      showCheckmark: false,
      label: Text(feature.label, overflow: TextOverflow.ellipsis),
      // There are about seventy of them.
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      selected: locked,
      onSelected: _saving ? null : (lock) => _lock(feature.id, lock),
    );
  }
}

class _OfferForm extends StatefulWidget {
  const _OfferForm({required this.offer});

  final PromoConfig offer;

  @override
  State<_OfferForm> createState() => _OfferFormState();
}

class _OfferFormState extends State<_OfferForm> {
  late bool _shown = widget.offer.enabled;
  late final _headline = TextEditingController(text: widget.offer.headline);
  late final _text = TextEditingController(text: widget.offer.subtext);
  late final _fullHeadline = TextEditingController(
    text: widget.offer.fullHeadline,
  );
  late final _fullText = TextEditingController(text: widget.offer.fullSubtext);
  late final _places = TextEditingController(text: '${widget.offer.capCount}');
  late final _taken = TextEditingController(
    text: '${widget.offer.claimedCount}',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final field in [
      _headline,
      _text,
      _fullHeadline,
      _fullText,
      _places,
      _taken,
    ]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final offer = widget.offer.copyWith(
      enabled: _shown,
      headline: _headline.text.trim(),
      subtext: _text.text.trim(),
      fullHeadline: _fullHeadline.text.trim(),
      fullSubtext: _fullText.text.trim(),
      capCount: int.tryParse(_places.text.trim()) ?? widget.offer.capCount,
      claimedCount: int.tryParse(_taken.text.trim()) ?? 0,
    );
    final admin = context.read<SuperAdminProvider>();
    final offers = context.read<PromoProvider>();
    final ok = await admin.change(
      (actor) => offers.save(offer, before: widget.offer, actor: actor),
      'Could not save the offer.',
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
    title: 'Offer for new shops',
    saveLabel: 'Save',
    onSave: _save,
    saving: _saving,
    error: _error,
    changed: _shown != widget.offer.enabled,
    children: [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _shown,
        onChanged: _saving ? null : (on) => setState(() => _shown = on),
        title: const Text('Show it to new people'),
        subtitle: const Text('On the pages to sign up and to sign in.'),
      ),
      const SizedBox(height: 12),
      ConsoleField(_headline, label: 'Headline', enabled: !_saving),
      ConsoleField(_text, label: 'Text', enabled: !_saving, lines: 2),
      const ConsoleEditorPart('When all places are taken'),
      ConsoleField(_fullHeadline, label: 'Headline then', enabled: !_saving),
      ConsoleField(_fullText, label: 'Text then', enabled: !_saving, lines: 2),
      const ConsoleEditorPart(
        'Places',
        hint:
            'Only a guide. When all places are taken the words change, and not '
            'what people get. What a new shop gets is under Settings.',
      ),
      ResponsiveFormRow(
        stackedSpacing: 0,
        children: [
          ConsoleField(
            _places,
            label: 'All places',
            enabled: !_saving,
            keyboard: TextInputType.number,
            only: ConsoleField.digits,
          ),
          ConsoleField(
            _taken,
            label: 'Taken',
            enabled: !_saving,
            keyboard: TextInputType.number,
            only: ConsoleField.digits,
          ),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: _saving
              ? null
              : () => _taken.text =
                    '${context.read<SuperAdminProvider>().companies.length}',
          icon: const Icon(Icons.sync_rounded, size: 20),
          label: const Text('Take the number of companies'),
        ),
      ),
    ],
  );
}
