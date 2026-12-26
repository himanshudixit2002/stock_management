import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../config/theme.dart';
import '../../../models/announcement_model.dart';
import '../../../models/company_plan_model.dart';
import '../../../models/feedback_model.dart';
import '../../../providers/super_admin_provider.dart';
import '../../../services/platform_log.dart';
import '../../../utils/date_formats.dart';
import '../../../utils/dialogs.dart';
import '../../../widgets/announcement_card.dart';
import '../../../widgets/brand/toy_block.dart';
import '../../../widgets/record_card.dart';
import '../../../widgets/records.dart';
import '../announcement_form.dart';
import '../console_data.dart';
import '../console_parts.dart';
import '../console_scope.dart';
import '../console_widgets.dart';

/// What shops write to the platform, and what it tells them.
class MessagesPage extends StatefulWidget {
  const MessagesPage({super.key, this.toShops = false});

  /// Begins with what the platform tells the shops.
  final bool toShops;

  @override
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage>
    with SingleTickerProviderStateMixin {
  late final ConsoleData _data = context.console;
  late final _tabs = TabController(
    length: 2,
    initialIndex: widget.toShops ? 1 : 0,
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    _data.feedback.start();
    _data.announcements.start();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mayChange = context.watch<SuperAdminProvider>().mayChange;
    return ConsoleFrame(
      title: 'Messages',
      subtitle: 'What shops write to you, and you to them',
      button: mayChange
          ? FloatingActionButton.extended(
              onPressed: () async {
                final sent = await showAnnouncementForm(context);
                if (sent && mounted) _tabs.animateTo(1);
              },
              icon: const Icon(Icons.campaign_rounded),
              label: const Text('Write to shops'),
            )
          : null,
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabAlignment: TabAlignment.start,
        tabs: const [
          Tab(text: 'From shops'),
          Tab(text: 'To shops'),
        ],
      ),
      body: TabBarView(
        controller: _tabs,
        children: [
          _FromShops(data: _data, mayChange: mayChange),
          _ToShops(data: _data, mayChange: mayChange),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// From shops
// -----------------------------------------------------------------------------

enum _Which {
  open('Waiting'),
  done('Done'),
  all('All');

  const _Which(this.label);

  final String label;

  bool has(ShopFeedback letter) => switch (this) {
    open => !letter.done,
    done => letter.done,
    all => true,
  };
}

class _FromShops extends StatefulWidget {
  const _FromShops({required this.data, required this.mayChange});

  final ConsoleData data;
  final bool mayChange;

  @override
  State<_FromShops> createState() => _FromShopsState();
}

class _FromShopsState extends State<_FromShops> {
  _Which _which = _Which.open;

  static Widget _picture(ShopFeedback letter) => ToyBlock(
    icon: switch (letter.category) {
      'Bug' => Icons.bug_report_rounded,
      'Feature request' => Icons.lightbulb_rounded,
      _ => Icons.chat_rounded,
    },
    color: letter.done
        ? AppTheme.accentColor
        : letter.category == 'Bug'
        ? AppTheme.dangerColor
        : AppTheme.primaryColor,
    size: 40,
  );

  static StatusBadge _state(BuildContext context, ShopFeedback letter) =>
      letter.isAnswered
      ? const StatusBadge('Answered', color: AppTheme.successColor)
      : letter.done
      ? StatusBadge('Done', color: AppTheme.textSec(context))
      : const StatusBadge('Waiting', color: AppTheme.warningColor);

  String _shop(ShopFeedback letter) {
    final name = widget.data.companyName(letter.companyId);
    return name.isEmpty ? widget.data.noCompany : name;
  }

  void _open(ShopFeedback letter) => showConsoleForm<void>(
    context,
    _Letter(letter: letter, mayChange: widget.mayChange),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.data.feedback, widget.data.people]),
    builder: (context, _) {
      final live = widget.data.feedback;
      final all = live.value ?? const <ShopFeedback>[];
      final shown = [
        for (final letter in all)
          if (_which.has(letter)) letter,
      ];
      return Column(
        children: [
          ListTools(
            chips: [
              for (final which in _Which.values)
                ChoiceChip(
                  label: Text(
                    // Before they are there, a 0 would be a guess.
                    live.value == null
                        ? which.label
                        : '${which.label} '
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
              emptyIcon: Icons.mark_email_read_rounded,
              emptyTitle: all.isEmpty
                  ? 'Nobody has written yet'
                  : _which == _Which.open
                  ? 'Everybody has an answer'
                  : 'Nothing here',
              emptySubtitle: all.isEmpty
                  ? 'In the app they write under Help, "Send feedback".'
                  : null,
              child: Records<ShopFeedback>(
                records: shown,
                idOf: (letter) => letter.id,
                onOpen: _open,
                rowHeight: 62,
                card: (context, letter) => RecordCard(
                  leading: _picture(letter),
                  title: letter.message,
                  subtitle: [
                    '${letter.userName}, ${_shop(letter)}',
                    if (letter.createdAt case final at?)
                      AppDates.dayTime.format(at),
                  ].join('\n'),
                  badges: [_state(context, letter)],
                  onTap: () => _open(letter),
                ),
                columns: [
                  RecordColumn(
                    'Message',
                    flex: 4,
                    cell: (_, letter) => NameCell(
                      letter.message.replaceAll('\n', ' '),
                      picture: _picture(letter),
                      line: letter.about,
                    ),
                  ),
                  RecordColumn(
                    'From',
                    by: (letter) => _shop(letter).toLowerCase(),
                    cell: (_, letter) =>
                        NameCell(_shop(letter), line: letter.userName),
                  ),
                  RecordColumn(
                    'State',
                    width: 96,
                    by: (letter) => letter.isAnswered
                        ? 2
                        : letter.done
                        ? 1
                        : 0,
                    cell: _state,
                  ),
                  RecordColumn(
                    'When',
                    width: 168,
                    from: 720,
                    by: (letter) => letter.createdAt,
                    cell: (_, letter) => TextCell(
                      letter.createdAt == null
                          ? ''
                          : AppDates.dayTime.format(letter.createdAt!),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

/// One message of a shop, and the answer to it.
class _Letter extends StatefulWidget {
  const _Letter({required this.letter, required this.mayChange});

  final ShopFeedback letter;
  final bool mayChange;

  @override
  State<_Letter> createState() => _LetterState();
}

class _LetterState extends State<_Letter> {
  late final _reply = TextEditingController(text: widget.letter.reply);
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _save({required bool done, bool withReply = false}) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final admin = context.console.admin;
    final ok = await admin.change(
      (actor) => admin.service.answerFeedback(
        actor: actor,
        feedback: widget.letter,
        done: done,
        reply: withReply ? _reply.text : null,
      ),
      'Could not save the answer.',
    );
    if (!mounted) return;
    if (ok) {
      showSuccessSnackBar(
        context,
        withReply
            ? 'They read your answer on their Help page'
            : done
            ? 'Done'
            : 'Open again',
      );
      Navigator.pop(context);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  Future<void> _go(VoidCallback open) async {
    final leave = await confirmDiscardChanges(
      context,
      hasChanges: _reply.text.trim() != widget.letter.reply.trim(),
    );
    if (!leave || !mounted) return;
    Navigator.pop(context);
    open();
  }

  @override
  Widget build(BuildContext context) {
    final letter = widget.letter;
    final console = context.console;
    final nav = context.consoleNav;
    final shop = console.companyName(letter.companyId);
    final writer = console.people[letter.userId];
    return ConsoleEditor(
      title: letter.about,
      saveLabel: !widget.mayChange
          ? null
          : letter.isAnswered
          ? 'Save the answer'
          : 'Send the answer',
      saving: _saving,
      error: _error,
      onSave: _reply.text.trim().isEmpty
          ? null
          : () => _save(done: true, withReply: true),
      children: [
        ConsoleRow(
          side: 0,
          leading: LetterBlock(letter.userName, size: 40),
          title: letter.userName.isEmpty ? 'Somebody' : letter.userName,
          detail: [
            if (letter.userEmail.isNotEmpty) letter.userEmail,
            if (letter.createdAt case final at?) AppDates.dayTime.format(at),
          ].join(', '),
          onTap: writer == null
              ? null
              : () => _go(() => nav.openPerson(letter.userId)),
        ),
        if (shop.isNotEmpty)
          ConsoleRow(
            side: 0,
            leading: LetterBlock(shop, size: 40),
            title: shop,
            detail: 'Its page',
            onTap: () => _go(() => nav.openCompany(letter.companyId)),
          ),
        const SizedBox(height: 8),
        DecoratedBox(
          decoration: BoxDecoration(
            color: AppTheme.well(context),
            borderRadius: BorderRadius.circular(AppTheme.radiusMD),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              letter.message,
              style: Theme.of(
                context,
              ).textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 16),
        ConsoleField(
          _reply,
          label: 'Your answer',
          helper: letter.repliedAt == null
              ? 'They read it on their Help page, under what they wrote.'
              : 'Answered on ${AppDates.dayTime.format(letter.repliedAt!)}.',
          enabled: widget.mayChange && !_saving,
          lines: 4,
          onChanged: (_) => setState(() {}),
        ),
        if (widget.mayChange)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _saving ? null : () => _save(done: !letter.done),
              icon: Icon(
                letter.done ? Icons.undo_rounded : Icons.done_rounded,
                size: 20,
              ),
              label: Text(
                letter.done ? 'Open it again' : 'Done, without an answer',
              ),
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// To shops
// -----------------------------------------------------------------------------

class _ToShops extends StatelessWidget {
  const _ToShops({required this.data, required this.mayChange});

  final ConsoleData data;
  final bool mayChange;

  static String _who(ConsoleData data, Announcement message) {
    final who = !message.everyone
        ? data.companyName(message.companyId).isEmpty
              ? message.companyName
              : data.companyName(message.companyId)
        : message.planIds.isEmpty
        ? 'All shops'
        : PlanCatalog.freeForAll
        ? 'Some shops'
        : 'Shops on ${[for (final id in message.planIds) PlanCatalog.byId(id).label].join(', ')}';
    return message.ownersOnly ? '$who, only owners and admins' : who;
  }

  StatusBadge _state(BuildContext context, Announcement message) =>
      switch (whyUnseen(data, message)) {
        null => const StatusBadge('They see it', color: AppTheme.successColor),
        final why => StatusBadge(why, color: AppTheme.textSec(context)),
      };

  Future<void> _change(
    BuildContext context,
    String done,
    Future<void> Function(SuperAdminProvider admin, PlatformActor actor) work,
  ) => act(
    context,
    (admin) => admin.change(
      (actor) => work(admin, actor),
      'Could not change the message.',
    ),
    done: done,
  );

  Future<void> _delete(BuildContext context, Announcement message) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Delete this message?',
      message: 'Nobody sees it any more, and it is gone from this list.',
    );
    if (!sure || !context.mounted) return;
    await _change(
      context,
      'Deleted',
      (admin, actor) =>
          admin.service.deleteAnnouncement(actor: actor, message: message),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([data.announcements, data.people]),
    builder: (context, _) {
      final live = data.announcements;
      final all = live.value ?? const <Announcement>[];
      return ConsoleListState(
        isLoading: live.loading,
        error: live.value == null ? live.error : null,
        onRetry: live.again,
        isEmpty: all.isEmpty,
        emptyIcon: Icons.campaign_rounded,
        emptyTitle: 'No message yet',
        emptySubtitle:
            'Tell all shops something new, or one shop what it should know.',
        child: ConsolePageList(
          children: [
            const SizedBox(height: 4),
            for (final message in all)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AnnouncementCard(message: message),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 0, 0),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _state(context, message),
                              Text(
                                [
                                  _who(data, message),
                                  if (message.createdAt case final at?)
                                    AppDates.day.format(at),
                                  if (message.until case final at?)
                                    'until ${AppDates.day.format(at)}',
                                  if (nameByUid(data, message.createdBy)
                                      case final name?)
                                    'by $name',
                                ].join(', '),
                                style: consoleQuiet(context),
                              ),
                            ],
                          ),
                          if (mayChange) _buttons(context, message),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _buttons(BuildContext context, Announcement message) {
    final other = message.withLive(!message.live);
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // One whose last day is over needs another one first, under "Change".
        if (!message.isOver())
          TextButton(
            onPressed: () => _change(
              context,
              message.live
                  ? 'Nobody sees it any more'
                  : whyUnseen(data, other) == null
                  ? 'They see it again'
                  : seenLater,
              (admin, actor) =>
                  admin.service.saveAnnouncement(actor: actor, message: other),
            ),
            child: Text(message.live ? 'Take back' : 'Show again'),
          ),
        IconButton(
          tooltip: 'Change',
          onPressed: () => showAnnouncementForm(context, was: message),
          icon: const Icon(Icons.edit_rounded, size: 20),
        ),
        IconButton(
          tooltip: 'Delete',
          onPressed: () => _delete(context, message),
          icon: const Icon(Icons.delete_outline_rounded, size: 20),
        ),
      ],
    );
  }
}
