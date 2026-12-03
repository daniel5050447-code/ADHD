import sys
import io
import datetime
import time
import re

from firebase_admin import firestore
from pydantic import BaseModel

from gemini_client import (
    db,
    GEMINI_MODEL,
    GEMINI_API_KEY,
    call_gemini_structured,
    process_base64_file,
)
from fraud.pipeline import on_fraud_snapshot
from holidays import is_holiday
from scheduling.pipeline import on_schedule_snapshot
from subdivision import SubdivisionResult, build_subdivision_system_prompt, normalize_subtasks

sys.stdout = io.TextIOWrapper(sys.stdout.detach(), encoding='utf-8', line_buffering=True)
sys.stderr = io.TextIOWrapper(sys.stderr.detach(), encoding='utf-8', line_buffering=True)


# ===== 구조화 출력 스키마 =====

class ScheduleItem(BaseModel):
    title: str
    time: str  # "HH:MM"
    priority: int  # 1~3, 클수록 중요
    date: str  # "YYYY-MM-DD" — 상대 표현("내일" 등)을 실제 날짜로 변환한 값
    target_hours: float | None = None  # 사용자가 걸릴 시간을 말했을 때만 채움(할 일 화면의 "목표 시간"과 동일 필드)


class ChatResult(BaseModel):
    reply: str
    save: list[ScheduleItem] = []
    delete: list[str] = []
    clear_all: bool = False  # 할 일 전체 삭제를 명시적으로 요청함 → 바로 지우지 않고 확인부터 받는다
    confirm_clear_all: bool = False  # 직전 확인 질문에 동의함 (확인 대기 중일 때만 의미 있음)


# ===== Firestore 헬퍼 =====

def _parse_date_or_today(date_str):
    """'YYYY-MM-DD' 문자열을 자정 datetime으로 변환한다. 비었거나 파싱 실패 시 오늘."""
    _now = datetime.datetime.now()
    _today = datetime.datetime(_now.year, _now.month, _now.day)
    if not date_str:
        return _today
    try:
        d = datetime.datetime.strptime(date_str.strip(), '%Y-%m-%d')
        return datetime.datetime(d.year, d.month, d.day)
    except (ValueError, TypeError):
        print(f'⚠️ 날짜 파싱 실패 "{date_str}", 오늘로 대체')
        return _today


def save_daily_plan(title, time_str, priority, user_id, date_str='', target_hours=None):
    # 앱과 동일하게 배정 날짜(date)를 자정 기준으로 넣는다.
    plan_date = _parse_date_or_today(date_str)
    task = {
        'title': title, 'time': time_str, 'priority': priority,
        'is_completed': False, 'date': plan_date,
        'created_at': firestore.SERVER_TIMESTAMP
    }
    # target_hours가 있어야 "오늘 일정 자동 배치"가 이 할 일을 진짜 세분화 대상으로 본다
    # (scheduling/pipeline.py의 _collect_target_tasks/run_schedule_pipeline 참고) —
    # 할 일 화면에서 목표 시간을 입력해 추가하는 것과 동일한 필드라 그대로 맞춰준다.
    if target_hours:
        task['target_hours'] = target_hours
    db.collection('users').document(user_id).collection('tasks').add(task)
    print(f'✅ 일정 추가: {title} ({plan_date.strftime("%Y-%m-%d")})')


def report_subdivision_failure(user_id, target_task_id, title, reason):
    # 일반 채팅은 실패하면 chat_history에 사과 메시지가 남지만, 세분화는 할 일 화면에서 요청하므로
    # 결과 카드가 오기만 기다리게 된다. status='failed' 문서를 남겨 앱이 안내 후 지우게 한다.
    try:
        db.collection('pending_subdivisions').add({
            'uid': user_id,
            'original_task_id': target_task_id,
            'original_title': title,
            'status': 'failed',
            'reason': reason,
            'created_at': firestore.SERVER_TIMESTAMP,
        })
    except Exception as e:
        print(f'⚠️ 세분화 실패 알림 저장 실패: {e}')


def clear_all_tasks(user_id):
    tasks_ref = db.collection('users').document(user_id).collection('tasks')
    count = 0
    for doc in tasks_ref.stream():
        doc.reference.delete()
        count += 1
    print(f'🧹 전체 초기화 완료! ({count}개 삭제)')
    return count


def count_tasks(user_id):
    return sum(1 for _ in db.collection('users').document(user_id).collection('tasks').stream())


def delete_task_by_keyword(keyword, user_id):
    keyword = (keyword or '').strip()
    if not keyword:
        # 빈 문자열은 모든 제목에 포함되므로 그대로 두면 전체 삭제가 된다.
        print('⚠️ 빈 삭제 키워드 무시')
        return
    try:
        tasks_ref = db.collection('users').document(user_id).collection('tasks')
        docs = {d.id: d.to_dict() or {} for d in tasks_ref.stream()}
        matched = {tid for tid, t in docs.items() if keyword in t.get('title', '')}
        # 지운 원본의 하위 단계도 같이 지운다 — 남겨두면 어디에도 안 보이는 고아가 된다.
        to_delete = matched | {tid for tid, t in docs.items() if t.get('parent_id') in matched}

        batch = db.batch()
        for tid in to_delete:
            batch.delete(tasks_ref.document(tid))
        # 하위 단계만 지워져 자식이 하나도 안 남은 원본은 세분화 표시를 풀어서 다시 쪼갤 수 있게 한다.
        for pid in {docs[tid].get('parent_id') for tid in to_delete} - to_delete - {None}:
            if pid in docs and not any(
                t.get('parent_id') == pid for tid, t in docs.items() if tid not in to_delete
            ):
                batch.update(tasks_ref.document(pid), {'is_subdivided': False})
        batch.commit()
        print(f'🗑️ \'{keyword}\' 포함된 일정 {len(matched)}개(하위 단계 포함 {len(to_delete)}개) 삭제 완료')
    except Exception as e:
        print(f'❌ 부분 삭제 에러: {e}')


# ===== 프롬프트 빌더 =====

def get_reply_style(user_id):
    # 첫 실행 맞춤 설정 검사(또는 설정 화면)에서 정한 핑이 말투. 못 읽으면 기본.
    try:
        prefs = (db.collection('users').document(user_id).get().to_dict() or {}).get('preferences') or {}
        style = prefs.get('reply_style')
        return style if style in REPLY_STYLE_RULES else 'basic'
    except Exception as e:
        print(f'⚠️ 맞춤 설정 조회 실패 (기본 말투로 진행): {e}')
        return 'basic'


REPLY_STYLE_RULES = {
    'basic': '',
    'short': (
        '\n[답변 말투]\n'
        '- reply는 쉬운 단어로 된 짧은 문장 2~3개로만 써. 한 문장에 한 가지 내용만 담아.\n'
    ),
    'short_example': (
        '\n[답변 말투]\n'
        '- reply는 쉬운 단어로 된 짧은 문장 2~3개로 쓰고, 이해를 돕는 구체적인 예시를 하나 꼭 붙여.\n'
        '- 한 문장에 한 가지 내용만 담아. 어려운 말은 쉬운 말로 바꿔.\n'
    ),
}


def build_chat_system_prompt(context_text, awaiting_clear_confirm=False, reply_style='basic'):
    _day_names = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일']
    _now = datetime.datetime.now()
    _now_str = _now.strftime('%H:%M')
    _today_str = _now.strftime('%Y-%m-%d')
    _day_str = _day_names[_now.weekday()]

    return f"""
너는 다정한 코치 '핑이'야. 아래 상황에 맞춰 응답을 구성해줘.

오늘: {_today_str} ({_day_str}), 현재 시각: {_now_str}

[상황 1: 일정 추가 요청]
- reply에 자연스러운 대답을 쓰고, save 목록에 {{title, time, priority, date, target_hours}}를 채워줘.
- time은 사용자가 몇 시(또는 "아침", "저녁"처럼 구체적 시간대)를 직접 말했을 때만 "HH:MM"으로 채워.
  사용자가 시간을 말하지 않았으면 절대 임의로 시간을 지어내지 말고 time을 빈 문자열("")로 둬 —
  나머지 화면(할 일 추가, 세분화, 자동 배치)과 마찬가지로 시각을 강제하지 않는 게 이 앱의 원칙이야.
- target_hours는 사용자가 "2시간짜리로", "1시간 정도 걸릴 것 같아" 처럼 이 할 일에 걸리는 시간을
  직접 말했을 때만 그 시간을 시간 단위 숫자(예: 1.5)로 채워. 언급이 없으면 null로 둬.
  이 값이 있어야 나중에 "오늘 일정 자동 배치"를 눌렀을 때 이 할 일이 진짜 세분화(작은 단계로
  쪼개기) 대상이 되니, 사용자가 시간을 말했다면 빠뜨리지 말고 채워줘.
- 우선도는 1~3 사이 정수이고, 클수록 중요한 일정이야.
- date는 반드시 "YYYY-MM-DD" 형식이야. 오늘은 {_today_str}({_day_str})이니 이걸 기준으로 계산해.
  - 날짜 언급이 없으면 오늘({_today_str})을 넣어.
  - "내일"이면 오늘+1일, "모레"면 오늘+2일.
  - "다음 주 월요일" 같은 표현은 오늘 요일({_day_str}) 기준으로 실제 날짜를 계산해서 넣어.
- 예시(시간/소요시간 언급 없음): "수학 공부할래" -> reply: "추가할게요!", save: [{{"title": "수학 공부", "time": "", "priority": 1, "date": "{_today_str}", "target_hours": null}}]
- 예시(시각 언급 있음): "저녁 7시에 헬스장 가야해" -> reply: "추가할게요!", save: [{{"title": "헬스장", "time": "19:00", "priority": 1, "date": "{_today_str}", "target_hours": null}}]
- 예시(소요시간 언급 있음): "발표 준비 2시간짜리로 추가해줘" -> reply: "추가할게요!", save: [{{"title": "발표 준비", "time": "", "priority": 1, "date": "{_today_str}", "target_hours": 2}}]

[상황 2: 특정 일정 삭제 요청]
- reply에 자연스러운 대답을 쓰고, delete 목록에 지울 일정의 키워드만 넣어줘.
- 이 경우 save는 절대 채우지 마.
- 예시: "수학 지워줘" -> reply: "수학 일정을 지울게요!", delete: ["수학"]

[상황 3: 문서/사진 요약]
- 아래 [참고 자료] 내용을 3~4줄로 알기 쉽게 요약해서 reply에 써줘. save/delete는 비워둬.
[참고 자료]: {context_text}

[상황 4: 할 일 전체 삭제 요청]
- 사용자가 등록된 할 일을 전부/전체/모두 지워 달라고 **분명하게 요청할 때만** clear_all을 true로 해.
  이 경우 save/delete는 비워둬 (실제 삭제는 확인을 받은 뒤에 따로 처리돼).
- 요청이 아닌 말은 절대 true로 하지 마. 예:
  - "숙제 다 지워졌어"(상황 설명), "초기화 버튼 어디 있어?"(질문), "전체 삭제는 하지 마"(부정) → false
  - "수학 지워줘"처럼 특정 일정만 지우는 건 상황 2 → clear_all은 false
{_clear_confirm_block(awaiting_clear_confirm)}
{REPLY_STYLE_RULES.get(reply_style, '')}
해당하지 않는 상황의 목록 필드는 빈 배열로, clear_all/confirm_clear_all은 false로 둬.
"""


def _clear_confirm_block(awaiting):
    if not awaiting:
        return ''
    return """
[확인 대기 중]
- 직전에 핑이가 "할 일을 전부 지울까요?"라고 물어본 상태야.
- 이번 메시지에서 사용자가 분명하게 동의하면("응", "네", "지워줘", "ㅇㅇ") confirm_clear_all을 true로 해.
- 망설이거나 거절하거나("아니", "잠깐", "취소") 다른 얘기를 하면 false로 하고, 다른 얘기면 그 내용대로 답해.
"""


def ask_agent(user_input, user_id, context_text='', target_task_id=None,
              minute_interval=15, target_hours=None):
    is_secret_mode = target_task_id is not None

    task_title = (
        re.sub(r"'(.*?)' 일정을 잘게 세분화해줘", r'\1', user_input).strip()
        if is_secret_mode else ''
    )

    try:
        if is_secret_mode:
            system_prompt = build_subdivision_system_prompt(task_title, minute_interval, target_hours)

            result: SubdivisionResult = call_gemini_structured(
                system_prompt, user_input, past_msgs=[], schema=SubdivisionResult
            )
            result = normalize_subtasks(result, minute_interval, target_hours)
            subtasks = [
                {'title': s.title, 'duration_min': s.duration_min, 'priority': s.priority}
                for s in result.subtasks
            ]

            if subtasks:
                db.collection('pending_subdivisions').add({
                    'uid': user_id,
                    'original_task_id': target_task_id,
                    'original_title': task_title,
                    'subtasks': subtasks,
                    'status': 'pending',
                    'created_at': firestore.SERVER_TIMESTAMP
                })
                print(f'⏳ 세분화 제안 저장 완료 ({len(subtasks)}개) - 사용자 확인 대기')
            else:
                report_subdivision_failure(user_id, target_task_id, task_title,
                                           '나눌 단계를 만들지 못했어요. 다시 시도해주세요')

        else:
            past_msgs = []
            # 가장 최근 AI 메시지가 "전부 지울까요?" 확인 질문이었는지. 이후 AI가 다른 답을 하면
            # 자연히 풀리므로 별도 저장소가 필요 없다. 기록 조회가 실패하면 삭제 안 하는 쪽(False).
            awaiting_clear_confirm = False
            try:
                all_history = (
                    db.collection('chat_history')
                    .where('uid', '==', user_id)
                    .get()
                )
                _epoch = datetime.datetime(1970, 1, 1, tzinfo=datetime.timezone.utc)
                sorted_history = sorted(
                    all_history,
                    key=lambda d: d.to_dict().get('created_at') or _epoch
                )[-6:]
                for h in sorted_history:
                    hdata = h.to_dict()
                    role = 'assistant' if hdata.get('sender') in ('ai', 'assistant') else 'user'
                    past_msgs.append({'role': role, 'content': hdata.get('message', '')})
                    if role == 'assistant':
                        awaiting_clear_confirm = hdata.get('pending_action') == 'clear_all'
            except Exception as e:
                print(f'⚠️ 대화 기록 조회 실패 (무시하고 진행): {e}')

            final_user_input = (
                f'다음 내용을 요약해줘:\n\n{context_text}'
                if context_text
                else user_input
            )
            system_prompt = build_chat_system_prompt(context_text, awaiting_clear_confirm,
                                                     get_reply_style(user_id))

            result: ChatResult = call_gemini_structured(
                system_prompt, final_user_input, past_msgs, schema=ChatResult
            )
            print(f'🔍 AI 응답: {result.reply[:200]}')

            # 전체 삭제는 되돌릴 수 없어서 [요청 → 확인 질문 → 동의] 두 단계를 거쳐야만 실행한다.
            if awaiting_clear_confirm and result.confirm_clear_all:
                count = clear_all_tasks(user_id)
                db.collection('chat_history').add({
                    'message': f'등록된 할 일 {count}개를 모두 지웠어요. 새로 시작해봐요! ✨',
                    'sender': 'ai', 'uid': user_id,
                    'created_at': firestore.SERVER_TIMESTAMP
                })
                return
            if result.clear_all:
                total = count_tasks(user_id)
                if total == 0:
                    message, pending = '지울 할 일이 없어요!', None
                else:
                    message = (f'날짜 상관없이 등록된 할 일 {total}개를 전부 지울까요? '
                               f'되돌릴 수 없어요. 맞으면 "응"이라고 답해주세요.')
                    pending = 'clear_all'
                db.collection('chat_history').add({
                    'message': message,
                    'sender': 'ai', 'uid': user_id,
                    'pending_action': pending,
                    'created_at': firestore.SERVER_TIMESTAMP
                })
                return

            for keyword in result.delete:
                delete_task_by_keyword(keyword.strip(), user_id)

            holiday_notes = []
            for item in result.save:
                save_daily_plan(item.title, item.time, item.priority, user_id, item.date,
                                 target_hours=item.target_hours)
                if is_holiday(item.date):
                    holiday_notes.append(f'⚠️ {item.date}은(는) 공휴일이에요. 그래도 일정에 넣어뒀어요!')

            final_reply = result.reply if result.reply else '일정을 정리했어요!'
            if holiday_notes:
                final_reply = final_reply + '\n\n' + '\n'.join(holiday_notes)

            db.collection('chat_history').add({
                'message': final_reply,
                'sender': 'ai', 'uid': user_id,
                'created_at': firestore.SERVER_TIMESTAMP
            })

        print(f'🤖 핑이 응답 완료 (세분화 모드: {is_secret_mode})')

    except Exception as e:
        print(f'❌ AI 에러: {e}')
        if is_secret_mode:
            report_subdivision_failure(user_id, target_task_id, task_title,
                                       '잠시 문제가 생겼어요. 다시 시도해주세요')
        else:
            db.collection('chat_history').add({
                'message': '죄송해요, 잠시 문제가 생겼어요. 다시 시도해줘요! 🙏',
                'sender': 'ai', 'uid': user_id,
                'created_at': firestore.SERVER_TIMESTAMP
            })


def on_snapshot(col_snapshot, changes, read_time):
    for change in changes:
        if change.type.name != 'ADDED':
            continue

        doc = change.document
        try:
            data = doc.to_dict()
            user_text = data.get('query')
            user_id = data.get('uid')
            target_task_id = data.get('target_task_id')
            minute_interval = data.get('minute_interval', 15)

            if not user_text or not user_id:
                continue

            print(f'📩 신호 수신: {user_text[:30]} / uid={user_id}')

            target_hours = None
            if target_task_id:
                try:
                    task_doc = (
                        db.collection('users').document(user_id)
                        .collection('tasks').document(target_task_id).get()
                    )
                    if task_doc.exists:
                        task_data = task_doc.to_dict()
                        target_hours = task_data.get('target_hours')
                        if task_data.get('is_subdivided'):
                            print(f'⏭️ 이미 세분화된 할 일이라 건너뜀: {target_task_id}')
                            report_subdivision_failure(user_id, target_task_id,
                                                       task_data.get('title', ''),
                                                       '이미 세분화된 할 일이에요')
                            continue
                except Exception as e:
                    print(f'⚠️ target_hours 조회 실패: {e}')

            context = ''
            file_base64 = data.get('file_base64')
            file_type = data.get('file_type', 'image')
            if file_base64:
                context = process_base64_file(file_base64, file_type)

            ask_agent(user_text, user_id, context, target_task_id,
                      minute_interval=minute_interval, target_hours=target_hours)

        except Exception as e:
            print(f'❌ on_snapshot 처리 오류: {e}')
        finally:
            try:
                doc.reference.delete()
            except:
                pass


def _check_setup():
    if not GEMINI_API_KEY:
        print('⚠️  경고: GEMINI_API_KEY가 설정되지 않았습니다! (.env 파일 확인)')
    else:
        print(f'✅ Gemini API 키 확인됨 (모델: {GEMINI_MODEL})')


if __name__ == '__main__':
    print(f'\n🚀 ADHD 코치 \'핑이\' 가동 완료! (텍스트/비전: {GEMINI_MODEL})')
    _check_setup()
    db.collection('user_queries').on_snapshot(on_snapshot)
    db.collection('fraud_checks').on_snapshot(on_fraud_snapshot)
    db.collection('auto_schedule_requests').on_snapshot(on_schedule_snapshot)
    print('🕵️ 사기방지 리스너 가동 완료 (fraud_checks)')
    print('📅 자동 배치 리스너 가동 완료 (auto_schedule_requests)')
    try:
        while True:
            time.sleep(1)
    except KeyboardInterrupt:
        print('\n👋 종료합니다.')
