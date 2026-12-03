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
  final Set<String> _expandedGroups = {};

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

  List<Map<String, dynamic>> _childrenOf(String parentId) {
    return _tasks.where((t) => t['parent_id'] == parentId).toList();
  }

  Future<void> _deleteTaskWithChildren(
      String parentId, List<Map<String, dynamic>> children) async {
    if (_userId == null) return;
    final tasksCol = _firestore.collection('users').doc(_userId).collection('tasks');
    final batch = _firestore.batch();
    batch.delete(tasksCol.doc(parentId));
    for (final c in children) {
      batch.delete(tasksCol.doc(c['id'] as String));
    }
    await batch.commit();
  }

  Future<void> _toggleChildTask(String childId, bool current, String parentId,
      List<Map<String, dynamic>> children) async {
    if (_userId == null) return;
    final tasksCol = _firestore.collection('users').doc(_userId).collection('tasks');
    final newState = !current;
    await tasksCol.doc(childId).update({'is_completed': newState});
    final allDone = children.every(
        (c) => c['id'] == childId ? newState : (c['is_completed'] == true));
    await tasksCol.doc(parentId).update({'is_completed': allDone});
  }

  // 세분화된 할 일은 todo 화면과 같은 완료 배지 + 펼치기 카드로, 아니면 기존 평범한 카드로.
  Widget _taskEntry(Map<String, dynamic> t) {
    final taskId = t['id'] as String;
    final isSubdivided = t['is_subdivided'] == true;
    final children = _childrenOf(taskId);

    if (isSubdivided && children.isNotEmpty) {
      final doneCount = children.where((c) => c['is_completed'] == true).length;
      final allDone = doneCount == children.length;
      final isExpanded = _expandedGroups.contains(taskId);

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF3EEFF),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() {
                  if (isExpanded) {
                    _expandedGroups.remove(taskId);
                  } else {
                    _expandedGroups.add(taskId);
                  }
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Row(children: [
                    const Text('📌', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        t['title'] ?? '',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFF2D2A24),
                          decoration: allDone ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: allDone ? const Color(0xFFE8F5E9) : Colors.white,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '$doneCount / ${children.length} 완료',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: allDone ? const Color(0xFF43A047) : const Color(0xFF8B7CF6),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: isExpanded ? 0.25 : 0,
                      duration: const Duration(milliseconds: 250),
                      child: const Icon(Icons.chevron_right, color: Color(0xFF8A8078)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Color(0xFF8A8078)),
                      onPressed: () => _deleteTaskWithChildren(taskId, children),
                    ),
                  ]),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeInOut,
                child: isExpanded
                    ? Column(
                        children: [
                          const Divider(height: 1, indent: 16, endIndent: 16),
                          ...children.map((c) => CheckboxListTile(
                                value: c['is_completed'] == true,
                                onChanged: (_) => _toggleChildTask(
                                    c['id'] as String,
                                    c['is_completed'] == true,
                                    taskId,
                                    children),
                                title: Text(
                                  c['title'] ?? '',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: const Color(0xFF2D2A24),
                                    decoration: c['is_completed'] == true
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                                dense: true,
                                activeColor: const Color(0xFF8B7CF6),
                              )),
                          const SizedBox(height: 6),
                        ],
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }

    // 세분화되지 않은 일반 할 일 (기존 그대로)
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      child: Card(
        color: const Color(0xFFF3EEFF),
        child: ListTile(
          leading: const Text('📌', style: TextStyle(fontSize: 24)),
          title: Text(
            t['title'] ?? '',
            style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF2D2A24)),
          ),
          subtitle: Text(
            '${t['time']?.isNotEmpty == true ? t['time'] : '시간 미정'}  ·  중요도 ${t['priority'] ?? 1}',
            style: const TextStyle(fontSize: 12, color: Color(0xFF8A8078)),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (t['is_completed'] == true)
                const Icon(Icons.check_circle, color: Color(0xFF8B7CF6), size: 20),
              IconButton(
                icon: const Icon(Icons.delete_outline, color: Color(0xFF8A8078)),
                onPressed: () => _deleteTask(taskId),
              ),
            ],
          ),
        ),
      ),
    );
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
              ...selectedTasks.map(_taskEntry),
            ],
          ],
        ),
      ),
    );
  }
}
