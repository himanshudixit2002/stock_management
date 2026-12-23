import '../services/nova_voices.dart';

/// How a message ended up on screen.
enum ChatRole { user, assistant }

/// Where an assistant message is in its lifecycle.
///
/// [failed] exists because a network failure used to be rendered as an ordinary
/// assistant sentence — indistinguishable from a real answer, and with no way to
/// retry it.
enum ChatStatus { streaming, complete, failed }

/// One turn in the Ask AI conversation.
///
/// Promoted out of the chat screen, where it was a private class with no
/// timestamp and a hand-written encoder that silently dropped [pendingAction]
/// and [responseKind] — so confirm cards and no-history prompts disappeared
/// whenever the history was reloaded.
class ChatMessage {
  ChatMessage({
    required this.text,
    required this.role,
    String? id,
    DateTime? createdAt,
    this.status = ChatStatus.complete,
    this.actionPayload,
    this.statsPayload,
    this.itemsPayload,
    this.clarificationOptions,
    this.pendingAction,
    this.responseKind,
    this.answeredBy,
    this.suggestions,
    this.nudge,
    this.visual,
    this.trace,
    this.sections,
    this.evidence,
    this.actions,
    this.latencyMs,
    this.intent,
    this.speech,
    this.expectsReply = false,
    this.isActionExecuted = false,
  }) : id = id ?? '${DateTime.now().microsecondsSinceEpoch}-${role.name}',
       createdAt = createdAt ?? DateTime.now();

  final String id;
  final String text;
  final ChatRole role;
  final DateTime createdAt;
  final ChatStatus status;

  /// A stock movement the assistant proposes, rendered as a confirm card.
  final Map<String, dynamic>? actionPayload;

  /// The inventory snapshot behind a stats answer.
  final Map<String, dynamic>? statsPayload;

  /// The rows behind a list answer: low-stock items, a reorder plan, or the
  /// products a bulk action will touch. Rendered as cards so each row is
  /// actionable, instead of being read out of a markdown table.
  final List<Map<String, dynamic>>? itemsPayload;

  /// Products the assistant could not tell apart, offered as chips so the user
  /// picks the SKU rather than the assistant guessing.
  final List<Map<String, dynamic>>? clarificationOptions;

  /// A write awaiting confirmation.
  final Map<String, dynamic>? pendingAction;

  /// The backend's `response_kind`: preview / clarification / product_detail /
  /// report / no_history / executed / prose.
  final String? responseKind;

  /// The backend's `answered_by`: deterministic / llm / cache / pending /
  /// fallback. Useful for spotting when the model is being paid for something
  /// the backend could answer for free.
  final String? answeredBy;

  /// Follow-up chips from the backend: `{label, prompt}`. Tapping one sends
  /// [prompt] as the next question.
  final List<Map<String, dynamic>>? suggestions;

  /// A short proactive heads-up. Usually already present in [text]; kept so
  /// history can restore it if a future client wants to render it separately.
  final String? nudge;

  /// Intent-matched structured visual (`bar_chart`, `metrics`, `product_card`,
  /// `comparison`).
  final Map<String, dynamic>? visual;

  /// Real execution trace steps from the backend (or received SSE status lines).
  final List<Map<String, dynamic>>? trace;

  /// One entry per question when the message held several:
  /// `{title, text, visual, items}`. [text] carries the same content as prose.
  final List<Map<String, dynamic>>? sections;

  /// What the answer rests on: `{as_of, records: [{kind, count}]}`.
  final Map<String, dynamic>? evidence;

  /// Next steps offered with the answer: `{label, icon, prompt | open}`.
  final List<Map<String, dynamic>>? actions;

  /// End-to-end backend latency in milliseconds, when reported.
  final int? latencyMs;

  /// Backend intent (`ANALYTICS`, `EXECUTION`, `KNOWLEDGE`).
  final String? intent;

  /// How the message is said aloud, in its own script and accent.
  final NovaSpeech? speech;

  /// Nova asked something in it, so a spoken "haan" is an answer.
  final bool expectsReply;

  final bool isActionExecuted;

  bool get isUser => role == ChatRole.user;
  bool get isStreaming => status == ChatStatus.streaming;
  bool get hasFailed => status == ChatStatus.failed;

  ChatMessage copyWith({
    String? text,
    ChatStatus? status,
    Map<String, dynamic>? actionPayload,
    Map<String, dynamic>? statsPayload,
    List<Map<String, dynamic>>? itemsPayload,
    List<Map<String, dynamic>>? clarificationOptions,
    Map<String, dynamic>? pendingAction,
    String? responseKind,
    String? answeredBy,
    List<Map<String, dynamic>>? suggestions,
    String? nudge,
    Map<String, dynamic>? visual,
    List<Map<String, dynamic>>? trace,
    List<Map<String, dynamic>>? sections,
    Map<String, dynamic>? evidence,
    List<Map<String, dynamic>>? actions,
    int? latencyMs,
    String? intent,
    NovaSpeech? speech,
    bool? expectsReply,
    bool? isActionExecuted,
  }) {
    return ChatMessage(
      id: id,
      createdAt: createdAt,
      role: role,
      text: text ?? this.text,
      status: status ?? this.status,
      actionPayload: actionPayload ?? this.actionPayload,
      statsPayload: statsPayload ?? this.statsPayload,
      itemsPayload: itemsPayload ?? this.itemsPayload,
      clarificationOptions: clarificationOptions ?? this.clarificationOptions,
      pendingAction: pendingAction ?? this.pendingAction,
      responseKind: responseKind ?? this.responseKind,
      answeredBy: answeredBy ?? this.answeredBy,
      suggestions: suggestions ?? this.suggestions,
      nudge: nudge ?? this.nudge,
      visual: visual ?? this.visual,
      trace: trace ?? this.trace,
      sections: sections ?? this.sections,
      evidence: evidence ?? this.evidence,
      actions: actions ?? this.actions,
      latencyMs: latencyMs ?? this.latencyMs,
      intent: intent ?? this.intent,
      speech: speech ?? this.speech,
      expectsReply: expectsReply ?? this.expectsReply,
      isActionExecuted: isActionExecuted ?? this.isActionExecuted,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'text': text,
    'role': role.name,
    'createdAt': createdAt.toIso8601String(),
    // A half-streamed message is restored as complete: there is no stream
    // left to resume, and restoring it as `streaming` would show a cursor
    // that never stops blinking.
    'status':
        (status == ChatStatus.streaming ? ChatStatus.complete : status).name,
    'actionPayload': actionPayload,
    'statsPayload': statsPayload,
    'itemsPayload': itemsPayload,
    'clarificationOptions': clarificationOptions,
    'pendingAction': pendingAction,
    'responseKind': responseKind,
    'answeredBy': answeredBy,
    'suggestions': suggestions,
    'nudge': nudge,
    'visual': visual,
    'trace': trace,
    'sections': sections,
    'evidence': evidence,
    'actions': actions,
    'latencyMs': latencyMs,
    'intent': intent,
    'speech': speech?.toJson(),
    'isActionExecuted': isActionExecuted,
  };

  /// Tolerant of every shape this has ever been stored in — including the old
  /// `isUser` boolean and records with no id, timestamp or status.
  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final roleName = json['role'] as String?;
    final role = roleName != null
        ? ChatRole.values.firstWhere(
            (r) => r.name == roleName,
            orElse: () => ChatRole.assistant,
          )
        : (json['isUser'] == true ? ChatRole.user : ChatRole.assistant);

    final statusName = json['status'] as String?;
    final status = statusName != null
        ? ChatStatus.values.firstWhere(
            (s) => s.name == statusName,
            orElse: () => ChatStatus.complete,
          )
        : ChatStatus.complete;

    return ChatMessage(
      id: json['id'] as String?,
      text: (json['text'] as String?) ?? '',
      role: role,
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? ''),
      status: status,
      actionPayload: _map(json['actionPayload']),
      statsPayload: _map(json['statsPayload']),
      // `lowStockItemsPayload` is the name this was stored under before it
      // carried reorder plans and bulk targets too.
      itemsPayload: _list(json['itemsPayload'] ?? json['lowStockItemsPayload']),
      clarificationOptions: _list(json['clarificationOptions']),
      pendingAction: _map(json['pendingAction']),
      responseKind: json['responseKind'] as String?,
      answeredBy: json['answeredBy'] as String?,
      suggestions: _list(json['suggestions']),
      nudge: json['nudge'] as String?,
      visual: _map(json['visual']),
      trace: _list(json['trace']),
      sections: _list(json['sections']),
      evidence: _map(json['evidence']),
      actions: _list(json['actions']),
      latencyMs: json['latencyMs'] is num
          ? (json['latencyMs'] as num).toInt()
          : (json['latency_ms'] is num
                ? (json['latency_ms'] as num).toInt()
                : null),
      intent: json['intent'] as String?,
      speech: NovaSpeech.fromJson(json['speech']),
      isActionExecuted: json['isActionExecuted'] == true,
    );
  }

  static Map<String, dynamic>? _map(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  static List<Map<String, dynamic>>? _list(dynamic v) => v is List
      ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : null;
}
