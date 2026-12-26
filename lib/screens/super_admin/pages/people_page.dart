import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/platform_person_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/desk.dart';
import '../../../widgets/admin_search_bar.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../person/person_actions.dart';
import '../platform_log_words.dart';

/// Which people to show.
enum PeopleFilter {
  all('Everybody'),
  owners('Owners'),
  helpers('With a key'),
  noCompany('In no company'),
  blocked('Blocked'),
  admins('Super admins'),
  apart('Something is missing');

  const PeopleFilter(this.label);

  final String label;

  bool matches(PlatformPerson person, ConsoleData data) => switch (this) {
    all => true,
    owners => data.ownedBy(person.uid).isNotEmpty,
    helpers => person.keyNumber != null,
    noCompany =>
      person.hasRecord &&
          person.companyId.isEmpty &&
          data.ownedBy(person.uid).isEmpty,
    blocked => person.blocked,
    admins => data.people.levelOf(person.uid) != null,
    // The one without the other.
    apart => !person.hasRecord || data.people.hasNoAccount(person),
  };
}

/// Everybody who can sign in, also those who are in no company.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, this.show = PeopleFilter.all});

  final PeopleFilter show;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  late final ConsoleData _data = context.console;
  late PeopleFilter _show = widget.show;
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _data.people.start();
    });
  }

  bool _finds(PlatformPerson person, String q) {
    // A phone number or the number of a key, however it was typed.
    final tight = q.replaceAll(RegExp(r'[\s+-]'), '');
    return [
      person.name,
      person.email,
      person.signInWords,
      person.phone,
      person.uid,
      _company(person),
    ].any((words) {
      final said = words.toLowerCase();
      return said.contains(q) ||
          (tight.length > 3 && said.replaceAll(' ', '').contains(tight));
    });
  }

  /// The company they have open, by the name it has today. The others on their
  /// list are only what they say themselves; their page asks each of them.
  String _company(PlatformPerson person) {
    if (person.companyId.isEmpty) return '';
    final now = _data.companyName(person.companyId);
    return now.isEmpty ? person.companyName : now;
  }

  String _job(PlatformPerson person) => person.companyId.isEmpty
      ? ''
      : _data
            .ownedBy(person.uid)
            .any((company) => company.id == person.companyId)
      ? 'Owner'
      : jobName(person.roleId);

  List<Widget> _badges(PlatformPerson person) => [
    if (person.blocked)
      const StatusBadge('Blocked', color: AppTheme.dangerColor),
    if (_data.people.levelOf(person.uid) != null)
      const StatusBadge('Super admin', color: AppTheme.violetColor),
    if (PeopleFilter.apart.matches(person, _data))
      StatusBadge(
        person.hasRecord ? 'No account' : 'No record',
        color: AppTheme.warningColor,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final mayChange = context.watch<SuperAdminProvider>().mayChange;
    return ListenableBuilder(
      listenable: _data.people,
      builder: (context, _) {
        final people = _data.people;
        final all = people.all;
        final q = _query.toLowerCase();
        final shown = [
          for (final person in all)
            if (_show.matches(person, _data) &&
                (q.isEmpty || _finds(person, q)))
              person,
        ];
        return ConsoleFrame(
          title: 'People',
          subtitle: people.loading || all.isEmpty
              ? null
              : shown.length == all.length
              ? howMany(all.length, 'person', 'people')
              : '${consoleNumber(shown.length)} of '
                    '${howMany(all.length, 'person', 'people')}',
          actions: [
            ConsoleHeadButton(
              icon: Icons.refresh_rounded,
              label: 'Look again',
              busy: _data.accounts.asking,
              onPressed: people.again,
            ),
            if (shown.isNotEmpty)
              ConsoleHeadButton(
                icon: Icons.copy_all_rounded,
                label: 'Copy this list',
                onPressed: () => _copy(shown),
              ),
          ],
          button: mayChange
              ? FloatingActionButton.extended(
                  onPressed: () => showNewPerson(context),
                  icon: const Icon(Icons.person_add_rounded),
                  label: const Text('New person'),
                )
              : null,
          body: Column(
            children: [
              ListTools(
                search: AdminSearchBar<void, void>(
                  hintText: Desk.of(context)
                      ? 'Name, email, phone, key'
                      : 'Search people',
                  onChanged: (words) => setState(() => _query = words),
                ),
                chips: [
                  for (final filter in PeopleFilter.values)
                    if (filter == PeopleFilter.all ||
                        filter == _show ||
                        all.any((p) => filter.matches(p, _data)))
                      ChoiceChip(
                        label: Text(filter.label),
                        selected: filter == _show,
                        onSelected: (_) => setState(
                          () => _show = filter == _show
                              ? PeopleFilter.all
                              : filter,
                        ),
                      ),
                ],
              ),
              Expanded(
                child: ConsoleListState(
                  isLoading: people.loading,
                  error: all.isEmpty ? _data.records.error : null,
                  onRetry: people.again,
                  isEmpty: shown.isEmpty,
                  emptyIcon: all.isEmpty
                      ? Icons.people_alt_rounded
                      : Icons.search_off_rounded,
                  emptyTitle: all.isEmpty ? 'Nobody yet' : 'Nobody found',
                  emptySubtitle: all.isEmpty
                      ? 'Whoever signs up in the app is here at once.'
                      : _query.isEmpty
                      ? 'Nobody is like that.'
                      : 'Try fewer letters, or part of the email.',
                  child: _list(shown),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Why some of it is missing. The records and the accounts come from two
  /// places.
  Widget? get _head {
    if (_data.accounts.error case final error?) {
      return ConsoleNote(
        '$error Who was here last, and people without a record, are missing.',
        icon: Icons.cloud_off_rounded,
        color: AppTheme.warningColor,
        action: TextButton(
          onPressed: _data.accounts.again,
          child: const Text('Try again'),
        ),
      );
    }
    return null;
  }

  Widget _list(List<PlatformPerson> shown) => Records<PlatformPerson>(
    records: shown,
    idOf: (p) => p.uid,
    onOpen: (p) => context.consoleNav.openPerson(p.uid),
    head: _head,
    card: (context, p) => RecordCard(
      leading: LetterBlock(p.name),
      title: p.name,
      subtitle: [
        if (p.name != p.signInWords) p.signInWords,
        if (_company(p) case final shop when shop.isNotEmpty)
          '${_job(p)}, $shop',
      ].join('\n'),
      badges: _badges(p),
      onTap: () => context.consoleNav.openPerson(p.uid),
    ),
    columns: [
      RecordColumn(
        'Person',
        flex: 3,
        by: (p) => p.name.toLowerCase(),
        cell: (_, p) => NameCell(
          p.name,
          picture: LetterBlock(p.name, size: 36),
          line: p.name == p.signInWords ? null : p.signInWords,
        ),
      ),
      RecordColumn(
        'Company',
        by: (p) => _company(p).toLowerCase(),
        cell: (_, p) => TextCell(_company(p)),
      ),
      RecordColumn(
        'Job',
        width: 92,
        from: 700,
        by: _job,
        cell: (_, p) => TextCell(_job(p)),
      ),
      RecordColumn(
        'State',
        width: 118,
        by: (p) => _badges(p).length,
        cell: (context, p) => switch (_badges(p)) {
          [] => TextCell(_data.people.knowsAccountOf(p) ? 'Fine' : ''),
          final badges => badges.first,
        },
      ),
      RecordColumn(
        'Last here',
        width: 116,
        from: 860,
        by: (p) => p.seenAt,
        cell: (_, p) => TextCell(
          p.seenAt != null || _data.people.knowsAccountOf(p)
              ? agoInWords(p.seenAt)
              : '',
        ),
      ),
      RecordColumn(
        'Since',
        width: 92,
        from: 980,
        by: (p) => p.madeAt,
        cell: (_, p) =>
            TextCell(p.madeAt == null ? '' : AppDates.day.format(p.madeAt!)),
      ),
    ],
  );

  Future<void> _copy(List<PlatformPerson> people) => copyRowsAsTsv(
    context,
    headers: const [
      'Name',
      'Email or key',
      'Phone',
      'Company',
      'Job',
      'Blocked',
      'Last here',
      'Since',
      'App',
      'Id',
    ],
    rows: [
      for (final p in people)
        [
          p.name,
          p.signInWords,
          p.phone,
          _company(p),
          _job(p),
          p.blocked ? 'yes' : '',
          if (p.seenAt case final at?) AppDates.isoDay.format(at) else '',
          if (p.madeAt case final at?) AppDates.isoDay.format(at) else '',
          p.appWords,
          p.uid,
        ],
    ],
  );
}
