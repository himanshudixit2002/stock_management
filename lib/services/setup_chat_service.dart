import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../config/shop_options.dart';
import 'ai_backend.dart';
import 'setup_talk.dart';
import 'shop_settings.dart';

/// What the assistant made of a line in the setup talk.
class SetupReply {
  const SetupReply({
    this.text = '',
    this.answer,
    this.problem = '',
    this.changes = const [],
    this.maybe = const [],
    this.none = false,
    this.show = const [],
  });

  /// Words to say back: an explanation, or a question. Never that something was
  /// saved; only the app knows that.
  final String text;

  /// An answer to the open question, already checked.
  final Object? answer;

  /// Why the answer it heard cannot be: "Choose 7, 14, 30, 60 or 90.".
  final String problem;
  final List<SetupChange> changes;

  /// What it takes them to mean, with a number that is not to be found in their
  /// words: "ஒரு மாதம்" for 30 days. Only a yes makes it so.
  final List<SetupChange> maybe;

  /// They have none of what was asked for: no brands, no GST number.
  final bool none;

  /// Things worth showing with the answer.
  final List<ShopOption> show;

  bool get isEmpty =>
      text.isEmpty &&
      answer == null &&
      problem.isEmpty &&
      changes.isEmpty &&
      maybe.isEmpty &&
      !none &&
      show.isEmpty;
}

/// Asks the assistant's server what somebody meant, when the phone could not
/// tell by itself (see [SetupTalk]).
///
/// The server only proposes. Everything it sends is checked here once more
/// against the same list the screens use, so an id it made up, a rate of 180%
/// or a UPI ID nobody could have is dropped rather than shown.
class SetupChatService {
  SetupChatService({
    http.Client? client,
    Future<Map<String, String>> Function()? headers,
  }) : _client = client ?? http.Client(),
       _headers = headers ?? AiBackend.headers;

  final http.Client _client;
  final Future<Map<String, String>> Function() _headers;

  static const Duration timeout = Duration(seconds: 15);

  /// Null when it cannot be reached or has nothing to say.
  Future<SetupReply?> ask(
    String text, {
    required ShopSettings shop,
    ShopOption? asking,
    List<({bool mine, String text})> history = const [],
  }) async {
    try {
      final response = await _client
          .post(
            Uri.parse('${AiBackend.baseUrl}/api/setup/chat'),
            headers: await _headers(),
            body: jsonEncode({
              'message': _short(text, 600),
              'asking': ?asking?.id,
              'on': shop.needs.active.toList(),
              'settings': _knownTo(shop),
              'history': [
                for (final turn in history)
                  {'mine': turn.mine, 'text': _short(turn.text, 200)},
              ],
            }),
          )
          .timeout(timeout);
      if (response.statusCode != 200) {
        debugPrint('Setup chat: assistant said ${response.statusCode}');
        return null;
      }
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      if (json is! Map<String, dynamic>) return null;
      final reply = read(json, shop: shop, asking: asking);
      return reply.isEmpty ? null : reply;
    } catch (e) {
      debugPrint('Setup chat: assistant unreachable: $e');
      return null;
    }
  }

  static String _short(String text, int most) =>
      text.length <= most ? text : text.substring(0, most);

  /// What the assistant needs to answer "is GST on?": what is chosen, but not
  /// what was written. A phone number or an address is only "filled in", and
  /// a bank account is not mentioned at all.
  static Map<String, String> _knownTo(ShopSettings shop) => {
    for (final option in ShopOptions.all)
      if (!option.isPrivate && option.applies(shop) && option is! NeedOption)
        if (switch (option) {
              SwitchOption() || ChoiceOption() => option.shown(shop),
              TextOption() ||
              ListOption() => option.value(shop) == null ? '' : 'filled in',
              PageOption() => '',
            }
            case final now when now.isNotEmpty)
          option.id: now,
  };

  static SetupReply read(
    Map<String, dynamic> json, {
    required ShopSettings shop,
    ShopOption? asking,
  }) {
    final changes = <SetupChange>[];
    Object? answer;
    for (final raw in json['changes'] is List ? json['changes'] as List : []) {
      if (raw is! Map) continue;
      // One that is so already as well: "do not stop credit" is worth an answer.
      final change = SetupTalk.changeOf(
        '${raw['id']}',
        raw['value'],
        shop,
        same: true,
      );
      if (change == null ||
          changes.any((c) => c.option.id == change.option.id)) {
        continue;
      }
      if (change.option.id == asking?.id) {
        answer = change.value;
      } else {
        changes.add(change);
      }
    }
    if (asking is PageOption) {
      answer = json['answer'] is bool ? json['answer'] : null;
    } else if (asking != null && json['answer'] != null) {
      answer =
          SetupTalk.changeOf(
            asking.id,
            json['answer'],
            shop,
            same: true,
          )?.value ??
          answer;
    }
    return SetupReply(
      text: json['reply'] is String ? (json['reply'] as String).trim() : '',
      answer: answer,
      problem:
          answer == null && asking is ChoiceOption && json['answer'] != null
          ? asking.read('${json['answer']}', shop).problem ?? ''
          : '',
      changes: SetupTalk(shop).withNeeds(changes),
      maybe: [
        for (final raw in json['maybe'] is List ? json['maybe'] as List : [])
          if (raw is Map)
            ?SetupTalk.changeOf('${raw['id']}', raw['value'], shop, same: true),
      ],
      none: json['none'] == true && (asking?.none.isNotEmpty ?? false),
      show: [
        for (final id in json['show'] is List ? json['show'] as List : [])
          ?ShopOptions.byId('$id'),
      ].take(2).toList(),
    );
  }

  void dispose() => _client.close();
}
