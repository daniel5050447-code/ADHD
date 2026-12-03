import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/notification_service.dart';

const _purple = Color(0xFF8B7CF6);
const _green = Color(0xFF43A047);

/// 단계에 걸리는 시간이 정해져 있지 않은 할 일을 시작할 때 몇 분 집중할지 고른다.
Future<int?> pickFocusMinutes(BuildContext context, String title) {
  return showModalBottomSheet<int>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('몇 분 집중할까요?',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text('"$title"',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF8A8078), fontSize: 13)),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [5, 10, 15, 20, 25, 30, 45, 60]
                .map((m) => OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: _purple),
                        foregroundColor: _purple,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 12),
                      ),
                      onPressed: () => Navigator.pop(ctx, m),
                      child: Text('$m분',
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ))
                .toList(),
          ),
        ],
      ),
    ),
  );
}

class FocusTimerScreen extends StatefulWidget {
  final String userId;
  final String taskId;
  final String title;
  final int minutes;
  final String? parentId;

  const FocusTimerScreen({
    super.key,
    required this.userId,
    required this.taskId,
    required this.title,
    required this.minutes,
    this.parentId,
  });

  @override
  State<FocusTimerScreen> createState() => _FocusTimerScreenState();
}

enum _Phase { running, paused, timeUp, completed }

class _FocusTimerScreenState extends State<FocusTimerScreen> {
  late int _totalSec;
  late int _remainingSec;
  // 남은 시간을 1초씩 빼지 않고 종료 시각에서 계산한다 — 앱이 백그라운드에 있거나
  // 프레임이 밀려도 시간이 어긋나지 않는다.
  DateTime? _endAt;
  _Phase _phase = _Phase.running;
  Timer? _ticker;
  bool _saving = false;
  QueryDocumentSnapshot<Map<String, dynamic>>? _nextStep;
  bool _allStepsDone = false;

  CollectionReference<Map<String, dynamic>> get _tasks => FirebaseFirestore
      .instance
      .collection('users')
      .doc(widget.userId)
      .collection('tasks');

  @override
  void initState() {
    super.initState();
    _totalSec = widget.minutes * 60;
    _remainingSec = _totalSec;
    _start();
    _ticker = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    if (_phase == _Phase.running || _phase == _Phase.paused) {
      NotificationService.cancelTimerEnd();
    }
    super.dispose();
  }

  void _start() {
    _endAt = DateTime.now().add(Duration(seconds: _remainingSec));
    _phase = _Phase.running;
    NotificationService.scheduleTimerEnd(_endAt!, widget.title);
  }

  void _tick() {
    if (_phase != _Phase.running || _endAt == null) return;
    final left = _endAt!.difference(DateTime.now()).inMilliseconds;
    final sec = (left / 1000).ceil().clamp(0, _totalSec);
    if (sec != _remainingSec || left <= 0) {
      setState(() {
        _remainingSec = sec;
        if (left <= 0) _phase = _Phase.timeUp;
      });
    }
  }

  void _togglePause() {
    setState(() {
      if (_phase == _Phase.running) {
        _remainingSec = _endAt!.difference(DateTime.now()).inSeconds.clamp(0, _totalSec);
        _phase = _Phase.paused;
        NotificationService.cancelTimerEnd();
      } else if (_phase == _Phase.paused) {
        _start();
      }
    });
  }

  void _addFiveMinutes() {
    setState(() {
      _totalSec += 300;
      switch (_phase) {
        case _Phase.running:
          _endAt = _endAt!.add(const Duration(minutes: 5));
          _remainingSec += 300;
          NotificationService.scheduleTimerEnd(_endAt!, widget.title);
        case _Phase.paused:
          _remainingSec += 300; // 멈춘 상태는 그대로 두고 시간만 늘린다.
        case _Phase.timeUp:
          _remainingSec = 300;
          _start();
        case _Phase.completed:
          break;
      }
    });
  }

  Future<void> _complete() async {
    if (_saving) return;
    setState(() => _saving = true);
    NotificationService.cancelTimerEnd();
    try {
      await _tasks.doc(widget.taskId).update({'is_completed': true});
      final pid = widget.parentId;
      if (pid != null) {
        final siblings = (await _tasks.where('parent_id', isEqualTo: pid).get()).docs;
        final remaining = siblings
            .where((d) => d.id != widget.taskId && d.data()['is_completed'] != true)
            .toList()
          ..sort((a, b) {
            final ao = (a.data()['order'] as num?) ?? 1 << 30;
            final bo = (b.data()['order'] as num?) ?? 1 << 30;
            return ao.compareTo(bo);
          });
        // 할 일 화면과 같은 규칙: 하위 단계가 다 끝나면 원본도 완료.
        if (remaining.isEmpty) {
          await _tasks.doc(pid).update({'is_completed': true});
          _allStepsDone = true;
        } else {
          _nextStep = remaining.first;
        }
      }
      if (mounted) setState(() => _phase = _Phase.completed);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('완료 처리에 실패했어요. 다시 눌러주세요 ($e)')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _startNext() {
    final next = _nextStep!;
    final d = next.data();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => FocusTimerScreen(
          userId: widget.userId,
          taskId: next.id,
          title: d['title'] as String? ?? '다음 단계',
          minutes: (d['duration_min'] as num?)?.toInt() ?? 15,
          parentId: widget.parentId,
        ),
      ),
    );
  }

  Future<bool> _confirmLeave() async {
    if (_phase == _Phase.completed || _phase == _Phase.timeUp) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('집중을 그만둘까요?'),
        content: const Text('타이머가 멈추고, 할 일은 완료되지 않은 상태로 남아요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('계속 집중')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('그만두기')),
        ],
      ),
    );
    return leave ?? false;
  }

  String get _clock {
    final m = (_remainingSec ~/ 60).toString().padLeft(2, '0');
    final s = (_remainingSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? Colors.white60 : const Color(0xFF8A8078);
    final done = _phase == _Phase.completed;
    final ringColor = done || _phase == _Phase.timeUp ? _green : _purple;

    final status = switch (_phase) {
      _Phase.running => '집중하는 중',
      _Phase.paused => '잠깐 쉬는 중',
      _Phase.timeUp => '시간 다 됐어요!',
      _Phase.completed => '완료!',
    };

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('집중 타이머')),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(status,
                      style: TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w600, color: ringColor)),
                  const SizedBox(height: 8),
                  Text(widget.title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: 240,
                    height: 240,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CircularProgressIndicator(
                          value: done ? 1 : (_totalSec == 0 ? 0 : _remainingSec / _totalSec),
                          strokeWidth: 14,
                          strokeCap: StrokeCap.round,
                          backgroundColor: ringColor.withValues(alpha: 0.15),
                          valueColor: AlwaysStoppedAnimation(ringColor),
                        ),
                        Center(
                          child: done
                              ? const Icon(Icons.check_rounded, size: 96, color: _green)
                              : Text(_clock,
                                  style: const TextStyle(
                                    fontSize: 56,
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  )),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  ..._actions(muted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _actions(Color muted) {
    final primary = ElevatedButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      backgroundColor: _purple,
      foregroundColor: Colors.white,
    );
    final secondary = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      foregroundColor: _purple,
      side: const BorderSide(color: _purple),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );

    switch (_phase) {
      case _Phase.running:
      case _Phase.paused:
        return [
          Text('딱 ${widget.minutes}분만 이것만 해봐요. 다른 건 나중에!',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                style: secondary,
                onPressed: _togglePause,
                icon: Icon(_phase == _Phase.running ? Icons.pause : Icons.play_arrow),
                label: Text(_phase == _Phase.running ? '잠깐 멈춤' : '다시 시작'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                style: secondary,
                onPressed: _addFiveMinutes,
                icon: const Icon(Icons.add),
                label: const Text('5분 더'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          ElevatedButton(
            style: primary,
            onPressed: _saving ? null : _complete,
            child: const Text('벌써 다 했어요!'),
          ),
        ];
      case _Phase.timeUp:
        return [
          Text('끝까지 해냈어요. 다 끝냈다면 완료로 체크해요.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: muted)),
          const SizedBox(height: 20),
          ElevatedButton(
            style: primary,
            onPressed: _saving ? null : _complete,
            child: const Text('완료했어요'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            style: secondary,
            onPressed: _addFiveMinutes,
            child: const Text('조금만 더 할래요 (+5분)'),
          ),
        ];
      case _Phase.completed:
        return [
          Text(
            _allStepsDone
                ? '모든 단계를 끝냈어요! 정말 대단해요 🎉'
                : _nextStep != null
                    ? '잘했어요! 바로 다음 단계도 해볼까요?'
                    : '잘했어요! 펫이 경험치를 받았어요 🐣',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 20),
          if (_nextStep != null) ...[
            ElevatedButton(
              style: primary,
              onPressed: _startNext,
              child: Text(
                '다음: ${_nextStep!.data()['title'] ?? ''} '
                '(${(_nextStep!.data()['duration_min'] as num?)?.toInt() ?? 15}분)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 12),
          ],
          OutlinedButton(
            style: secondary,
            onPressed: () => Navigator.pop(context),
            child: Text(_nextStep != null ? '여기까지 할래요' : '닫기'),
          ),
        ];
    }
  }
}
