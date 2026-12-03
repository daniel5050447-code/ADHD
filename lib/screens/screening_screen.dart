import 'package:flutter/material.dart';

import '../models/screening.dart';
import '../services/screening_service.dart';
import 'screening_result_screen.dart';

const _purple = Color(0xFF8B7CF6);

/// 첫 실행 맞춤 설정 검사. [onboarding]이면 첫 로그인 때 뜬 것이라 건너뛰기를 보여준다.
class ScreeningScreen extends StatefulWidget {
  final String userId;
  final bool onboarding;
  const ScreeningScreen({super.key, required this.userId, this.onboarding = false});

  @override
  State<ScreeningScreen> createState() => _ScreeningScreenState();
}

class _ScreeningScreenState extends State<ScreeningScreen> {
  final _answers = <String, int>{};
  int _index = -1; // -1: 안내·동의 화면
  bool _consent = false;
  bool _saving = false;

  ScreeningQuestion get _q => screeningQuestions[_index];

  Future<void> _finish(ScreeningResult result) async {
    setState(() => _saving = true);
    try {
      await ScreeningService.save(widget.userId, result);
      if (!mounted) return;
      if (result.skipped) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('기본 설정으로 시작할게요. 설정 화면에서 언제든 검사할 수 있어요.'),
        ));
      } else {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => ScreeningResultScreen(userId: widget.userId, afterTest: true),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('저장하지 못했어요. 인터넷 연결을 확인하고 다시 눌러주세요. ($e)')),
      );
    }
  }

  void _answer(int score) {
    setState(() => _answers[_q.id] = score);
    Future.delayed(const Duration(milliseconds: 220), () {
      if (!mounted) return;
      if (_index == screeningQuestions.length - 1) {
        _finish(ScreeningResult(Map.of(_answers)));
      } else {
        setState(() => _index++);
      }
    });
  }

  void _back() {
    if (_index > 0) {
      setState(() => _index--);
    } else if (_index == 0) {
      setState(() => _index = -1);
    } else if (!widget.onboarding) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _back();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('나에게 맞춘 설정 찾기'),
          automaticallyImplyLeading: false,
          leading: (_index >= 0 || !widget.onboarding)
              ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: _saving ? null : _back)
              : null,
        ),
        body: SafeArea(
          child: _saving
              ? const Center(child: CircularProgressIndicator())
              : (_index < 0 ? _intro() : _question()),
        ),
      ),
    );
  }

  Widget _intro() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final boxColor = dark ? const Color(0xFF2C2824) : const Color(0xFFF4F1FD);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
      children: [
        const Text('🐣', style: TextStyle(fontSize: 52), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        const Text('나에게 맞는 설정을 찾아볼게요',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Text(
          '질문 ${screeningQuestions.length}개, 3분 정도 걸려요.\n'
          '답에 맞춰 할 일을 쪼개는 시간, 쉬는 간격, 핑이의 말투를 정해 드려요.',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14.5, height: 1.6),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: boxColor, borderRadius: BorderRadius.circular(16)),
          child: const Text(
            '이 검사는 진단이 아니에요. 병원 진단을 대신하지 않고, 앱을 나에게 맞추는 데에만 써요.',
            style: TextStyle(fontSize: 13.5, height: 1.6, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFDCD6EE)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('개인정보 수집·이용 안내',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text(
                '· 수집 항목: 문항별 응답과 결과\n'
                '· 이용 목적: 앱 맞춤 설정(다른 용도로 쓰지 않아요)\n'
                '· 보관 기간: 계정 데이터 삭제를 요청할 때까지\n'
                '· 건강과 관련된 정보라 민감정보에 해당할 수 있어요. 동의하지 않아도 앱은 기본 설정으로 쓸 수 있어요.',
                style: TextStyle(fontSize: 13, height: 1.65),
              ),
              CheckboxListTile(
                value: _consent,
                onChanged: (v) => setState(() => _consent = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: _purple,
                title: const Text('위 내용을 읽었고 동의해요', style: TextStyle(fontSize: 14)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        ElevatedButton(
          onPressed: _consent ? () => setState(() => _index = 0) : null,
          style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          child: const Text('시작하기', style: TextStyle(fontSize: 16)),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: widget.onboarding ? () => _finish(ScreeningResult.skipped()) : () => Navigator.pop(context),
          child: Text(widget.onboarding ? '건너뛰고 기본 설정으로 시작' : '다음에 할게요'),
        ),
      ],
    );
  }

  Widget _question() {
    final q = _q;
    final isC = q.part == ScreeningPart.c;
    final options = isC ? troubleOptions : frequencyOptions;
    final partTitle = const {
      ScreeningPart.a: '주의력과 실행',
      ScreeningPart.b: '이해와 판단',
      ScreeningPart.c: '생활 속 어려움',
    }[q.part]!;
    final guide = isC
        ? '위와 같은 어려움 때문에 지난 6개월 동안 얼마나 곤란했나요?'
        : '지난 6개월 동안의 내 모습을 떠올리며, 얼마나 자주 해당되는지 골라주세요.';
    final selected = _answers[q.id];
    final muted = Theme.of(context).brightness == Brightness.dark ? Colors.white60 : const Color(0xFF8A8078);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Text(partTitle, style: const TextStyle(color: _purple, fontWeight: FontWeight.bold)),
            const Spacer(),
            Text('${_index + 1} / ${screeningQuestions.length}', style: TextStyle(color: muted)),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: (_index + 1) / screeningQuestions.length,
              minHeight: 8,
              backgroundColor: const Color(0xFFEDE9FF),
              valueColor: const AlwaysStoppedAnimation(_purple),
            ),
          ),
          const SizedBox(height: 28),
          Text(guide, style: TextStyle(fontSize: 13.5, color: muted, height: 1.5)),
          const SizedBox(height: 10),
          Text(
            isC ? '${q.text} 얼마나 곤란했나요?' : q.text,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, height: 1.45),
          ),
          const SizedBox(height: 24),
          Expanded(
            child: ListView.separated(
              itemCount: options.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, score) {
                final isSel = selected == score;
                return SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    onPressed: () => _answer(score),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: isSel ? _purple : null,
                      foregroundColor: isSel ? Colors.white : null,
                      side: BorderSide(color: isSel ? _purple : const Color(0xFFD0C8FA), width: 1.5),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    child: Text(options[score],
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
