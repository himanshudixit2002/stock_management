import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// How loud a message of the platform is.
enum AnnouncementTone {
  /// Something new, or good to know.
  info,

  /// Something was put right, or is a present.
  good,

  /// Something that needs them to do something.
  important;

  static AnnouncementTone of(String stored) =>
      values.where((t) => t.name == stored).firstOrNull ?? info;
}

/// Something the platform tells shops: all of them, those on some plans, or one.
class Announcement {
  const Announcement({
    required this.id,
    required this.title,
    this.text = '',
    this.tone = AnnouncementTone.info,
    this.everyone = true,
    this.planIds = const {},
    this.companyId = '',
    this.companyName = '',
    this.ownersOnly = false,
    this.live = true,
    this.from,
    this.until,
    this.createdAt,
    this.createdBy = '',
  });

  final String id;
  final String title;
  final String text;
  final AnnouncementTone tone;

  /// For more than one company. The rules let everybody read it then, so
  /// [planIds] is no secret, only a choice of who is shown it.
  final bool everyone;

  /// Only for shops on these plans. Empty is all of them.
  final Set<String> planIds;

  /// The one company it is for, when it is not for [everyone].
  final String companyId;
  final String companyName;

  /// Not for helpers: about the plan, or about money.
  final bool ownersOnly;

  /// Off, it is only kept.
  final bool live;
  final DateTime? from;
  final DateTime? until;
  final DateTime? createdAt;
  final String createdBy;

  /// Whether it is shown to somebody in a shop on [planId].
  bool isFor({required String planId, required bool owner, DateTime? now}) {
    final time = now ?? DateTime.now();
    return live &&
        (from == null || !from!.isAfter(time)) &&
        (until == null || until!.isAfter(time)) &&
        (owner || !ownersOnly) &&
        (planIds.isEmpty || planIds.contains(planId));
  }

  /// The same message, shown or only kept.
  Announcement withLive(bool live) => Announcement(
    id: id,
    title: title,
    text: text,
    tone: tone,
    everyone: everyone,
    planIds: planIds,
    companyId: companyId,
    companyName: companyName,
    ownersOnly: ownersOnly,
    live: live,
    from: from,
    until: until,
    createdAt: createdAt,
    createdBy: createdBy,
  );

  bool isOver([DateTime? now]) =>
      until != null && !until!.isAfter(now ?? DateTime.now());

  factory Announcement.fromMap(Map<String, dynamic> map, String id) =>
      Announcement(
        id: id,
        title: safeString(map['title']),
        text: safeString(map['text']),
        tone: AnnouncementTone.of(safeString(map['tone'])),
        everyone: map['everyone'] == true,
        planIds: {
          if (map['planIds'] case final List<dynamic> ids)
            for (final id in ids) '$id',
        },
        companyId: safeString(map['companyId']),
        companyName: safeString(map['companyName']),
        ownersOnly: map['ownersOnly'] == true,
        live: map['live'] != false,
        from: _day(map['from']),
        until: _day(map['until']),
        createdAt: _day(map['createdAt']),
        createdBy: safeString(map['createdBy']),
      );

  static DateTime? _day(Object? value) =>
      value is Timestamp ? value.toDate() : null;

  Map<String, dynamic> toMap() => {
    'title': title,
    'text': text,
    'tone': tone.name,
    'everyone': everyone,
    'planIds': planIds.toList()..sort(),
    'companyId': everyone ? '' : companyId,
    'companyName': everyone ? '' : companyName,
    'ownersOnly': ownersOnly,
    'live': live,
    'from': from == null ? null : Timestamp.fromDate(from!),
    'until': until == null ? null : Timestamp.fromDate(until!),
    'createdAt': Timestamp.fromDate(createdAt ?? DateTime.now()),
    'createdBy': createdBy,
  };
}
