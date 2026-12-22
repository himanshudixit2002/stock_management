/// One thing Nova did while answering, as the backend reported it.
///
/// These are the operations themselves ("Kept what is at or below its minimum,
/// 2 of 3"), not a description written for show. The client never adds one.
class NovaStep {
  const NovaStep({
    required this.id,
    required this.label,
    this.detail,
    this.kind,
    this.active = false,
    this.ms,
  });

  /// Stable within a turn: a step is announced active, then finished under the
  /// same id.
  final String id;
  final String label;

  /// What came out of it: "3 of 12 products".
  final String? detail;

  /// What sort of work it was, for the icon. Null for plain status lines from
  /// backends that predate steps.
  final String? kind;
  final bool active;
  final int? ms;

  static NovaStep? fromJson(Map<String, dynamic> json) {
    final label = json['step']?.toString().trim() ?? '';
    if (label.isEmpty) return null;
    final detail = json['detail']?.toString().trim() ?? '';
    final ms = json['ms'];
    return NovaStep(
      id: json['id']?.toString() ?? label,
      label: label,
      detail: detail.isEmpty ? null : detail,
      kind: json['kind']?.toString(),
      active: json['status'] == 'active',
      ms: ms is num ? ms.toInt() : null,
    );
  }

  static List<NovaStep> listFrom(List<Map<String, dynamic>>? raw) => [
    for (final entry in raw ?? const <Map<String, dynamic>>[])
      ?NovaStep.fromJson(entry),
  ];

  Map<String, dynamic> toJson() => {
    'id': id,
    'step': label,
    'detail': ?detail,
    'kind': ?kind,
    'status': 'done',
    'ms': ?ms,
  };
}
