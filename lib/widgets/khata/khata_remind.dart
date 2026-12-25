import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme.dart';
import '../../models/invoice_model.dart';
import '../../models/khata_model.dart';
import '../../providers/billing_settings_provider.dart';
import '../../providers/khata_provider.dart';
import '../../services/khata_service.dart';
import '../../utils/currency.dart';
import '../../utils/date_formats.dart';
import '../../utils/dialogs.dart';
import '../../utils/khata_words.dart';
import '../../utils/whatsapp_share.dart';
import '../../utils/whatsapp_share_ui.dart';
import '../glass_panel.dart';
import 'khata_data.dart';
import 'khata_share.dart';

/// A line of news about a khata with what one can do about it.
class KhataNote extends StatelessWidget {
  const KhataNote({
    super.key,
    required this.icon,
    required this.text,
    this.actions = const [],
    this.danger = false,
  });

  final IconData icon;
  final String text;
  final List<(String, VoidCallback)> actions;
  final bool danger;

  @override
  Widget build(BuildContext context) => GlassPanel(
    useContentVariant: true,
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(
                icon,
                size: 19,
                color: danger
                    ? AppTheme.danger(context)
                    : AppTheme.primary(context),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  color: AppTheme.textPri(context),
                ),
              ),
            ),
          ],
        ),
        if (actions.isEmpty)
          const SizedBox(height: 4)
        else
          Padding(
            padding: const EdgeInsets.only(left: 21),
            child: Wrap(
              children: [
                for (final (label, run) in actions)
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: run,
                    child: Text(label),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// When they were last asked, and what they said.
class KhataAsked extends StatelessWidget {
  const KhataAsked({
    super.key,
    required this.party,
    required this.khata,
    required this.owed,
  });

  final KhataParty party;
  final KhataModel? khata;

  /// In paise.
  final int owed;

  /// Whether there is anything to say.
  bool get isShown =>
      owed > 0 && (khata?.askedAt != null || khata?.promisedOn != null);

  @override
  Widget build(BuildContext context) {
    if (!isShown) return const SizedBox.shrink();
    final asked = khata?.askedAt;
    final promised = khata?.promisedOn;
    final khatas = khatasOf(context, listen: false);
    return KhataNote(
      icon: promised != null ? Icons.event_rounded : Icons.chat_rounded,
      text: promised != null
          ? '${promiseWords(promised)}.'
          : 'Asked ${dayWord(asked!)}'
                '${khata!.askedByName.isEmpty ? '' : ' by ${khata!.askedByName}'}.',
      actions: [
        (
          promised != null ? 'Another day' : 'They said a day',
          () => askPromise(context, party),
        ),
        if (promised != null)
          ('Forget it', () => khatas.remember(party, forgetPromise: true)),
      ],
    );
  }
}

/// Asks which day they named, and remembers it. True when there is one now.
Future<bool> askPromise(BuildContext context, KhataParty party) async {
  final khatas = khatasOf(context, listen: false);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  // Wages come in the first days of a month, and many pay then.
  final fifth = now.day < 5
      ? DateTime(now.year, now.month, 5)
      : DateTime(now.year, now.month + 1, 5);
  final day = await showDialog<DateTime>(
    context: context,
    builder: (question) => SimpleDialog(
      title: const Text('When do they pay?'),
      children: [
        for (final (label, date) in [
          ('Tomorrow', today.add(const Duration(days: 1))),
          for (var i = 2; i < 7; i++)
            (
              AppDates.of('EEEE').format(today.add(Duration(days: i))),
              today.add(Duration(days: i)),
            ),
          ('On the 5th of ${AppDates.of('MMMM').format(fifth)}', fifth),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(question, date),
            child: Text(label, style: const TextStyle(fontSize: 16)),
          ),
        SimpleDialogOption(
          onPressed: () async {
            final picked = await showDatePicker(
              context: question,
              initialDate: today.add(const Duration(days: 7)),
              firstDate: today,
              lastDate: today.add(const Duration(days: 365)),
            );
            if (picked != null && question.mounted) {
              Navigator.pop(question, picked);
            }
          },
          child: const Text('Another day', style: TextStyle(fontSize: 16)),
        ),
      ],
    ),
  );
  if (day == null) return false;
  khatas.remember(party, promisedOn: day);
  return true;
}

/// Opens their chat with the words written, and notes that they were asked. The
/// shopkeeper presses send; the app never does.
///
/// Returns whether the chat was opened.
Future<bool> remindParty(
  BuildContext context,
  KhataParty party,
  double owed, {
  bool sure = false,
}) async {
  final khatas = khatasOf(context, listen: false);
  final bs = context.read<BillingSettingsProvider>().settings;
  if (!sure) {
    final asked = khatas.khataOf(party.id)?.askedAt;
    final again = asked != null && AppDates.daysUntil(asked) > -3;
    final hour = DateTime.now().hour;
    final isLate = hour >= 21 || hour < 8;
    if (again || isLate) {
      final go = await showConfirmDialog(
        context,
        title: again ? 'You asked ${dayWord(asked)}' : 'It is late',
        message: again
            ? 'Ask ${party.name} again?'
            : 'A message about money now may wake ${party.name}.',
        confirmLabel: again ? 'Ask again' : 'Write now',
        cancelLabel: again ? 'No' : 'Tomorrow',
        icon: Icons.chat_rounded,
        iconColor: AppTheme.primaryColor,
      );
      if (!go || !context.mounted) return false;
    }
  }
  final phone = customerPhoneNow(context, party.id, party.phone);
  final language = await languageFor(context, party.id);
  if (language == null || !context.mounted) return false;
  // Nothing to ask for: the chat opens, and the rest is typed there.
  final asks = owed >= 0.005;
  final opened = await WhatsAppShare.shareText(
    phone: phone,
    message: asks
        ? WhatsAppShare.buildCustomerReminderMessage(
            customerName: party.name,
            totalDue: owed,
            bs: bs,
            language: language,
          )
        : WhatsAppShare.greeting(party.name, bs, language),
  );
  if (opened) {
    if (asks) khatas.remember(party, askedAt: DateTime.now());
  } else if (context.mounted) {
    showErrorSnackBar(context, 'Could not open WhatsApp.');
  }
  return opened;
}

/// Reminds whoever has to pay [bill] of all they owe, as their khata has it. A name
/// that was only typed on the bill has no khata, and is asked for this one.
Future<void> remindOfBill(BuildContext context, InvoiceModel bill) async {
  if (bill.customerId.isEmpty)
    return sharePaymentNudgeOnWhatsApp(context, bill);
  final party = KhataParty.ofBill(bill);
  await remindParty(
    context,
    party,
    oweBook(context, listen: false).of(party.id),
  );
}

/// Both looked through the khata and agree. A new page begins from here.
Future<void> matchKhata(
  BuildContext context,
  KhataParty party,
  KhataView view,
) async {
  final khatas = khatasOf(context, listen: false);
  final symbol = Money.symbolOf(context, listen: false);
  final owed = view.owed;
  final words = owed >= 0.005
      ? '${Money.short(symbol, owed)} is left to pay'
      : owed <= -0.005
      ? '${Money.short(symbol, -owed)} of theirs is with you'
      : 'nothing is left to pay';
  final agreed = await showConfirmDialog(
    context,
    title: 'You both agree?',
    message:
        'Go through the khata with ${party.name}. If you both say that $words, a '
        'new page begins today.',
    confirmLabel: 'Yes, we agree',
    cancelLabel: 'Not yet',
    icon: Icons.handshake_rounded,
    iconColor: AppTheme.primaryColor,
  );
  if (!agreed || !context.mounted) return;
  final before = khatas.khataOf(party.id);
  final problem = await khatas.match(party, owed);
  if (!context.mounted) return;
  if (problem != null) {
    showErrorSnackBar(context, problem);
    return;
  }
  showUndoSnackBar(context, 'Matched. A new page begins.', () async {
    final problem = await khatas.unmatch(party, before);
    if (problem != null && context.mounted) showErrorSnackBar(context, problem);
  });
}
