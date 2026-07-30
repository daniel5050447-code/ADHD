실행 방법

1) 압축 풀기
2) 터미널에서 프로젝트 폴더 이동
3) 처음 받은 경우 플랫폼 폴더 생성:
   flutter create .
4) 패키지 설치:
   flutter clean
   flutter pub get
5) 실행:
   flutter run

Python Gemma 백엔드 실행:
1) Ollama 설치
2) ollama pull gemma:2b
3) 새 터미널:
   cd python_backend
   py -m pip install -r requirements.txt
   py main.py
4) 앱 AI 탭 주소:
   http://127.0.0.1:5000/chat
   실제 휴대폰이면 PC IP로 변경:
   http://내PC_IP:5000/chat

포함 기능:
- 로그인 / 회원가입
- 홈 인스타 느낌 스토리
- AI 버튼
- 설정 / 실시간 다크모드
- 프로필 사진 추가 + 텍스트 추가 + 드래그 + 크기 조절
- 달력 오류 방지
- 일정 추가
- 할 일 추가 / 우선순위 / 완료
- 사각형 펫 게임 성장
- Gemma Python 백엔드


추가 반영:
- 홈 화면 깔끔한 구조 유지
- 스토리 DB 저장 기능 추가
- AI Gemma 백엔드 연결 강화
- 홈 화면 게임 카드 제거, 하단 배너 게임 유지

실행:
flutter create .
flutter clean
flutter pub get
flutter run

AI 백엔드:
cd python_backend
py -m pip install -r requirements.txt
py main.py
