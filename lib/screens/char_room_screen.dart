import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../models/game_data.dart';

const int _kFps = 60;
const int _kExpInc = 200;

final _rndColors = [
  Colors.red, Colors.blue, Colors.green,
  Colors.purple, const Color(0xFFFE8EA4), Colors.orange,
];

class CharRoomScreen extends StatefulWidget {
  final PetCharacter char;
  final GameState gameState;

  const CharRoomScreen({
    super.key,
    required this.char,
    required this.gameState,
  });

  @override
  State<CharRoomScreen> createState() => _CharRoomScreenState();
}

class _CharRoomScreenState extends State<CharRoomScreen>
    with TickerProviderStateMixin {

  List<TodoItem> _todos = [];
  final List<PopupData> _popups = [];
  final List<FloatingTextData> _floatTexts = [];

  bool _locked = false;
  bool _levelUpPending = false;
  int _levelUpAtMs = 0;
  int _successUntilMs = 0;
  int _allDoneUntilMs = 0;
  bool _triggerAllowed = false;
  int _overflowExp = 0;

  late DateTime _todayDate;
  bool _hasCheckedPenalty = false;

  late Ticker _ticker;
  int _nowMs = 0;

  final _scroll = ScrollController();

  PetCharacter get _c => widget.char;
  GameState get _gs => widget.gameState;

  @override
  void initState() {
    super.initState();
    _todayDate = _dateOnly(DateTime.now());
    _todos = List.generate(3, (_) => TodoItem(text: '할 일을 입력하세요'));
    _ticker = createTicker(_onTick)..start();
  }

  DateTime _dateOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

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
        final bonus = _c.clearBonusExp;
        _c.currentExp += bonus;
        _addPopup('할 일을 전부 완료하여 경험치가 부여됩니다.',
            (2.5 * _kFps).toInt(), isSmall: true, customY: 265);
        _floatTexts.add(FloatingTextData(
          text: '+$bonus',
          startX: 200, startY: 115,
          color: Colors.black,
          durationFrames: (1.5 * _kFps).toInt(),
        ));
      }
      if (!isAllDone) _triggerAllowed = _locked;

      // Level up
      if (_c.currentExp >= _c.maxExp && _c.level < 5 && !_levelUpPending) {
        _levelUpPending = true;
        _levelUpAtMs = _nowMs + 1000;
        _successUntilMs = _levelUpAtMs;
        _overflowExp = _c.currentExp - _c.maxExp;
      }
      if (_levelUpPending && _nowMs >= _levelUpAtMs) {
        _c.level++;
        _c.maxExp += _c.maxExpStep;
        _c.currentExp = _c.level >= 5 ? 0 : _overflowExp;
        _overflowExp = 0;
        _levelUpPending = false;
        _addPopup('${_c.name} LEVEL UP! ${_c.level}단계!',
            (2 * _kFps).toInt());
      }

      // Daily penalty
      final now = DateTime.now();
      final today = _dateOnly(now);
      if (today.isAfter(_todayDate)) {
        if (!_hasCheckedPenalty) {
          final hasDone = _todos.any((t) => t.done);
          if (!hasDone) {
            _c.currentExp = max(0, _c.currentExp - 100);
            if (_gs.starvingFrames <= 0) _gs.starvingFrames = 5 * _kFps;
            _addPopup('${_c.name}에게 밥을 주세요!',
                (3 * _kFps).toInt(), color: Colors.black);
          }
          _hasCheckedPenalty = true;
        }
        for (var t in _todos) {
          t.done = false;
          t.text = '할 일을 입력하세요';
          t.active = false;
        }
        _locked = false;
        _todayDate = today;
        _hasCheckedPenalty = false;
      }
    });
  }

  void _addPopup(String text, int frames,
      {Color? color, bool isSmall = false, double? customY}) {
    _popups.add(PopupData(
      text: text,
      color: color ?? _rndColors[Random().nextInt(_rndColors.length)],
      durationFrames: frames,
      isSmall: isSmall,
      customY: customY,
    ));
  }

  void _completeTodo(TodoItem item) {
    if (item.done || _levelUpPending) return;
    setState(() {
      item.done = true;
      item.active = false;
      _c.currentExp += _kExpInc;
      _successUntilMs = _nowMs + _kFps;
      _floatTexts.add(FloatingTextData(
        text: 'EXP +$_kExpInc',
        startX: 200, startY: 140,
        color: Colors.black,
        durationFrames: (1.2 * _kFps).toInt(),
      ));
    });
  }

  void _toggleLock() {
    setState(() {
      _locked = !_locked;
      _addPopup(_locked ? '할 일이 고정되었습니다.' : '고정이 해제되었습니다.',
          (1.5 * _kFps).toInt());
      final isAllDone = _todos.isNotEmpty && _todos.every((t) => t.done);
      _triggerAllowed = _locked && !isAllDone;
    });
  }

  Future<void> _editTodoText(TodoItem item) async {
    if (_locked) return;
    final ctrl = TextEditingController(
        text: item.text == '할 일을 입력하세요' ? '' : item.text);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${_c.name} 할 일 수정'),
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
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ─── BUILD ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      body: Stack(children: [
        _bg(size),
        SafeArea(child: _mainContent(size)),
        ..._buildFloatTexts(),
        ..._buildPopups(),
      ]),
    );
  }

  Widget _bg(Size size) => Container(color: const Color(0xFFF5F3FF));

  Widget _mainContent(Size size) {
    final charSize = 130.0;
    final isAllDone = _todos.isNotEmpty && _todos.every((t) => t.done);
    final isClick = _nowMs < _successUntilMs ||
        (_locked && isAllDone && _nowMs < _allDoneUntilMs);
    final charImg = isClick ? _c.currentClickImage : _c.currentIdleImage;

    return Column(children: [
      _topBar(),
      _lockPin(),
      _charArea(charImg, charSize, isAllDone),
      _expGaugeSection(),
      Expanded(child: _todoListView()),
      _bottomBar(),
    ]);
  }

  Widget _topBar() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(children: [
          Text(
            'LEVEL: ${_c.level < 5 ? _c.level : "MAX"} (${_c.name})',
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {
              widget.gameState.isMusicOn = !widget.gameState.isMusicOn;
              setState(() {});
            },
            child: _imgOrIcon(
              _gs.isMusicOn ? 'assets/images/스피커.png' : 'assets/images/음소거.png',
              30,
              fallbackIcon: _gs.isMusicOn ? Icons.volume_up : Icons.volume_off,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: () => setState(() {
              for (var t in _todos) {
                t.done = false;
                t.text = '할 일을 입력하세요';
                t.active = false;
              }
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(8)),
              child: const Text('새로고침',
                  style: TextStyle(fontSize: 12, color: Color(0xFF646464))),
            ),
          ),
        ]),
      );

  Widget _lockPin() => GestureDetector(
        onTap: _toggleLock,
        child: _imgOrIcon(
          _locked ? 'assets/images/파란 압정.png' : 'assets/images/빨간 압정.png',
          32,
          fallbackIcon: _locked ? Icons.push_pin : Icons.push_pin_outlined,
          fallbackColor: _locked ? Colors.blue : Colors.red,
        ),
      );

  Widget _charArea(String charImg, double charSize, bool isAllDone) =>
      SizedBox(
        height: charSize + 50,
        child: Stack(alignment: Alignment.topCenter, children: [
          Positioned(left: 16, top: 8, child: _speechBubble(isAllDone)),
          Positioned(top: 8, child: _charImage(charImg, charSize)),
          if (!_locked)
            Positioned(
              right: 16, top: 16,
              child: Column(children: [
                _plusMinusBtn('+', Colors.green,
                    () => setState(() =>
                        _todos.add(TodoItem(text: '할 일을 입력하세요')))),
                const SizedBox(height: 8),
                _plusMinusBtn('-', Colors.red, () {
                  if (_todos.isNotEmpty) setState(() => _todos.removeLast());
                }),
              ]),
            ),
        ]),
      );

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

  Widget _charImage(String assetPath, double size) => SizedBox(
        width: size, height: size,
        child: Image.asset(assetPath, fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => Container(
              decoration: BoxDecoration(
                color: _c.gaugeColor.withOpacity(0.7),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Center(
                child: Text('Lv.${_c.level}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 22)),
              ),
            )),
      );

  Widget _expGaugeSection() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(children: [
          Text('${_c.currentExp.clamp(0, _c.maxExp)} / ${_c.maxExp}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          _expBar(_c.currentExp, _c.maxExp, _c.gaugeColor),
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
          ]),
        ),
      );

  Widget _todoListView() => ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: _todos.length,
        itemBuilder: (_, i) => _todoItem(_todos[i]),
      );

  Widget _todoItem(TodoItem item) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        height: 50,
        decoration: BoxDecoration(
          color: item.done ? const Color(0xFFF0FDF4) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: item.active
              ? Border.all(color: const Color(0xFF8B7CF6), width: 1.5)
              : null,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(children: [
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
                        ? Colors.grey.shade400
                        : item.active
                            ? const Color(0xFF8B7CF6)
                            : Colors.black87,
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    decoration: item.done ? TextDecoration.lineThrough : null,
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
                color: item.done ? const Color(0xFF43A047) : const Color(0xFF8B7CF6),
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(
                    color: (item.done ? const Color(0xFF43A047) : const Color(0xFF8B7CF6))
                        .withOpacity(0.3),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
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
      );

  Widget _bottomBar() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          GestureDetector(
            onTap: () => Navigator.pop(context),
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

  List<Widget> _buildPopups() => _popups.map((p) => Positioned(
        top: p.customY ?? 80, left: 0, right: 0,
        child: IgnorePointer(
          child: Center(
            child: Text(p.text,
                style: TextStyle(
                    color: p.color,
                    fontWeight: FontWeight.bold,
                    fontSize: p.isSmall ? 14 : 20,
                    shadows: [
                      Shadow(
                          color: Colors.grey.shade400,
                          offset: const Offset(2, 2))
                    ]),
                textAlign: TextAlign.center),
          ),
        ),
      )).toList();

  Widget _imgOrIcon(String asset, double size,
      {IconData? fallbackIcon, Color? fallbackColor}) =>
      SizedBox(
        width: size, height: size,
        child: Image.asset(asset,
            errorBuilder: (_, __, ___) => Icon(fallbackIcon,
                size: size * 0.85, color: fallbackColor ?? Colors.black54)),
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
