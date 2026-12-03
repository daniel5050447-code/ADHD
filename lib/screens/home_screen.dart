import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/todo_item.dart';
import '../models/calendar_event.dart';
import '../models/screening.dart';
import '../models/story_item.dart';
import '../services/screening_service.dart';
import '../services/storage_service.dart';
import 'fraud_check_screen.dart';
import 'settings_screen.dart';
import 'calendar_screen.dart';
import 'main_shell.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ImagePicker _picker = ImagePicker();
  final _firestore = FirebaseFirestore.instance;
  List<TodoItem> _todos = [];
  List<CalendarEvent> _events = [];
  List<StoryItem> _stories = [];
  String _name = '집중합시다';
  String? _userId;
  StreamSubscription? _todosSub;
  StreamSubscription? _eventsSub;
  StreamSubscription? _storiesSub;
  StreamSubscription<UserPrefs>? _prefsSub;
  UserPrefs _prefs = const UserPrefs();

  final List<String> _storyEmojis = const ['🐱', '📘', '🌸', '☕', '⭐', '📝', '🍀', '🔥', '💻', '🎵'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _todosSub?.cancel();
    _eventsSub?.cancel();
    _storiesSub?.cancel();
    _prefsSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final name = await StorageService.getString('profile_name') ?? '집중합시다';
    final id = await StorageService.getString('user_login_id');
    final userId = (id?.isNotEmpty == true) ? id! : 'guest';

    if (!mounted) return;
    setState(() {
      _userId = userId;
      _name = name;
    });

    _todosSub?.cancel();
    _todosSub = _firestore
        .collection('users')
        .doc(userId)
        .collection('tasks')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final list = snapshot.docs
          .map((d) => TodoItem.fromFirestore(d.id, d.data()))
          .toList();
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      setState(() => _todos = list);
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

    _storiesSub?.cancel();
    _storiesSub = _firestore
        .collection('users')
        .doc(userId)
        .collection('stories')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      final list = snapshot.docs
          .map((d) => StoryItem.fromFirestore(d.id, d.data()))
          .toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      setState(() => _stories = list);
    });

    _prefsSub?.cancel();
    _prefsSub = ScreeningService.watchPrefs(userId).listen(
      (p) { if (mounted) setState(() => _prefs = p); },
      onError: (e) => debugPrint('[Prefs] 리스너 오류: $e'),
    );
  }

  // 맞춤 설정에 따라 계약서 검사 바로가기. 'pinned'면 맨 위에 두고 쓰는 법까지 알려준다.
  Widget _contractShortcut(bool dark, {required bool pinned}) {
    return _card(
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FraudCheckScreen())),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(color: Color(0xFFEDE9FF), shape: BoxShape.circle),
              child: const Center(child: Text('🕵️', style: TextStyle(fontSize: 22))),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('계약서 사기 검사',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold,
                        color: dark ? Colors.white : const Color(0xFF2D2A24))),
                const SizedBox(height: 3),
                Text(
                  pinned
                      ? '서명하기 전에 계약서 사진이나 글을 넣어 보세요. 불리한 조항을 찾아 쉽게 알려 드려요.'
                      : '서명 전에 불리한 조항이 있는지 확인해요',
                  style: TextStyle(fontSize: 12.5, height: 1.45,
                      color: dark ? Colors.white60 : const Color(0xFF8A8078)),
                ),
              ]),
            ),
            const Icon(Icons.chevron_right, color: Color(0xFF8B7CF6)),
          ]),
        ),
      ),
    );
  }

  void _openAddStoryDialog() {
    final title = TextEditingController();
    String selectedEmoji = '🌸';
    String imagePath = '';

    showDialog(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('스토리 추가'),
            content: SizedBox(
              width: 330,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    GestureDetector(
                      onTap: () async {
                        final picked = await _picker.pickImage(source: ImageSource.gallery, imageQuality: 85);
                        if (picked == null) return;
                        setDialogState(() => imagePath = picked.path);
                      },
                      child: Container(
                        width: 160,
                        height: 160,
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8DDFF),
                          borderRadius: BorderRadius.circular(26),
                          border: Border.all(color: const Color(0xFF8B7CF6), width: 2),
                        ),
                        child: imagePath.isNotEmpty && File(imagePath).existsSync()
                            ? Image.file(File(imagePath), fit: BoxFit.cover)
                            : const Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_photo_alternate, size: 44),
                                  SizedBox(height: 8),
                                  Text('사진 업로드'),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: title,
                      decoration: const InputDecoration(hintText: '스토리 이름', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 135,
                      child: GridView.count(
                        crossAxisCount: 5,
                        children: _storyEmojis.map((emoji) {
                          return GestureDetector(
                            onTap: () => setDialogState(() => selectedEmoji = emoji),
                            child: Container(
                              margin: const EdgeInsets.all(6),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: selectedEmoji == emoji ? const Color(0xFF8B7CF6) : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                              child: Text(emoji, style: const TextStyle(fontSize: 27)),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
              TextButton(
                onPressed: () async {
                  final t = title.text.trim().isEmpty ? selectedEmoji : title.text.trim();
                  String uploadedUrl = '';
                  if (imagePath.isNotEmpty) {
                    try {
                      final bytes = await File(imagePath).readAsBytes();
                      uploadedUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('이미지 처리 실패: $e')),
                        );
                      }
                    }
                  }
                  await _firestore
                      .collection('users')
                      .doc(_userId)
                      .collection('stories')
                      .add({
                    'emoji': selectedEmoji,
                    'title': t,
                    'image_url': uploadedUrl,
                    'created_at': FieldValue.serverTimestamp(),
                  });
                  if (!mounted) return;
                  Navigator.pop(context);
                },
                child: const Text('추가'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _openStoryViewer(StoryItem story) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => StoryViewerScreen(story: story)));
  }

  void _confirmDeleteStory(StoryItem story) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('삭제하시겠습니까'),
        content: Text('${story.title} 스토리를 삭제할까요?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('아니요')),
          TextButton(
            onPressed: () async {
              await _firestore
                  .collection('users')
                  .doc(_userId)
                  .collection('stories')
                  .doc(story.id)
                  .delete();
              if (!mounted) return;
              Navigator.pop(context);
            },
            child: const Text('예'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteTodo(String docId, List<TodoItem> children) async {
    if (_userId == null) return;
    final tasksCol = _firestore.collection('users').doc(_userId).collection('tasks');
    final batch = _firestore.batch();
    batch.delete(tasksCol.doc(docId));
    for (final c in children) {
      batch.delete(tasksCol.doc(c.id));
    }
    await batch.commit();
  }

  Future<void> _deleteImportantOne() async {
    if (_userId == null) return;
    // 이미 세분화된 할 일은 백엔드가 건너뛰므로 처음부터 후보에서 뺀다.
    final sorted = _todos
        .where((e) => !e.isDone && e.parentId == null && !e.isSubdivided)
        .toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));
    if (sorted.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('새로 세분화할 할 일이 없어요')),
      );
      return;
    }
    final top = sorted.first;

    await _firestore.collection('user_queries').add({
      'query': "'${top.title}' 일정을 잘게 세분화해줘",
      'uid': _userId,
      'target_task_id': top.id,
      'minute_interval': _prefs.unitMinutes, // 맞춤 설정의 세분화 단위
      'created_at': FieldValue.serverTimestamp(),
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("'${top.title}' 세분화를 핑이에게 맡겼어요!")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final textColor = dark ? Colors.white : Colors.black87;

    return Scaffold(
      floatingActionButton: FloatingActionButton(
        onPressed: _openAddStoryDialog,
        backgroundColor: const Color(0xFF8B7CF6),
        elevation: 4,
        child: const Icon(Icons.add, size: 28, color: Colors.white),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 110),
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFF8B7CF6), Color(0xFFE040FB)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    child: const Center(child: Text('🐣', style: TextStyle(fontSize: 24))),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('안녕하세요 👋', style: TextStyle(fontSize: 12, color: dark ? Colors.white54 : Colors.black45)),
                        Text(_name, overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: textColor, letterSpacing: -0.3)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.settings_outlined, color: textColor, size: 26),
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen()));
                      final name = await StorageService.getString('profile_name') ?? '집중합시다';
                      if (mounted) setState(() => _name = name);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEDE9FF), Color(0xFFFCE4EC)],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text('조금 느려도 앞으로 가는 중이에요 ✨', style: TextStyle(fontSize: 13, color: Color(0xFF8B7CF6), fontWeight: FontWeight.w600)),
              ),
              const SizedBox(height: 26),
              if (_prefs.contractShortcut == 'pinned') ...[
                _contractShortcut(dark, pinned: true),
                const SizedBox(height: 16),
              ],
              if (_stories.isNotEmpty) ...[
                _storyRow(),
                const SizedBox(height: 24),
              ],
              _progressCard(dark),
              const SizedBox(height: 16),
              if (_prefs.contractShortcut == 'home') ...[
                _contractShortcut(dark, pinned: false),
                const SizedBox(height: 16),
              ],
              _weekScheduleCard(textColor, dark),
              const SizedBox(height: 26),
              _rememberHeader(textColor),
              const SizedBox(height: 12),
              _rememberList(textColor, dark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progressCard(bool dark) {
    final topLevel = _todos.where((t) => t.parentId == null).toList();
    final total = topLevel.length;
    final done = topLevel.where((t) => t.isDone).length;
    final ratio = total == 0 ? 0.0 : done / total;

    String message;
    if (total == 0) {
      message = '오늘 할 일을 추가해봐요 😊';
    } else if (done == total) {
      message = '모두 완료! 오늘 정말 잘했어요 🎉';
    } else if (ratio >= 0.5) {
      message = '절반 이상 해냈어요! 조금만 더 💪';
    } else {
      message = '한 걸음씩, 할 수 있어요 ✨';
    }

    return _card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('오늘의 진행률',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: dark ? Colors.white54 : Colors.black45)),
              const Spacer(),
              Text(
                total == 0 ? '-' : '$done / $total',
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF8B7CF6)),
              ),
            ]),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: dark ? const Color(0xFF3A3632) : const Color(0xFFEDE9FF),
                valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFF8B7CF6)),
              ),
            ),
            const SizedBox(height: 10),
            Text(message,
                style: TextStyle(
                    fontSize: 13,
                    color: dark ? Colors.white60 : const Color(0xFF8A8078))),
          ],
        ),
      ),
    );
  }

  Widget _storyRow() {
    return SizedBox(
      height: 92,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _stories.length,
        separatorBuilder: (_, __) => const SizedBox(width: 17),
        itemBuilder: (context, i) {
          final story = _stories[i];
          return GestureDetector(
            onTap: () => _openStoryViewer(story),
            onLongPress: () => _confirmDeleteStory(story),
            child: _storyCircle(story.emoji, imageUrl: story.imageUrl),
          );
        },
      ),
    );
  }

  Widget _storyCircle(String text, {bool isAdd = false, String imageUrl = ''}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = dark ? const Color(0xFF1C1917) : Colors.white;

    Widget inner;
    if (imageUrl.isNotEmpty) {
      if (imageUrl.startsWith('data:')) {
        try {
          final b64 = imageUrl.split(',').last;
          final bytes = base64Decode(b64);
          inner = Image.memory(bytes, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
        } catch (_) {
          inner = Text(text, style: const TextStyle(fontSize: 31));
        }
      } else {
        inner = Image.network(imageUrl, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
      }
    } else {
      inner = Text(text, style: TextStyle(fontSize: isAdd ? 34 : 31, color: Colors.black87));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 84,
          height: 84,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: isAdd
                ? const LinearGradient(colors: [Color(0xFFD0C8FA), Color(0xFFD0C8FA)])
                : const LinearGradient(
                    colors: [Color(0xFF8B7CF6), Color(0xFFE040FB), Color(0xFFFF6B6B), Color(0xFFFFB347)],
                    begin: Alignment.bottomLeft,
                    end: Alignment.topRight,
                  ),
          ),
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(shape: BoxShape.circle, color: bgColor),
            child: ClipOval(
              child: Container(
                color: isAdd ? const Color(0xFFEDE9FF) : null,
                alignment: Alignment.center,
                child: inner,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _weekScheduleCard(Color textColor, bool dark) {
    final now = DateTime.now();
    final start = now.subtract(Duration(days: now.weekday % 7));
    final days = List.generate(7, (i) => start.add(Duration(days: i)));

    return GestureDetector(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CalendarScreen())),
      child: _card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Text('금주 일정표', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: dark ? Colors.white70 : Colors.black54)),
                const SizedBox(width: 22),
                Text('${now.month}월', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: dark ? Colors.white70 : Colors.black54)),
              ]),
              const SizedBox(height: 16),
              SizedBox(
                height: 160,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: days.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final d = days[i];
                    final isToday = d.year == now.year && d.month == now.month && d.day == now.day;
                    final dayEvents = _events.where((e) => e.date.year == d.year && e.date.month == d.month && e.date.day == d.day).toList();
                    // 캘린더 화면과 동일한 기준: 부모 없는(세분화 자식이 아닌) 최상위 할 일만,
                    // scheduledDate(= date, 없으면 created_at)로 그 날짜에 속하는지 판단한다.
                    final dayTasks = _todos.where((t) =>
                        t.parentId == null &&
                        t.scheduledDate.year == d.year &&
                        t.scheduledDate.month == d.month &&
                        t.scheduledDate.day == d.day).toList();
                    final dayItems = [
                      ...dayEvents.map((e) => (emoji: e.emoji, title: e.title)),
                      ...dayTasks.map((t) => (emoji: '📝', title: t.title)),
                    ];
                    final dayLabel = '${d.day} ${['월', '화', '수', '목', '금', '토', '일'][d.weekday - 1]}';
                    final dayTextColor = isToday ? const Color(0xFF8B7CF6) : textColor;
                    return Container(
                      width: 126,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: dark ? const Color(0xFF2C2824) : const Color(0xFFFFF8F6), borderRadius: BorderRadius.circular(24)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          isToday
                              ? Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEDE9FF),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(dayLabel, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: dayTextColor)),
                                )
                              : Text(dayLabel, style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900, color: dayTextColor)),
                          const SizedBox(height: 12),
                          ...dayItems.take(1).map((item) => Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                decoration: BoxDecoration(color: dark ? const Color(0xFF2F2F2F) : const Color(0xFFF0EAFF), borderRadius: BorderRadius.circular(13)),
                                child: Text('${item.emoji} ${item.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: textColor, fontSize: 12, fontWeight: FontWeight.w700)),
                              )),
                          if (dayItems.length > 1)
                            Text('+${dayItems.length - 1}개 더',
                                style: TextStyle(color: textColor.withOpacity(0.6), fontSize: 11)),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _rememberHeader(Color textColor) {
    return Row(
      children: [
        Expanded(child: Text('잊지마세요', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: textColor))),
        TextButton(onPressed: _deleteImportantOne, child: const Text('AI에게 맡기기')),
        TextButton(onPressed: () => MainShellController.switchTab(1), child: const Text('할 일로 이동')),
      ],
    );
  }

  Widget _rememberList(Color textColor, bool dark) {
    final childrenMap = <String, List<TodoItem>>{};
    for (final t in _todos) {
      if (t.parentId != null) {
        childrenMap.putIfAbsent(t.parentId!, () => []).add(t);
      }
    }
    final visible = _todos
        .where((e) => !e.isDone && e.parentId == null)
        .toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));
    if (visible.isEmpty) {
      return _card(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Text('🌿', style: TextStyle(fontSize: 40)),
            const SizedBox(height: 10),
            Text('오늘은 아직 비어있어요\n핑이에게 일정을 맡겨볼까요? 😊',
              textAlign: TextAlign.center,
              style: TextStyle(color: dark ? Colors.white70 : const Color(0xFF8A8078), fontSize: 15, height: 1.7)),
          ],
        ),
      ));
    }
    return Column(
      children: visible.take(4).map((todo) {
        final children = childrenMap[todo.id] ?? [];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          child: _todoCard(todo, children, textColor, dark),
        );
      }).toList(),
    );
  }

  void _openSubtaskSheet(TodoItem todo, List<TodoItem> children) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (context, setSheetState) {
          final doneCount = children.where((c) => c.isDone).length;
          final sorted = [...children]
            ..sort((a, b) {
              if (a.order != null && b.order != null) return a.order!.compareTo(b.order!);
              return a.createdAt.compareTo(b.createdAt);
            });
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 36),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Icon(Icons.push_pin, color: Color(0xFF8B7CF6)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(todo.title,
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
                  ),
                  Text('$doneCount / ${children.length}',
                      style: const TextStyle(color: Color(0xFF8B7CF6), fontWeight: FontWeight.bold)),
                ]),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: children.isEmpty ? 0 : doneCount / children.length,
                  backgroundColor: const Color(0xFFE8DDFF),
                  color: const Color(0xFF8B7CF6),
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(10),
                ),
                const SizedBox(height: 16),
                ...sorted.map((sub) {
                  return CheckboxListTile(
                    value: sub.isDone,
                    activeColor: const Color(0xFF8B7CF6),
                    title: Text(
                      sub.title,
                      style: TextStyle(
                        decoration: sub.isDone ? TextDecoration.lineThrough : null,
                        color: sub.isDone ? Colors.grey : null,
                      ),
                    ),
                    subtitle: sub.durationMin != null
                        ? Text('${sub.durationMin}분',
                            style: const TextStyle(fontSize: 12, color: Colors.grey))
                        : (sub.time.isNotEmpty
                            ? Text(sub.time,
                                style: const TextStyle(fontSize: 12, color: Colors.grey))
                            : null),
                    onChanged: (val) async {
                      final newVal = val ?? false;
                      final tasksCol = _firestore
                          .collection('users')
                          .doc(_userId)
                          .collection('tasks');
                      await tasksCol.doc(sub.id).update({'is_completed': newVal});
                      setSheetState(() => sub.isDone = newVal);
                      // 할 일 탭·캘린더와 같이, 하위 단계가 전부 끝나면 원본도 완료로 맞춘다.
                      final allDone = children.every((c) => c.isDone);
                      await tasksCol.doc(todo.id).update({'is_completed': allDone});
                    },
                  );
                }),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _todoCard(TodoItem todo, List<TodoItem> children, Color textColor, bool dark) {
    final doneCount = children.where((c) => c.isDone).length;
    final hasChildren = todo.isSubdivided && children.isNotEmpty;
    final subtitle = hasChildren ? '$doneCount / ${children.length} 완료' : '중요도 ${todo.priority}';
    final priorityColor = todo.priority >= 3
        ? const Color(0xFFFF6B6B)
        : todo.priority == 2
            ? const Color(0xFFFFB347)
            : const Color(0xFF8B7CF6);

    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2C2824) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: dark ? [] : [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: hasChildren ? () => _openSubtaskSheet(todo, children) : null,
        child: Row(
          children: [
            Container(
              width: 5,
              height: 72,
              decoration: BoxDecoration(
                color: priorityColor,
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(20)),
              ),
            ),
            const SizedBox(width: 14),
            const Icon(Icons.push_pin, size: 22, color: Color(0xFF8B7CF6)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(todo.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textColor, fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 3),
                  Text(subtitle, style: TextStyle(color: dark ? Colors.white54 : Colors.black45, fontSize: 12)),
                ],
              ),
            ),
            if (hasChildren)
              const Icon(Icons.chevron_right, color: Color(0xFF8B7CF6), size: 20),
            IconButton(
              icon: Icon(Icons.delete_outline, size: 22, color: dark ? Colors.white38 : Colors.black26),
              onPressed: () => _deleteTodo(todo.id, children),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2C2824) : const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(24),
        boxShadow: dark ? [] : [BoxShadow(color: const Color(0x14A78BFA), blurRadius: 20, spreadRadius: 0, offset: const Offset(0, 4))],
      ),
      child: child,
    );
  }
}

class StoryViewerScreen extends StatelessWidget {
  final StoryItem story;
  const StoryViewerScreen({super.key, required this.story});

  @override
  Widget build(BuildContext context) {
    final hasImage = story.imageUrl.isNotEmpty;

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => Navigator.pop(context),
        child: Stack(
          children: [
            Positioned.fill(
              child: hasImage
                  ? Image.network(story.imageUrl, fit: BoxFit.cover)
                  : Center(child: Text(story.emoji, style: const TextStyle(fontSize: 90))),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    Expanded(child: Text(story.title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold))),
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
