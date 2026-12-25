import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/notification_engine.dart';
import '../utils/parse_helpers.dart';

class AppNotificationModel {
  final String id;
  final String type;
  final String title;
  final String message;

  /// Read by the person who is signed in.
  final bool isRead;

  /// Who has read it. The alerts belong to the whole shop, and "Mark all read"
  /// by a helper took them away from the owner. Rows from before have only
  /// [isRead], which then means everybody.
  final List<String> readBy;
  final String entityType;
  final String entityId;
  final DateTime timestamp;

  /// How loud this alert is. Rows written before severity existed decode as
  /// [AlertSeverity.info], which is the safe default — it never escalates an
  /// old row into a tray notification.
  final AlertSeverity severity;

  AppNotificationModel({
    required this.id,
    required this.type,
    required this.title,
    this.message = '',
    this.isRead = false,
    this.readBy = const [],
    this.entityType = '',
    this.entityId = '',
    required this.timestamp,
    this.severity = AlertSeverity.info,
  });

  factory AppNotificationModel.fromMap(Map<String, dynamic> map, String docId) {
    return AppNotificationModel(
      id: docId,
      type: safeString(map['type']),
      title: safeString(map['title']),
      message: safeString(map['message']),
      isRead: safeBool(map['isRead']),
      readBy: [
        if (map['readBy'] case final List<dynamic> ids)
          for (final id in ids) '$id',
      ],
      entityType: safeString(map['entityType']),
      entityId: safeString(map['entityId']),
      timestamp: safeTimestamp(map['timestamp']),
      severity: parseSeverity(safeString(map['severity'])),
    );
  }

  /// Decodes the stored severity name, tolerating absent or unknown values.
  static AlertSeverity parseSeverity(String raw) => switch (raw) {
    'critical' => AlertSeverity.critical,
    'warning' => AlertSeverity.warning,
    _ => AlertSeverity.info,
  };

  /// The same alert as [userId] sees it.
  AppNotificationModel seenBy(String userId) =>
      !isRead && readBy.contains(userId) ? copyWith(isRead: true) : this;

  Map<String, dynamic> toMap() => {
    'type': type,
    'title': title,
    'message': message,
    'isRead': isRead,
    'entityType': entityType,
    'entityId': entityId,
    'severity': severity.name,
    'timestamp': Timestamp.fromDate(timestamp),
  };

  AppNotificationModel copyWith({
    String? id,
    String? type,
    String? title,
    String? message,
    bool? isRead,
    String? entityType,
    String? entityId,
    DateTime? timestamp,
    AlertSeverity? severity,
  }) {
    return AppNotificationModel(
      id: id ?? this.id,
      type: type ?? this.type,
      title: title ?? this.title,
      message: message ?? this.message,
      isRead: isRead ?? this.isRead,
      readBy: readBy,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      timestamp: timestamp ?? this.timestamp,
      severity: severity ?? this.severity,
    );
  }
}
