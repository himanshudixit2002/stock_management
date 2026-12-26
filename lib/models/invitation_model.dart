import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// How an invitation stands today.
enum InvitationState { good, used, over, stopped }

/// An invitation to open a shop here, while new shops come in by invitation only.
///
/// It lies in `invitations/{code}`. Whoever has the code can read it, because it is
/// looked at before anybody has an account. So nothing stands on it that the person
/// who was invited may not see. Only whoever runs the platform makes one or changes
/// it, and [used] goes up in the same step in which a shop opens with it: the rules
/// let neither happen alone.
class Invitation {
  const Invitation({
    required this.code,
    this.name = '',
    this.places = 1,
    this.used = 0,
    this.until,
    this.stopped = false,
    this.createdAt,
    this.lastUsedAt,
    this.lastCompany = '',
  });

  static const String collection = 'invitations';

  /// More than this is no invitation any more. The rules hold to it too.
  static const int mostPlaces = 1000;

  /// The id of its record: eight signs, see `InvitationCode`.
  final String code;

  /// Whom it is for, as they read it themselves. Can be empty.
  final String name;

  /// How many shops can open with it, and how many have.
  final int places;
  final int used;

  /// Until when it can be used. Null is without an end.
  final DateTime? until;

  /// Taken back. It can be let go on again.
  final bool stopped;

  final DateTime? createdAt;
  final DateTime? lastUsedAt;

  /// The shop that opened with it last, by its id.
  final String lastCompany;

  int get left => places > used ? places - used : 0;

  InvitationState stateAt(DateTime now) => stopped
      ? InvitationState.stopped
      : left == 0
      ? InvitationState.used
      : until != null && !until!.isAfter(now)
      ? InvitationState.over
      : InvitationState.good;

  InvitationState get state => stateAt(DateTime.now());

  bool get isGood => state == InvitationState.good;

  /// Why nobody can open a shop with it, for the person who tries. Null when they
  /// can.
  String? get whyNot => switch (state) {
    InvitationState.good => null,
    InvitationState.used =>
      places == 1
          ? 'This invitation was used already. Ask for a new one.'
          : 'All places of this invitation are taken. Ask for a new one.',
    InvitationState.over => 'This invitation is too old. Ask for a new one.',
    InvitationState.stopped =>
      'This invitation does not count any more. Ask for a new one.',
  };

  /// The same on the page to sign up, which has a way to sign in below. Many tap the
  /// link of the first day whenever they want to open the app. And when the
  /// internet goes in the middle of a sign-up, it can have worked.
  String? get whyNotHere => places == 1 && state == InvitationState.used
      ? 'This invitation was used already. If that was you, sign in below.'
      : whyNot;

  factory Invitation.fromMap(Map<String, dynamic> map, String code) =>
      Invitation(
        code: code,
        name: safeString(map['name']).trim(),
        places: safeInt(map['places']),
        used: safeInt(map['used']),
        until: map['until'] == null ? null : safeTimestamp(map['until']),
        stopped: map['stopped'] == true,
        createdAt: map['createdAt'] == null
            ? null
            : safeTimestamp(map['createdAt']),
        lastUsedAt: map['lastUsedAt'] == null
            ? null
            : safeTimestamp(map['lastUsedAt']),
        lastCompany: safeString(map['lastCompany']),
      );

  /// What whoever runs the platform decides about it.
  Map<String, dynamic> get terms => {
    'name': name,
    'places': places,
    'until': until == null ? null : Timestamp.fromDate(until!),
    'stopped': stopped,
  };

  Invitation copyWith({
    String? name,
    int? places,
    DateTime? Function()? until,
    bool? stopped,
  }) => Invitation(
    code: code,
    name: name ?? this.name,
    places: places ?? this.places,
    used: used,
    until: until == null ? this.until : until(),
    stopped: stopped ?? this.stopped,
    createdAt: createdAt,
    lastUsedAt: lastUsedAt,
    lastCompany: lastCompany,
  );
}
