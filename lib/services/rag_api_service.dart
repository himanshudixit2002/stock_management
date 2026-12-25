import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;

import '../models/chat_message.dart';
import 'ai_backend.dart';
import 'database_service.dart';
import 'nova_voices.dart';

class RagResponse {
  final String text;

  /// What the server did itself, so the screens know to read again.
  final List<dynamic>? executedActions;

  /// Products the assistant could not tell apart. When this is populated the
  /// answer is a question, and the user picks one instead of the assistant
  /// guessing which SKU they meant.
  final List<Map<String, dynamic>>? clarificationOptions;

  /// How the answer was produced: `deterministic`, `llm`, `cache`, `pending`.
  /// Useful for spotting when the model is being called for something the
  /// backend could have answered for free.
  final String? answeredBy;

  final Map<String, dynamic>? pendingAction;
  final String? responseKind;

  /// The rows behind a list answer — low stock, a reorder plan, or the products
  /// a bulk action will touch. Rendered as cards, so the user can act on an
  /// item instead of reading it out of a markdown table.
  final List<Map<String, dynamic>>? items;

  /// Follow-up chips: `{label, prompt}`. Additive — older backends omit it.
  final List<Map<String, dynamic>>? suggestions;

  /// Intent-matched structured visual (`bar_chart`, `metrics`, `product_card`).
  final Map<String, dynamic>? visual;

  /// Real execution trace steps reported by the backend.
  final List<Map<String, dynamic>>? trace;

  /// One entry per question when the message held several:
  /// `{title, text, visual, items}`.
  final List<Map<String, dynamic>>? sections;

  /// What the answer rests on: `{as_of, records: [{kind, count}]}`.
  final Map<String, dynamic>? evidence;

  /// Next steps offered with the answer: `{label, icon, prompt | open}`.
  final List<Map<String, dynamic>>? actions;

  /// Measured backend latency in milliseconds.
  final int? latencyMs;

  /// The answer as it should be spoken, or null from an older backend.
  final NovaSpeech? speech;

  /// Nova asked something back, so the mic can open for the reply.
  final bool expectsReply;

  /// True when this is not an answer but a report that the request failed.
  ///
  /// Without it the chat screen rendered a transport failure as an ordinary
  /// assistant reply — correct-looking text, no error styling, and no Retry —
  /// because a response object had, technically, arrived.
  final bool failed;

  const RagResponse(
    this.text, {
    this.executedActions,
    this.clarificationOptions,
    this.answeredBy,
    this.pendingAction,
    this.responseKind,
    this.items,
    this.suggestions,
    this.visual,
    this.trace,
    this.sections,
    this.evidence,
    this.actions,
    this.latencyMs,
    this.speech,
    this.expectsReply = false,
    this.failed = false,
  });

  /// A reply as the server sends it. Whatever is missing or of another kind is
  /// left out: an answer in words is still an answer.
  factory RagResponse.fromJson(Map<String, dynamic> data) {
    Map<String, dynamic>? map(String key) => switch (data[key]) {
      final Map<dynamic, dynamic> m => Map<String, dynamic>.from(m),
      _ => null,
    };
    List<Map<String, dynamic>>? list(String key) => switch (data[key]) {
      final List<dynamic> l => [
        for (final m in l.whereType<Map>()) Map<String, dynamic>.from(m),
      ],
      _ => null,
    };
    return RagResponse(
      data['answer'] as String? ?? '',
      executedActions: data['executed_actions'] as List<dynamic>?,
      clarificationOptions: list('clarification_options'),
      answeredBy: data['answered_by'] as String?,
      pendingAction: map('pending_action'),
      responseKind: data['response_kind'] as String?,
      items: list('items'),
      suggestions: list('suggestions'),
      visual: map('visual'),
      trace: list('trace'),
      sections: list('sections'),
      evidence: map('evidence'),
      actions: list('actions'),
      latencyMs: (data['latency_ms'] as num?)?.toInt(),
      speech: NovaSpeech.fromJson(data['speech']),
      expectsReply: data['expects_reply'] == true,
    );
  }

  /// This reply as a line of the talk: [waiting] with the answer in it, when
  /// that was on the screen already. [steps] is what was seen while it was
  /// worked out, for a reply that does not say.
  ChatMessage toMessage({
    ChatMessage? waiting,
    List<Map<String, dynamic>>? steps,
  }) {
    final line = waiting ?? ChatMessage(text: '', role: ChatRole.assistant);
    return line.copyWith(
      text: text,
      status: failed ? ChatStatus.failed : ChatStatus.complete,
      itemsPayload: items,
      clarificationOptions: clarificationOptions,
      pendingAction: pendingAction,
      responseKind: responseKind,
      answeredBy: answeredBy,
      suggestions: suggestions,
      visual: visual,
      trace: trace == null || trace!.isEmpty ? steps : trace,
      sections: sections,
      evidence: evidence,
      actions: actions,
      latencyMs: latencyMs,
      speech: speech,
      expectsReply: expectsReply,
    );
  }
}

class RagApiService {
  /// Identifies this chat session so the backend can hold a pending action
  /// against it. Confirmations then execute exactly what was previewed, rather
  /// than the backend re-parsing its own rendered message.
  ///
  /// The bound must stay well inside 32 bits. `Random().nextInt(1 << 32)` looks
  /// correct and works on the VM, but dart2js evaluates `1 << 32` to 0 because
  /// JavaScript bitwise operators are 32-bit — so on web it threw
  /// "RangeError: max must be in range 0 < max ≤ 2^32, was 0" on the very first
  /// request, which surfaced to users as a connection failure.
  ///
  /// Building it lazily and defensively matters as much as the bound: this is a
  /// cosmetic session tag, and it must never be the reason a question fails.
  static String? _cachedSessionId;

  /// Clears the cached chat session id so the next account or workspace cannot
  /// inherit a pending action handle from the previous one.
  static void clearSession() {
    _cachedSessionId = null;
  }

  static String get _sessionId {
    var id = _cachedSessionId;
    if (id != null) return id;
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    id = 'sess_${bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join()}';
    _cachedSessionId = id;
    return id;
  }

  /// Whether a company id is known yet. The chat screen checks this before
  /// sending so the user gets a "still loading" state instead of an error.
  static bool get isWorkspaceReady => DatabaseService().companyId.isNotEmpty;

  /// Kept open between requests, so a question does not start by negotiating a
  /// new connection to the server that was just warmed up.
  static final http.Client _client = http.Client();

  static DateTime? _warmedAt;

  /// [lines] in Nova's voice: the rows `/api/voice` sends, each as soon as it is
  /// there. `NovaSpeaker` is who asks.
  static Stream<Map<String, dynamic>> voice(List<NovaSpeech> lines) async* {
    final url = Uri.parse('${AiBackend.baseUrl}/api/voice');
    final request = http.Request('POST', url)
      ..headers.addAll(await AiBackend.headers())
      ..body = jsonEncode({'lines': lines});
    final response = await _client.send(request);
    if (response.statusCode != 200) {
      // It is there, so this is not the internet's fault.
      debugPrint('Ask AI: no voice, ${response.statusCode}');
      yield const {'quiet': 'trouble'};
      return;
    }
    await for (final row
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (row.isNotEmpty) yield jsonDecode(row) as Map<String, dynamic>;
    }
  }

  static DateTime? _wokenAt;

  /// Wakes the server when the app is opened. It sleeps when nobody uses it and
  /// needs six to eleven seconds to get up, which used to be the first question's
  /// to wait for. It reads nothing of the shop, so it costs nothing.
  static Future<void> wake() async {
    final now = DateTime.now(), last = _wokenAt;
    if (last != null && now.difference(last) < const Duration(minutes: 10)) {
      return;
    }
    _wokenAt = now;
    try {
      await _client.get(Uri.parse('${AiBackend.baseUrl}/health'));
    } catch (_) {
      _wokenAt = null; // No internet. The next page that opens tries again.
    }
  }

  /// Wakes the assistant and has it read the shop before the question arrives.
  ///
  /// The server sleeps when nobody is using it, and reading a whole shop is the
  /// slowest part of most answers. Called as someone starts to speak, both are
  /// over by the time they finish. Never fails: a question asked without it
  /// only takes longer.
  static Future<void> warmUp() async {
    final now = DateTime.now();
    final last = _warmedAt;
    // The server keeps what it read for a little longer than this.
    if (last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _warmedAt = now;
    try {
      if (!isWorkspaceReady) {
        _warmedAt = null;
        return;
      }
      await _client.post(
        Uri.parse('${AiBackend.baseUrl}/api/warm'),
        headers: await AiBackend.headers(),
      );
    } catch (e) {
      _warmedAt = null;
      debugPrint('Ask AI: warm-up skipped: $e');
    }
  }

  static const RagResponse _notReady = RagResponse(
    'I am still loading your business. Wait a moment and try again.',
  );

  /// What a failed ask should say, given the last HTTP status seen.
  ///
  /// [status] is null when the request never got a response at all. The
  /// distinction is the whole point: every failure used to read "I couldn't
  /// reach the assistant", which sounds like the user's connection. The failure
  /// that actually took the assistant down was a 500 from Cloud Run whose body
  /// said "billing is disabled for this project" — nothing to do with the
  /// device, and nothing the user or the next person debugging could have
  /// guessed from the message.
  static String failureMessageFor(int? status) {
    if (status == null) {
      return 'I could not connect. Check your internet and try again.';
    }
    if (status == 401 || status == 403) {
      return 'I am not allowed to answer for this business. Ask an admin to '
          'check, then try again.';
    }
    if (status == 429) {
      return 'Too many people are asking me now. Wait a moment and try again.';
    }
    if (status >= 500) {
      return 'I am not working right now. This is not your internet. Please '
          'tell support.';
    }
    return 'I could not do that (error $status). Please try again.';
  }

  /// Whether another attempt could plausibly succeed.
  ///
  /// A 401 or a 404 will say the same thing 800 ms later, so retrying it only
  /// makes the user wait twice as long to read the same message.
  static bool isRetryableStatus(int status) => status == 429 || status >= 500;

  static Map<String, dynamic> _body(
    String question,
    String? context,
    List<Map<String, String>>? history, {
    required String requestId,
    String? actionId,
    List<String>? alternatives,
    bool spoken = false,
  }) {
    return {
      'question': question,
      'request_id': requestId,
      if (spoken) 'spoken': true,
      if (alternatives != null && alternatives.isNotEmpty)
        'alternatives': alternatives,
      'user_name': ?firstName,
      'session_id': _sessionId,
      // This app carries out cards marked `runs: app` itself (nova_actions.dart).
      'client_actions': true,
      'context': ?context,
      'history': ?history,
      'action_id': ?actionId,
    };
  }

  /// So Nova can say "Done Asha ji!" now and then.
  static String? get firstName {
    try {
      final name = FirebaseAuth.instance.currentUser?.displayName?.trim();
      return name == null || name.isEmpty ? null : name.split(' ').first;
    } catch (_) {
      return null;
    }
  }

  /// One question keeps one id through every try to get it answered. The
  /// server works on it once, and answers a second try with the same reply.
  static String _newRequestId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';

  /// Non-streaming ask, with one retry for cold starts.
  static Future<RagResponse> askQuestion(
    String question, {
    String? context,
    List<Map<String, String>>? history,
    String? actionId,
    List<String>? alternatives,
    String? requestId,
  }) async {
    if (!isWorkspaceReady) return _notReady;
    final id = requestId ?? _newRequestId();
    final url = Uri.parse('${AiBackend.baseUrl}/api/chat');

    // The last status seen, so the message can name what actually went wrong
    // rather than blaming the network for everything.
    int? lastStatus;

    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final response = await _client.post(
          url,
          headers: await AiBackend.headers(),
          body: jsonEncode(
            _body(
              question,
              context,
              history,
              requestId: id,
              actionId: actionId,
              alternatives: alternatives,
            ),
          ),
        );
        if (response.statusCode == 200) {
          return RagResponse.fromJson(
            jsonDecode(response.body) as Map<String, dynamic>,
          );
        }
        lastStatus = response.statusCode;
        // The body is where a platform error explains itself. Logging only the
        // status is what sent the last diagnosis of this to the Cloud Run
        // console instead of the debug output.
        final detail = response.body.trim().replaceAll(RegExp(r'\s+'), ' ');
        debugPrint(
          'Ask AI attempt ${attempt + 1}: HTTP ${response.statusCode} — '
          '${detail.length > 300 ? '${detail.substring(0, 300)}…' : detail}',
        );
        if (!isRetryableStatus(response.statusCode)) break;
      } catch (e) {
        lastStatus = null;
        debugPrint('Ask AI attempt ${attempt + 1} failed: $e');
      }
      if (attempt == 0) {
        await Future.delayed(const Duration(milliseconds: 800));
      }
    }
    return RagResponse(failureMessageFor(lastStatus), failed: true);
  }

  /// Asks the assistant, streaming the answer when the transport allows it.
  ///
  /// Events are `{'type': 'step'|'status'|'delta'|'reset'|'done', ...}`. A
  /// `step` is one real operation (`{id, step, detail, kind, status}`), sent as
  /// it happens; `status` is the plain line older backends send. The `done`
  /// event carries a fully parsed [RagResponse] under `response`.
  ///
  /// Streaming is treated as an optimisation, never a requirement. Server-sent
  /// events are the most fragile thing this app does over the network — proxies
  /// buffer them, browser HTTP clients differ, and a dropped connection mid-body
  /// is normal. So if the stream fails, or ends without ever delivering a final
  /// answer, this transparently falls back to the plain `/api/chat` request that
  /// the app used before streaming existed. A transport problem degrades the
  /// experience; it must never cost the user their answer.
  static Stream<Map<String, dynamic>> askQuestionStream(
    String question, {
    String? context,
    List<Map<String, String>>? history,
    String? actionId,
    List<String>? alternatives,
    bool spoken = false,
  }) async* {
    if (!isWorkspaceReady) {
      yield {'type': 'done', 'response': _notReady};
      return;
    }

    final id = _newRequestId();
    var delivered = false;
    var sawPartialText = false;
    Object? streamError;

    try {
      await for (final event in _streamEvents(
        question,
        context,
        history,
        requestId: id,
        actionId: actionId,
        alternatives: alternatives,
        spoken: spoken,
      )) {
        if (event['type'] == 'delta') sawPartialText = true;
        if (event['type'] == 'done') delivered = true;
        yield event;
      }
    } catch (e) {
      streamError = e;
      debugPrint('Ask AI: streaming transport failed: $e');
    }

    if (delivered) return;

    // Either the stream threw, or it closed without a final answer. Retry once
    // over plain HTTP.
    debugPrint(
      'Ask AI: falling back to non-streaming request'
      '${streamError != null ? ' after $streamError' : ' (stream ended early)'}',
    );

    // Any half-streamed text is about to be superseded; tell the UI to clear it
    // so partial and final content cannot appear concatenated.
    if (sawPartialText) yield {'type': 'reset'};

    final response = await askQuestion(
      question,
      context: context,
      history: history,
      actionId: actionId,
      alternatives: alternatives,
      requestId: id,
    );
    yield {'type': 'done', 'response': response};
  }

  /// The raw SSE read. Throws on transport failure; the caller handles recovery.
  static Stream<Map<String, dynamic>> _streamEvents(
    String question,
    String? context,
    List<Map<String, String>>? history, {
    required String requestId,
    String? actionId,
    List<String>? alternatives,
    bool spoken = false,
  }) async* {
    final url = Uri.parse('${AiBackend.baseUrl}/api/chat/stream');
    final request = http.Request('POST', url);
    (await AiBackend.headers()).forEach((k, v) => request.headers[k] = v);
    request.body = jsonEncode(
      _body(
        question,
        context,
        history,
        requestId: requestId,
        actionId: actionId,
        alternatives: alternatives,
        spoken: spoken,
      ),
    );

    final response = await _client.send(request);
    if (response.statusCode != 200) {
      throw http.ClientException(
        'stream endpoint returned ${response.statusCode}',
        url,
      );
    }

    await for (final line
        in response.stream
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      if (!line.startsWith('data: ')) continue;
      final payload = line.substring(6).trim();
      if (payload.isEmpty) continue;

      Map<String, dynamic> event;
      try {
        event = jsonDecode(payload) as Map<String, dynamic>;
      } catch (e) {
        debugPrint('Ask AI: skipping malformed stream frame: $e');
        continue;
      }

      if (event['type'] == 'done') {
        yield {'type': 'done', 'response': RagResponse.fromJson(event)};
      } else {
        yield event;
      }
    }
  }

  /// Tells the assistant that a card was carried out here, or dropped, so its
  /// next answer is read from fresh data.
  ///
  /// Whoever says "Sharma paid 5000 and Gupta 2000" gets one card at a time.
  /// The next one comes back from here, or null when that was all.
  static Future<RagResponse?> actionDone() async {
    try {
      final response = await _client.post(
        Uri.parse('${AiBackend.baseUrl}/api/actions/done'),
        headers: await AiBackend.headers(),
        body: jsonEncode({
          'session_id': _sessionId,
          'shows_next': true,
          'user_name': ?firstName,
        }),
      );
      if (response.statusCode != 200) return null;
      final next = (jsonDecode(response.body) as Map<String, dynamic>)['next'];
      return next is Map<String, dynamic> ? RagResponse.fromJson(next) : null;
    } catch (e) {
      debugPrint('Ask AI: could not refresh after an action: $e');
      return null;
    }
  }

  /// Clears cached answers for this company only.
  static Future<void> clearCache() async {
    try {
      await http.post(
        Uri.parse('${AiBackend.baseUrl}/api/cache/clear'),
        headers: await AiBackend.headers(),
      );
    } catch (e) {
      debugPrint('Ask AI: cache clear failed: $e');
    }
  }
}
