import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../config/permissions.dart';
import '../../../config/shop_options.dart';
import '../../../models/audit_log_model.dart';
import '../../../models/chat_message.dart';
import '../../../services/database_service.dart';
import '../../../services/nova_voices.dart';
import '../../../services/setting_changes.dart';
import '../../../services/setup_talk.dart';
import '../../../services/shop_settings.dart';
import '../../../services/unsent_changes.dart';
import 'nova_actions.dart';

/// "GST 18 kar do", "turn on expiry dates": a setting, changed by saying so.
///
/// Read in the app, like opening a screen: the app knows every setting, who may
/// change it, and how to put it back. It ends in the same card as everything
/// else Nova does, so nothing changes before somebody has seen what will.
class NovaSettings {
  const NovaSettings._();

  /// The [ChatMessage.pendingAction] tool these cards carry.
  static const String tool = 'change_settings';

  /// Whether nothing else is being talked about: [last], Nova's latest line, asks
  /// for nothing, and has no card of the server's that waits for an answer.
  static bool isFree(ChatMessage? last) {
    if (last == null || last.isActionExecuted) return true;
    final card = last.pendingAction;
    if (card != null) return card['tool'] == tool;
    return last.responseKind != 'clarification' &&
        !last.text.trimRight().endsWith('?');
  }

  /// [turns] without the lines that gave the shop something private. The chat
  /// goes along with the next question, but the phone has read those by itself:
  /// a bank account or a UPI ID is nobody's business but the shop's.
  static List<ChatMessage> toSend(Iterable<ChatMessage> turns) {
    final all = turns.toList();
    return [
      for (final (i, turn) in all.indexed)
        if (!turn.isUser || !_isPrivate(all.elementAtOrNull(i + 1))) turn,
    ];
  }

  static bool _isPrivate(ChatMessage? reply) {
    final card = reply?.pendingAction;
    if (card == null || card['tool'] != tool) return false;
    final args = card['args'];
    final changes = args is Map ? args['changes'] : null;
    return changes is List &&
        changes.any(
          (c) =>
              c is Map && (ShopOptions.byId('${c['id']}')?.isPrivate ?? false),
        );
  }

  /// [card] as Nova shows it, and asks about it.
  static ChatMessage offer(Map<String, dynamic> card, {required bool hindi}) {
    final text = hindi ? 'Yeh badal doon?' : 'Shall I change this?';
    return ChatMessage(
      text: text,
      role: ChatRole.assistant,
      pendingAction: card,
      speech: NovaSpeech(
        [
          text,
          for (final field in card['fields'] as List)
            '${(field as Map)['label']}: ${field['value']}.',
        ].join(' '),
        hindi ? 'hi-IN' : 'en-IN',
      ),
    );
  }

  /// The card for what [said] asks to change, or null when it is about
  /// something else, or this person may not change the shop's settings.
  static Map<String, dynamic>? cardFor(BuildContext context, String said) {
    final ShopSettings shop;
    try {
      shop = ShopSettings.read(context);
    } catch (_) {
      // Nova is on a screen without the shop's settings around it.
      return null;
    }
    if (!shop.settings.isInitialized ||
        shop.auth.isOnlyLooking ||
        !shop.visibility.has(AppPermissions.manageCompanySettings)) {
      return null;
    }
    final changes = SetupTalk(shop).onlyChangesIn(said);
    if (changes.isEmpty) return null;
    final made = SettingChanges(() => shop, changes);
    return {
      'tool': tool,
      'runs': 'app',
      'title': changes.length == 1
          ? 'Change a setting'
          : 'Change ${changes.length} settings',
      'fields': [
        for (final (i, change) in changes.indexed)
          {'label': change.option.title, 'value': made.describe(i)},
      ],
      'confirm_label': 'Change it',
      'args': {
        'changes': [
          for (final change in changes)
            {
              'id': change.option.id,
              // In words: 0 is "no limit" in the books, and "none" to people.
              'value': change.option is ChoiceOption
                  ? change.option.say(change.value, shop)
                  : change.value,
            },
        ],
      },
    };
  }

  static Future<NovaOutcome> run(
    BuildContext context,
    Map<String, dynamic> action,
  ) async {
    ShopSettings now() => ShopSettings.read(context);
    final args = action['args'];
    final asked = args is Map ? args['changes'] : null;
    final changes = [
      if (asked is List)
        for (final entry in asked)
          if (entry is Map)
            // Checked again: a card may have waited in the chat since last week.
            ?SetupTalk.changeOf('${entry['id']}', entry['value'], now()),
    ];
    if (changes.isEmpty) {
      return const NovaOutcome(
        'It is like that already.',
        hinglish: 'Yeh pehle se aisa hi hai.',
      );
    }
    final made = SettingChanges(now, changes);
    final what = [
      for (final (i, change) in changes.indexed)
        // The chat goes along with the next question. A bank account does not.
        '**${change.option.title}**: '
            '${change.option.isPrivate ? 'changed' : made.describe(i)}',
    ].join('\n');
    if (!await made.make()) {
      return const NovaOutcome.failed(
        'That did not save, so nothing changed. Check your internet and try '
        'again.',
        hinglish:
            'Yeh save nahi hua, kuch nahi badla. Internet dekhiye, phir '
            'boliye.',
      );
    }
    if (context.mounted) unawaited(_log(now(), changes));
    return NovaOutcome(
      [
        'Changed.',
        what,
        if (UnsentChanges.instance.value > 0)
          'There is no internet now. I keep it here and save it when it is '
              'back.',
      ].join('\n'),
      hinglish: UnsentChanges.instance.value > 0
          ? null
          : ['Badal diya.', what].join('\n'),
      undo: made.canUndo ? () => _undo(made) : null,
    );
  }

  static Future<NovaOutcome> _undo(SettingChanges made) async {
    if (!await made.undo()) {
      return const NovaOutcome.failed(
        "I couldn't put all of it back. Look in Settings.",
      );
    }
    final now = made.shop();
    return NovaOutcome(
      [
        'Put back as it was.',
        for (final option in made.stays)
          '${option.title} stays '
              '${option.isPrivate ? 'as it is' : option.shown(now)}.',
      ].join('\n'),
    );
  }

  static Future<void> _log(ShopSettings shop, List<SetupChange> changes) async {
    try {
      await DatabaseService().addAuditLog(
        AuditLogModel(
          id: '',
          action: 'nova_$tool',
          entityType: 'assistant',
          entityName: [for (final c in changes) c.option.title].join(', '),
          userId: shop.user?.uid ?? '',
          userName: shop.user?.name ?? '',
          changes: {
            for (final c in changes)
              // A bank account or a UPI ID does not belong in a log.
              c.option.id: c.option.isPrivate ? 'changed' : '${c.value}',
          },
          timestamp: DateTime.now(),
        ),
      );
    } catch (e) {
      // The change went through; a missing log line must not say it did not.
      debugPrint('Nova: could not log a settings change: $e');
    }
  }
}
