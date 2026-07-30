# 스토리 사진 업로드 + 실제 Gemma 연결

## 스토리
- 홈 `+` 버튼 클릭
- 사진 업로드 가능
- 스토리 이름 입력 가능
- 저장 후 앱 재실행해도 유지
- 스토리 탭하면 전체 화면 보기
- 스토리 길게 누르면 삭제

## Gemma
```bash
ollama pull gemma:2b
ollama run gemma:2b
cd python_backend
py -m pip install -r requirements.txt
py main.py
```

## 앱 AI 주소
실제 휴대폰:
```text
http://PC_IP:5000/chat
```

에뮬레이터:
```text
http://10.0.2.2:5000/chat
```
