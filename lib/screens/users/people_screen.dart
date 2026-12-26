import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/feature_visibility.dart';
import '../../config/permissions.dart';
import '../../config/routes.dart';
import '../../config/shop_rooms.dart';
import '../../config/theme.dart';
import '../../guide/guide_parts.dart';
import '../../models/person_rights.dart';
import '../../providers/auth_provider.dart';
import '../../providers/role_provider.dart';
import '../../providers/settings_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/debouncer.dart';
import '../../utils/desk.dart';
import '../../utils/responsive.dart';
import '../../widgets/animated_list_item.dart';
import '../../widgets/animations.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_screen_scaffold.dart';
import '../../widgets/brand/shop_house.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/desk/record_pane.dart';
import '../../widgets/empty_state_widget.dart';
import '../../widgets/form_sides.dart';
import '../../widgets/glass_panel.dart';
import '../../widgets/permission_gate.dart';
import '../../widgets/record_card.dart';
import '../../widgets/records.dart';
import '../../widgets/shimmer_loading.dart';
import '../settings/settings_page_shell.dart';
import 'roster.dart';

/// Opens the page of one person: beside the list on a computer, or over it.
void openPerson(BuildContext context, String uid) =>
    openRecord(context, AppRoutes.staffPermissions, arguments: uid, id: uid);

/// Who works in the shop, and which rooms of it are open to them.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen> {
  final _search = TextEditingController();
  final _typing = Debouncer();
  String _looked = '';

  // Held here, so that a letter typed into the search does not ask the server
  // for everybody again.
  Stream<Roster>? _roster;
  String _rosterOf = '';
  int _tries = 0;

  /// So many people find each other without a search.
  static const _searchFrom = 8;

  @override
  void dispose() {
    _search.dispose();
    _typing.dispose();
    super.dispose();
  }

  Future<void> _giveKey() async {
    await Navigator.pushNamed(context, AppRoutes.giveKey);
    if (mounted) setState(() => _tries++);
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final shop = auth.currentUser?.companyId ?? '';
    final which = '$shop-$_tries';
    if (_rosterOf != which) {
      _rosterOf = which;
      _roster = shop.isEmpty ? null : Roster.of(auth);
    }
    return PermissionGate(
      permission: AppPermissions.manageUsers,
      featureName: 'People',
      child: AppScreenScaffold(
        icon: Icons.people_rounded,
        title: 'People',
        subtitle: auth.currentUser?.companyName,
        constrainWidth: false,
        maxWidth: FormSides.widest,
        actions: [
          if (Desk.of(context) && pageIsOpen(context, AppRoutes.roles))
            TextButton(
              onPressed: () => Navigator.pushNamed(context, AppRoutes.roles),
              child: const Text('What people do'),
            ),
        ],
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _giveKey,
          icon: const Icon(Icons.vpn_key_rounded),
          label: const Text('Give a key'),
        ),
        body: StreamBuilder<Roster>(
          key: ValueKey(which),
          stream: _roster,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return EmptyStateWidget(
                icon: Icons.cloud_off_rounded,
                title: 'Could not load the people',
                subtitle: 'Check the internet, then try again.',
                buttonText: 'Try again',
                onButtonPressed: () => setState(() => _tries++),
              );
            }
            if (!snapshot.hasData) {
              return const ShimmerLoading(
                itemCount: 4,
                layout: ShimmerLayout.listTile,
              );
            }
            return _list(context, snapshot.data!.people);
          },
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<Person> all) {
    final roles = context.watch<RoleProvider>();
    final vis = FeatureVisibility.watch(context);
    bool used(String right) => ShopRooms.isUsed(right, vis.allows);
    final me = context.read<AuthProvider>().currentUser?.uid;
    final owner = context.watch<SettingsProvider>().company?.adminUid ?? '';
    final lines = [
      for (final person in all)
        _Line(
          person: person,
          rights: person.rights(roles.getRoleById),
          job: owner == person.uid
              ? 'Owner'
              : switch (roles.nameOf(person.roleId, role: person.role)) {
                  '' => 'No job',
                  final name => name,
                },
          isMe: person.uid == me,
        ),
    ]..sort((a, b) => a.place(owner).compareTo(b.place(owner)));
    final shown = _looked.isEmpty
        ? lines
        : lines.where((line) => line.matches(_looked)).toList();

    final search = all.length < _searchFrom
        ? null
        : TextField(
            controller: _search,
            onChanged: (text) => _typing.run(() {
              if (mounted) {
                setState(() => _looked = text.trim().toLowerCase());
              }
            }),
            decoration: InputDecoration(
              hintText: 'Name, or what they do',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _looked.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.clear, size: 20),
                      onPressed: () {
                        _search.clear();
                        setState(() => _looked = '');
                      },
                    ),
            ),
          );
    final alone = all.length <= 1;
    final foot = [
      if (alone)
        const _FirstHelper()
      else ...[
        const SizedBox(height: 14),
        _JobsRow(
          show: !Desk.of(context) && pageIsOpen(context, AppRoutes.roles),
        ),
      ],
    ];

    if (Desk.of(context)) {
      return PageWidth(
        width: FormSides.widest,
        child: Column(
          children: [
            if (search != null) ListTools(search: search),
            Expanded(
              child: shown.isEmpty
                  ? _nobody()
                  : GuideMark(
                      part: GuidePart.people,
                      when: !alone,
                      child: _table(
                        shown,
                        used,
                        foot: alone ? foot.first : null,
                      ),
                    ),
            ),
          ],
        ),
      );
    }
    final side = Responsive.horizontalPadding(context);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: Responsive.formMaxWidth(context)),
        child: ListView(
          // Room at the end for the round button.
          padding: EdgeInsets.fromLTRB(side, 8, side, 96),
          children: [
            if (search != null) ...[search, const SizedBox(height: 12)],
            if (shown.isEmpty)
              SizedBox(height: 260, child: _nobody())
            else
              GuideMark(
                part: GuidePart.people,
                when: !alone,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, line) in shown.indexed) ...[
                      if (!line.person.isHere &&
                          (i == 0 || shown[i - 1].person.isHere))
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: SectionHeader(
                            title: _elsewhere,
                            subtitle: 'They can come back here any time.',
                          ),
                        ),
                      AnimatedListItem(
                        index: i.clamp(0, 12),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _PersonCard(
                            line: line,
                            used: used,
                            onTap: () => _open(line),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ...foot,
          ],
        ),
      ),
    );
  }

  static const _elsewhere = 'In another shop right now';

  Widget _nobody() => EmptyStateWidget(
    icon: Icons.search_off_rounded,
    title: 'Nobody found',
    subtitle: 'Nobody is called "$_looked" or does that.',
  );

  /// One's own page is where one's name and password are.
  void _open(_Line line) => line.isMe
      ? openRecord(context, AppRoutes.profile, id: line.person.uid)
      : openPerson(context, line.person.uid);

  /// Everybody in one table. The houses stand under each other, so one sees who
  /// gets where nobody else does.
  Widget _table(
    List<_Line> lines,
    bool Function(String right) used, {
    Widget? foot,
  }) => Records<_Line>(
    records: lines,
    idOf: (line) => line.person.uid,
    opensFirst: true,
    onOpen: _open,
    rowHeight: 72,
    foot: foot,
    groupOf: lines.any((line) => !line.person.isHere)
        ? (line) => line.person.isHere ? 'Here' : _elsewhere
        : null,
    card: (context, line) =>
        _PersonCard(line: line, used: used, onTap: () => _open(line)),
    columns: [
      RecordColumn(
        'Name',
        flex: 3,
        by: (line) => line.name.toLowerCase(),
        cell: (context, line) => NameCell(
          line.name,
          picture: LetterBlock(line.person.name, size: 40),
          line: [if (line.isMe) 'You', line.job].join(' · '),
        ),
      ),
      RecordColumn(
        'Rooms',
        width: 92,
        cell: (context, line) => TinyHouse(
          rooms: ShopRooms.of(used),
          lightOf: (room) =>
              ShopRooms.lightOf(room, line.rights.now, used: used),
        ),
      ),
      RecordColumn(
        'They can',
        flex: 4,
        from: 720,
        cell: (context, line) => Text(
          line.canWords(used),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            height: 1.35,
            color: AppTheme.textSec(context),
          ),
        ),
      ),
      RecordColumn(
        'Signs in with',
        flex: 3,
        from: 980,
        by: (line) => line.person.signsInWith.toLowerCase(),
        cell: (_, line) => TextCell(line.person.signsInWith),
      ),
      RecordColumn(
        'Since',
        width: 100,
        from: 860,
        by: (line) => line.person.since,
        cell: (_, line) => TextCell(switch (line.person.since) {
          null => '',
          final since => AppDates.day.format(since),
        }),
      ),
    ],
  );
}

/// One person, with what the page says about them.
class _Line {
  const _Line({
    required this.person,
    required this.rights,
    required this.job,
    required this.isMe,
  });

  final Person person;
  final PersonRights rights;
  final String job;
  final bool isMe;

  String get name => person.name.isEmpty ? 'No name' : person.name;

  /// Oneself and the owner first, then who is here, then the others. The name
  /// after that, so that nobody jumps about.
  String place(String owner) {
    final first = person.uid == owner
        ? 0
        : isMe
        ? 1
        : person.isHere
        ? 2
        : 3;
    return '$first ${name.toLowerCase()}';
  }

  bool matches(String looked) =>
      name.toLowerCase().contains(looked) ||
      job.toLowerCase().contains(looked) ||
      person.signsInWith.toLowerCase().contains(looked);

  String canWords(bool Function(String right) used) {
    if (rights.isFull) return 'Everything';
    final can = ShopRooms.sentences(rights.now, used: used).can;
    if (can.isEmpty) return 'Nothing yet';
    final words = can.join(', ');
    return '${words[0].toUpperCase()}${words.substring(1)}';
  }
}

class _PersonCard extends StatelessWidget {
  const _PersonCard({
    required this.line,
    required this.used,
    required this.onTap,
  });

  final _Line line;
  final bool Function(String right) used;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final special = line.rights.special.isNotEmpty;
    return RecordCard(
      leading: LetterBlock(line.person.name),
      title: line.name,
      subtitle: line.canWords(used),
      badges: [
        StatusBadge(line.job, color: AppTheme.primaryColor),
        if (special)
          const StatusBadge('With changes', color: AppTheme.warningColor),
        if (line.isMe) StatusBadge('You', color: AppTheme.textMute(context)),
      ],
      trailing: Padding(
        padding: const EdgeInsets.only(left: 8, right: 4),
        child: TinyHouse(
          rooms: ShopRooms.of(used),
          lightOf: (room) =>
              ShopRooms.lightOf(room, line.rights.now, used: used),
        ),
      ),
      onTap: onTap,
    );
  }
}

/// The way to the jobs, on a phone.
class _JobsRow extends StatelessWidget {
  const _JobsRow({required this.show});

  final bool show;

  @override
  Widget build(BuildContext context) => !show
      ? const SizedBox.shrink()
      : RowPanel(
          children: [
            AppListRow(
              icon: Icons.badge_rounded,
              accent: AppTheme.primaryColor,
              title: 'What people do',
              subtitle:
                  'Each job opens the same rooms for everybody who has it',
              onTap: () => Navigator.pushNamed(context, AppRoutes.roles),
            ),
          ],
        );
}

/// Nobody works here yet but the owner.
class _FirstHelper extends StatelessWidget {
  const _FirstHelper();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: GlassPanel(
      useContentVariant: true,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Does somebody help you?',
            style: AppTheme.display(20, color: AppTheme.textPri(context)),
          ),
          const SizedBox(height: 6),
          Text(
            'Give them a key of their own. You choose which rooms it opens. '
            'What you pay and earn stays in your cupboard, and you see who sold '
            'what.',
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              color: AppTheme.textSec(context),
            ),
          ),
        ],
      ),
    ),
  );
}
