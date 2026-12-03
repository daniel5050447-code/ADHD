// 첫 실행 맞춤 설정 검사 (진단 도구 아님).
// 문항·채점·설정 반영 기준은 「집중합시다 첫 실행 맞춤 설정 검사지 초안」(2026-12)을 따른다.
// 기준 개수는 임시 값이라, 사용성 설문 후 바뀌면 이 파일의 상수만 고치면 된다.

const screeningVersion = '2026-12-draft';

enum ScreeningPart { a, b, c }

class ScreeningQuestion {
  final String id;
  final String text;
  final ScreeningPart part;
  final String axis; // A·B 문항만 (6각형 영역 키), C는 빈 값
  const ScreeningQuestion(this.id, this.text, this.part, [this.axis = '']);
}

const frequencyOptions = ['전혀 그렇지 않다', '드물게 그렇다', '가끔 그렇다', '자주 그렇다', '매우 자주 그렇다'];
const troubleOptions = ['전혀 아니다', '조금 곤란했다', '어느 정도 곤란했다', '많이 곤란했다', '매우 많이 곤란했다'];

const screeningQuestions = <ScreeningQuestion>[
  ScreeningQuestion('A1', '해야 할 일을 시작하기까지 오래 미루게 된다.', ScreeningPart.a, 'start'),
  ScreeningQuestion('A2', '할 일의 순서를 정하지 못해 손을 놓고 있을 때가 있다.', ScreeningPart.a, 'start'),
  ScreeningQuestion('A3', '지루한 일을 하다 보면 금방 다른 생각이나 다른 일로 넘어간다.', ScreeningPart.a, 'focus'),
  ScreeningQuestion('A4', '마무리 단계에서 집중이 풀려 일을 끝내지 못한다.', ScreeningPart.a, 'focus'),
  ScreeningQuestion('A5', '약속이나 마감, 챙겨야 할 물건을 깜빡한다.', ScreeningPart.a, 'memory'),
  ScreeningQuestion('A6', '다른 사람이 말하는 도중에 내용을 놓쳐 다시 물어보게 된다.', ScreeningPart.a, 'focus'),
  ScreeningQuestion('A7', '꼼꼼히 봐야 하는 일에서 실수가 잦다.', ScreeningPart.a, 'focus'),
  ScreeningQuestion('A8', '시간이 얼마나 지났는지 감이 오지 않아 늦거나 서두르게 된다.', ScreeningPart.a, 'memory'),
  ScreeningQuestion('A9', '오래 앉아 있어야 할 때 몸을 움직이거나 일어나고 싶어진다.', ScreeningPart.a, 'impulse'),
  ScreeningQuestion('A10', '줄을 서거나 차례를 기다리는 것이 힘들다.', ScreeningPart.a, 'impulse'),
  ScreeningQuestion('A11', '다른 사람의 말이 끝나기 전에 끼어들거나 대답해 버린다.', ScreeningPart.a, 'impulse'),
  ScreeningQuestion('A12', '깊이 생각하지 않고 결정하거나 물건을 사서 나중에 후회한다.', ScreeningPart.a, 'impulse'),
  ScreeningQuestion('B1', '설명을 한 번 들어서는 이해가 잘 안 되어 여러 번 다시 듣는다.', ScreeningPart.b, 'understand'),
  ScreeningQuestion('B2', '글이 길면 핵심 내용이 무엇인지 찾기 어렵다.', ScreeningPart.b, 'understand'),
  ScreeningQuestion('B3', '내 생각을 말이나 글로 정리해서 전하기 어렵다.', ScreeningPart.b, 'understand'),
  ScreeningQuestion('B4', '처음 하는 일은 방법을 익히는 데 남들보다 오래 걸린다.', ScreeningPart.b, 'understand'),
  ScreeningQuestion('B5', '계산하기, 돈 관리, 요금 확인 같은 일이 어렵다.', ScreeningPart.b, 'understand'),
  ScreeningQuestion('B6', '상대의 농담이나 돌려 말하는 뜻을 알아차리지 못할 때가 있다.', ScreeningPart.b, 'social'),
  ScreeningQuestion('B7', '누가 부탁하거나 권하면 싫어도 거절하기 어렵다.', ScreeningPart.b, 'social'),
  ScreeningQuestion('B8', '계획이 틀어지거나 예상하지 못한 일이 생기면 크게 당황한다.', ScreeningPart.b, 'social'),
  ScreeningQuestion('C1', '학교 생활이나 일을 할 때', ScreeningPart.c),
  ScreeningQuestion('C2', '가족이나 친구와의 관계에서', ScreeningPart.c),
  ScreeningQuestion('C3', '돈, 계약, 서류를 처리할 때', ScreeningPart.c),
];

class ScreeningAxis {
  final String key;
  final String name; // 6각형 꼭짓점 이름
  final String summary; // 한 줄 설명
  final String detail; // 이 영역이 뜻하는 것
  final List<String> tips; // 생활 팁
  final List<String> appHelp; // 앱에서 도와주는 기능
  const ScreeningAxis(this.key, this.name, this.summary, this.detail, this.tips, this.appHelp);
}

const screeningAxes = <ScreeningAxis>[
  ScreeningAxis('start', '시작·계획', '할 일을 시작하고 순서를 정하는 힘',
      '해야 할 일을 시작하기까지 오래 걸리거나, 무엇부터 할지 정하지 못해 멈춰 있는 정도예요.',
      ['할 일을 "5분만 해보기"처럼 아주 작게 시작해 보세요.', '오늘 꼭 할 일은 하나만 먼저 고르세요.'],
      ['AI 과업 세분화', '오늘 일정 자동 배치']),
  ScreeningAxis('focus', '집중 유지', '하던 일에 주의를 붙잡아 두는 힘',
      '지루한 일에서 다른 생각으로 넘어가거나, 마무리 단계에서 집중이 풀리는 정도예요.',
      ['한 번에 한 가지 일만 화면에 띄워 두세요.', '짧게 집중하고 짧게 쉬는 리듬을 만들어 보세요.'],
      ['집중 타이머', '쉬는 시간이 들어간 자동 배치']),
  ScreeningAxis('memory', '기억·시간', '약속과 시간을 챙기는 힘',
      '약속·마감·물건을 깜빡하거나, 시간이 얼마나 지났는지 감을 놓치는 정도예요.',
      ['떠오른 일은 바로 앱에 적어 두세요.', '시간이 정해진 일은 시각을 함께 적어 두면 알림이 와요.'],
      ['할 일 알림', '아침 9시 오늘 할 일 요약', '캘린더']),
  ScreeningAxis('impulse', '충동 조절', '기다리고 한 번 더 생각하는 힘',
      '가만히 있기 힘들거나, 차례를 기다리기 어렵거나, 깊이 생각하지 않고 결정하는 정도예요.',
      ['큰 결정이나 결제 전에는 하루만 미뤄 보세요.', '몸이 근질거리면 짧게 움직이는 시간을 일정에 넣으세요.'],
      ['쉬는 시간이 들어간 자동 배치', '계약서 사기 검사']),
  ScreeningAxis('understand', '이해·소통', '설명을 이해하고 내 생각을 전하는 힘',
      '설명이나 긴 글을 이해하는 데 시간이 걸리거나, 생각을 정리해 전하기, 돈 계산이 어려운 정도예요.',
      ['긴 글은 핑이에게 요약해 달라고 해보세요.', '모르는 건 한 번 더 물어봐도 괜찮아요.'],
      ['문서·사진 요약', '짧고 쉬운 핑이 답변']),
  ScreeningAxis('social', '관계·감정', '관계 속 뜻을 알아차리고 감정을 다루는 힘',
      '돌려 말하는 뜻을 놓치거나, 싫은 부탁을 거절하기 어렵거나, 계획이 틀어지면 크게 당황하는 정도예요.',
      ['계약이나 돈 관련 부탁은 바로 답하지 말고 시간을 두세요.', '계획이 바뀌면 할 일을 다시 순서대로 정리해 보세요.'],
      ['계약서 사기 검사', '오늘 일정 다시 배치']),
];

class UserPrefs {
  final int unitMinutes; // 세분화 기본 단위
  final int breakEveryMin; // 자동 배치 휴식 간격
  final String replyStyle; // basic | short | short_example
  final String contractShortcut; // none | home | pinned
  const UserPrefs({
    this.unitMinutes = 15,
    this.breakEveryMin = 90,
    this.replyStyle = 'basic',
    this.contractShortcut = 'none',
  });

  factory UserPrefs.fromMap(Map<String, dynamic>? m) => UserPrefs(
        unitMinutes: (m?['unit_minutes'] as num?)?.toInt() ?? 15,
        breakEveryMin: (m?['break_every_min'] as num?)?.toInt() ?? 90,
        replyStyle: m?['reply_style'] as String? ?? 'basic',
        contractShortcut: m?['contract_shortcut'] as String? ?? 'none',
      );

  Map<String, dynamic> toMap() => {
        'unit_minutes': unitMinutes,
        'break_every_min': breakEveryMin,
        'reply_style': replyStyle,
        'contract_shortcut': contractShortcut,
      };

  UserPrefs copyWith({int? unitMinutes, int? breakEveryMin, String? replyStyle, String? contractShortcut}) =>
      UserPrefs(
        unitMinutes: unitMinutes ?? this.unitMinutes,
        breakEveryMin: breakEveryMin ?? this.breakEveryMin,
        replyStyle: replyStyle ?? this.replyStyle,
        contractShortcut: contractShortcut ?? this.contractShortcut,
      );
}

const replyStyleLabels = {'basic': '기본', 'short': '짧은 문장 위주', 'short_example': '짧은 문장과 예시 함께'};
const contractShortcutLabels = {'none': '표시 안 함', 'home': '홈에 바로가기', 'pinned': '홈 맨 위에 고정'};

class ScreeningResult {
  final Map<String, int> answers;
  final bool skipped;
  final DateTime? completedAt;

  ScreeningResult(this.answers, {this.skipped = false, this.completedAt});

  factory ScreeningResult.skipped() => ScreeningResult(const {}, skipped: true);

  int _sum(ScreeningPart p) => screeningQuestions
      .where((q) => q.part == p)
      .fold(0, (s, q) => s + (answers[q.id] ?? 0));

  // "자주 그렇다(3점)" 이상으로 답한 문항 수 — WHO 척도 판정 방식
  int _often(ScreeningPart p) =>
      screeningQuestions.where((q) => q.part == p && (answers[q.id] ?? 0) >= 3).length;

  int get sumA => _sum(ScreeningPart.a);
  int get sumB => _sum(ScreeningPart.b);
  int get sumC => _sum(ScreeningPart.c);
  int get oftenA => _often(ScreeningPart.a);
  int get oftenB => _often(ScreeningPart.b);

  bool get highLifeImpact => sumC >= 8;

  static int _stage(int count, int stage2From, int stage3From) =>
      count >= stage3From ? 3 : (count >= stage2From ? 2 : 1);

  // 생활 지장이 크면(C ≥ 8) 한 단계 올린다. 건너뛰면 모두 1단계.
  int get stageA => skipped ? 1 : (_stage(oftenA, 4, 8) + (highLifeImpact ? 1 : 0)).clamp(1, 3);
  int get stageB => skipped ? 1 : (_stage(oftenB, 3, 6) + (highLifeImpact ? 1 : 0)).clamp(1, 3);

  bool get suggestProfessional => !skipped && (stageA == 3 || stageB == 3) && highLifeImpact;

  /// 영역별 점수 0.0~1.0 (높을수록 도움이 더 필요한 영역)
  Map<String, double> get axisScores => {
        for (final axis in screeningAxes)
          axis.key: () {
            final qs = screeningQuestions.where((q) => q.axis == axis.key).toList();
            final sum = qs.fold(0, (s, q) => s + (answers[q.id] ?? 0));
            return qs.isEmpty ? 0.0 : sum / (qs.length * 4);
          }(),
      };

  UserPrefs get recommendedPrefs => UserPrefs(
        unitMinutes: const {1: 15, 2: 10, 3: 5}[stageA]!,
        breakEveryMin: const {1: 90, 2: 60, 3: 45}[stageA]!,
        replyStyle: const {1: 'basic', 2: 'short', 3: 'short_example'}[stageB]!,
        contractShortcut: const {1: 'none', 2: 'home', 3: 'pinned'}[stageB]!,
      );

  Map<String, dynamic> toMap() => {
        'version': screeningVersion,
        'skipped': skipped,
        'answers': answers,
        'sum_a': sumA,
        'sum_b': sumB,
        'sum_c': sumC,
        'often_a': oftenA,
        'often_b': oftenB,
        'stage_a': stageA,
        'stage_b': stageB,
      };

  factory ScreeningResult.fromMap(Map<String, dynamic> m, {DateTime? completedAt}) => ScreeningResult(
        (m['answers'] as Map?)?.map((k, v) => MapEntry(k as String, (v as num).toInt())) ?? {},
        skipped: m['skipped'] == true,
        completedAt: completedAt,
      );
}

/// 영역 점수(0~1)를 단계 대신 쉬운 말로.
String axisLevelLabel(double score) =>
    score >= 0.67 ? '도움이 많이 필요해요' : (score >= 0.34 ? '가끔 도움이 필요해요' : '여유 있어요');
