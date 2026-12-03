import 'package:flutter/material.dart';

import '../models/screening.dart';

const _purple = Color(0xFF8B7CF6);

/// 영역별 자세한 설명 (결과 화면에서 따로 여는 페이지).
class ScreeningGuideScreen extends StatelessWidget {
  final ScreeningResult result;
  const ScreeningGuideScreen({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = dark ? const Color(0xFF2C2824) : Colors.white;
    final muted = dark ? Colors.white60 : const Color(0xFF8A8078);
    final scores = result.axisScores;

    return Scaffold(
      appBar: AppBar(title: const Text('영역별 자세한 설명')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
            child: Text(
              '6개 영역은 검사 문항을 비슷한 것끼리 묶은 거예요. 막대가 길수록 그 영역에서 '
              '핑이의 도움이 더 필요하다는 뜻이고, 잘하고 못하고를 나누는 점수는 아니에요.',
              style: TextStyle(fontSize: 13.5, height: 1.6, color: muted),
            ),
          ),
          for (final axis in screeningAxes)
            _AxisCard(axis: axis, score: scores[axis.key]!, card: card, muted: muted),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('검사에 대해', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text(
                '이 검사는 WHO 성인 ADHD 자기보고 척도와 경계선 지능 성인 선별 체크리스트의 구성 방식을 '
                '참고해 앱에 맞게 새로 쓴 문항이에요. 진단 도구가 아니며, 할 일을 쪼개는 시간과 쉬는 간격, '
                '핑이의 말투를 맞추는 데에만 사용해요. 결과가 걱정된다면 전문가와 상담해 보세요.',
                style: TextStyle(fontSize: 13, height: 1.65, color: muted),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _AxisCard extends StatelessWidget {
  final ScreeningAxis axis;
  final double score;
  final Color card;
  final Color muted;
  const _AxisCard({required this.axis, required this.score, required this.card, required this.muted});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(axis.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const Spacer(),
          Text(axisLevelLabel(score),
              style: const TextStyle(color: _purple, fontWeight: FontWeight.w600, fontSize: 13)),
        ]),
        const SizedBox(height: 4),
        Text(axis.summary, style: TextStyle(fontSize: 12.5, color: muted)),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: score,
            minHeight: 8,
            backgroundColor: const Color(0xFFEDE9FF),
            valueColor: const AlwaysStoppedAnimation(_purple),
          ),
        ),
        const SizedBox(height: 12),
        Text(axis.detail, style: const TextStyle(fontSize: 14, height: 1.6)),
        const SizedBox(height: 12),
        const Text('이렇게 해보세요', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        for (final tip in axis.tips)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('· $tip', style: const TextStyle(fontSize: 13.5, height: 1.5)),
          ),
        const SizedBox(height: 12),
        const Text('앱에서 이렇게 도와줘요', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final h in axis.appHelp)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _purple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(h,
                  style: const TextStyle(fontSize: 12.5, color: _purple, fontWeight: FontWeight.w600)),
            ),
        ]),
      ]),
    );
  }
}
