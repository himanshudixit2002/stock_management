import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/theme.dart';
import '../../models/role_model.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/date_formats.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/record_card.dart';
import '../../widgets/searchable_picker.dart';
import 'console_data.dart';
import 'console_scope.dart';
import 'console_widgets.dart';
import 'platform_log_words.dart';

// Pieces that the page of a company and the page of a person both have.

/// Reads something live for as long as it is on the page.
class LiveBuilder<T> extends StatefulWidget {
  const LiveBuilder({
    super.key,
    required this.open,
    required this.fallback,
    required this.builder,
  });

  final Stream<T> Function(SuperAdminProvider admin) open;

  /// What is said when it does not load and nobody knows why.
  final String fallback;
  final Widget Function(BuildContext context, Live<T> live) builder;

  @override
  State<LiveBuilder<T>> createState() => _LiveBuilderState<T>();
}

class _LiveBuilderState<T> extends State<LiveBuilder<T>> {
  late final Live<T> _live = Live(
    () => widget.open(context.console.admin),
    fallback: widget.fallback,
  )..start();

  @override
  void dispose() {
    _live.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _live,
    builder: (context, _) => widget.builder(context, _live),
  );
}

/// What whoever runs the platform wrote about a company or a person. Nobody
/// else can read it.
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.id,
    required this.about,
    required this.name,
  });

  final String id;

  /// `company` or `person`.
  final String about;
  final String name;

  @override
  Widget build(BuildContext context) => LiveBuilder<String>(
    open: (admin) => admin.service.watchNote(id),
    fallback: 'Could not load the note.',
    builder: (context, live) {
      final text = live.value ?? '';
      return ConsoleCard(
        title: 'Your note',
        trailing: context.mayChange && live.value != null
            ? IconButton(
                tooltip: text.isEmpty ? 'Write a note' : 'Change the note',
                icon: Icon(
                  text.isEmpty ? Icons.add_rounded : Icons.edit_rounded,
                  size: 20,
                ),
                onPressed: () => showConsoleForm<bool>(
                  context,
                  _NoteForm(id: id, about: about, name: name, text: text),
                ),
              )
            : null,
        child: Text(
          live.error ??
              (text.isEmpty
                  ? 'Nothing yet. Only super admins can read it.'
                  : text),
          style: text.isEmpty
              ? consoleQuiet(context)
              : Theme.of(context).textTheme.bodyMedium,
        ),
      );
    },
  );
}

class _NoteForm extends StatefulWidget {
  const _NoteForm({
    required this.id,
    required this.about,
    required this.name,
    required this.text,
  });

  final String id;
  final String about;
  final String name;
  final String text;

  @override
  State<_NoteForm> createState() => _NoteFormState();
}

class _NoteFormState extends State<_NoteForm> {
  late final _text = TextEditingController(text: widget.text);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.console.admin;
    final ok = await admin.change(
      (actor) => admin.service.saveNote(
        actor: actor,
        id: widget.id,
        about: widget.about,
        name: widget.name,
        text: _text.text,
      ),
      'Could not save the note.',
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
    title: 'Note about ${widget.name}',
    saveLabel: 'Save',
    saving: _saving,
    error: _error,
    onSave: _save,
    children: [
      Text('Only super admins can read it.', style: consoleQuiet(context)),
      const SizedBox(height: 14),
      ConsoleField(
        _text,
        label: 'Note',
        enabled: !_saving,
        lines: 5,
        autofocus: true,
      ),
    ],
  );
}

/// The lines of the platform's log about one company, or one person.
class DoneHere extends StatelessWidget {
  const DoneHere({
    super.key,
    this.companyId,
    this.targetId,
    this.title = 'Done here by super admins',
    this.limit = 8,
  });

  final String? companyId;
  final String? targetId;
  final String title;
  final int limit;

  @override
  Widget build(BuildContext context) => LiveBuilder<List<Map<String, dynamic>>>(
    open: (admin) => admin.service.watchPlatformAuditLogs(
      limit: limit,
      companyId: companyId,
      targetId: targetId,
    ),
    fallback: 'Could not load the log.',
    builder: (context, live) {
      final lines = live.value ?? const <Map<String, dynamic>>[];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleSectionTitle(title: title),
          if (lines.isEmpty)
            ConsoleNote(
              live.error ?? (live.loading ? 'Loading' : 'Nothing yet.'),
              icon: live.error == null
                  ? Icons.history_rounded
                  : Icons.error_outline_rounded,
              color: live.error == null
                  ? AppTheme.infoColor
                  : AppTheme.dangerColor,
            )
          else
            RowPanel(
              children: [
                for (final line in lines) LogRow(PlatformLogLine(line)),
              ],
            ),
        ],
      );
    },
  );
}

/// Who did what a line of the log says. By their account, which the rules hold
/// to; the email in the line is only what stood there on that day.
String whoDid(ConsoleData data, PlatformLogLine line) =>
    nameByUid(data, line.actorUid) ??
    (line.actorEmail.isEmpty ? 'Somebody' : line.actorEmail);

/// The name of somebody from their id. Null when nobody knows them.
String? nameByUid(ConsoleData data, String uid) {
  final name = data.people[uid]?.name ?? '';
  return name.isEmpty ? null : name;
}

/// One line of the platform's log. What was and what is unfolds under it.
class LogRow extends StatelessWidget {
  const LogRow(this.line, {super.key, this.withCompany = false});

  final PlatformLogLine line;

  /// Also says in which company it was, for a log of all of them.
  final bool withCompany;

  @override
  Widget build(BuildContext context) {
    final changes = line.changes;
    final company = withCompany && line.kind != LogKind.companies
        ? context.console.companyName(line.companyId)
        : '';
    return ConsoleRow(
      leading: ToyBlock(icon: line.icon, color: line.color),
      title: line.words,
      detail: [
        if (company.isNotEmpty && company != line.name) company,
        whoDid(context.console, line),
        if (line.at case final at?) AppDates.dayTime.format(at),
      ].join(', '),
      trailing: line.trouble == null
          ? null
          : StatusBadge(line.trouble!, color: AppTheme.dangerColor),
      more: changes.isEmpty ? null : LogChanges(changes),
    );
  }
}

/// What was and what is, one under the other.
class LogChanges extends StatelessWidget {
  const LogChanges(this.changes, {super.key});

  final List<LogChange> changes;

  @override
  Widget build(BuildContext context) {
    final quiet = consoleQuiet(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        for (final change in changes)
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${change.name}: '),
                if (change.was case final was? when change.now != null) ...[
                  TextSpan(
                    text: was,
                    style: TextStyle(color: AppTheme.textTer(context)),
                  ),
                  const TextSpan(text: ' → ', semanticsLabel: ' is now '),
                ],
                TextSpan(
                  text: change.now ?? change.was ?? '',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textPri(context),
                  ),
                ),
              ],
            ),
            style: quiet,
          ),
      ],
    );
  }
}

/// A thing one can do, as a row that says what will happen.
class ConsoleDeed extends StatelessWidget {
  const ConsoleDeed({
    super.key,
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.color = AppTheme.primaryColor,
  });

  final IconData icon;
  final String title;
  final String detail;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ConsoleRow(
    leading: ToyBlock(icon: icon, color: color),
    title: title,
    detail: detail,
    onTap: onTap,
  );
}

// -----------------------------------------------------------------------------
// Choosing
// -----------------------------------------------------------------------------

/// Which company. Null when none was chosen.
Future<String?> chooseCompany(
  BuildContext context, {
  String title = 'Which company',
  Set<String> without = const {},
}) => showSearchablePicker(
  context: context,
  title: title,
  searchHint: 'Name of the company',
  items: [
    for (final company in context.console.admin.companies)
      if (!company.isDeleted && !without.contains(company.id))
        PickerItem(value: company.id, label: company.displayName),
  ],
);

/// The jobs a company has, by their id. A company that has none yet gets the
/// ready ones.
Map<String, String> jobsFrom(List<Map<String, dynamic>>? roles) {
  final own = {
    for (final role in roles ?? const <Map<String, dynamic>>[])
      // The one of a single person is no job for others.
      if (!'${role['id']}'.startsWith('p_'))
        '${role['id']}': '${role['name'] ?? ''}'.trim(),
  };
  final all = own.isEmpty
      ? {
          for (final id in const [
            RoleModel.adminRoleId,
            RoleModel.managerRoleId,
            RoleModel.staffRoleId,
            RoleModel.viewerRoleId,
          ])
            id: RoleModel.readyName(id),
        }
      : own;
  return {
    for (final MapEntry(:key, :value) in all.entries)
      // There is one owner, and that is a step of its own.
      if (key != RoleModel.ownerRoleId)
        key: value.isEmpty ? jobName(key) : value,
  };
}

/// The job somebody gets in a company.
class JobField extends StatelessWidget {
  const JobField({
    super.key,
    required this.companyId,
    required this.roleId,
    required this.onChanged,
    this.enabled = true,
  });

  final String companyId;
  final String roleId;
  final ValueChanged<String> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) => LiveBuilder<List<Map<String, dynamic>>>(
    // Another company has other jobs.
    key: ValueKey('jobs-$companyId'),
    open: (admin) => admin.service.watchCompanyRoles(companyId),
    fallback: 'Could not load the jobs.',
    builder: (context, live) {
      final jobs = jobsFrom(live.value);
      final known = jobs.containsKey(roleId);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: ValueKey(jobs.length),
          initialValue: known ? roleId : null,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Job there'),
          items: [
            for (final MapEntry(:key, :value) in jobs.entries)
              DropdownMenuItem(value: key, child: Text(value)),
          ],
          onChanged: enabled
              ? (id) {
                  if (id != null) onChanged(id);
                }
              : null,
        ),
      );
    },
  );
}
