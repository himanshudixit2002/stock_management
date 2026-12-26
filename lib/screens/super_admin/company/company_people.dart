import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/company_model.dart';
import '../../../models/platform_person_model.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../person/person_actions.dart';
import '../platform_log_words.dart';
import 'company_data.dart';

/// The people of one company, with their jobs.
class CompanyPeople extends StatefulWidget {
  const CompanyPeople({super.key, required this.company, required this.data});

  final CompanyModel company;
  final CompanyData data;

  @override
  State<CompanyPeople> createState() => _CompanyPeopleState();
}

/// Somebody in a company: what its list says, and what the platform knows.
class _Member {
  _Member(this.uid, this.listed, this.person);

  final String uid;
  final Map<String, dynamic> listed;
  final PlatformPerson person;

  String get roleId => jobIdIn(listed);
}

class _CompanyPeopleState extends State<CompanyPeople> {
  late final ConsoleData _console = context.console;

  @override
  void initState() {
    super.initState();
    widget.data.members.start();
    widget.data.roles.start();
  }

  Map<String, String> get _ownJobs => {
    for (final role
        in widget.data.roles.value ?? const <Map<String, dynamic>>[])
      '${role['id']}': '${role['name'] ?? ''}'.trim(),
  };

  String _job(_Member member, Map<String, String> own) =>
      member.uid == widget.company.adminUid
      ? 'Owner'
      // A job made for this one person has its own name.
      : own['p_${member.uid}'] ?? jobName(member.roleId, own);

  /// Whether it is known when somebody was here last, or that they never were.
  bool _isSeen(_Member member) =>
      member.person.seenAt != null ||
      _console.people.knowsAccountOf(member.person);

  @override
  Widget build(BuildContext context) {
    final mayChange = context.mayChange;
    final live = widget.data.members;
    return ListenableBuilder(
      listenable: Listenable.merge([live, widget.data.roles, _console.people]),
      builder: (context, _) {
        final own = _ownJobs;
        final members = [
          for (final row in live.value ?? const <Map<String, dynamic>>[])
            _Member(
              '${row['id']}',
              row,
              _console.people['${row['id']}'] ??
                  // The list has them, and nobody else does.
                  PlatformPerson(
                    uid: '${row['id']}',
                    record: {'name': row['name'], 'email': row['email']},
                  ),
            ),
        ];
        // The owner first, then by name.
        members.sort((a, b) {
          final owner = widget.company.adminUid;
          if (a.uid == owner) return -1;
          if (b.uid == owner) return 1;
          return a.person.name.toLowerCase().compareTo(
            b.person.name.toLowerCase(),
          );
        });
        return ConsoleListState(
          isLoading: live.loading,
          error: live.value == null ? live.error : null,
          onRetry: live.again,
          isEmpty: false,
          emptyIcon: Icons.people_alt_rounded,
          emptyTitle: '',
          child: Records<_Member>(
            records: members,
            idOf: (m) => m.uid,
            onOpen: (m) => context.consoleNav.openPerson(m.uid),
            top: 12,
            head: _head(context, members.length, mayChange),
            card: (context, m) => RecordCard(
              leading: LetterBlock(m.person.name),
              title: m.person.name,
              subtitle: [
                if (m.person.name != m.person.signInWords) m.person.signInWords,
                if (_isSeen(m))
                  'Last here: ${agoInWords(m.person.seenAt).toLowerCase()}',
              ].join('\n'),
              badges: [
                StatusBadge(_job(m, own), color: AppTheme.primaryColor),
                if (m.person.blocked)
                  const StatusBadge('Blocked', color: AppTheme.dangerColor),
              ],
              trailing: mayChange ? _more(context, m) : null,
              onTap: () => context.consoleNav.openPerson(m.uid),
            ),
            columns: [
              RecordColumn(
                'Person',
                flex: 3,
                by: (m) => m.person.name.toLowerCase(),
                cell: (_, m) => NameCell(
                  m.person.name,
                  picture: LetterBlock(m.person.name, size: 36),
                  line: m.person.name == m.person.signInWords
                      ? null
                      : m.person.signInWords,
                ),
              ),
              RecordColumn(
                'Job',
                width: 120,
                by: (m) => _job(m, own),
                cell: (_, m) => TextCell(_job(m, own)),
              ),
              RecordColumn(
                'State',
                width: 100,
                from: 640,
                by: (m) => m.person.blocked ? 1 : 0,
                cell: (_, m) => m.person.blocked
                    ? const StatusBadge('Blocked', color: AppTheme.dangerColor)
                    : const TextCell('Fine'),
              ),
              RecordColumn(
                'Last here',
                width: 116,
                from: 720,
                by: (m) => m.person.seenAt,
                cell: (_, m) =>
                    TextCell(_isSeen(m) ? agoInWords(m.person.seenAt) : ''),
              ),
              if (mayChange)
                RecordColumn(
                  '',
                  width: 40,
                  cell: (context, m) => _more(context, m),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _head(BuildContext context, int count, bool mayChange) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    children: [
      Text(howMany(count, 'person', 'people'), style: consoleQuiet(context)),
      // Nobody comes into a deleted one.
      if (mayChange && !widget.company.isDeleted)
        TextButton.icon(
          onPressed: () => showNewPerson(context, into: widget.company),
          icon: const Icon(Icons.person_add_rounded, size: 20),
          label: const Text('Add a person'),
        ),
    ],
  );

  Widget _more(BuildContext context, _Member member) {
    final person = member.person;
    final id = widget.company.id;
    final name = widget.company.displayName;
    final owns = member.uid == widget.company.adminUid;
    final may = PersonLimits(_console, person);
    // An owner without a new password: there is nothing to do here.
    if (owns && !may.mayGetPassword) return const SizedBox.shrink();
    return PopupMenuButton<VoidCallback>(
      tooltip: 'More',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        if (may.mayGetPassword)
          PopupMenuItem(
            value: () => givePassword(context, person),
            child: Text(
              person.keyNumber == null ? 'New password' : 'New digits',
            ),
          ),
        if (!owns) ...[
          PopupMenuItem(
            value: () => changeJob(
              context,
              person,
              companyId: id,
              companyName: name,
              roleId: member.roleId,
            ),
            child: const Text('Another job'),
          ),
          if (may.mayOwn)
            PopupMenuItem(
              value: () =>
                  makeOwner(context, person, companyId: id, companyName: name),
              child: const Text('Make the owner'),
            ),
          PopupMenuItem(
            value: () => takeOutOfCompany(
              context,
              person,
              companyId: id,
              companyName: name,
            ),
            child: Text(
              'Take out',
              style: TextStyle(color: AppTheme.danger(context)),
            ),
          ),
        ],
      ],
    );
  }
}
