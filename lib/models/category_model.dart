import 'package:cloud_firestore/cloud_firestore.dart';
import '../utils/parse_helpers.dart';
import '../utils/place_names.dart';
import '../utils/racks.dart';

class CategoryModel {
  final String id;
  final String name;
  final String description;

  /// The big category this small one is part of: "Cream" in "Biscuits". Empty
  /// for a category of its own. Never more than these two levels, see
  /// `CategoryTree`, which also knows what an app from before this field did.
  final String parentId;

  /// On which rack it stands, by place: `{'Shop': 'A3'}`.
  Map<String, String> get racks => PlaceNames.now.racks(_racks);
  final Map<String, String> _racks;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String createdBy;
  final String createdByName;
  final String updatedBy;
  final String updatedByName;

  CategoryModel({
    required this.id,
    required this.name,
    this.description = '',
    this.parentId = '',
    Map<String, String> racks = const {},
    required this.createdAt,
    DateTime? updatedAt,
    this.createdBy = '',
    this.createdByName = '',
    this.updatedBy = '',
    this.updatedByName = '',
  }) : updatedAt = updatedAt ?? createdAt,
       _racks = racks;

  factory CategoryModel.fromMap(Map<String, dynamic> map, String docId) {
    final created = safeTimestamp(map['createdAt']);
    final updated = safeTimestamp(map['updatedAt'], created);
    return CategoryModel(
      id: docId,
      name: safeString(map['name']),
      description: safeString(map['description']),
      parentId: safeString(map['parentId']),
      racks: racksFrom(map['racks']),
      createdAt: created,
      updatedAt: updated,
      createdBy: safeString(map['createdBy']),
      createdByName: safeString(map['createdByName']),
      updatedBy: safeString(map['updatedBy']),
      updatedByName: safeString(map['updatedByName']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'description': description,
      if (parentId.isNotEmpty) 'parentId': parentId,
      if (racks.isNotEmpty) 'racks': racks,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
      'createdBy': createdBy,
      'createdByName': createdByName,
      'updatedBy': updatedBy,
      'updatedByName': updatedByName,
    };
  }

  CategoryModel copyWith({
    String? id,
    String? name,
    String? description,
    String? parentId,
    Map<String, String>? racks,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? createdBy,
    String? createdByName,
    String? updatedBy,
    String? updatedByName,
  }) {
    return CategoryModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      parentId: parentId ?? this.parentId,
      racks: racks ?? this.racks,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedByName: updatedByName ?? this.updatedByName,
    );
  }

  @override
  String toString() => name;
}
