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
from scheduling.pipeline import on_schedule_snapshot
from subdivision import SubdivisionResult, build_subdivision_system_prompt

sys.stdout = io.TextIOWrapper(sys.stdout.detach(), encoding='utf-8', line_buffering=True)
sys.stderr = io.TextIOWrapper(sys.stderr.detach(), encoding='utf-8', line_buffering=True)


# ===== 구조화 출력 스키마 =====

class ScheduleItem(BaseModel):
    title: str
    time: str  # "HH:MM"
    priority: int  # 1~3, 클수록 중요
    date: str  # "YYYY-MM-DD" — 상대 표현("내일" 등)을 실제 날짜로 변환한 값


class ChatResult(BaseModel):
    reply: str
    save: list[ScheduleItem] = []
    delete: list[str] = []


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


def save_daily_plan(title, time_str, priority, user_id, date_str=''):
    # 앱과 동일하게 배정 날짜(date)를 자정 기준으로 넣는다.
    plan_date = _parse_date_or_today(date_str)
    db.collection('users').document(user_id).collection('tasks').add({
        'title': title, 'time': time_str, 'priority': priority,
        'is_completed': False, 'date': plan_date,
        'created_at': firestore.SERVER_TIMESTAMP
    })
    print(f'✅ 일정 추가: {title} ({plan_date.strftime("%Y-%m-%d")})')


def clear_all_tasks(user_id):
    tasks_ref = db.collection('users').document(user_id).collection('tasks')
    count = 0
    for doc in tasks_ref.stream():
        doc.reference.delete()
        count += 1
    print(f'🧹 전체 초기화 완료! ({count}개 삭제)')
    return count


def delete_task_by_keyword(keyword, user_id):
    try:
        tasks_ref = db.collection('users').document(user_id).collection('tasks')
        count = 0
        for doc in tasks_ref.stream():
            if keyword in doc.to_dict().get('title', ''):
                doc.reference.delete()
                count += 1
        print(f'🗑️ \'{keyword}\' 포함된 일정 {count}개 삭제 완료')
    except Exception as e:
        print(f'❌ 부분 삭제 에러: {e}')


# ===== 프롬프트 빌더 =====

def build_chat_system_prompt(context_text):
    _day_names = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일']
    _now = datetime.datetime.now()
    _now_str = _now.strftime('%H:%M')
    _today_str = _now.strftime('%Y-%m-%d')
    _day_str = _day_names[_now.weekday()]

    return f"""
너는 다정한 코치 '핑이'야. 아래 상황에 맞춰 응답을 구성해줘.

오늘: {_today_str} ({_day_str}), 현재 시각: {_now_str}

[상황 1: 일정 추가 요청]
- reply에 자연스러운 대답을 쓰고, save 목록에 {{title, time, priority, date}}를 채워줘.
- 시간을 말하지 않으면, 현재 시각({_now_str}) 이후 적당한 시간을 제안해줘.
- 우선도는 1~3 사이 정수이고, 클수록 중요한 일정이야.
- date는 반드시 "YYYY-MM-DD" 형식이야. 오늘은 {_today_str}({_day_str})이니 이걸 기준으로 계산해.
  - 날짜 언급이 없으면 오늘({_today_str})을 넣어.
  - "내일"이면 오늘+1일, "모레"면 오늘+2일.
  - "다음 주 월요일" 같은 표현은 오늘 요일({_day_str}) 기준으로 실제 날짜를 계산해서 넣어.
- 예시: "수학 공부할래" -> reply: "추가할게요!", save: [{{"title": "수학 공부", "time": "{_now_str}", "priority": 1, "date": "{_today_str}"}}]

[상황 2: 특정 일정 삭제 요청]
- reply에 자연스러운 대답을 쓰고, delete 목록에 지울 일정의 키워드만 넣어줘.
- 이 경우 save는 절대 채우지 마.
- 예시: "수학 지워줘" -> reply: "수학 일정을 지울게요!", delete: ["수학"]

[상황 3: 문서/사진 요약]
- 아래 [참고 자료] 내용을 3~4줄로 알기 쉽게 요약해서 reply에 써줘. save/delete는 비워둬.
[참고 자료]: {context_text}

해당하지 않는 상황의 필드는 각각 빈 배열로 둬.
"""


def ask_agent(user_input, user_id, context_text='', target_task_id=None,
              minute_interval=15, target_hours=None):
    is_secret_mode = target_task_id is not None

    if not is_secret_mode and any(word in user_input for word in ['초기화', '전체 삭제', '다 지워', '전부 삭제']):
        clear_all_tasks(user_id)
        db.collection('chat_history').add({
            'message': '요청하신 대로 오늘의 일정을 모두 초기화했습니다! ✨',
            'sender': 'ai', 'uid': user_id,
            'created_at': firestore.SERVER_TIMESTAMP
        })
        return

    try:
        if is_secret_mode:
            task_title = re.sub(r"'(.*?)' 일정을 잘게 세분화해줘", r'\1', user_input).strip()
            system_prompt = build_subdivision_system_prompt(task_title, minute_interval, target_hours)

            result: SubdivisionResult = call_gemini_structured(
                system_prompt, user_input, past_msgs=[], schema=SubdivisionResult
            )
            subtasks = [
                {'title': s.title, 'time': s.time, 'priority': s.priority}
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
            past_msgs = []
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
            except Exception as e:
                print(f'⚠️ 대화 기록 조회 실패 (무시하고 진행): {e}')

            final_user_input = (
                f'다음 내용을 요약해줘:\n\n{context_text}'
                if context_text
                else user_input
            )
            system_prompt = build_chat_system_prompt(context_text)

            result: ChatResult = call_gemini_structured(
                system_prompt, final_user_input, past_msgs, schema=ChatResult
            )
            print(f'🔍 AI 응답: {result.reply[:200]}')

            for keyword in result.delete:
                delete_task_by_keyword(keyword.strip(), user_id)

            for item in result.save:
                save_daily_plan(item.title, item.time, item.priority, user_id, item.date)

            db.collection('chat_history').add({
                'message': result.reply if result.reply else '일정을 정리했어요!',
                'sender': 'ai', 'uid': user_id,
                'created_at': firestore.SERVER_TIMESTAMP
            })

        print(f'🤖 핑이 응답 완료 (세분화 모드: {is_secret_mode})')

    except Exception as e:
        print(f'❌ AI 에러: {e}')
        if not is_secret_mode:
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
                        target_hours = task_doc.to_dict().get('target_hours')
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
