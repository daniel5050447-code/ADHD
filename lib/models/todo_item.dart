import 'package:cloud_firestore/cloud_firestore.dart';

class TodoItem {
  final String id;
  String title;
  String time;
  int? durationMin;
  int? order;
  int priority;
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
    this.durationMin,
    this.order,
    this.priority = 1,
    this.isDone = false,
    this.isSubdivided = false,
    this.parentId,
    DateTime? createdAt,
    DateTime? scheduledDate,
  })  : createdAt = createdAt ?? DateTime.now(),
        scheduledDate = scheduledDate ?? createdAt ?? DateTime.now();

  factory TodoItem.fromFirestore(String docId, Map<String, dynamic> data) {
    final createdAt = (data['created_at'] as Timestamp?)?.toDate();
    final scheduledDate =
        (data['date'] as Timestamp?)?.toDate() ?? createdAt;
    return TodoItem(
      id: docId,
      title: data['title'] ?? '',
      time: data['time'] as String? ?? '',
      durationMin: (data['duration_min'] as num?)?.toInt(),
      order: (data['order'] as num?)?.toInt(),
      priority: (data['priority'] as num?)?.toInt() ?? 1,
      isDone: data['is_completed'] ?? false,
      isSubdivided: data['is_subdivided'] ?? false,
      parentId: data['parent_id'] as String?,
      createdAt: createdAt,
      scheduledDate: scheduledDate,
    );
  }
}
