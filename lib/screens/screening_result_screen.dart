import 'package:flutter/material.dart';

import '../models/screening.dart';
import '../services/screening_service.dart';
import '../widgets/radar_chart.dart';
import 'screening_guide_screen.dart';
import 'screening_screen.dart';

const _purple = Color(0xFF8B7CF6);

/// 검사 결과: 6각형 그래프 + 나에게 맞춘 설정. 설정 화면에서 언제든 다시 열 수 있다.
class ScreeningResultScreen extends StatefulWidget {
  final String userId;
  final bool afterTest; // 방금 검사를 마치고 온 경우 "시작하기" 버튼을 보여준다
  const ScreeningResultScreen({super.key, required this.userId, this.afterTest = false});

  @override
  State<ScreeningResultScreen> createState() => _ScreeningResultScreenState();
}

class _ScreeningResultScreenState extends State<ScreeningResultScreen> {
  late Future<(ScreeningResult?, UserPrefs)> _load;

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<(ScreeningResult?, UserPrefs)> _fetch() async =>
      (await ScreeningService.latest(widget.userId), await ScreeningService.loadPrefs(widget.userId));

  Future<void> _retake() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ScreeningScreen(userId: widget.userId)),
    );
    if (mounted) setState(() => _load = _fetch());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('나에게 맞춘 결과'),
        automaticallyImplyLeading: !widget.afterTest,
      ),
      body: FutureBuilder<(ScreeningResult?, UserPrefs)>(
        future: _load,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('결과를 불러오지 못했어요: ${snap.error}'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final (result, prefs) = snap.data!;
          if (result == null || result.skipped) return _empty();
          return _body(result, prefs);
        },
      ),
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('📝', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 12),
            const Text('아직 검사 결과가 없어요', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            const Text('3분이면 나에게 맞는 설정을 찾을 수 있어요.', textAlign: TextAlign.center),
            const SizedBox(height: 20),
            ElevatedButton(onPressed: _retake, child: const Text('검사하기')),
          ]),
        ),
      );

  Widget _body(ScreeningResult r, UserPrefs prefs) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final card = dark ? const Color(0xFF2C2824) : Colors.white;
    final muted = dark ? Colors.white60 : const Color(0xFF8A8078);
    final scores = r.axisScores;
    final ranked = screeningAxes.toList()..sort((a, b) => scores[b.key]!.compareTo(scores[a.key]!));
    final focus = ranked.where((a) => scores[a.key]! >= 0.34).take(2).toList();
    final date = r.completedAt;

    Widget section(Widget child) => Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(20)),
          child: child,
        );

    final settingLines = <String>[
      '할 일을 ${prefs.unitMinutes}분 단위로 잘게 나눠 드릴게요.',
      '오늘 일정을 배치할 때 ${prefs.breakEveryMin}분마다 쉬는 시간을 넣을게요.',
      const {
        'basic': '핑이가 평소처럼 답할게요.',
        'short': '핑이가 짧은 문장으로 답할게요.',
        'short_example': '핑이가 짧은 문장과 예시를 함께 들어 답할게요.',
      }[prefs.replyStyle]!,
      if (prefs.contractShortcut == 'home') '홈 화면에 계약서 검사 바로가기를 둘게요.',
      if (prefs.contractShortcut == 'pinned') '홈 화면 맨 위에 계약서 검사를 두고 쓰는 법을 알려 드릴게요.',
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
      children: [
        if (date != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10, left: 4),
            child: Text('${date.year}.${date.month}.${date.day} 검사',
                style: TextStyle(color: muted, fontSize: 12.5)),
          ),
        section(Column(children: [
          const Text('영역별로 보면', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('꼭짓점이 바깥쪽일수록 핑이의 도움이 더 필요한 영역이에요.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: muted)),
          const SizedBox(height: 4),
          RadarChart(
            values: [for (final a in screeningAxes) scores[a.key]!],
            labels: [for (final a in screeningAxes) a.name],
          ),
          Text(
            focus.isEmpty
                ? '전반적으로 여유 있는 편이에요. 필요할 때 핑이를 불러주세요!'
                : '특히 ${focus.map((a) => "'${a.name}'").join(', ')} 쪽을 더 신경 써서 도와드릴게요.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, height: 1.5),
          ),
        ])),
        section(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('생활 속 어려움', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const Spacer(),
            Text(r.highLifeImpact ? '많이 곤란했어요' : (r.sumC >= 4 ? '가끔 곤란했어요' : '크게 곤란하지 않았어요'),
                style: const TextStyle(color: _purple, fontWeight: FontWeight.w600, fontSize: 13)),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: r.sumC / 12,
              minHeight: 10,
              backgroundColor: const Color(0xFFEDE9FF),
              valueColor: const AlwaysStoppedAnimation(_purple),
            ),
          ),
          const SizedBox(height: 8),
          Text('학교·일, 관계, 돈·계약 처리에서 지난 6개월 동안 곤란했던 정도예요.',
              style: TextStyle(fontSize: 12.5, color: muted)),
        ])),
        section(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('나에게 맞춘 설정', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          for (final line in settingLines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(Icons.check_circle, size: 18, color: _purple),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(line, style: const TextStyle(fontSize: 14, height: 1.45))),
              ]),
            ),
          Text('설정 화면에서 언제든 직접 바꿀 수 있어요.', style: TextStyle(fontSize: 12.5, color: muted)),
        ])),
        if (r.suggestProfessional)
          section(Text(
            '요즘 생활에서 곤란한 일이 많았다면, 가까운 정신건강의학과나 정신건강복지센터에서 '
            '정확한 평가를 받아 보는 것도 도움이 될 수 있어요.',
            style: TextStyle(fontSize: 13.5, height: 1.6, color: dark ? Colors.white : const Color(0xFF2D2A24)),
          )),
        OutlinedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ScreeningGuideScreen(result: r)),
          ),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('영역별 자세한 설명 보기'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            foregroundColor: _purple,
            side: const BorderSide(color: _purple),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
        const SizedBox(height: 10),
        if (widget.afterTest)
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: const Text('이 설정으로 시작하기'),
          )
        else
          TextButton(onPressed: _retake, child: const Text('다시 검사하기 (설정이 검사 결과에 맞춰 다시 바뀌어요)')),
        const SizedBox(height: 12),
        Text('이 결과는 진단이 아니며, 앱을 나에게 맞추는 데에만 쓰여요.',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: muted)),
      ],
    );
  }
}
