import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show Uint8List, debugPrint;
import 'package:http/http.dart' as http;

import 'ai_backend.dart';
import 'database_service.dart';
import 'nova_voices.dart';

class RagResponse {
  final String text;
  final Map<String, dynamic>? actionPayload;
  final Map<String, dynamic>? statsPayload;
  final List<dynamic>? executedActions;
  final String? intent;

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

  /// A short proactive heads-up from the backend.
  final String? nudge;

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
    this.text,
    this.actionPayload, {
    this.statsPayload,
    this.executedActions,
    this.intent,
    this.clarificationOptions,
    this.answeredBy,
    this.pendingAction,
    this.responseKind,
    this.items,
    this.suggestions,
    this.nudge,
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
}

/// Raised when the assistant is asked something before the app knows which
/// workspace it is acting for. Answering anyway is what made the assistant
/// reply with another tenant's demo inventory, so this is deliberately fatal
/// to the request rather than something we paper over.
class WorkspaceNotReadyException implements Exception {
  const WorkspaceNotReadyException();
  @override
  String toString() => 'WorkspaceNotReadyException';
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

  /// Whether the server offers the natural voice (voice_cloud.py).
  static bool _naturalVoice = false;

  /// [speech] in the natural voice, or null to say it with the device's own:
  /// when it is switched off, over its monthly limit, or simply too slow.
  static Future<Uint8List?> voiceClip(NovaSpeech speech) async {
    if (!_naturalVoice || !isWorkspaceReady) return null;
    try {
      final response = await _client
          .post(
            Uri.parse('${AiBackend.baseUrl}/api/speak'),
            headers: await AiBackend.headers(),
            body: jsonEncode(speech.toJson()),
          )
          .timeout(const Duration(milliseconds: 1800));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        return response.bodyBytes;
      }
      if (response.statusCode != 204) _naturalVoice = false;
    } catch (e) {
      debugPrint('Ask AI: natural voice skipped: $e');
    }
    return null;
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
      final response = await _client.post(
        Uri.parse('${AiBackend.baseUrl}/api/warm'),
        headers: await AiBackend.headers(),
      );
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body);
        _naturalVoice = body is Map && body['natural_voice'] == true;
      }
    } catch (e) {
      _warmedAt = null;
      debugPrint('Ask AI: warm-up skipped: $e');
    }
  }

  static const RagResponse _notReady = RagResponse(
    "I'm still loading your workspace. Give it a second and try again.",
    null,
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
      return "I couldn't reach the assistant. Check your connection and try "
          'again.';
    }
    if (status == 401 || status == 403) {
      return "I'm not allowed to answer for this workspace. Ask an admin to "
          'check your access, then try again.';
    }
    if (status == 429) {
      return 'The assistant is handling too many requests right now. Give it a '
          'moment and try again.';
    }
    if (status >= 500) {
      return 'The assistant service is unavailable right now — this is not your '
          'connection. An administrator needs to check the backend.';
    }
    return 'The assistant refused that request (error $status). Please try '
        'again.';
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
    String? actionId,
    List<String>? alternatives,
    bool spoken = false,
  }) {
    return {
      'question': question,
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

  static final RegExp _actionTag = RegExp(
    r'\[ACTION:\s*({.*?})\s*\]',
    dotAll: true,
  );
  static final RegExp _statsTag = RegExp(
    r'\[STATS:\s*({.*?})\s*\]',
    dotAll: true,
  );

  /// Pulls the machine-readable trailers out of an answer and returns the
  /// prose the user should actually see.
  static RagResponse _parse(Map<String, dynamic> data) {
    String answer = data['answer'] as String? ?? '';
    final intent = data['intent'] as String?;
    final executedActions = data['executed_actions'] as List<dynamic>?;

    Map<String, dynamic>? actionPayload;
    final actionMatch = _actionTag.firstMatch(answer);
    if (actionMatch != null) {
      try {
        actionPayload =
            jsonDecode(actionMatch.group(1)!) as Map<String, dynamic>;
        answer = answer.replaceFirst(actionMatch.group(0)!, '').trim();
      } catch (e) {
        debugPrint('Ask AI: could not parse action payload: $e');
      }
    }

    Map<String, dynamic>? statsPayload;
    final statsMatch = _statsTag.firstMatch(answer);
    if (statsMatch != null) {
      try {
        statsPayload = jsonDecode(statsMatch.group(1)!) as Map<String, dynamic>;
        answer = answer.replaceFirst(statsMatch.group(0)!, '').trim();
      } catch (e) {
        debugPrint('Ask AI: could not parse stats payload: $e');
      }
    }

    // The backend executes actions itself, so synthesise the card the UI shows.
    if (actionPayload == null &&
        executedActions != null &&
        executedActions.isNotEmpty) {
      final first = executedActions.first;
      if (first is Map) {
        final tool = first['tool'];
        final result = first['result'];
        if (result is Map && result['success'] == true) {
          const stockTools = {'update_stock', 'audit_inventory'};
          const poTools = {'create_purchase_order'};
          if (stockTools.contains(tool) || poTools.contains(tool)) {
            actionPayload = {
              'type': poTools.contains(tool) ? 'create_po' : 'update_stock',
              'barcode': result['barcode'] ?? '',
              'product_name': result['product_name'] ?? '',
              'qty_change':
                  result['qty_change'] ??
                  result['reorder_qty'] ??
                  result['discrepancy'] ??
                  0,
              'is_executed': true,
            };
          }
        }
      }
    }

    final rawOptions = data['clarification_options'] as List<dynamic>?;
    final rawItems = data['items'] as List<dynamic>?;
    final rawSuggestions = data['suggestions'] as List<dynamic>?;
    final rawVisual = data['visual'];
    final rawTrace = data['trace'];
    final rawSections = data['sections'];
    final rawEvidence = data['evidence'];
    final rawActions = data['actions'];
    final rawLatency = data['latency_ms'];

    return RagResponse(
      answer,
      actionPayload,
      statsPayload: statsPayload,
      executedActions: executedActions,
      intent: intent,
      clarificationOptions: rawOptions
          ?.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      answeredBy: data['answered_by'] as String?,
      pendingAction: data['pending_action'] is Map
          ? Map<String, dynamic>.from(data['pending_action'] as Map)
          : null,
      responseKind: data['response_kind'] as String?,
      items: rawItems
          ?.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      suggestions: rawSuggestions
          ?.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      nudge: data['nudge'] as String?,
      visual: rawVisual is Map ? Map<String, dynamic>.from(rawVisual) : null,
      trace: rawTrace is List
          ? rawTrace
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : null,
      sections: rawSections is List
          ? rawSections
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : null,
      evidence: rawEvidence is Map
          ? Map<String, dynamic>.from(rawEvidence)
          : null,
      actions: rawActions is List
          ? rawActions
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
          : null,
      latencyMs: rawLatency is num ? rawLatency.toInt() : null,
      speech: NovaSpeech.fromJson(data['speech']),
      expectsReply: data['expects_reply'] == true,
    );
  }

  /// Non-streaming ask, with one retry for cold starts.
  static Future<RagResponse> askQuestion(
    String question, {
    String? context,
    List<Map<String, String>>? history,
    String? actionId,
    List<String>? alternatives,
  }) async {
    if (!isWorkspaceReady) return _notReady;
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
              actionId: actionId,
              alternatives: alternatives,
            ),
          ),
        );
        if (response.statusCode == 200) {
          return _parse(jsonDecode(response.body) as Map<String, dynamic>);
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
    return RagResponse(failureMessageFor(lastStatus), null, failed: true);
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

    var delivered = false;
    var sawPartialText = false;
    Object? streamError;

    try {
      await for (final event in _streamEvents(
        question,
        context,
        history,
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
    );
    yield {'type': 'done', 'response': response};
  }

  /// The raw SSE read. Throws on transport failure; the caller handles recovery.
  static Stream<Map<String, dynamic>> _streamEvents(
    String question,
    String? context,
    List<Map<String, String>>? history, {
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
        yield {'type': 'done', 'response': _parse(event)};
      } else {
        yield event;
      }
    }
  }

  /// Pushes the user's live catalog into the assistant's fact layer.
  static Future<bool> syncCatalogToRag(
    List<Map<String, dynamic>> products,
  ) async {
    if (products.isEmpty) return false;
    try {
      final response = await http.post(
        Uri.parse('${AiBackend.baseUrl}/api/inventory/sync'),
        headers: await AiBackend.headers(),
        body: jsonEncode({'products': products}),
      );
      return response.statusCode == 200;
    } catch (e) {
      debugPrint('Ask AI: catalog sync failed: $e');
      return false;
    }
  }

  /// Tells the assistant that a card was carried out here, or dropped, so its
  /// next answer is read from fresh data.
  static Future<void> actionDone() async {
    try {
      await http.post(
        Uri.parse('${AiBackend.baseUrl}/api/actions/done'),
        headers: await AiBackend.headers(),
        body: jsonEncode({'session_id': _sessionId}),
      );
    } catch (e) {
      debugPrint('Ask AI: could not refresh after an action: $e');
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
