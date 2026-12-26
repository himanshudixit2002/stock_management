import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/invitation_model.dart';
import '../../../models/platform_config_model.dart';
import '../../../providers/platform_news_provider.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/person_key.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../console_data.dart';
import '../console_scope.dart';
import '../console_widgets.dart';
import '../invitation_forms.dart';

enum _Which {
  all('All'),
  open('Open'),
  used('Used'),
  over('Over or taken back');

  const _Which(this.label);

  final String label;

  bool has(Invitation one) => switch (this) {
    all => true,
    open => one.isGood,
    used => one.state == InvitationState.used,
    over =>
      one.state == InvitationState.over || one.state == InvitationState.stopped,
  };
}

/// Who was invited to open a shop, and who came.
class InvitationsPage extends StatefulWidget {
  const InvitationsPage({super.key});

  @override
  State<InvitationsPage> createState() => _InvitationsPageState();
}

class _InvitationsPageState extends State<InvitationsPage> {
  late final ConsoleData _data = context.console;
  _Which _which = _Which.all;

  @override
  void initState() {
    super.initState();
    _data.invitations.start();
  }

  /// Said when nobody needs one now.
  static String? _whyNone(NewShops now) => switch (now) {
    NewShops.byInvitation => null,
    NewShops.anybody =>
      'Anybody can open a shop now, so nobody needs an invitation.',
    NewShops.nobody =>
      'Nobody can open a shop now, also not with an invitation.',
  };

  String _came(Invitation one) =>
      [for (final c in _data.cameWith(one.code)) c.displayName].join(', ');

  Widget _picture(Invitation one) => ToyBlock(
    icon: Icons.confirmation_number_rounded,
    color: switch (one.state) {
      InvitationState.good => AppTheme.successColor,
      InvitationState.used => AppTheme.primaryColor,
      _ => AppTheme.accentColor,
    },
    size: 40,
  );

  StatusBadge _state(BuildContext context, Invitation one) {
    final (words, color) = invitationStateOf(context, one);
    return StatusBadge(words, color: color);
  }

  @override
  Widget build(BuildContext context) {
    // Whose shops came with one is on the list of the companies.
    final mayChange = context.watch<SuperAdminProvider>().mayChange;
    final now = context.watch<PlatformNewsProvider>().config.newShops;
    return ConsoleFrame(
      title: 'Invitations',
      subtitle: switch (now) {
        NewShops.byInvitation => 'New shops come in with a code from you',
        NewShops.anybody => 'Not needed now',
        NewShops.nobody => 'No new shops now',
      },
      button: mayChange
          ? FloatingActionButton.extended(
              onPressed: () => showNewInvitation(context),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Invite a shop'),
            )
          : null,
      body: ListenableBuilder(
        listenable: _data.invitations,
        builder: (context, _) => _page(context, mayChange, now),
      ),
    );
  }

  Widget _page(BuildContext context, bool mayChange, NewShops now) {
    final live = _data.invitations;
    final all = live.value ?? const <Invitation>[];
    final shown = [
      for (final one in all)
        if (_which.has(one)) one,
    ];
    return Column(
      children: [
        if (_whyNone(now) case final why?)
          Padding(
            padding: EdgeInsets.fromLTRB(
              ConsolePageList.sideOf(context, 0, consoleWidth),
              12,
              ConsolePageList.sideOf(context, 0, consoleWidth),
              0,
            ),
            child: ConsoleNote(
              why,
              icon: Icons.info_rounded,
              color: AppTheme.infoColor,
              besideFrom: 480,
              action: TextButton(
                onPressed: () => context.consoleNav.go(ConsolePage.settings),
                child: const Text('To the settings'),
              ),
            ),
          ),
        if (all.isNotEmpty)
          ListTools(
            chips: [
              for (final which in _Which.values)
                ChoiceChip(
                  label: Text(
                    '${which.label} '
                    '(${consoleNumber(all.where(which.has).length)})',
                  ),
                  selected: which == _which,
                  onSelected: (_) => setState(() => _which = which),
                ),
            ],
          ),
        Expanded(
          child: ConsoleListState(
            isLoading: live.loading,
            error: live.value == null ? live.error : null,
            onRetry: live.again,
            isEmpty: shown.isEmpty,
            emptyIcon: Icons.confirmation_number_rounded,
            emptyTitle: all.isEmpty ? 'No invitation yet' : 'Nothing here',
            emptySubtitle: all.isEmpty
                ? 'Make one for a shop and send it on WhatsApp. They tap the '
                      'link, and their shop is open.'
                : null,
            emptyButton: all.isEmpty && mayChange
                ? ('Invite a shop', () => showNewInvitation(context))
                : null,
            child: Records<Invitation>(
              records: shown,
              idOf: (one) => one.code,
              onOpen: (one) => showInvitation(context, one),
              rowHeight: 62,
              card: (context, one) => RecordCard(
                leading: _picture(one),
                title: one.name.isEmpty
                    ? InvitationCode.shown(one.code)
                    : one.name,
                // Two lines have room, so who came does not stand in a third.
                subtitle: [
                  [
                    if (one.name.isNotEmpty) InvitationCode.shown(one.code),
                    placesInWords(one),
                  ].join('. '),
                  if (_came(one) case final came when came.isNotEmpty)
                    'Came: $came',
                ].join('\n'),
                badges: [_state(context, one)],
                onTap: () => showInvitation(context, one),
              ),
              columns: [
                RecordColumn(
                  'For whom',
                  flex: 3,
                  by: (one) => one.name.toLowerCase(),
                  cell: (_, one) => NameCell(
                    one.name.isEmpty ? 'Anybody' : one.name,
                    picture: _picture(one),
                    line: InvitationCode.shown(one.code),
                  ),
                ),
                RecordColumn(
                  'State',
                  width: 104,
                  by: (one) => one.state.index,
                  cell: _state,
                ),
                RecordColumn(
                  'Shops',
                  width: 96,
                  by: (one) => one.used,
                  cell: (_, one) => TextCell(
                    '${consoleNumber(one.used)} of ${consoleNumber(one.places)}',
                  ),
                ),
                RecordColumn(
                  'Who came',
                  flex: 2,
                  from: 760,
                  by: (one) => _came(one).toLowerCase(),
                  cell: (_, one) => TextCell(_came(one)),
                ),
                RecordColumn(
                  'Counts until',
                  width: 112,
                  from: 640,
                  by: (one) => one.until,
                  cell: (_, one) => TextCell(
                    one.until == null
                        ? 'No end'
                        : AppDates.day.format(one.until!),
                  ),
                ),
                RecordColumn(
                  'Made',
                  width: 112,
                  from: 900,
                  by: (one) => one.createdAt,
                  cell: (_, one) => TextCell(
                    one.createdAt == null
                        ? ''
                        : AppDates.day.format(one.createdAt!),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
