import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import '../models/calendar_event.dart';
import '../services/storage_service.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  final _firestore = FirebaseFirestore.instance;
  DateTime _focused = DateTime.now();
  DateTime _selected = DateTime.now();
  List<CalendarEvent> _events = [];
  List<Map<String, dynamic>> _tasks = [];
  StreamSubscription? _tasksSub;
  StreamSubscription? _eventsSub;
  String? _userId;
  String _emoji = '🌸';

  final List<String> _emojis = const [
    '❤️', '💔', '🍀', '🌸', '🔥', '💦', '✌️', '👌', '👍', '👎',
    '🎉', '🎂', '🎁', '💊', '🍓', '👀', '☕', '🍞', '🍚', '🍗',
    '🍺', '🌙', '⭐', '📚', '📝', '💻', '🏃', '🧹', '🚌', '🏥',
    '🎵', '🐱', '🐶', '🌊', '🌳', '🍎', '🥕', '🌽', '🍰', '😊',
    '😎', '😭', '😴', '😡', '🥰', '🤔', '✅', '❗', '📌', '🧠',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tasksSub?.cancel();
    _eventsSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final id = await StorageService.getString('user_login_id');
    final userId = (id?.isNotEmpty == true) ? id! : 'guest';

    if (!mounted) return;
    setState(() => _userId = userId);

    _tasksSub?.cancel();
    _tasksSub = _firestore
        .collection('users')
        .doc(userId)
        .collection('tasks')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final list = snapshot.docs.map((d) {
        final data = Map<String, dynamic>.from(d.data());
        data['id'] = d.id;
        return data;
      }).toList();
      list.sort((a, b) {
        final aTime = a['created_at'];
        final bTime = b['created_at'];
        if (aTime == null || bTime == null) return 0;
        return (aTime as Timestamp).compareTo(bTime as Timestamp);
      });
      setState(() => _tasks = list);
    });

    _eventsSub?.cancel();
    _eventsSub = _firestore
        .collection('users')
        .doc(userId)
        .collection('calendar_events')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final list = snapshot.docs
          .map((d) => CalendarEvent.fromFirestore(d.id, d.data()))
          .toList();
      setState(() => _events = list);
    });
  }

  List<CalendarEvent> _eventsFor(DateTime day) {
    return _events.where((e) =>
        e.date.year == day.year &&
        e.date.month == day.month &&
        e.date.day == day.day).toList();
  }

  List<Map<String, dynamic>> _tasksFor(DateTime day) {
    return _tasks.where((t) {
      if (t['parent_id'] != null) return false;
      // date(배정 날짜)를 우선 쓰고, 없는 옛 문서는 created_at으로 폴백한다.
      final ts = (t['date'] as Timestamp?) ?? (t['created_at'] as Timestamp?);
      if (ts == null) return false;
      final dt = ts.toDate();
      return dt.year == day.year && dt.month == day.month && dt.day == day.day;
    }).toList();
  }

  List<Object> _allFor(DateTime day) {
    return [..._eventsFor(day), ..._tasksFor(day)];
  }

  void _openAddDialog() {
    final text = TextEditingController();
    String selectedEmoji = _emoji;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final bottom = MediaQuery.of(context).viewInsets.bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20, bottom + 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${_selected.month}월 ${_selected.day}일 일정 추가',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: text,
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: '일정 내용을 입력하세요',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 160,
                      child: GridView.count(
                        crossAxisCount: 5,
                        children: _emojis.map((e) {
                          return GestureDetector(
                            onTap: () => setSheetState(() => selectedEmoji = e),
                            child: Container(
                              margin: const EdgeInsets.all(5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: selectedEmoji == e ? const Color(0xFF8B7CF6) : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                              child: Text(e, style: const TextStyle(fontSize: 27)),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: () async {
                          final title = text.text.trim();
                          if (title.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('일정 내용을 입력해주세요')),
                            );
                            return;
                          }
                          await _firestore
                              .collection('users')
                              .doc(_userId)
                              .collection('calendar_events')
                              .add({
                            'date': Timestamp.fromDate(_selected),
                            'title': title,
                            'emoji': selectedEmoji,
                            'created_at': FieldValue.serverTimestamp(),
                          });
                          if (!mounted) return;
                          setState(() => _emoji = selectedEmoji);
                          if (Navigator.canPop(sheetContext)) Navigator.pop(sheetContext);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('일정을 추가했어요')),
                          );
                        },
                        child: const Text('추가'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _deleteTask(String taskId) async {
    if (_userId == null) return;
    await _firestore.collection('users').doc(_userId).collection('tasks').doc(taskId).delete();
  }

  @override
  Widget build(BuildContext context) {
    final selectedEvents = _eventsFor(_selected);
    final selectedTasks = _tasksFor(_selected);
    final hasAnything = selectedEvents.isNotEmpty || selectedTasks.isNotEmpty;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      appBar: AppBar(title: const Text('달력')),
      floatingActionButton: FloatingActionButton(
        onPressed: _openAddDialog,
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 90),
          children: [
            TableCalendar(
              firstDay: DateTime(2020, 1, 1),
              lastDay: DateTime(2035, 12, 31),
              focusedDay: _focused,
              selectedDayPredicate: (day) => isSameDay(day, _selected),
              onDaySelected: (selectedDay, focusedDay) {
                setState(() {
                  _selected = selectedDay;
                  _focused = focusedDay;
                });
              },
              eventLoader: _allFor,
              calendarFormat: CalendarFormat.month,
              availableCalendarFormats: const {CalendarFormat.month: '월'},
              daysOfWeekHeight: 34,
              daysOfWeekStyle: DaysOfWeekStyle(
                dowTextFormatter: (date, locale) =>
                    ['월', '화', '수', '목', '금', '토', '일'][date.weekday - 1],
                weekendStyle: const TextStyle(color: Colors.redAccent),
              ),
              headerStyle: HeaderStyle(
                titleCentered: true,
                formatButtonVisible: false,
                titleTextFormatter: (date, locale) => '${date.year}년 ${date.month}월',
                titleTextStyle: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              calendarStyle: const CalendarStyle(
                outsideDaysVisible: false,
                selectedDecoration: BoxDecoration(color: Color(0xFF8B7CF6), shape: BoxShape.circle),
                todayDecoration: BoxDecoration(color: Color(0xFFE8DDFF), shape: BoxShape.circle),
                todayTextStyle: TextStyle(color: Color(0xFF8B7CF6), fontWeight: FontWeight.bold),
                weekendTextStyle: TextStyle(color: Colors.redAccent),
                markerDecoration: BoxDecoration(color: Color(0xFF19B989), shape: BoxShape.circle),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_selected.month}월 ${_selected.day}일 일정',
                      style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: _openAddDialog,
                    icon: const Icon(Icons.add),
                    label: const Text('추가'),
                  ),
                ],
              ),
            ),
            if (!hasAnything)
              const Padding(
                padding: EdgeInsets.only(top: 90),
                child: Center(child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('🌿', style: TextStyle(fontSize: 40)),
                    SizedBox(height: 10),
                    Text('이 날은 여유로운 하루예요',
                      style: TextStyle(fontSize: 15, color: Color(0xFF9E9589), height: 1.6)),
                  ],
                )),
              )
            else ...[
              ...selectedEvents.map((e) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Card(
                  child: ListTile(
                    leading: Text(e.emoji, style: const TextStyle(fontSize: 28)),
                    title: Text(e.title),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _firestore
                          .collection('users')
                          .doc(_userId)
                          .collection('calendar_events')
                          .doc(e.id)
                          .delete(),
                    ),
                  ),
                ),
              )),
              ...selectedTasks.map((t) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
                child: Card(
                  color: const Color(0xFFF3EEFF),
                  child: ListTile(
                    leading: const Text('📌', style: TextStyle(fontSize: 24)),
                    title: Text(
                      t['title'] ?? '',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${t['time']?.isNotEmpty == true ? t['time'] : '시간 미정'}  ·  중요도 ${t['priority'] ?? 1}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (t['is_completed'] == true)
                          const Icon(Icons.check_circle, color: Color(0xFF8B7CF6), size: 20),
                        IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _deleteTask(t['id']),
                        ),
                      ],
                    ),
                  ),
                ),
              )),
            ],
          ],
        ),
      ),
    );
  }
}
