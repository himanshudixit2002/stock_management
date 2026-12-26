import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/company_model.dart';
import '../../models/invitation_model.dart';
import '../../models/platform_config_model.dart';
import '../../providers/platform_news_provider.dart';
import '../../providers/super_admin_provider.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/person_key.dart';
import '../../utils/whatsapp_share.dart';
import '../../widgets/barcode_view.dart';
import '../../widgets/brand/ticket.dart';
import '../../widgets/brand/toy_block.dart';
import '../../widgets/record_card.dart';
import 'console_scope.dart';
import 'console_widgets.dart';

/// What somebody gets on WhatsApp who is invited to open a shop.
String invitationText(Invitation invitation, PlatformConfig platform) => [
  'You are invited to SmartShelfKart, the app for the bills, the stock and the '
      'khata of your shop.',
  'Open your shop here:\n${InvitationCode.linkFor(invitation.code)}',
  'In the Android app, tap "Open my shop" and type this code: '
      '${InvitationCode.shown(invitation.code)}',
  [
    if (platform.freeForAll)
      platform.hasEverything
          ? 'It is free for everyone, with every feature.'
          : 'It is free for everyone.',
    if (invitation.until case final until?)
      'The invitation counts until ${AppDates.day.format(until)}.',
  ].join(' '),
].where((part) => part.isNotEmpty).join('\n\n');

/// How an invitation stands, in a word, and its colour.
(String, Color) invitationStateOf(BuildContext context, Invitation one) =>
    switch (one.state) {
      InvitationState.good when one.used > 0 => (
        'In use',
        AppTheme.successColor,
      ),
      InvitationState.good => ('Open', AppTheme.successColor),
      InvitationState.used => ('Used', AppTheme.primaryColor),
      InvitationState.over => ('Too old', AppTheme.textSec(context)),
      InvitationState.stopped => ('Taken back', AppTheme.warningColor),
    };

/// `1 shop, not used yet`, `3 of 10 shops came`.
String placesInWords(Invitation one) => one.places == 1
    ? one.used == 0
          ? 'For 1 shop, not used yet'
          : 'For 1 shop, used'
    : '${consoleNumber(one.used)} of ${consoleNumber(one.places)} shops came';

/// Makes an invitation, and shows what to send.
Future<void> showNewInvitation(BuildContext context) async {
  final made = await showConsoleForm<Invitation>(
    context,
    const _InvitationForm(),
  );
  if (made != null && context.mounted) await showInvitation(context, made);
}

/// One invitation: its code and link, who came with it, and what can be done.
Future<void> showInvitation(BuildContext context, Invitation invitation) =>
    showConsoleForm<void>(context, _OneInvitation(invitation));

class _InvitationForm extends StatefulWidget {
  const _InvitationForm({this.was});

  /// Null makes a new one.
  final Invitation? was;

  @override
  State<_InvitationForm> createState() => _InvitationFormState();
}

class _InvitationFormState extends State<_InvitationForm> {
  /// How long a new one counts, in days. 0 is without an end, and null leaves the
  /// day as it is.
  static const _lengths = [7, 30, 90, 0];

  late final _name = TextEditingController(text: widget.was?.name ?? '');
  late final _places = TextEditingController(
    text: '${widget.was?.places ?? 1}',
  );
  late int? _days = widget.was == null ? 30 : null;
  late final _code = widget.was?.code ?? InvitationCode.random();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _places.dispose();
    super.dispose();
  }

  int get _count => int.tryParse(_places.text.trim()) ?? 0;

  /// The end of the last day.
  DateTime? get _until => switch (_days) {
    null => widget.was?.until,
    0 => null,
    final days => switch (DateTime.now()) {
      final now => DateTime(now.year, now.month, now.day + days, 23, 59, 59),
    },
  };

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final now = Invitation(
      code: _code,
      name: _name.text.trim(),
      places: _count,
      used: widget.was?.used ?? 0,
      until: _until,
      stopped: widget.was?.stopped ?? false,
    );
    final admin = context.read<SuperAdminProvider>();
    final ok = await admin.change(
      (actor) => admin.service.saveInvitation(
        actor: actor,
        invitation: now,
        before: widget.was,
      ),
      'Could not save the invitation.',
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, now);
    } else {
      setState(() {
        _saving = false;
        _error = whyNot(admin);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final was = widget.was;
    return ConsoleEditor(
      title: was == null ? 'Invite a shop' : 'Change the invitation',
      saveLabel: was == null ? 'Make it' : 'Save',
      saving: _saving,
      error: _error,
      changed: was != null && _days != null,
      onSave: _count < 1 ? null : _save,
      children: [
        ConsoleField(
          _name,
          label: 'For whom',
          hint: 'Sharma Kirana',
          helper:
              'They read this name when they open the link. When it is for one '
              'shop, the shop is called that, unless they change it. It can '
              'stay empty.',
          enabled: !_saving,
          autofocus: was == null,
          most: 100,
        ),
        ConsoleField(
          _places,
          label: 'How many shops can open with it',
          helper: 'More than 1 is for a group, such as a market or a class.',
          enabled: !_saving,
          keyboard: TextInputType.number,
          only: ConsoleField.digits,
          upTo: Invitation.mostPlaces,
          onChanged: (_) => setState(() {}),
        ),
        const ConsoleEditorPart('How long it counts'),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (was != null)
              _choice(
                null,
                was.until == null
                    ? 'No end, as now'
                    : 'Until ${AppDates.day.format(was.until!)}, as now',
              ),
            for (final days in _lengths)
              if (was == null || days != 0 || was.until != null)
                _choice(days, days == 0 ? 'No end' : '$days days'),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _choice(int? days, String label) => ChoiceChip(
    label: Text(label),
    selected: _days == days,
    onSelected: _saving ? null : (_) => setState(() => _days = days),
  );
}

class _OneInvitation extends StatelessWidget {
  const _OneInvitation(this.first);

  /// As it was when this opened. The list knows it as it is now.
  final Invitation first;

  Future<void> _send(
    BuildContext context,
    Invitation one,
    PlatformConfig platform,
  ) async {
    final sent = await WhatsAppShare.shareText(
      phone: '',
      message: invitationText(one, platform),
    );
    if (!sent && context.mounted) {
      showErrorSnackBar(context, 'Could not open WhatsApp. Copy the message.');
    }
  }

  Future<void> _copy(
    BuildContext context,
    Invitation one,
    PlatformConfig platform,
  ) async {
    await Clipboard.setData(ClipboardData(text: invitationText(one, platform)));
    if (context.mounted) showSuccessSnackBar(context, 'Message copied');
  }

  Future<void> _stop(BuildContext context, Invitation one) async {
    final stop = !one.stopped;
    if (stop) {
      final sure = await showConfirmDialog(
        context,
        title: 'Take this invitation back?',
        message:
            'Nobody can open a shop with it any more. Shops that came with it '
            'stay. You can let it count again.',
        confirmLabel: 'Take it back',
      );
      if (!sure || !context.mounted) return;
    }
    await act(
      context,
      (admin) => admin.change(
        (actor) => admin.service.saveInvitation(
          actor: actor,
          invitation: one.copyWith(stopped: stop),
          before: one,
        ),
        'Could not change the invitation.',
      ),
      done: stop ? 'Taken back' : 'It counts again',
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = context.console;
    final nav = context.consoleNav;
    final mayChange = context.mayChange;
    final platform = context.watch<PlatformNewsProvider>().config;
    return ListenableBuilder(
      listenable: data.invitations,
      builder: (context, _) {
        final one =
            data.invitations.value
                ?.where((i) => i.code == first.code)
                .firstOrNull ??
            first;
        final came = data.cameWith(one.code);
        final (state, color) = invitationStateOf(context, one);
        return ConsoleEditor(
          title: one.name.isEmpty ? 'Invitation' : one.name,
          // Nothing is typed here, so there is only a way out.
          saveLabel: null,
          onSave: null,
          children: [
            Ticket(
              height: 76,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SelectableText(
                  InvitationCode.shown(one.code),
                  style: AppTheme.display(
                    28,
                    color: AppTheme.toyInk,
                  ).copyWith(letterSpacing: 2),
                ),
              ),
            ),
            // Somebody stands in their shop, with the phone in the hand.
            if (one.isGood) ...[
              const SizedBox(height: 14),
              LinkCode(
                link: '${InvitationCode.linkFor(one.code)}',
                line: 'They point the camera of their phone at this',
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusBadge(state, color: color),
                Text(placesInWords(one), style: consoleQuiet(context)),
              ],
            ),
            const SizedBox(height: 6),
            ConsoleFact(
              'Link',
              '${InvitationCode.linkFor(one.code)}',
              copyAs: 'Link',
            ),
            ConsoleFact(
              'Counts until',
              one.until == null ? 'No end' : AppDates.day.format(one.until!),
            ),
            if (one.createdAt case final at?)
              ConsoleFact('Made', AppDates.dayTime.format(at)),
            if (one.isGood) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _send(context, one, platform),
                icon: const Icon(Icons.chat_rounded, size: 20),
                label: const Text('Send on WhatsApp'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _copy(context, one, platform),
                icon: const Icon(Icons.copy_rounded, size: 20),
                label: const Text('Copy the message'),
              ),
            ],
            if (came.isNotEmpty) ...[
              ConsoleEditorPart(
                came.length == 1 ? 'Came with it' : 'They came with it',
              ),
              for (final company in came) _shop(context, nav, company),
            ],
            if (mayChange) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 4,
                children: [
                  TextButton.icon(
                    onPressed: () => showConsoleForm<Invitation>(
                      context,
                      _InvitationForm(was: one),
                    ),
                    icon: const Icon(Icons.edit_rounded, size: 20),
                    label: const Text('Change'),
                  ),
                  if (one.isGood || one.stopped)
                    TextButton.icon(
                      onPressed: () => _stop(context, one),
                      icon: Icon(
                        one.stopped ? Icons.undo_rounded : Icons.block_rounded,
                        size: 20,
                      ),
                      label: Text(
                        one.stopped ? 'Let it count again' : 'Take back',
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _shop(BuildContext context, ConsoleNav nav, CompanyModel company) =>
      ConsoleRow(
        side: 0,
        leading: LetterBlock(company.displayName, size: 40),
        title: company.displayName,
        detail: company.createdAt == null
            ? 'Its page'
            : 'Since ${AppDates.day.format(company.createdAt!)}',
        onTap: () {
          Navigator.pop(context);
          nav.openCompany(company.id);
        },
      );
}
