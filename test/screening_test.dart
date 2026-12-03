import 'package:flutter_test/flutter_test.dart';
import 'package:jibjunghapsida/models/screening.dart';

/// [aOften]개의 A문항, [bOften]개의 B문항에 3점(자주 그렇다), 나머지는 1점, C는 [c]점씩.
ScreeningResult make({int aOften = 0, int bOften = 0, int c = 0}) {
  final answers = <String, int>{};
  var a = 0, b = 0;
  for (final q in screeningQuestions) {
    switch (q.part) {
      case ScreeningPart.a:
        answers[q.id] = a++ < aOften ? 3 : 1;
      case ScreeningPart.b:
        answers[q.id] = b++ < bOften ? 3 : 1;
      case ScreeningPart.c:
        answers[q.id] = c;
    }
  }
  return ScreeningResult(answers);
}

void main() {
  test('문항 수는 초안대로 A12 · B8 · C3', () {
    int count(ScreeningPart p) => screeningQuestions.where((q) => q.part == p).length;
    expect([count(ScreeningPart.a), count(ScreeningPart.b), count(ScreeningPart.c)], [12, 8, 3]);
  });

  test('모든 A·B 문항은 6각형 영역 중 하나에 속함', () {
    final keys = screeningAxes.map((a) => a.key).toSet();
    expect(screeningAxes.length, 6);
    for (final q in screeningQuestions.where((q) => q.part != ScreeningPart.c)) {
      expect(keys.contains(q.axis), isTrue, reason: q.id);
    }
  });

  test('A파트 단계 경계: 0~3개 1단계, 4~7개 2단계, 8개 이상 3단계', () {
    expect(make(aOften: 3).stageA, 1);
    expect(make(aOften: 4).stageA, 2);
    expect(make(aOften: 7).stageA, 2);
    expect(make(aOften: 8).stageA, 3);
  });

  test('B파트 단계 경계: 0~2개 1단계, 3~5개 2단계, 6개 이상 3단계', () {
    expect(make(bOften: 2).stageB, 1);
    expect(make(bOften: 3).stageB, 2);
    expect(make(bOften: 6).stageB, 3);
  });

  test('C 합계 8점 이상이면 한 단계씩 올리고, 3단계는 그대로', () {
    final r = make(aOften: 4, bOften: 6, c: 3); // C = 9
    expect(r.sumC, 9);
    expect(r.stageA, 3);
    expect(r.stageB, 3);
    expect(make(aOften: 4, c: 2).stageA, 2); // C = 6, 그대로
  });

  test('단계에 따라 설정이 정해짐', () {
    final p1 = make().recommendedPrefs;
    expect([p1.unitMinutes, p1.breakEveryMin, p1.replyStyle, p1.contractShortcut], [15, 90, 'basic', 'none']);
    final p3 = make(aOften: 8, bOften: 6).recommendedPrefs;
    expect([p3.unitMinutes, p3.breakEveryMin, p3.replyStyle, p3.contractShortcut], [5, 45, 'short_example', 'pinned']);
  });

  test('건너뛰면 모든 설정이 1단계', () {
    final r = ScreeningResult.skipped();
    expect([r.stageA, r.stageB], [1, 1]);
    expect(r.recommendedPrefs.unitMinutes, 15);
    expect(r.suggestProfessional, isFalse);
  });

  test('전문가 상담 안내는 3단계이면서 생활 지장이 클 때만', () {
    expect(make(aOften: 8).suggestProfessional, isFalse);
    expect(make(aOften: 8, c: 3).suggestProfessional, isTrue);
  });

  test('영역 점수는 0~1, 전부 4점이면 1', () {
    final all4 = ScreeningResult({for (final q in screeningQuestions) q.id: 4});
    expect(all4.axisScores.values.every((v) => v == 1.0), isTrue);
    expect(ScreeningResult(const {}).axisScores.values.every((v) => v == 0.0), isTrue);
  });
}
