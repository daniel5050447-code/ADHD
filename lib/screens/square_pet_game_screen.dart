import 'dart:async';
import 'dart:math';
import 'package:audioplayers/audioplayers.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../models/game_data.dart';
import '../services/storage_service.dart';
import 'char_room_screen.dart';

const int kFps = 60;
const int kExpIncrement = 200;

final _popupColors = [
  Colors.red, Colors.blue, Colors.green,
  Colors.purple, const Color(0xFFFE8EA4), Colors.orange,
];

class SquarePetGameScreen extends StatefulWidget {
  const SquarePetGameScreen({super.key});

  @override
  State<SquarePetGameScreen> createState() => _SquarePetGameScreenState();
}

class _SquarePetGameScreenState extends State<SquarePetGameScreen>
    with TickerProviderStateMixin {

  final _gs = GameState.initial();
  final _firestore = FirebaseFirestore.instance;
  late final AudioPlayer _audio;
  String _userId = 'guest';

  // Main char state
  List<TodoItem> _todos = [];
  final List<PopupData> _popups = [];
  final List<FloatingTextData> _floatTexts = [];
  StreamSubscription<QuerySnapshot>? _tasksSub;
  final Set<String> _locallyCompletedIds = {};
  final Map<String, bool> _lastCompletionState = {};

  bool _showCollection = false;
  bool _locked = false;
  bool _levelUpPending = false;
  int _levelUpAtMs = 0;
  int _successUntilMs = 0;
  int _allDoneUntilMs = 0;
  bool _triggerAllowed = false;
  int _overflowExp = 0;

  // Daily penalty — 날짜를 pet_state에 저장해서, 앱을 껐다 켜도 지난날을 검사한다.
  String? _lastCheckDate; // 마지막으로 페널티를 검사한 날 (yyyy-MM-dd)
  String? _lastDoneDate; // 마지막으로 할 일을 완료한 날 (할 일 탭에서 완료한 것 포함)
  bool _petStateLoaded = false;
  Timer? _dailyTimer;

  // Ticker
  late Ticker _ticker;
  int _nowMs = 0;

  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _audio = AudioPlayer();
    _ticker = createTicker(_onTick)..start();
    _dailyTimer = Timer.periodic(const Duration(minutes: 1), (_) => _checkDailyPenalty());
    _init();
  }

  Future<void> _init() async {
    final id = await StorageService.getString('user_login_id');
    _userId = (id?.isNotEmpty == true) ? id! : 'guest';
    await _loadPetState();
    _startTasksListener();
    _checkDailyPenalty();
    _startMusic();
  }

  void _startTasksListener() {
    _tasksSub?.cancel();
    _lastCompletionState.clear();
    _tasksSub = _firestore
        .collection('users').doc(_userId)
        .collection('tasks')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;

      // 세분화된 원본은 하위 단계로만 센다. 둘 다 세면 목록에 같은 일이 두 번 보이고,
      // 마지막 단계를 끝낼 때 원본도 자동 완료되면서 EXP가 두 번 들어온다.
      // 원본이 지워진 하위 단계(옛 데이터)는 어디서도 안 보이므로 게임에서도 뺀다.
      final allIds = snapshot.docs.map((d) => d.id).toSet();
      final parentsWithChildren = <String>{};
      for (final d in snapshot.docs) {
        final pid = d.data()['parent_id'] as String?;
        if (pid != null && allIds.contains(pid)) parentsWithChildren.add(pid);
      }
      final gameDocs = snapshot.docs.where((d) {
        if (parentsWithChildren.contains(d.id)) return false;
        final pid = d.data()['parent_id'] as String?;
        return pid == null || allIds.contains(pid);
      }).toList();

      // 외부(할 일 화면)에서 완료/취소된 항목 감지
      int expToAdd = 0;
      int expToRemove = 0;
      for (final doc in gameDocs) {
        final isNowCompleted = (doc.data()['is_completed'] as bool?) ?? false;
        final wasTracked = _lastCompletionState.containsKey(doc.id);
        final wasCompleted = _lastCompletionState[doc.id] ?? false;
        if (wasTracked && !wasCompleted && isNowCompleted) {
          // false → true: 완료 → EXP 지급
          if (!_locallyCompletedIds.contains(doc.id)) {
            expToAdd += kExpIncrement;
          }
          _locallyCompletedIds.remove(doc.id);
        } else if (wasTracked && wasCompleted && !isNowCompleted) {
          // true → false: 취소 → EXP 차감
          expToRemove += kExpIncrement;
        }
        _lastCompletionState[doc.id] = isNowCompleted;
      }
      final currentIds = gameDocs.map((d) => d.id).toSet();
      _lastCompletionState.removeWhere((id, _) => !currentIds.contains(id));

      if (expToAdd > 0) _markDoneToday();
      setState(() {
        if (expToAdd > 0) {
          _gs.mainChar.currentExp += expToAdd;
          _successUntilMs = _nowMs + kFps;
          _addPopup('할 일 완료! +$expToAdd EXP', (1.5 * kFps).toInt(), color: Colors.green);
          _floatTexts.add(FloatingTextData(
            text: 'EXP +$expToAdd',
            startX: 200, startY: 140,
            color: Colors.black,
            durationFrames: (1.2 * kFps).toInt(),
          ));
        }
        if (expToRemove > 0) {
          _gs.mainChar.currentExp = max(0, _gs.mainChar.currentExp - expToRemove);
          _addPopup('취소됨 -$expToRemove EXP', (1.5 * kFps).toInt(), color: Colors.red);
          _floatTexts.add(FloatingTextData(
            text: 'EXP -$expToRemove',
            startX: 200, startY: 140,
            color: Colors.red,
            durationFrames: (1.2 * kFps).toInt(),
          ));
        }

        // 미완료 항목만 게임 UI에 표시
        final existingById = {
          for (final t in _todos)
            if (t.firestoreId != null) t.firestoreId!: t
        };
        final incoming = gameDocs
            .where((d) => !((d.data()['is_completed'] as bool?) ?? false))
            .map((d) {
          final existing = existingById[d.id];
          return TodoItem(
            firestoreId: d.id,
            text: d.data()['title'] as String? ?? '할 일',
            done: existing?.done ?? false,
            active: existing?.active ?? false,
          );
        }).toList();
        final localItems = _todos.where((t) => t.firestoreId == null).toList();
        _todos = [...incoming, ...localItems];
      });

      if (expToAdd > 0 || expToRemove > 0) _savePetState();
    });
  }

  Future<void> _loadPetState() async {
    try {
      final doc = await _firestore.collection('users').doc(_userId).get();
      if (!mounted || !doc.exists) return;
      final state = doc.data()?['pet_state'] as Map<String, dynamic>?;
      if (state == null) return;
      _lastCheckDate = state['last_check_date'] as String?;
      _lastDoneDate = state['last_done_date'] as String?;
      setState(() {
        _gs.mainChar.level = (state['level'] as int?) ?? 1;
        _gs.mainChar.currentExp = (state['current_exp'] as int?) ?? 0;
        _gs.mainChar.maxExp = (state['max_exp'] as int?) ?? 1000;
        final duck = state['duck'] as Map<String, dynamic>?;
        if (duck != null) {
          _gs.duckChar.level = (duck['level'] as int?) ?? 1;
          _gs.duckChar.currentExp = (duck['current_exp'] as int?) ?? 0;
          _gs.duckChar.maxExp = (duck['max_exp'] as int?) ?? 1000;
        }
        final rabbit = state['rabbit'] as Map<String, dynamic>?;
        if (rabbit != null) {
          _gs.rabbitChar.level = (rabbit['level'] as int?) ?? 1;
          _gs.rabbitChar.currentExp = (rabbit['current_exp'] as int?) ?? 0;
          _gs.rabbitChar.maxExp = (rabbit['max_exp'] as int?) ?? 1000;
        }
        final cat = state['cat'] as Map<String, dynamic>?;
        if (cat != null) {
          _gs.catChar.level = (cat['level'] as int?) ?? 1;
          _gs.catChar.currentExp = (cat['current_exp'] as int?) ?? 0;
          _gs.catChar.maxExp = (cat['max_exp'] as int?) ?? 1000;
        }
      });
    } catch (_) {
    } finally {
      // 저장된 상태가 없어도(첫 실행) 검사는 시작한다 — 아래 _checkDailyPenalty가 오늘을 기준일로 잡는다.
      _petStateLoaded = true;
    }
  }

  Future<void> _startMusic() async {
    if (!_gs.isMusicOn) return;
    try {
      await _audio.setReleaseMode(ReleaseMode.loop);
      await _audio.play(AssetSource('audio/캡톤 배경음악.mp3'));
    } catch (_) {}
  }


  void _onTick(Duration elapsed) {
    _nowMs = elapsed.inMilliseconds;
    if (!mounted) return;
    setState(() {
      if (_gs.starvingFrames > 0) _gs.starvingFrames--;

      for (var ft in _floatTexts) {
        ft.framesLeft--;
        ft.y -= 1.2;
      }
      _floatTexts.removeWhere((ft) => ft.framesLeft <= 0);

      for (var p in _popups) {
        p.framesLeft--;
      }
      _popups.removeWhere((p) => p.framesLeft <= 0);

      final isAllDone = _todos.isNotEmpty && _todos.every((t) => t.done);

      if (_locked && isAllDone && _triggerAllowed) {
        _allDoneUntilMs = _nowMs + 3000;
        _triggerAllowed = false;
        final bonus = _gs.mainChar.clearBonusExp;
        _gs.mainChar.currentExp += bonus;
        _addPopup('할 일을 전부 완료하여 경험치가 부여됩니다.',
            (2.5 * kFps).toInt(), isSmall: true, customY: 265);
        _floatTexts.add(FloatingTextData(
          text: '+$bonus',
          startX: 200, startY: 115,
          color: Colors.black,
          durationFrames: (1.5 * kFps).toInt(),
        ));
      }
      if (!isAllDone) _triggerAllowed = _locked;

      final c = _gs.mainChar;
      if (c.currentExp >= c.maxExp && c.level < 4 && !_levelUpPending) {
        _levelUpPending = true;
        _levelUpAtMs = _nowMs + 1000;
        _successUntilMs = _levelUpAtMs;
        _overflowExp = c.currentExp - c.maxExp;
      }
      if (_levelUpPending && _nowMs >= _levelUpAtMs) {
        c.level++;
        c.maxExp += c.maxExpStep;
        c.currentExp = c.level >= 4 ? 0 : _overflowExp;
        _overflowExp = 0;
        _levelUpPending = false;
        _addPopup('LEVEL UP! ${c.level}단계!', (2 * kFps).toInt());
        _savePetState();
      }
    });
  }

  void _addPopup(String text, int frames,
      {Color? color, bool isSmall = false, double? customY}) {
    _popups.add(PopupData(
      text: text,
      color: color ?? _popupColors[Random().nextInt(_popupColors.length)],
      durationFrames: frames,
      isSmall: isSmall,
      customY: customY,
    ));
  }

  String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _markDoneToday() {
    // 자정 직후 첫 완료가 페널티 검사보다 먼저 오면 어제 기록을 덮어쓰므로, 검사부터 끝낸다.
    _checkDailyPenalty();
    _lastDoneDate = _dateKey(DateTime.now());
  }

  void _checkDailyPenalty() {
    if (!_petStateLoaded) return;
    final today = _dateKey(DateTime.now());
    final last = _lastCheckDate;
    if (last == null) {
      // 첫 실행 — 비교할 지난날이 없으니 오늘을 기준일로만 잡는다.
      _lastCheckDate = today;
      _savePetState();
      return;
    }
    if (last == today) return;

    final missed = missedDailyGoal(
        lastCheckDate: last, today: today, lastDoneDate: _lastDoneDate);

    if (mounted) {
      setState(() {
        if (missed) {
          _gs.mainChar.currentExp = max(0, _gs.mainChar.currentExp - 100);
          if (_gs.starvingFrames <= 0) _gs.starvingFrames = 5 * kFps;
        }
        // 게임 안에서 직접 적은 칸만 비운다. 실제 할 일(Firestore)은 목록 스트림이 관리한다.
        for (var t in _todos.where((t) => t.firestoreId == null)) {
          t.done = false;
          t.text = '할 일을 입력하세요';
          t.active = false;
        }
        _locked = false;
      });
    }
    if (missed) {
      _addPopup('${_gs.mainChar.name}에게 밥을 주세요!',
          (3 * kFps).toInt(), color: Colors.black);
    }
    _lastCheckDate = today;
    _savePetState();
  }

  Future<void> _completeTodo(TodoItem item) async {
    if (item.done || _levelUpPending) return;
    _markDoneToday();
    setState(() {
      item.done = true;
      item.active = false;
      _gs.mainChar.currentExp += kExpIncrement;
      _successUntilMs = _nowMs + kFps;
      _floatTexts.add(FloatingTextData(
        text: 'EXP +$kExpIncrement',
        startX: 200, startY: 140,
        color: Colors.black,
        durationFrames: (1.2 * kFps).toInt(),
      ));
    });
    if (item.firestoreId != null) {
      _locallyCompletedIds.add(item.firestoreId!); // 스트림 이중 지급 방지
      try {
        final tasksCol = _firestore.collection('users').doc(_userId).collection('tasks');
        final ref = tasksCol.doc(item.firestoreId);
        await ref.update({'is_completed': true});
        // 게임엔 하위 단계만 보이므로, 마지막 단계를 여기서 끝내면 원본도 완료로 맞춘다(할 일 탭과 동일).
        final pid = (await ref.get()).data()?['parent_id'] as String?;
        if (pid != null) {
          final siblings = await tasksCol.where('parent_id', isEqualTo: pid).get();
          if (siblings.docs.every((d) => d.data()['is_completed'] == true)) {
            await tasksCol.doc(pid).update({'is_completed': true});
          }
        }
      } catch (_) {}
    }
    _savePetState();
  }

  Future<void> _savePetState() async {
    try {
      final c = _gs.mainChar;
      await _firestore.collection('users').doc(_userId).set({
        'pet_state': {
          'level': c.level,
          'current_exp': c.currentExp,
          'max_exp': c.maxExp,
          'duck': {'level': _gs.duckChar.level, 'current_exp': _gs.duckChar.currentExp, 'max_exp': _gs.duckChar.maxExp},
          'rabbit': {'level': _gs.rabbitChar.level, 'current_exp': _gs.rabbitChar.currentExp, 'max_exp': _gs.rabbitChar.maxExp},
          'cat': {'level': _gs.catChar.level, 'current_exp': _gs.catChar.currentExp, 'max_exp': _gs.catChar.maxExp},
          // 불러오기 전에 저장되면 저장된 날짜를 null로 덮어쓰므로, 불러온 뒤에만 기록한다.
          if (_petStateLoaded) 'last_check_date': _lastCheckDate,
          if (_petStateLoaded) 'last_done_date': _lastDoneDate,
          'updated_at': FieldValue.serverTimestamp(),
        }
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  void _toggleMusic() {
    setState(() => _gs.isMusicOn = !_gs.isMusicOn);
    if (_gs.isMusicOn) {
      _startMusic();
    } else {
      _audio.pause();
    }
  }

  void _toggleLock() {
    setState(() {
      _locked = !_locked;
      _addPopup(_locked ? '할 일이 고정되었습니다.' : '고정이 해제되었습니다.',
          (1.5 * kFps).toInt());
      final isAllDone = _todos.isNotEmpty && _todos.every((t) => t.done);
      _triggerAllowed = _locked && !isAllDone ? true : false;
    });
  }

  Future<void> _editTodoText(TodoItem item) async {
    if (_locked) return;
    final ctrl = TextEditingController(
        text: item.text == '할 일을 입력하세요' ? '' : item.text);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('할 일 수정'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 20,
          decoration: const InputDecoration(hintText: '내용을 입력하세요'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('확인')),
        ],
      ),
    );
    if (result != null) {
      setState(() {
        item.text = result.trim().isEmpty ? '할 일을 입력하세요' : result.trim();
      });
    }
  }

  @override
  void dispose() {
    _tasksSub?.cancel();
    _ticker.dispose();
    _dailyTimer?.cancel();
    _audio.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ─── BUILD ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      body: Stack(children: [
        _bg('assets/images/동물 배경.png', size),
        SafeArea(child: _mainContent(size)),
        ..._buildFloatTexts(),
        ..._buildPopups(),
        if (_showCollection) _collectionOverlay(size),
      ]),
    );
  }

  Widget _bg(String asset, Size size) => SizedBox(
        width: size.width, height: size.height,
        child: Image.asset(asset, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) =>
                Container(color: const Color(0xFFFFF8F0))),
      );

  Widget _mainContent(Size size) {
    final c = _gs.mainChar;
    final charSize = 120.0 + (c.level * 10.0);
    final isAllDone = _todos.isNotEmpty && _todos.every((t) => t.done);
    final isClick = _nowMs < _successUntilMs ||
        (_locked && isAllDone && _nowMs < _allDoneUntilMs);
    final charImg = isClick ? c.currentClickImage : c.currentIdleImage;

    return Column(children: [
      _topBar(c),
      _lockPin(),
      _charArea(c, charImg, charSize, isAllDone),
      _expGaugeSection(c),
      Expanded(child: _todoListView()),
      _bottomBar(),
    ]);
  }

  // Top bar
  Widget _topBar(PetCharacter c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [
          Text('LEVEL: ${c.level < 4 ? c.level : "MAX"} (${c.name})',
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _toggleMusic,
            child: Text(
              _gs.isMusicOn ? '🔊' : '🔇',
              style: const TextStyle(fontSize: 22),
            ),
          ),
          const Spacer(),
          _smallBtn('새로고침', Colors.grey.shade200, const Color(0xFF646464), () {
            _startTasksListener();
          }),
        ]),
      );

  // Lock pin
  Widget _lockPin() => GestureDetector(
        onTap: _toggleLock,
        child: _imgOrIcon(
          _locked ? 'assets/images/파란 압정.png' : 'assets/images/빨간 압정.png',
          32,
          fallbackIcon: _locked ? Icons.push_pin : Icons.push_pin_outlined,
          fallbackColor: _locked ? Colors.blue : Colors.red,
        ),
      );

  // Character area (with speech bubble and +/- buttons)
  Widget _charArea(PetCharacter c, String charImg, double charSize, bool isAllDone) {
    return SizedBox(
      height: charSize + 50,
      child: Stack(alignment: Alignment.topCenter, children: [
        Positioned(left: 16, top: 8, child: _speechBubble(isAllDone)),
        Positioned(top: 8, child: _charImage(charImg, charSize, c)),
        if (!_locked)
          Positioned(
            right: 16, top: 16,
            child: Column(children: [
              _plusMinusBtn('+', Colors.green,
                  () => setState(() => _todos.add(TodoItem(text: '할 일을 입력하세요')))),
              const SizedBox(height: 8),
              _plusMinusBtn('-', Colors.red, () {
                if (_todos.isNotEmpty) setState(() => _todos.removeLast());
              }),
            ]),
          ),
      ]),
    );
  }

  Widget _speechBubble(bool isAllDone) {
    if (_locked && isAllDone && _nowMs < _allDoneUntilMs) {
      return _bubbleWidget('최고에요!', Colors.black);
    }
    if (_gs.starvingFrames > 0) {
      final hasDone = _todos.any((t) => t.done);
      return _bubbleWidget(
        hasDone ? '배고파요...' : '밥 주세요',
        hasDone ? Colors.black : Colors.red,
      );
    }
    return const SizedBox.shrink();
  }

  Widget _bubbleWidget(String text, Color color) => CustomPaint(
        painter: _BubblePainter(),
        child: SizedBox(
          width: 110, height: 58,
          child: Align(
            alignment: const Alignment(0, -0.2),
            child: Text(text,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.bold, color: color)),
          ),
        ),
      );

  Widget _charImage(String assetPath, double size, PetCharacter c) =>
      SizedBox(
        width: size, height: size,
        child: Image.asset(assetPath, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Container(
              decoration: BoxDecoration(
                color: c.gaugeColor.withOpacity(0.7),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(
                child: Text('Lv.${c.level}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 22)),
              ),
            )),
      );

  // EXP gauge
  Widget _expGaugeSection(PetCharacter c) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: [
          Text('${c.currentExp.clamp(0, c.maxExp)} / ${c.maxExp}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          _expBar(c.currentExp, c.maxExp, c.gaugeColor),
        ]),
      );

  Widget _expBar(int cur, int max, Color color) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 22,
          child: Stack(fit: StackFit.expand, children: [
            Container(color: Colors.grey.shade300),
            FractionallySizedBox(
              widthFactor: (cur / max).clamp(0.0, 1.0),
              alignment: Alignment.centerLeft,
              child: Container(color: color),
            ),
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.black54, width: 1.5),
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ]),
        ),
      );

  // Todo list
  Widget _todoListView() => ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: _todos.length,
        itemBuilder: (_, i) => _todoItem(_todos[i]),
      );

  Widget _todoItem(TodoItem item) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        height: 50,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(children: [
            SizedBox.expand(
              child: Image.asset('assets/images/버튼 배경.png', fit: BoxFit.fill,
                  errorBuilder: (_, __, ___) => Container(
                    color: const Color(0xFFF5E6C8),
                  )),
            ),
            if (item.done)
              Container(color: Colors.green.withOpacity(0.12)),
            if (item.active)
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.blue, width: 2),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            Row(children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => _editTodoText(item),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 20, right: 8),
                    child: Text(
                      item.text,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: item.done
                            ? Colors.grey.shade600
                            : item.active
                                ? Colors.blue.shade700
                                : Colors.black87,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                        decoration: item.done ? TextDecoration.lineThrough : null,
                        shadows: const [
                          Shadow(
                            color: Color(0x33000000),
                            offset: Offset(0, 1),
                            blurRadius: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => _completeTodo(item),
                child: Container(
                  margin: const EdgeInsets.only(right: 10),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: item.done
                        ? Colors.green.shade500
                        : const Color(0xFFE07B39),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.2),
                        offset: const Offset(0, 2),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                  child: Text(
                    item.done ? '✓' : '완료',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ]),
          ]),
        ),
      );

  // Bottom bar
  Widget _bottomBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          GestureDetector(
            onTap: () => setState(() => _showCollection = true),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey),
              ),
              child: const Text('도감',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ]),
      );

  // Floating texts overlay
  List<Widget> _buildFloatTexts() => _floatTexts.map((ft) {
        final alpha = (ft.framesLeft / ft.maxFrames).clamp(0.0, 1.0);
        return Positioned(
          left: ft.startX - 30, top: ft.y,
          child: IgnorePointer(
            child: Opacity(
              opacity: alpha,
              child: Text(ft.text,
                  style: TextStyle(
                      color: ft.color,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      shadows: const [
                        Shadow(color: Colors.grey, offset: Offset(1, 1))
                      ])),
            ),
          ),
        );
      }).toList();

  // Popups overlay
  List<Widget> _buildPopups() => _popups.map((p) => Positioned(
        top: p.customY ?? 80, left: 0, right: 0,
        child: IgnorePointer(
          child: Center(
            child: Stack(children: [
              Text(p.text,
                  style: TextStyle(
                      color: Colors.grey.shade400,
                      fontWeight: FontWeight.bold,
                      fontSize: p.isSmall ? 14 : 20),
                  textAlign: TextAlign.center),
              Positioned(
                left: 2, top: 2,
                child: Text(p.text,
                    style: TextStyle(
                        color: Colors.grey.shade400,
                        fontWeight: FontWeight.bold,
                        fontSize: p.isSmall ? 14 : 20),
                    textAlign: TextAlign.center),
              ),
              Text(p.text,
                  style: TextStyle(
                      color: p.color,
                      fontWeight: FontWeight.bold,
                      fontSize: p.isSmall ? 14 : 20),
                  textAlign: TextAlign.center),
            ]),
          ),
        ),
      )).toList();

  // ─── COLLECTION OVERLAY ─────────────────────────────────────────────────

  Widget _collectionOverlay(Size size) {
    final chars = [_gs.mainChar, _gs.duckChar, _gs.rabbitChar, _gs.catChar];
    final unlocked = [
      true,
      _gs.mainChar.level >= 3,
      _gs.duckChar.level >= 3,
      _gs.rabbitChar.level >= 3,
    ];
    final lockLabels = [
      '',
      '(밥돌이 LV.3 필요)',
      _gs.mainChar.level >= 3 ? '(오리 LV.3 필요)' : '미해금',
      _gs.duckChar.level >= 3 ? '(토끼 LV.3 필요)' : '미해금',
    ];

    return GestureDetector(
      onTap: () => setState(() => _showCollection = false),
      child: Stack(children: [
        SizedBox.expand(
          child: Image.asset('assets/images/도감 배경.png', fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  Container(color: const Color(0xFFF5F0E8))),
        ),
        SafeArea(
          child: Column(children: [
            const SizedBox(height: 50),
            const Text('캐릭터 도감',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF3D2B1F))),
            const SizedBox(height: 16),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                children: [
                  // 4 characters
                  for (int i = 0; i < 4; i++)
                    GestureDetector(
                      onTap: unlocked[i] && i > 0
                          ? () async {
                              setState(() => _showCollection = false);
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CharRoomScreen(
                                    char: chars[i],
                                    gameState: _gs,
                                  ),
                                ),
                              );
                              _savePetState();
                              setState(() => _showCollection = true);
                            }
                          : null,
                      child: _collectionSlot(
                        unlocked[i] ? chars[i].currentIdleImage : null,
                        unlocked[i]
                            ? '${chars[i].name} (LV.${chars[i].level})'
                            : lockLabels[i],
                        unlocked[i],
                        unlocked[i] ? chars[i].gaugeColor : null,
                      ),
                    ),
                  // 5th slot always locked
                  _collectionSlot(
                    null,
                    _gs.catChar.level >= 3
                        ? '미해금'
                        : _gs.rabbitChar.level >= 3
                            ? '(고양이 LV.3 필요)'
                            : '미해금',
                    false, null,
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('화면을 클릭하면 돌아갑니다',
                  style: TextStyle(fontSize: 12, color: Color(0xFF3D2B1F))),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _collectionSlot(
      String? imgPath, String label, bool isUnlocked, Color? color) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      height: 85,
      child: Stack(children: [
        SizedBox.expand(
          child: Image.asset('assets/images/buttong.png', fit: BoxFit.fill,
              errorBuilder: (_, __, ___) => Container(
                decoration: BoxDecoration(
                  color: isUnlocked ? Colors.white : Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade400),
                ),
              )),
        ),
        if (!isUnlocked)
          Container(
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        Row(children: [
          const SizedBox(width: 20),
          SizedBox(
            width: 65, height: 65,
            child: imgPath != null
                ? Image.asset(imgPath,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.lock, size: 36, color: Colors.grey))
                : const Icon(Icons.lock, size: 36, color: Colors.grey),
          ),
          const SizedBox(width: 14),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: isUnlocked
                      ? const Color(0xFF3D2B1F)
                      : const Color(0xFF787060))),
        ]),
      ]),
    );
  }

  // ─── HELPERS ─────────────────────────────────────────────────────────────

  Widget _imgOrIcon(String asset, double size,
      {IconData? fallbackIcon, Color? fallbackColor}) =>
      SizedBox(
        width: size, height: size,
        child: Image.asset(asset,
            errorBuilder: (_, __, ___) => Icon(fallbackIcon,
                size: size * 0.85, color: fallbackColor ?? Colors.black54)),
      );

  Widget _smallBtn(String label, Color bg, Color fg, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
              color: bg, borderRadius: BorderRadius.circular(8)),
          child: Text(label, style: TextStyle(fontSize: 12, color: fg)),
        ),
      );

  Widget _plusMinusBtn(String label, Color color, VoidCallback onTap) =>
      GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38, height: 30,
          decoration: BoxDecoration(
              color: Colors.grey.shade200,
              borderRadius: BorderRadius.circular(8)),
          child: Center(
            child: Text(label,
                style: TextStyle(
                    color: color, fontSize: 20, fontWeight: FontWeight.bold)),
          ),
        ),
      );
}

// ─── SPEECH BUBBLE PAINTER ───────────────────────────────────────────────────
class _BubblePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final bubbleH = size.height - 12;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, bubbleH),
          const Radius.circular(10)))
      ..moveTo(size.width * 0.65, bubbleH)
      ..lineTo(size.width * 0.78, size.height)
      ..lineTo(size.width * 0.52, bubbleH)
      ..close();

    canvas.drawPath(path,
        Paint()..color = Colors.white..style = PaintingStyle.fill);
    canvas.drawPath(
        path,
        Paint()
          ..color = Colors.grey.shade400
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_) => false;
}
