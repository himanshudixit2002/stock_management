import 'package:cloud_firestore/cloud_firestore.dart';

import '../utils/parse_helpers.dart';

/// Something a shop wrote to the people behind the app, and their answer.
class ShopFeedback {
  const ShopFeedback({
    required this.id,
    required this.companyId,
    required this.message,
    this.category = 'General',
    this.userId = '',
    this.userName = '',
    this.userEmail = '',
    this.createdAt,
    this.done = false,
    this.reply = '',
    this.repliedAt,
    this.repliedByName = '',
  });

  final String id;

  /// Which company it lies under. Not written in it: the path says it.
  final String companyId;
  final String message;

  /// `General`, `Bug` or `Feature request`, as the app has always saved it.
  final String category;
  final String userId;
  final String userName;
  final String userEmail;
  final DateTime? createdAt;

  /// Nobody has to look at it any more.
  final bool done;
  final String reply;
  final DateTime? repliedAt;
  final String repliedByName;

  bool get isAnswered => reply.isNotEmpty;

  /// What it is about, in the words of the form it was written in.
  String get about => switch (category) {
    'Bug' => 'Something is wrong',
    'Feature request' => 'A wish',
    _ => 'Something to say',
  };

  factory ShopFeedback.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final map = doc.data() ?? const {};
    return ShopFeedback(
      id: doc.id,
      companyId: doc.reference.parent.parent?.id ?? '',
      message: safeString(map['message']),
      category: safeString(map['category'], 'General'),
      userId: safeString(map['userId']),
      userName: safeString(map['userName']),
      userEmail: safeString(map['userEmail']),
      createdAt: _day(map['createdAt']),
      done: map['state'] == 'done',
      reply: safeString(map['reply']),
      repliedAt: _day(map['repliedAt']),
      repliedByName: safeString(map['repliedByName']),
    );
  }

  static DateTime? _day(Object? value) =>
      value is Timestamp ? value.toDate() : null;
}
