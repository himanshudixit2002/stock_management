import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/announcement_model.dart';
import '../../models/company_model.dart';
import '../../models/company_plan_model.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../widgets/announcement_card.dart';
import 'console_data.dart';
import 'console_parts.dart';
import 'console_scope.dart';
import 'console_widgets.dart';

/// Writes a message to shops, or changes [was]. With [to] it is for that one
/// company. True when it was saved.
Future<bool> showAnnouncementForm(
  BuildContext context, {
  Announcement? was,
  CompanyModel? to,
}) async {
  final data = context.console;
  final saved = await showConsoleForm<Announcement>(
    context,
    _AnnouncementForm(was: was, to: to),
  );
  if (saved == null) return false;
  if (context.mounted) {
    showSuccessSnackBar(
      context,
      was != null
          ? 'Saved'
          : whyUnseen(data, saved) == null
          ? 'They see it now'
          : seenLater,
    );
  }
  return true;
}

const String seenLater = 'Saved. They see it once the company is open again.';

/// Why nobody sees [message] now, or null when they do.
String? whyUnseen(ConsoleData data, Announcement message) {
  if (!message.live) return 'Taken back';
  if (message.isOver()) return 'Over';
  if (message.everyone || !data.admin.companiesKnown) return null;
  final company = data.admin.companyById(message.companyId);
  return company == null
      ? 'The company is gone'
      : company.isActive
      ? null
      : 'The company is ${stateNameOf(company).toLowerCase()}';
}

/// Who a message is for.
enum _For {
  everybody('All shops'),
  plans('Shops on some plans'),
  one('One company');

  const _For(this.label);

  final String label;
}

class _AnnouncementForm extends StatefulWidget {
  const _AnnouncementForm({this.was, this.to});

  final Announcement? was;
  final CompanyModel? to;

  @override
  State<_AnnouncementForm> createState() => _AnnouncementFormState();
}

class _AnnouncementFormState extends State<_AnnouncementForm> {
  late final Announcement? _was = widget.was;
  late final _title = TextEditingController(text: _was?.title ?? '');
  late final _text = TextEditingController(text: _was?.text ?? '');
  late AnnouncementTone _tone = _was?.tone ?? AnnouncementTone.info;
  late String _companyId = _was?.companyId ?? widget.to?.id ?? '';
  late final Set<String> _plans = {...?_was?.planIds};
  late _For _for = _companyId.isNotEmpty
      ? _For.one
      : _plans.isNotEmpty
      ? _For.plans
      : _For.everybody;
  late bool _owners = _was?.ownersOnly ?? false;
  late DateTime? _until = _was?.until;
  bool _saving = false;
  String? _error;

  /// The same each time it is sent, so that a lost answer sends no second one.
  late final String _id = _was?.id ?? context.console.admin.service.newId();

  bool get _changed =>
      _tone != (_was?.tone ?? AnnouncementTone.info) ||
      _companyId != (_was?.companyId ?? widget.to?.id ?? '') ||
      _owners != (_was?.ownersOnly ?? false) ||
      _until != _was?.until ||
      !setEquals(_plans, {...?_was?.planIds});

  @override
  void dispose() {
    _title.dispose();
    _text.dispose();
    super.dispose();
  }

  Announcement get _message => Announcement(
    id: _id,
    title: _title.text.trim(),
    text: _text.text.trim(),
    tone: _tone,
    everyone: _for != _For.one,
    planIds: _for == _For.plans ? _plans : const {},
    companyId: _for == _For.one ? _companyId : '',
    companyName: _for == _For.one
        ? context.console.companyName(_companyId)
        : '',
    ownersOnly: _owners,
    live: _was?.live ?? true,
    from: _was?.from,
    until: _until,
    createdAt: _was?.createdAt,
    createdBy: _was?.createdBy ?? '',
  );

  Future<void> _save() async {
    final missing = _title.text.trim().isEmpty
        ? 'Write what it is about.'
        : _for == _For.one && _companyId.isEmpty
        ? 'Choose the company.'
        : _for == _For.plans && _plans.isEmpty
        ? 'Choose a plan.'
        : null;
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.console.admin;
    final message = _message;
    final ok = await admin.change(
      (actor) => admin.service.saveAnnouncement(
        actor: actor,
        message: message,
        isNew: _was == null,
      ),
      'Could not send the message.',
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, message);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  bool get _seenLater =>
      !(context.console.admin.companyById(_companyId)?.isActive ?? true);

  Future<void> _pickEnd() async {
    final now = DateTime.now();
    final until = _until ?? now.add(const Duration(days: 7));
    final picked = await showDatePicker(
      context: context,
      // Its last day can be over already.
      initialDate: until.isBefore(now) ? now : until,
      firstDate: now,
      lastDate: now.add(const Duration(days: 730)),
    );
    if (picked != null && mounted) {
      setState(
        // Until the end of that day.
        () => _until = DateTime(picked.year, picked.month, picked.day, 23, 59),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ConsoleEditor(
    title: _was == null ? 'A message to shops' : 'Change the message',
    saveLabel: _was == null ? 'Send' : 'Save',
    saving: _saving,
    error: _error,
    changed: _changed,
    onSave: _save,
    children: [
      ConsoleField(
        _title,
        label: 'What it is about',
        enabled: !_saving,
        autofocus: true,
        onChanged: (_) => setState(() {}),
      ),
      ConsoleField(
        _text,
        label: 'What you want to say',
        enabled: !_saving,
        lines: 3,
        onChanged: (_) => setState(() {}),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final tone in AnnouncementTone.values)
            ChoiceChip(
              label: Text(toneInWords(tone)),
              selected: tone == _tone,
              onSelected: _saving ? null : (_) => setState(() => _tone = tone),
            ),
        ],
      ),
      const ConsoleEditorPart('Who sees it'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final who in _For.values)
            if (who != _For.plans || who == _for || context.plansCount)
              ChoiceChip(
                label: Text(who.label),
                selected: who == _for,
                onSelected: _saving ? null : (_) => setState(() => _for = who),
              ),
        ],
      ),
      const SizedBox(height: 12),
      if (_for == _For.plans)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final plan in PlanCatalog.all)
                FilterChip(
                  label: Text(plan.label),
                  selected: _plans.contains(plan.id),
                  onSelected: _saving
                      ? null
                      : (on) => setState(
                          () =>
                              on ? _plans.add(plan.id) : _plans.remove(plan.id),
                        ),
                ),
            ],
          ),
        ),
      if (_for == _For.one)
        ConsoleRow(
          side: 0,
          title: _companyId.isEmpty
              ? 'Choose the company'
              : context.console.companyName(_companyId),
          detail: _seenLater ? 'They see it once it is open again.' : null,
          onTap: _saving
              ? null
              : () async {
                  final id = await chooseCompany(context);
                  if (id != null && mounted) setState(() => _companyId = id);
                },
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _owners,
        onChanged: _saving ? null : (on) => setState(() => _owners = on),
        title: const Text('Only for owners and admins'),
        subtitle: const Text('For money, and what helpers need not know.'),
      ),
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            _until == null
                ? 'Stays until you take it back'
                : 'Until ${AppDates.day.format(_until!)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: _saving ? null : _pickEnd,
                child: Text(_until == null ? 'Set a last day' : 'Change'),
              ),
              if (_until != null)
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _until = null),
                  child: const Text('No last day'),
                ),
            ],
          ),
        ],
      ),
      if (_title.text.trim().isNotEmpty) ...[
        const ConsoleEditorPart('How they see it'),
        ColoredBox(
          color: AppTheme.bg(context),
          child: AnnouncementCard(message: _message),
        ),
      ],
    ],
  );
}

/// "Good to know", "Good news", "Important".
String toneInWords(AnnouncementTone tone) => switch (tone) {
  AnnouncementTone.info => 'Good to know',
  AnnouncementTone.good => 'Good news',
  AnnouncementTone.important => 'Important',
};
