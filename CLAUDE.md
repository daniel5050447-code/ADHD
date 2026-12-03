# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

Flutter app (`jibjunghapsida` / 집중합시다) for ADHD-focused task management: task list, calendar,
AI chat coach that auto-splits tasks and creates schedule entries, and a pet-growth game tied to
task completion. Paired with a Python backend (`python_backend/`) that listens on Firestore and
talks to local/cloud LLMs — there is **no REST API** between the app and backend (see Architecture).

Not currently a git repository.

## Commands

Flutter app (run from repo root):
```
flutter create .        # regenerate platform folders (android/ios/etc. — required after a fresh checkout)
flutter clean
flutter pub get
flutter run
flutter analyze         # lint (flutter_lints via analysis_options.yaml)
flutter test            # test/screening_test.dart — pins the screening scoring rules
```
Windows desktop builds need Windows **Developer Mode** on (plugin symlinks); without it
`flutter run -d windows` fails with "Building with plugins requires symlink support".

Python backend (separate process, run from `python_backend/`):
```
.\venv\Scripts\Activate.ps1     # Windows PowerShell
python main.py
```
Requires:
- `python_backend/.env` with `GEMINI_API_KEY`. Optional: `LAW_API_KEY` (국가법령정보, fraud
  law verification) and `HOLIDAY_API_KEY` (공공데이터포털 특일정보). Both fail open — the
  feature is skipped, nothing breaks, when the key is absent.
- `python_backend/serviceAccountKey.json` (Firebase Admin credentials)

The venv must be created with an interpreter Windows Smart App Control already trusts (the
`uv`-managed Python works); a venv built from an untrusted python.exe gets blocked at launch.

There is no HTTP server in the backend (contrary to `README_RUN.txt`, which is stale and still
describes a Flask endpoint at `127.0.0.1:5000/chat`); communication is entirely via Firestore
listeners.

## Architecture

### App <-> backend communication (Firestore as a queue, not an API)

The Flutter app and `python_backend/main.py` never talk directly. Instead:

1. App writes a document to the top-level `user_queries` collection (`query`, `uid`,
   `target_task_id`, optional `file_base64`/`file_type`).
2. `main.py`'s `on_snapshot` listener on `user_queries` picks up new docs, runs the LLM, and
   **deletes the query doc** when done (regardless of success/failure).
3. Backend response text is scanned with regex for `[SAVE:title,HH:MM,priority]` and
   `[DELETE:keyword]` tags, which are applied directly to Firestore (`users/{uid}/tasks`). The
   tags are stripped and the remaining text is written to the top-level `chat_history` collection,
   which the app subscribes to via `StreamBuilder` (`ai_screen.dart`).

Two request modes distinguished by whether `target_task_id` is set:
- **Normal chat** (`target_task_id == null`): general coach persona ("핑이"), can add/delete
  schedule items, summarize attached image/PDF content. Includes last 6 messages of
  `chat_history` for that `uid` as conversation context.
- **Task subdivision / "secret mode"** (`target_task_id` set): breaks one task into small timed
  steps (`minute_interval`, optional `target_hours` read from the parent task doc). Results are
  **not** applied immediately — they're written to `pending_subdivisions` with `status: 'pending'`
  and the app (`todo_screen.dart`) shows them for user approval before creating real task docs.

File attachments: images go straight to Gemini 2.5 Flash for OCR; PDFs are opened with PyMuPDF
(`fitz`) and use extracted text directly if present, otherwise fall back to rendering pages to
images and running them through the same Gemini OCR path. PyMuPDF is imported optionally —
Smart App Control can block its `_mupdf` DLL; in that case PDFs are sent to Gemini directly
(`extract_pdf_with_gemini`). The Gemini client is pinned to `api_version='v1beta'` because
google-genai 3.x defaults to v1, where the `gemini-flash-latest` alias 404s.

### Data storage split

- **Firestore**, scoped `users/{uid}/...`: `tasks`, `calendar_events`, `stories`.
- **Firestore, top-level** (filtered by a `uid` field instead of being nested): `chat_history`,
  `user_queries`, `pending_subdivisions`. This inconsistency matters when writing security rules
  or new queries — don't assume everything lives under `users/{uid}`.
- **SharedPreferences** via `lib/services/storage_service.dart` (`StorageService`): login state
  (`is_logged_in`, `user_login_id`, `user_login_password`), dark mode, and all profile
  customization (name, image path, overlay text/position/size).
  There is no repository/service layer for Firestore data — each screen owns its own reads and
  writes (`todo_screen.dart`, `home_screen.dart`, `calendar_screen.dart`).

### Auth is not real auth

There is no Firebase Auth. `uid` throughout the app is literally the raw string the user typed
into the login screen (`login_screen.dart` / `signup_screen.dart`), and the password is stored in
plaintext in SharedPreferences. Anyone who enters another user's login string gets that user's
data. `storage.rules` is fully open (`allow read, write: if true`). Treat this as a known,
pre-existing state of the project rather than something to silently "fix" as a side effect of
unrelated work — flag it if asked to touch auth or security rules.

### Flutter app structure

- `lib/main.dart` — Firebase init, `AppThemeController` (a `ValueNotifier<bool>` driving real-time
  light/dark theme switching app-wide), and the logged-in/logged-out root switch.
- `lib/screens/main_shell.dart` — bottom `NavigationBar` with 4 tabs kept alive via `IndexedStack`:
  Home, Todo, AI, Game (`square_pet_game_screen.dart`). Calendar, Profile, Settings, and
  CharRoom are reached only via `Navigator.push` from Home/Settings/Game, not from the tab bar.
- `lib/services/notification_service.dart` — local notifications (task times, 9am summary for the next
  3 days, focus-timer end). `MainShell` watches the user's `tasks` and resyncs on every change. Windows
  can't repeat notifications, hence "next 3 days" instead of a daily repeat. No-op on web.
- `lib/screens/focus_timer_screen.dart` — focus timer started from the ▶ button on to-do items/steps;
  completing marks the task done (parent auto-completes when all steps are done) and offers the next step.
- First-run screening (`lib/models/screening.dart`, `screening_*_screen.dart`) — 23-item self-report
  (not a diagnosis) shown once per account when `users/{uid}.screening` is missing (skip also counts).
  Scores → stages → `users/{uid}.preferences` (`unit_minutes`, `break_every_min`, `reply_style`,
  `contract_shortcut`), editable in Settings. History in top-level `screening_results`. The backend
  reads `reply_style` for chat; the app sends `break_every_min` with `auto_schedule_requests`.
  Thresholds follow the team's draft and are provisional — change them only in `screening.dart`.
- `lib/models/game_data.dart` — `PetCharacter`/`GameState` models for the pet-growth game shared
  between `square_pet_game_screen.dart` and `char_room_screen.dart`; pet growth is driven by task
  completion elsewhere in the app.
- Each screen manages its own Firestore reads/writes directly (no repository layer) — when
  changing a data shape (e.g. task fields), check `home_screen.dart`, `todo_screen.dart`,
  `calendar_screen.dart`, and `square_pet_game_screen.dart`, since all four read/write `tasks`.

### Other notes

- `docs/`, `backend/`, `scripts/`, `firebase/` currently contain only placeholder READMEs (each
  just says to run `flutter create .`) — not yet real content.
- `python_backend.zip` and `lib.zip` (stale full-directory backups that used to sit at the repo
  root) were deleted after confirming every file inside was already superseded by the current
  `python_backend/` and `lib/` trees — nothing unique was lost.

---

## 추가 방향 (2026-07-20 결정사항)

### AI 백엔드 재작성 방향
- **유지**: Firestore `user_queries` 리스너 방식, `pending_subdivisions` 승인 패턴, 데이터 저장 위치 구조(위 Architecture 참고)
- **교체**: Ollama 완전 제거 → Gemini API로 텍스트 처리까지 통일. `[SAVE:...]`/`[DELETE:...]` 텍스트 태그 파싱 → 구조화 출력(JSON)으로 전환
- **구조**: 멀티에이전트로 확장 예정 — 일정관리(세분화) 에이전트 우선, 이후 사기방지(탐지→검증→판정) 에이전트 추가
- **requirements.txt 수정 필요**: `google-generativeai` → `google-genai`로 교체 (실제 코드가 신 SDK 사용 중)
- 기존 `.env`, `serviceAccountKey.json` 재사용

### 배포 관련
- 지금은 로컬 스크립트(`py main.py`) 방식 유지 — 카드/Blaze 문제로 Cloud Functions 이전은 보류
- 실제 앱 배포 시에는 로컬 스크립트로는 불가능(사용자 기기가 아닌 항상 켜져 있는 서버 필요) → 추후 Firebase Blaze 업그레이드 후 Cloud Functions/Run으로 이전 예정
- 로직(프롬프트, 에이전트 구조)은 로컬이든 클라우드든 재사용 가능하도록 설계

### 게임 화면
- `square_pet_game_screen.dart` 디자인 불만족 → 추후 완전 재작업 결정
- 재작업 시 정지 스프라이트(AI 생성) + `flutter_animate`/`AnimatedContainer` 코드 애니메이션 방식 사용
- 기존 4캐릭터(밥돌이/오리/토끼/고양이) 구조를 유지할지 단일 캐릭터로 갈지는 추후 결정 필요

### 로그인 보안
- Firebase Auth 미적용, 비밀번호 평문 저장, storage.rules 전면 개방 — 알려진 이슈로 백로그에 기록
- 우선순위 낮음(데모 우선), 관련 없는 작업 중 임의로 고치지 않기로 함
