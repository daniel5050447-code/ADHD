import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../models/screening.dart';
import '../models/todo_item.dart';
import '../services/screening_service.dart';
import '../services/storage_service.dart';
import 'focus_timer_screen.dart';

class TodoScreen extends StatefulWidget {
  const TodoScreen({super.key});

  @override
  State<TodoScreen> createState() => _TodoScreenState();
}

class _TodoScreenState extends State<TodoScreen> {
  final _firestore = FirebaseFirestore.instance;
  final _title = TextEditingController();
  final _targetHours = TextEditingController();
  DateTime _selectedDate = DateUtils.dateOnly(DateTime.now());
  String? _userId;
  StreamSubscription? _pendingSub;
  List<QueryDocumentSnapshot> _pendingItems = [];
  final Set<String> _expandedGroups = {};
  final Set<String> _shownFailures = {};
  // 요청은 보냈지만 아직 제안(또는 실패) 문서가 안 온 할 일 — 그 사이 버튼을 또 누르면 중복 요청이 된다.
  final Set<String> _subdivideRequested = {};

  bool _hasPendingProposal(String taskId) =>
      _pendingItems.any((d) => (d.data() as Map)['original_task_id'] == taskId);

  StreamSubscription? _scheduleSub;
  QueryDocumentSnapshot? _pendingSchedule;

  // 맞춤 설정(검사 결과로 정해지고 설정 화면에서 바꿀 수 있음)
  UserPrefs _prefs = const UserPrefs();
  StreamSubscription<UserPrefs>? _prefsSub;

  @override
  void initState() {
    super.initState();
    _loadUserId();
  }

  @override
  void dispose() {
    _pendingSub?.cancel();
    _prefsSub?.cancel();
    _scheduleSub?.cancel();
    _autoTriggerTimer?.cancel();
    _targetHours.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _loadUserId() async {
    final id = await StorageService.getString('user_login_id');
    if (mounted) {
      setState(() => _userId = (id?.isNotEmpty == true) ? id : 'guest');
      _listenPending();
      _listenPendingSchedule();
      _prefsSub = ScreeningService.watchPrefs(_userId!).listen(
        (p) { if (mounted) setState(() => _prefs = p); },
        onError: (e) => debugPrint('[Prefs] 리스너 오류: $e'),
      );
    }
  }

  void _listenPendingSchedule() {
    if (_userId == null) return;
    _scheduleSub?.cancel();
    _scheduleSub = _firestore
        .collection('pending_schedules')
        .where('uid', isEqualTo: _userId)
        .snapshots()
        .listen(
      (snapshot) {
        if (!mounted) return;
        final today = DateUtils.dateOnly(DateTime.now());
        QueryDocumentSnapshot? match;
        for (final doc in snapshot.docs) {
          final data = doc.data();
          if (data['status'] != 'pending') continue;
          final ts = data['date'] as Timestamp?;
          if (ts == null) continue;
          if (DateUtils.dateOnly(ts.toDate()) == today) {
            match = doc;
            break;
          }
        }
        setState(() => _pendingSchedule = match);
      },
      onError: (e) => debugPrint('[AutoSchedule] ❌ 리스너 오류: $e'),
    );
  }

  void _listenPending() {
    if (_userId == null) return;
    _pendingSub?.cancel();
    debugPrint('[Pending] 리스너 시작 - uid: $_userId');
    _pendingSub = _firestore
        .collection('pending_subdivisions')
        .where('uid', isEqualTo: _userId)
        .snapshots()
        .listen(
      (snapshot) {
        debugPrint('[Pending] 스냅샷 수신 - 문서 수: ${snapshot.docs.length}');
        if (!mounted) return;
        // 백엔드가 세분화를 못 했을 때 남기는 실패 문서 → 한 번 안내하고 지운다.
        // (홈 화면에서 요청해도 이 탭은 IndexedStack으로 살아 있어서 여기서 받는다.)
        for (final doc in snapshot.docs) {
          final data = doc.data();
          if (data['status'] != 'failed' || !_shownFailures.add(doc.id)) continue;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text("'${data['original_title'] ?? ''}' 세분화를 못 했어요 — ${data['reason'] ?? ''}"),
          ));
          doc.reference.delete();
        }
        final pending = snapshot.docs.where((doc) {
          final status = doc.data()['status'];
          debugPrint('[Pending] 문서 id=${doc.id}, status=$status');
          return status == 'pending';
        }).toList();
        debugPrint('[Pending] pending 상태 문서: ${pending.length}개');
        final answered = snapshot.docs
            .map((d) => d.data()['original_task_id'])
            .whereType<String>()
            .toSet();
        setState(() {
          _pendingItems = pending;
          _subdivideRequested.removeAll(answered);
        });
      },
      onError: (e) {
        debugPrint('[Pending] ❌ 리스너 오류: $e');
        // Firestore 보안 규칙 문제일 가능성이 높음
        // Firebase 콘솔 > Firestore > 규칙 에서 pending_subdivisions 허용 필요
      },
    );
  }

  CollectionReference? get _tasksRef => _userId == null
      ? null
      : _firestore.collection('users').doc(_userId).collection('tasks');

  Future<void> _add() async {
    final title = _title.text.trim();
    if (title.isEmpty || _tasksRef == null) {
      if (title.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('할 일을 입력해주세요')),
        );
      }
      return;
    }
    final hoursText = _targetHours.text.trim();
    final targetHours =
        hoursText.isNotEmpty ? double.tryParse(hoursText) : null;
    await _tasksRef!.add({
      'title': title,
      'time': '',
      'priority': 1,
      'is_completed': false,
      'date': Timestamp.fromDate(_selectedDate),
      if (targetHours != null) 'target_hours': targetHours,
      'created_at': FieldValue.serverTimestamp(),
    });
    _title.clear();
    _targetHours.clear();
    _triggerAutoScheduleForNewTask();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null && mounted) {
      setState(() => _selectedDate = DateUtils.dateOnly(picked));
    }
  }

  String _formatSelectedDate() {
    final today = DateUtils.dateOnly(DateTime.now());
    final diff = _selectedDate.difference(today).inDays;
    if (diff == 0) return '오늘';
    if (diff == 1) return '내일';
    if (diff == -1) return '어제';
    return '${_selectedDate.year}.${_selectedDate.month}.${_selectedDate.day}';
  }

  Future<void> _toggle(String docId, bool current) async {
    await _tasksRef?.doc(docId).update({'is_completed': !current});
  }

  Future<void> _delete(String docId) async {
    await _tasksRef?.doc(docId).delete();
  }

  Future<void> _deleteWithChildren(
      String parentId, List<TodoItem> children) async {
    if (_tasksRef == null) return;
    final batch = _firestore.batch();
    batch.delete(_tasksRef!.doc(parentId));
    for (final child in children) {
      batch.delete(_tasksRef!.doc(child.id));
    }
    await batch.commit();
  }

  Future<void> _toggleChild(String childId, bool current, String parentId,
      List<TodoItem> children) async {
    final newState = !current;
    await _tasksRef?.doc(childId).update({'is_completed': newState});

    if (newState) {
      final allDone =
          children.every((c) => c.id == childId ? newState : c.isDone);
      if (allDone) {
        await _tasksRef?.doc(parentId).update({'is_completed': true});
      }
    } else {
      await _tasksRef?.doc(parentId).update({'is_completed': false});
    }
  }

  Future<void> _subdivide(String docId, String title) async {
    if (_userId == null) return;
    if (_subdivideRequested.contains(docId) || _hasPendingProposal(docId)) return;

    final int? interval = await showModalBottomSheet<int>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _buildMinuteSelector(ctx, title),
    );
    if (interval == null) return;

    await _firestore.collection('user_queries').add({
      'query': "'$title' 일정을 잘게 세분화해줘",
      'uid': _userId,
      'target_task_id': docId,
      'minute_interval': interval,
      'created_at': FieldValue.serverTimestamp(),
    });
    if (mounted) {
      setState(() => _subdivideRequested.add(docId));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("'$title' 세분화 요청을 핑이에게 보냈어요!")),
      );
    }
  }

  static const _lastIntervalKey = 'auto_schedule_last_minute_interval';
  static const _autoTriggerDelay = Duration(seconds: 3);

  Future<void> _sendAutoScheduleRequest(int interval) async {
    if (_userId == null) return;
    // 이 요청은 항상 "오늘"에 대한 것 — 추가 폼의 _selectedDate(사용자가 다른 날짜로
    // 바꿔뒀을 수 있음)와는 무관하게 실제 오늘 날짜로 보낸다.
    final today = DateUtils.dateOnly(DateTime.now());
    await _firestore.collection('auto_schedule_requests').add({
      'uid': _userId,
      'date': Timestamp.fromDate(today),
      'minute_interval': interval,
      'break_every_min': _prefs.breakEveryMin, // 맞춤 설정의 휴식 간격
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _autoSchedule() async {
    if (_userId == null) return;

    final int? interval = await showModalBottomSheet<int>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _buildMinuteSelector(ctx, '오늘 할 일 전체'),
    );
    if (interval == null) return;

    await StorageService.saveString(_lastIntervalKey, interval.toString());
    await _sendAutoScheduleRequest(interval);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('오늘 일정 자동 배치를 요청했어요! 잠시 후 확인해보세요 📅')),
      );
    }
  }

  // 새 할 일이 "오늘" 추가됐을 때 자동으로 재배치를 트리거한다.
  // 연달아 여러 개 추가해도 파이프라인이 매번 돌지 않도록 디바운스하고,
  // 분 단위는 직전에 버튼으로 고른 값을 조용히 재사용한다(매번 물어보면 방해가 됨).
  // 자동 트리거는 요청 전송까지만 — 결과는 그대로 승인 대기(pending_schedules)로
  // 쌓이고 기존 시간표를 조용히 바꾸지 않는다.
  Timer? _autoTriggerTimer;

  Future<void> _triggerAutoScheduleForNewTask() async {
    if (_userId == null) return;
    if (_selectedDate != DateUtils.dateOnly(DateTime.now())) return;
    final enabled = await StorageService.getBool('auto_schedule_on_add') ?? true;
    if (!enabled) return;

    _autoTriggerTimer?.cancel();
    _autoTriggerTimer = Timer(_autoTriggerDelay, () async {
      final saved = await StorageService.getString(_lastIntervalKey);
      final interval = int.tryParse(saved ?? '') ?? _prefs.unitMinutes;
      await _sendAutoScheduleRequest(interval);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('새 할 일에 맞춰 오늘 일정을 다시 배치했어요! 확인해보세요 📅')),
        );
      }
    });
  }

  Widget _buildMinuteSelector(BuildContext ctx, String taskTitle) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0xFFE0D8F4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text('몇 분 단위로 쪼갤까요?',
              style:
                  TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
            '"$taskTitle"',
            style: const TextStyle(color: Color(0xFF8A8078), fontSize: 13),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [5, 10, 15, 20, 30].map((min) {
              // 맞춤 설정(검사 결과 또는 설정 화면)에서 정한 단위를 추천으로 강조한다.
              final recommended = min == _prefs.unitMinutes;
              return OutlinedButton(
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFF8B7CF6)),
                  backgroundColor: recommended ? const Color(0xFF8B7CF6) : null,
                  foregroundColor: recommended ? Colors.white : const Color(0xFF8B7CF6),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                ),
                onPressed: () => Navigator.pop(ctx, min),
                child: Text(recommended ? '$min분 · 추천' : '$min분',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  void _showPendingDialog(String pendingDocId, Map<String, dynamic> data) {
    final originalTaskId = data['original_task_id'] as String?;
    final originalTitle = data['original_title'] as String? ?? '원본 할 일';
    final rawSubtasks = data['subtasks'] as List<dynamic>? ?? [];
    final subtasks = rawSubtasks
        .map((s) => Map<String, dynamic>.from(s as Map))
        .toList();
    final checked = List<bool>.filled(subtasks.length, true);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20,
                  MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE0D8F4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    const Text('🤖', style: TextStyle(fontSize: 22)),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text('핑이가 세분화했어요',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold)),
                    ),
                  ]),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '"$originalTitle"를 이렇게 나눴어요',
                      style: const TextStyle(
                          color: Color(0xFF8A8078), fontSize: 13),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 300),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(subtasks.length, (i) {
                          final t = subtasks[i];
                          return CheckboxListTile(
                            value: checked[i],
                            onChanged: (v) =>
                                setSheet(() => checked[i] = v ?? true),
                            title: Text(t['title'] ?? '',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w500)),
                            subtitle: Text(
                              '${t['duration_min'] != null ? '${t['duration_min']}분' : '시간 미정'}  ·  중요도 ${t['priority'] ?? 1}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            activeColor: const Color(0xFF8B7CF6),
                            contentPadding: EdgeInsets.zero,
                          );
                        }),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          await _firestore
                              .collection('pending_subdivisions')
                              .doc(pendingDocId)
                              .delete();
                          if (Navigator.canPop(ctx)) Navigator.pop(ctx);
                        },
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFE0D8F4)),
                          foregroundColor: const Color(0xFF8A8078),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                          padding:
                              const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: const Text('취소'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        // 하나도 안 고르고 저장하면 자식 없이 원본에 is_subdivided만 붙어서
                        // 세분화 버튼이 사라지고 자동배치도 건너뛰는, 다시 못 쪼개는 할 일이 된다.
                        onPressed: !checked.contains(true) ? null : () async {
                          // 세분화된 하위 할 일은 원본(부모)과 같은 날짜에 배정한다.
                          Timestamp? parentDate;
                          bool alreadySubdivided = false;
                          bool parentMissing = false;
                          if (originalTaskId != null) {
                            final parentSnap = await _firestore
                                .collection('users')
                                .doc(_userId)
                                .collection('tasks')
                                .doc(originalTaskId)
                                .get();
                            parentMissing = !parentSnap.exists;
                            final pData = parentSnap.data();
                            parentDate = (pData?['date'] as Timestamp?) ??
                                (pData?['created_at'] as Timestamp?);
                            alreadySubdivided =
                                (pData?['is_subdivided'] as bool?) == true;
                          }
                          parentDate ??=
                              Timestamp.fromDate(DateUtils.dateOnly(DateTime.now()));

                          // 이 제안이 대기하는 동안 다른 경로(자동 배치)로 이미 세분화가
                          // 끝났다면, 그대로 저장하면 자식이 두 벌이 된다. 낡은 제안이므로 버린다.
                          // 원본이 그 사이 지워졌으면 원본 업데이트가 실패해 저장 전체가 막힌다.
                          if (alreadySubdivided || parentMissing) {
                            await _firestore
                                .collection('pending_subdivisions')
                                .doc(pendingDocId)
                                .delete();
                            if (ctx.mounted && Navigator.canPop(ctx)) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                    content: Text(parentMissing
                                        ? '원본 할 일이 삭제돼서 이 제안은 넘어갈게요'
                                        : '이미 세분화된 할 일이라 이 제안은 넘어갈게요')),
                              );
                            }
                            return;
                          }

                          final batch = _firestore.batch();
                          int order = 0;
                          for (int i = 0; i < subtasks.length; i++) {
                            if (checked[i]) {
                              final ref = _firestore
                                  .collection('users')
                                  .doc(_userId)
                                  .collection('tasks')
                                  .doc();
                              batch.set(ref, {
                                'title': subtasks[i]['title'],
                                'time': '',
                                'duration_min': subtasks[i]['duration_min'] ?? 15,
                                'order': ++order,
                                'priority': subtasks[i]['priority'] ?? 1,
                                'is_completed': false,
                                'parent_id': originalTaskId,
                                'date': parentDate,
                                'created_at': FieldValue.serverTimestamp(),
                              });
                            }
                          }
                          // 원본을 삭제하지 않고 세분화됨으로 표시
                          if (originalTaskId != null) {
                            batch.update(
                              _firestore
                                  .collection('users')
                                  .doc(_userId)
                                  .collection('tasks')
                                  .doc(originalTaskId),
                              {'is_subdivided': true},
                            );
                          }
                          batch.delete(_firestore
                              .collection('pending_subdivisions')
                              .doc(pendingDocId));
                          await batch.commit();
                          if (Navigator.canPop(ctx)) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content:
                                      Text('세분화된 할 일이 추가됐어요! ✨')),
                            );
                          }
                        },
                        child: const Text('저장하기'),
                      ),
                    ),
                  ]),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showScheduleDialog(String scheduleDocId, Map<String, dynamic> data) {
    final summary = data['summary'] as String? ?? '';
    final rawSlots = data['slots'] as List<dynamic>? ?? [];
    final slots = rawSlots.map((s) => Map<String, dynamic>.from(s as Map)).toList();
    final rawBreaks = data['breaks'] as List<dynamic>? ?? [];
    final breaks = rawBreaks.map((b) => Map<String, dynamic>.from(b as Map)).toList();
    final scheduleDate = data['date'] as Timestamp?;

    final assigned = slots.where((s) => s['order'] != null).toList()
      ..sort((a, b) => (a['order'] as num).compareTo(b['order'] as num));
    final unassigned = slots.where((s) => s['order'] == null).toList();

    // 순서(order) 뒤에 해당 쉬는 시간을 끼워 넣어 하나의 목록으로 만든다.
    // (정확한 시각 대신 순서만 정하기로 했으므로 타임라인이 아니라 순번 목록이다.)
    final timeline = <Map<String, dynamic>>[];
    for (final s in assigned) {
      timeline.add({'kind': 'slot', ...s});
      for (final b in breaks.where((b) => b['order'] == s['order'])) {
        timeline.add({'kind': 'break', ...b});
      }
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, MediaQuery.of(sheetCtx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE0D8F4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              Row(children: [
                const Text('📅', style: TextStyle(fontSize: 22)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('오늘 할 일 순서를 이렇게 정했어요',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                ),
              ]),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    summary,
                    style: const TextStyle(color: Color(0xFF8A8078), fontSize: 13),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 340),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ...timeline.map((entry) {
                        final isBreak = entry['kind'] == 'break';
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            SizedBox(
                              width: 28,
                              child: isBreak
                                  ? null
                                  : Text(
                                      '${entry['order']}',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Color(0xFF8B7CF6),
                                      ),
                                    ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              isBreak ? Icons.coffee_outlined : Icons.circle,
                              size: isBreak ? 16 : 8,
                              color: isBreak
                                  ? const Color(0xFF8A8078)
                                  : const Color(0xFF8B7CF6),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                isBreak
                                    ? (entry['label'] as String? ?? '쉬는 시간')
                                    : (entry['title'] as String? ?? ''),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: isBreak ? const Color(0xFF8A8078) : null,
                                  fontStyle:
                                      isBreak ? FontStyle.italic : FontStyle.normal,
                                ),
                              ),
                            ),
                            Text(
                              '${entry['duration_min']}분',
                              style: const TextStyle(
                                  fontSize: 11, color: Color(0xFF8A8078)),
                            ),
                          ]),
                        );
                      }),
                      if (unassigned.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Divider(height: 1),
                        const SizedBox(height: 8),
                        const Text(
                          '⚠️ 순서를 못 정한 항목 (그대로 유지돼요)',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        ...unassigned.map((s) => Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '· ${s['title'] ?? ''}',
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF8A8078)),
                              ),
                            )),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      await _firestore
                          .collection('pending_schedules')
                          .doc(scheduleDocId)
                          .delete();
                      if (Navigator.canPop(sheetCtx)) Navigator.pop(sheetCtx);
                    },
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFE0D8F4)),
                      foregroundColor: const Color(0xFF8A8078),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('취소'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ElevatedButton(
                    onPressed: () => _applySchedule(
                        sheetCtx, scheduleDocId, slots, scheduleDate),
                    child: const Text('적용하기'),
                  ),
                ),
              ]),
            ],
          ),
        );
      },
    );
  }

  Future<void> _applySchedule(
    BuildContext sheetCtx,
    String scheduleDocId,
    List<Map<String, dynamic>> slots,
    Timestamp? scheduleDate,
  ) async {
    if (_userId == null) return;
    final tasksCol = _firestore.collection('users').doc(_userId).collection('tasks');
    final dateValue = scheduleDate ??
        Timestamp.fromDate(DateUtils.dateOnly(DateTime.now()));

    // 이 제안이 만들어진 뒤에 이미 세분화가 끝난 부모가 있는지 확인한다.
    // 있다면 그 부모에 대한 '새로 만들기' 항목은 낡은 제안이므로 건너뛴다 —
    // 안 그러면 같은 할 일 밑에 자식이 두 벌 생긴다.
    final staleParents = <String>{};
    final newParentIds = slots
        .where((s) => s['is_new'] == true && s['parent_task_id'] != null)
        .map((s) => s['parent_task_id'] as String)
        .toSet();
    for (final pid in newParentIds) {
      final snap = await tasksCol.doc(pid).get();
      if (!snap.exists || (snap.data()?['is_subdivided'] as bool?) == true) {
        staleParents.add(pid);
      }
    }

    // 제안 이후 지워진 할 일에 update를 걸면 batch 전체가 실패하므로 미리 걸러낸다.
    final existingIds = slots
        .where((s) => s['is_new'] != true && s['task_id'] != null && s['order'] != null)
        .map((s) => s['task_id'] as String)
        .toSet();
    final existingSnaps =
        await Future.wait(existingIds.map((id) => tasksCol.doc(id).get()));
    final deletedIds = {
      for (final s in existingSnaps)
        if (!s.exists) s.id
    };

    final batch = _firestore.batch();
    final subdividedParents = <String>{};
    int skipped = 0;

    for (final slot in slots) {
      final order = slot['order'] as num?;
      final isNew = slot['is_new'] == true;
      final taskId = slot['task_id'] as String?;
      final parentTaskId = slot['parent_task_id'] as String?;

      if (isNew) {
        if (parentTaskId != null && staleParents.contains(parentTaskId)) {
          skipped++;
          continue;
        }
        final ref = tasksCol.doc();
        batch.set(ref, {
          'title': slot['title'] ?? '',
          'time': '',
          'order': order,
          'duration_min': slot['duration_min'],
          'priority': slot['priority'] ?? 1,
          'is_completed': false,
          if (parentTaskId != null) 'parent_id': parentTaskId,
          'date': dateValue,
          'created_at': FieldValue.serverTimestamp(),
        });
        if (parentTaskId != null) subdividedParents.add(parentTaskId);
      } else if (taskId != null && order != null && !deletedIds.contains(taskId)) {
        // 순서를 못 정한 기존 항목은 건드리지 않고 그대로 둔다.
        batch.update(tasksCol.doc(taskId), {'order': order});
      }
    }

    for (final parentId in subdividedParents) {
      batch.update(tasksCol.doc(parentId), {'is_subdivided': true});
    }

    batch.delete(_firestore.collection('pending_schedules').doc(scheduleDocId));
    await batch.commit();

    if (Navigator.canPop(sheetCtx)) Navigator.pop(sheetCtx);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(skipped > 0
              ? '오늘 일정이 배치됐어요! (이미 세분화됐거나 삭제된 할 일의 단계 $skipped개는 건너뛰었어요)'
              : '오늘 일정이 배치됐어요! ✨'),
        ),
      );
    }
  }

  // 세분화된 부모 + 하위 할 일 묶음 카드
  Widget _buildSubdividedGroup(TodoItem parent, List<TodoItem> children) {
    final doneCount = children.where((c) => c.isDone).length;
    final allDone = doneCount == children.length && children.isNotEmpty;
    final isExpanded = _expandedGroups.contains(parent.id);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        children: [
          // 부모 행
          GestureDetector(
            onTap: () => setState(() {
              if (isExpanded) {
                _expandedGroups.remove(parent.id);
              } else {
                _expandedGroups.add(parent.id);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 4),
              child: Row(children: [
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _deleteWithChildren(parent.id, children),
                ),
                Expanded(
                  child: Text(
                    parent.title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      decoration: allDone ? TextDecoration.lineThrough : null,
                      color: allDone ? const Color(0xFF8A8078) : null,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: allDone ? const Color(0xFFE8F5E9) : const Color(0xFFEDE9FF),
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
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: isExpanded ? 0 : -0.25,
                  duration: const Duration(milliseconds: 250),
                  child: const Icon(Icons.expand_more, color: Color(0xFF8A8078), size: 20),
                ),
              ]),
            ),
          ),
          // 하위 할 일들 (접기/펼치기)
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            child: isExpanded
                ? Column(

                    children: [
                      const Divider(height: 1, indent: 16, endIndent: 16),
                      ...children.asMap().entries.map((entry) {
                        final i = entry.key;
                        final child = entry.value;
                        final isLast = i == children.length - 1;
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(left: 24),
                              child: ListTile(
                                contentPadding: const EdgeInsets.only(right: 16),
                                leading: const Text(
                                  '└',
                                  style: TextStyle(color: Color(0xFF8A8078), fontSize: 16),
                                ),
                                title: Text(
                                  child.title,
                                  style: TextStyle(
                                    decoration: child.isDone ? TextDecoration.lineThrough : null,
                                    color: child.isDone ? const Color(0xFF8A8078) : null,
                                    fontSize: 14,
                                  ),
                                ),
                                subtitle: Row(
                                  children: [
                                    if (child.time.isNotEmpty) ...[
                                      const Icon(Icons.schedule, size: 11, color: Color(0xFF8B7CF6)),
                                      const SizedBox(width: 2),
                                      Text(
                                        child.time,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Color(0xFF8B7CF6),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ] else if (child.durationMin != null) ...[
                                      const Icon(Icons.timer_outlined, size: 11, color: Color(0xFF8A8078)),
                                      const SizedBox(width: 2),
                                      Text(
                                        '${child.durationMin}분',
                                        style: const TextStyle(fontSize: 11, color: Color(0xFF8A8078)),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Text('중요도 ${child.priority}', style: const TextStyle(fontSize: 11)),
                                  ],
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (!child.isDone) _focusButton(child),
                                    Checkbox(
                                      value: child.isDone,
                                      onChanged: (v) => _toggleChild(
                                          child.id, child.isDone, parent.id, children),
                                      activeColor: const Color(0xFF8B7CF6),
                                    ),
                                  ],
                                ),
                                dense: true,
                              ),
                            ),
                            if (!isLast) const Divider(height: 1, indent: 56, endIndent: 16),
                          ],
                        );
                      }),
                      const SizedBox(height: 4),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Future<void> _startFocus(TodoItem item) async {
    if (_userId == null) return;
    // 세분화된 단계는 정해둔 시간 그대로, 아니면 몇 분 집중할지 묻는다.
    final minutes = item.durationMin ?? await pickFocusMinutes(context, item.title);
    if (minutes == null || !mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => FocusTimerScreen(
          userId: _userId!,
          taskId: item.id,
          title: item.title,
          minutes: minutes,
          parentId: item.parentId,
        ),
      ),
    );
  }

  Widget _focusButton(TodoItem item) => IconButton(
        icon: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF8B7CF6)),
        tooltip: '집중 타이머 시작',
        visualDensity: VisualDensity.compact,
        onPressed: () => _startFocus(item),
      );

  // 일반 할 일 카드
  Widget _buildRegularItem(TodoItem item) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
      child: Card(
        child: ListTile(
          leading: IconButton(
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(item.id),
          ),
          title: Text(
            item.title,
            style: TextStyle(
              decoration:
                  item.isDone ? TextDecoration.lineThrough : null,
              fontWeight: FontWeight.bold,
            ),
          ),
          subtitle: Row(
            children: [
              if (item.time.isNotEmpty) ...[
                const Icon(Icons.schedule, size: 12, color: Color(0xFF8B7CF6)),
                const SizedBox(width: 3),
                Text(
                  item.time,
                  style: const TextStyle(
                    color: Color(0xFF8B7CF6),
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (item.order != null) ...[
                const Icon(Icons.format_list_numbered, size: 12, color: Color(0xFF8B7CF6)),
                const SizedBox(width: 3),
                Text(
                  '${item.order}번째',
                  style: const TextStyle(
                    color: Color(0xFF8B7CF6),
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Text('중요도 ${item.priority}'),
              const SizedBox(width: 10),
              if (!item.isDone && !item.isSubdivided &&
                  (_subdivideRequested.contains(item.id) || _hasPendingProposal(item.id)))
                Text(
                  _hasPendingProposal(item.id) ? '승인 대기' : '세분화 중…',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF8A8078)),
                )
              else if (!item.isDone && !item.isSubdivided)
                GestureDetector(
                  onTap: () => _subdivide(item.id, item.title),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color:
                          const Color(0xFF8B7CF6).withAlpha(30),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: const Color(0xFF8B7CF6), width: 1),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.call_split,
                            size: 13, color: Color(0xFF8B7CF6)),
                        SizedBox(width: 3),
                        Text('세분화',
                            style: TextStyle(
                                fontSize: 11,
                                color: Color(0xFF8B7CF6))),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!item.isDone) _focusButton(item),
              Checkbox(
                value: item.isDone,
                onChanged: (v) => _toggle(item.id, item.isDone),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_userId == null) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('할 일'),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF8B7CF6), Color(0xFFC084FC)],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
        ),
        foregroundColor: Colors.white,
        backgroundColor: Colors.transparent,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _tasksRef?.snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(child: Text('오류: ${snapshot.error}'));
          }

          final docs = [...(snapshot.data?.docs ?? [])]..sort((a, b) {
              final aTime = (a.data() as Map)['created_at'];
              final bTime = (b.data() as Map)['created_at'];
              if (aTime == null || bTime == null) return 0;
              return (aTime as Timestamp).compareTo(bTime as Timestamp);
            });
          final items = docs
              .map((d) => TodoItem.fromFirestore(
                  d.id, d.data() as Map<String, dynamic>))
              .toList();

          // 부모/자식 분리
          final topLevel =
              items.where((e) => e.parentId == null).toList();
          final childrenMap = <String, List<TodoItem>>{};
          for (final item in items) {
            if (item.parentId != null) {
              childrenMap
                  .putIfAbsent(item.parentId!, () => [])
                  .add(item);
            }
          }
          // 세분화 자식 항목 정렬: 아직 시간 배정 전이면 세분화 당시 순서(order)대로,
          // 시간이 배정됐으면(자동배치 승인 후) 시간순으로.
          for (final children in childrenMap.values) {
            children.sort((a, b) {
              if (a.order != null && b.order != null) {
                return a.order!.compareTo(b.order!);
              }
              if (a.time.isEmpty && b.time.isEmpty) return 0;
              if (a.time.isEmpty) return 1;
              if (b.time.isEmpty) return -1;
              return a.time.compareTo(b.time);
            });
          }

          final remain = topLevel.where((e) => !e.isDone).length;
          final done = topLevel.where((e) => e.isDone).length;

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF2C2824) : Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 24, offset: const Offset(0, 6))],
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _title,
                      onSubmitted: (_) => _add(),
                      decoration: InputDecoration(
                        hintText: '할 일을 입력해주세요',
                        prefixIcon: const Icon(Icons.edit_outlined, color: Color(0xFF8B7CF6), size: 20),
                        filled: true,
                        fillColor: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF3A3632)
                            : Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD0C8FA), width: 1.5)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD0C8FA), width: 1.5)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF8B7CF6), width: 2)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _targetHours,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        hintText: '목표 시간 (선택)  예: 1.5',
                        suffixText: '시간',
                        prefixIcon: const Icon(Icons.timer_outlined, color: Color(0xFF8B7CF6), size: 20),
                        filled: true,
                        fillColor: Theme.of(context).brightness == Brightness.dark
                            ? const Color(0xFF3A3632)
                            : Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD0C8FA), width: 1.5)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFFD0C8FA), width: 1.5)),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0xFF8B7CF6), width: 2)),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: ActionChip(
                        avatar: const Icon(Icons.calendar_today_outlined,
                            size: 18, color: Color(0xFF8B7CF6)),
                        label: Text('날짜: ${_formatSelectedDate()}'),
                        onPressed: _pickDate,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: Color(0xFFD0C8FA), width: 1.5),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    GestureDetector(
                      onTap: _add,
                      child: Container(
                        height: 52,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF5B21B6), Color(0xFF8B5CF6)],
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                          ),
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [BoxShadow(color: const Color(0xFF7C3AED).withOpacity(0.45), blurRadius: 14, offset: const Offset(0, 5))],
                        ),
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add, color: Colors.white, size: 20),
                            SizedBox(width: 6),
                            Text('추가', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              GestureDetector(
                onTap: _autoSchedule,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF2C2824)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFF8B7CF6), width: 1.5),
                  ),
                  child: const Row(children: [
                    Icon(Icons.auto_awesome, color: Color(0xFF8B7CF6), size: 22),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('오늘 일정 자동 배치',
                              style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF8B7CF6),
                                  fontSize: 15)),
                          Text('세분화와 시간 배치를 한 번에 해드려요',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF8A8078))),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: Color(0xFF8B7CF6)),
                  ]),
                ),
              ),
              const SizedBox(height: 20),
              Row(children: [
                Expanded(child: _countCard('남은 일', '$remain개', color: const Color(0xFF8B7CF6))),
                const SizedBox(width: 12),
                Expanded(child: _countCard('완료', '$done개', color: const Color(0xFF43A047))),
              ]),
              const SizedBox(height: 20),

              // 자동 배치 대기 카드
              if (_pendingSchedule != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE9FF),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF8B7CF6)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _showScheduleDialog(_pendingSchedule!.id,
                            _pendingSchedule!.data() as Map<String, dynamic>),
                        child: const Padding(
                          padding: EdgeInsets.fromLTRB(16, 14, 8, 14),
                          child: Row(children: [
                            Text('📅', style: TextStyle(fontSize: 22)),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                '오늘 일정 자동 배치 결과가 준비됐어요!',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF8B7CF6)),
                              ),
                            ),
                            Icon(Icons.chevron_right, color: Color(0xFF8B7CF6)),
                          ]),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18, color: Color(0xFF8A8078)),
                      onPressed: () => _firestore
                          .collection('pending_schedules')
                          .doc(_pendingSchedule!.id)
                          .delete(),
                      tooltip: '삭제',
                    ),
                    const SizedBox(width: 4),
                  ]),
                ),

              // 세분화 대기 카드
              ..._pendingItems.map((doc) {
                final data = doc.data() as Map<String, dynamic>;
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDE9FF),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF8B7CF6)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => _showPendingDialog(doc.id, data),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                          child: Row(children: [
                            const Text('🤖', style: TextStyle(fontSize: 22)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '세분화 결과가 준비됐어요!',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF8B7CF6)),
                                  ),
                                  Text(
                                    '"${data['original_title'] ?? ''}"',
                                    style: const TextStyle(
                                        fontSize: 12, color: Color(0xFF8A8078)),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right,
                                color: Color(0xFF8B7CF6)),
                          ]),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close,
                          size: 18, color: Color(0xFF8A8078)),
                      onPressed: () => _firestore
                          .collection('pending_subdivisions')
                          .doc(doc.id)
                          .delete(),
                      tooltip: '삭제',
                    ),
                    const SizedBox(width: 4),
                  ]),
                );
              }),

              if (topLevel.isEmpty && _pendingItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 32),
                  child: Column(
                    children: [
                      const Text('✨',
                          style: TextStyle(fontSize: 44)),
                      const SizedBox(height: 12),
                      Text(
                        '할 일이 없어요!\n오늘도 한 걸음씩 해봐요 😊',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 15,
                            height: 1.7,
                            color: Colors.grey.shade500),
                      ),
                    ],
                  ),
                ),

              // 할 일 목록 렌더링
              ...topLevel.map((parent) {
                final children = childrenMap[parent.id] ?? [];
                if (parent.isSubdivided && children.isNotEmpty) {
                  return _buildSubdividedGroup(parent, children);
                }
                return _buildRegularItem(parent);
              }),
            ],
          );
        },
      ),
    );
  }

  Widget _countCard(String title, String count, {required Color color}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [BoxShadow(color: color.withOpacity(0.12), blurRadius: 16, offset: const Offset(0, 4))],
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: color.withOpacity(0.12), shape: BoxShape.circle),
            child: Center(child: Icon(
              title == '남은 일' ? Icons.pending_actions_rounded : Icons.check_circle_outline,
              color: color, size: 20,
            )),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 12, color: Color(0xFF8A8A8E))),
              Text(count, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: color)),
            ],
          ),
        ],
      ),
    );
  }
}
