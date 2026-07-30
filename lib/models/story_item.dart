import 'package:cloud_firestore/cloud_firestore.dart';

class StoryItem {
  final String id;
  String emoji;
  String title;
  String imageUrl;
  DateTime createdAt;

  StoryItem({
    required this.id,
    required this.emoji,
    required this.title,
    this.imageUrl = '',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory StoryItem.fromFirestore(String docId, Map<String, dynamic> data) =>
      StoryItem(
        id: docId,
        emoji: data['emoji'] ?? '🌸',
        title: data['title'] ?? '',
        imageUrl: data['image_url'] ?? '',
        createdAt: (data['created_at'] as Timestamp?)?.toDate() ?? DateTime.now(),
      );
}
