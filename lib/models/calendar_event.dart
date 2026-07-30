import 'package:cloud_firestore/cloud_firestore.dart';

class CalendarEvent {
  final String id;
  final DateTime date;
  final String title;
  final String emoji;

  CalendarEvent({
    required this.id,
    required this.date,
    required this.title,
    this.emoji = '🌸',
  });

  factory CalendarEvent.fromFirestore(String docId, Map<String, dynamic> data) =>
      CalendarEvent(
        id: docId,
        date: (data['date'] as Timestamp?)?.toDate() ?? DateTime.now(),
        title: data['title'] ?? '',
        emoji: data['emoji'] ?? '🌸',
      );
}
