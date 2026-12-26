import 'dart:async';

import 'package:flutter/material.dart';

import '../../../config/theme.dart';
import '../../../models/platform_person_model.dart';
import '../../../services/platform_api.dart';
import '../../../utils/date_formats.dart';
import '../../../widgets/app_list_row.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../console_data.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../platform_log_words.dart';
import 'person_actions.dart';

/// Everything about one person, and everything that can be done for them.
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, required this.uid});

  final String uid;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late final ConsoleData _data = context.console;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _data.people.start();
      _data.aiMonth().start();
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // The names of their companies come with the list of those.
    listenable: Listenable.merge([_data.people, _data.admin, _data.aiMonth()]),
    builder: (context, _) {
      final person = _data.people[widget.uid];
      if (person == null) {
        // Only when both lists are there it is sure that nobody is missing.
        final known = _data.people.isKnown && !_data.accounts.asking;
        final error = _data.records.error ?? _data.accounts.error;
        return ConsoleFrame(
          title: 'Person',
          body: ConsoleListState(
            isLoading: !known && error == null,
            error: known ? null : error,
            onRetry: _data.people.again,
            isEmpty: true,
            emptyIcon: Icons.person_off_rounded,
            emptyTitle: 'Not here any more',
            emptySubtitle: 'This person was deleted.',
            child: const SizedBox.shrink(),
          ),
        );
      }
      return _page(context, person);
    },
  );

  Widget _page(BuildContext context, PlatformPerson person) {
    final mayChange = context.mayChange;
    return ConsoleFrame(
      title: person.name,
      subtitle: person.name == person.signInWords ? null : person.signInWords,
      actions: [
        if (mayChange && person.hasRecord)
          ConsoleHeadButton(
            icon: Icons.edit_rounded,
            label: 'Edit',
            onPressed: () => editPerson(context, person),
          ),
      ],
      body: ConsolePageList(
        children: [
          if (_warnings(person) case final warnings when warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(spacing: 8, children: warnings),
            ),
          ConsolePair(
            first: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _about(context, person),
                _Shops(person: person, mayChange: mayChange),
              ],
            ),
            second: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (mayChange) ...[
                  _deeds(context, person),
                  const SizedBox(height: 12),
                ],
                NoteCard(id: person.uid, about: 'person', name: person.name),
                DoneHere(targetId: person.uid),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _warnings(PlatformPerson person) => [
    if (person.blocked)
      ConsoleNote(
        [
          'Blocked. They cannot sign in.',
          if (person.blockedNote.isNotEmpty) person.blockedNote,
        ].join(' '),
        icon: Icons.block_rounded,
        color: AppTheme.dangerColor,
      ),
    if (!person.hasRecord)
      const ConsoleNote(
        'They have an account, but the app has no record of them. When they '
        'sign in the app starts afresh with them. Health can write the record '
        'too.',
        icon: Icons.help_rounded,
        color: AppTheme.warningColor,
      ),
    if (_data.people.hasNoAccount(person))
      const ConsoleNote(
        'There is a record, but no account. Nobody can sign in to it.',
        icon: Icons.warning_amber_rounded,
        color: AppTheme.warningColor,
      ),
    if (person.hasOtherEmail)
      ConsoleNote(
        'They sign in with ${person.email}. Their record in the app says '
        '${person.recordEmail}.',
        icon: Icons.alternate_email_rounded,
        color: AppTheme.warningColor,
      ),
  ];

  Widget _about(BuildContext context, PlatformPerson person) {
    final account = person.account;
    final level = _data.people.levelOf(person.uid);
    final spent = _data
        .aiMonth()
        .value
        ?.people
        .where((s) => s.id == person.uid)
        .fold<double>(0, (sum, AiSpender s) => sum + s.rupees);
    return ConsoleCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              LetterBlock(person.name, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (_data.people.ownsPlatform(person.uid))
                      const StatusBadge(
                        'Owns the platform',
                        color: AppTheme.violetColor,
                      ),
                    if (level != null)
                      StatusBadge(
                        level == 'look'
                            ? 'Super admin, only looks'
                            : 'Super admin',
                        color: AppTheme.violetColor,
                      ),
                    if (person.blocked)
                      const StatusBadge('Blocked', color: AppTheme.dangerColor)
                    else if (person.keyNumber != null)
                      const StatusBadge(
                        'Comes in with a key',
                        color: AppTheme.infoColor,
                      )
                    else if (account?.verified ?? false)
                      const StatusBadge(
                        'Email proved',
                        color: AppTheme.successColor,
                      )
                    else if (account != null)
                      StatusBadge(
                        'Email not proved',
                        color: AppTheme.textSec(context),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ConsoleFact(
            person.keyNumber == null ? 'Email' : 'Key',
            person.keyNumber == null
                ? person.email
                : person.signInWords.replaceFirst('Key ', ''),
            copyAs: person.keyNumber == null ? 'Email' : null,
          ),
          if (person.phone.isNotEmpty)
            ConsoleFact('Phone', person.phone, copyAs: 'Phone'),
          ConsoleFact(
            'Last here',
            person.seenAt == null && !_data.people.knowsAccountOf(person)
                ? notKnown
                : agoInWords(person.seenAt),
          ),
          if (person.madeAt case final day?)
            ConsoleFact('Since', AppDates.day.format(day)),
          if (person.appWords.isNotEmpty) ConsoleFact('App', person.appWords),
          if (spent != null && spent > 0)
            ConsoleFact('AI this month', rupees(spent)),
          ConsoleFact('Id', person.uid, copyAs: 'Id'),
        ],
      ),
    );
  }

  Widget _deeds(BuildContext context, PlatformPerson person) {
    final key = person.keyNumber != null;
    final may = PersonLimits(_data, person);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (may.why case final why?)
          ConsoleNote(
            why,
            icon: Icons.shield_rounded,
            color: AppTheme.infoColor,
          ),
        RowPanel(
          children: [
            if (may.mayGetPassword)
              ConsoleDeed(
                icon: key ? Icons.key_rounded : Icons.lock_reset_rounded,
                title: key ? 'New digits' : 'New password',
                detail: key
                    ? 'They forgot the digits of their key'
                    : 'They forgot theirs. A link, or one to read out',
                onTap: () => givePassword(context, person),
              ),
            if (!_data.people.hasNoAccount(person))
              ConsoleDeed(
                icon: Icons.logout_rounded,
                title: 'Sign out everywhere',
                detail: 'They lost a phone, or shared the password',
                onTap: () => signPersonOut(context, person),
              ),
            if (may.mayBlock && person.blocked)
              ConsoleDeed(
                icon: Icons.lock_open_rounded,
                color: AppTheme.successColor,
                title: 'Let in again',
                detail: 'They can sign in with the password they had',
                onTap: () => unblockPerson(context, person),
              )
            else if (may.mayBlock)
              ConsoleDeed(
                icon: Icons.block_rounded,
                color: AppTheme.warningColor,
                title: 'Block',
                detail: 'Shuts them out at once. Nothing is deleted',
                onTap: () => blockPerson(context, person),
              ),
            if (may.mayDelete)
              ConsoleDeed(
                icon: Icons.person_remove_rounded,
                color: AppTheme.dangerColor,
                title: 'Delete',
                detail: 'The account goes for good. What they did stays',
                onTap: () async {
                  final gone = await deletePerson(context, person);
                  if (gone && context.mounted) {
                    unawaited(Navigator.of(context).maybePop());
                  }
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// The companies somebody is in, with their job in each, as the companies say.
///
/// Everybody writes the list of companies on their own record. What stands only
/// there is shown apart, so that nobody is taken for one of the people of a shop
/// that does not know them.
class _Shops extends StatefulWidget {
  const _Shops({required this.person, required this.mayChange});

  final PlatformPerson person;
  final bool mayChange;

  @override
  State<_Shops> createState() => _ShopsState();
}

/// Whether a company knows somebody.
enum _Knows { yes, no, notKnownYet }

class _ShopsState extends State<_Shops> {
  late final ConsoleData _data = context.console;

  /// What each company has written down about them. Empty when it is nothing.
  final _said = <String, Live<Map<String, dynamic>>>{};

  @override
  void initState() {
    super.initState();
    _lookFor();
  }

  @override
  void didUpdateWidget(_Shops old) {
    super.didUpdateWidget(old);
    _lookFor();
  }

  /// Asks every company that names them, or that they name.
  void _lookFor() {
    final uid = widget.person.uid;
    final ids = {
      for (final shop in widget.person.shops) shop.companyId,
      for (final company in _data.ownedBy(uid)) company.id,
    };
    for (final id in _said.keys.toSet().difference(ids)) {
      _said.remove(id)!.dispose();
    }
    for (final id in ids) {
      _said[id] ??= Live(
        () => _data.admin.service
            .watchMembership(id, uid)
            .map((data) => data ?? const <String, dynamic>{}),
        fallback: 'Could not ask this company.',
      )..start();
    }
  }

  @override
  void dispose() {
    for (final live in _said.values) {
      live.dispose();
    }
    super.dispose();
  }

  bool _owns(String id) =>
      _data.admin.companyById(id)?.adminUid == widget.person.uid;

  _Knows _knows(String id) => _owns(id)
      ? _Knows.yes
      : switch (_said[id]?.value) {
          null => _Knows.notKnownYet,
          final said => said.isEmpty ? _Knows.no : _Knows.yes,
        };

  /// Its name today, else as it stands on their list.
  String _nameOf(String id) {
    final now = _data.companyName(id);
    if (now.isNotEmpty) return now;
    final saved = widget.person.shops
        .where((shop) => shop.companyId == id)
        .firstOrNull
        ?.companyName;
    return saved == null || saved.isEmpty ? id : saved;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge(_said.values),
    builder: (context, _) {
      final theirs = [
        for (final id in _said.keys)
          if (_knows(id) != _Knows.no) id,
      ];
      // A key belongs to the one shop that gave it.
      final more = widget.mayChange && widget.person.keyNumber == null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleSectionTitle(
            title: 'Companies',
            trailing: more
                ? TextButton.icon(
                    onPressed: () => putIntoCompany(
                      context,
                      widget.person,
                      without: theirs.toSet(),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('Put into one'),
                  )
                : null,
          ),
          if (theirs.isEmpty)
            const ConsoleNote(
              'In no company. They can join one with a code, or open their own.',
              icon: Icons.storefront_rounded,
              color: AppTheme.infoColor,
            )
          else
            RowPanel(children: [for (final id in theirs) _shop(context, id)]),
          for (final id in _said.keys)
            if (_knows(id) == _Knows.no)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: _claim(context, id),
              ),
        ],
      );
    },
  );

  Widget _shop(BuildContext context, String id) {
    final person = widget.person;
    final company = _data.admin.companyById(id);
    final name = _nameOf(id);
    final said = _said[id];
    final roleId = jobIdIn(said?.value ?? const {});
    final known = _knows(id) == _Knows.yes;
    final may = PersonLimits(_data, person);
    return ConsoleRow(
      leading: LetterBlock(name, size: 40),
      title: name,
      detail: [
        if (_owns(id))
          'Owner'
        else if (known)
          jobName(roleId)
        else
          said?.error ?? 'Asking the company',
        if (id == person.companyId && _said.length > 1) 'open now',
        if (company == null && _data.admin.companiesKnown)
          'this company is gone'
        else if (company != null && !company.isActive)
          stateNameOf(company).toLowerCase(),
      ].join(', '),
      trailing: !widget.mayChange || company == null || !known || _owns(id)
          ? null
          : PopupMenuButton<VoidCallback>(
              tooltip: 'More',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (run) => run(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: () => changeJob(
                    context,
                    person,
                    companyId: id,
                    companyName: name,
                    roleId: roleId,
                  ),
                  child: const Text('Another job'),
                ),
                if (may.mayOwn)
                  PopupMenuItem(
                    value: () => makeOwner(
                      context,
                      person,
                      companyId: id,
                      companyName: name,
                    ),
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
            ),
      onTap: company == null ? null : () => context.consoleNav.openCompany(id),
    );
  }

  /// A company that does not have them on its list of people.
  Widget _claim(BuildContext context, String id) {
    final name = _nameOf(id);
    // The one that is open is theirs all the same, and only got lost from that
    // list. Taken out, they would really be out, with their key.
    final isOpen =
        id == widget.person.companyId && _data.admin.companyById(id) != null;
    return ConsoleNote(
      isOpen
          ? '$name is open for them, but its list of people does not have '
                'them. "Repair" on its page puts them back.'
          : '$name is only on their own list. The shop does not know them.',
      icon: Icons.playlist_remove_rounded,
      color: AppTheme.warningColor,
      besideFrom: 420,
      action: !widget.mayChange
          ? null
          : TextButton(
              onPressed: isOpen
                  ? () => context.consoleNav.openCompany(id)
                  : () => takeOffList(
                      context,
                      widget.person,
                      companyId: id,
                      companyName: name,
                    ),
              child: Text(isOpen ? 'Its page' : 'Take it off the list'),
            ),
    );
  }
}
