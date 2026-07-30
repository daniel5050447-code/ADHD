import 'package:cloud_firestore/cloud_firestore.dart';

class TodoItem {
  final String id;
  String title;
  String time;
  int priority;
  int splitCount;
  bool isDone;
  bool isSubdivided;
  String? parentId;
  final DateTime createdAt;

  /// 이 할 일이 배정된 날짜(자정 기준). Firestore의 `date` 필드에서 오며,
  /// 없으면 `created_at`으로, 그것도 없으면 생성 시각으로 폴백한다.
  final DateTime scheduledDate;

  TodoItem({
    required this.id,
    required this.title,
    this.time = '',
    this.priority = 1,
    this.splitCount = 1,
    this.isDone = false,
    this.isSubdivided = false,
    this.parentId,
    DateTime? createdAt,
    DateTime? scheduledDate,
  })  : createdAt = createdAt ?? DateTime.now(),
        scheduledDate = scheduledDate ?? createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'priority': priority,
        'splitCount': splitCount,
        'isDone': isDone,
        'isSubdivided': isSubdivided,
        'parentId': parentId,
        'createdAt': createdAt.toIso8601String(),
      };

  factory TodoItem.fromJson(Map<String, dynamic> json) => TodoItem(
        id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
        title: json['title'] ?? '',
        priority: json['priority'] ?? 1,
        splitCount: json['splitCount'] ?? 1,
        isDone: json['isDone'] ?? false,
        isSubdivided: json['isSubdivided'] ?? false,
        parentId: json['parentId'] as String?,
        createdAt: DateTime.tryParse(json['createdAt'] ?? '') ?? DateTime.now(),
      );

  factory TodoItem.fromFirestore(String docId, Map<String, dynamic> data) {
    final createdAt = (data['created_at'] as Timestamp?)?.toDate();
    final scheduledDate =
        (data['date'] as Timestamp?)?.toDate() ?? createdAt;
    return TodoItem(
      id: docId,
      title: data['title'] ?? '',
      time: data['time'] as String? ?? '',
      priority: (data['priority'] as num?)?.toInt() ?? 1,
      isDone: data['is_completed'] ?? false,
      splitCount: (data['split_count'] as num?)?.toInt() ?? 1,
      isSubdivided: data['is_subdivided'] ?? false,
      parentId: data['parent_id'] as String?,
      createdAt: createdAt,
      scheduledDate: scheduledDate,
    );
  }
}
