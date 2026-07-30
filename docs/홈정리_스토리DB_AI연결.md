# 반영 내용

## 홈 화면
- 사진처럼 깔끔한 홈 화면 유지
- 홈 화면 게임 카드 제거
- 게임은 하단 배너에서만 유지
- AI 버튼은 설정 버튼 왼쪽에 유지

## 스토리 DB 저장
- `StoryItem` 모델 추가
- `AppDataService.loadStories`
- `AppDataService.addStory`
- `AppDataService.deleteStory`
- 홈 + 버튼으로 스토리 추가
- 스토리 길게 누르면 삭제
- shared_preferences 기반 로컬 DB 저장

## AI 연결
- AI 화면에서 Python 백엔드 주소 저장
- 채팅 내용 저장
- 처음부터 다시 채팅
- 할 일 추가 / 우선순위 정리 / 격려는 앱 내부에서 즉시 처리
- 그 외 질문은 Python Gemma 백엔드로 전송
