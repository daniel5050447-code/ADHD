import datetime

from firebase_admin import firestore

from async_runner import run_coroutine
from gemini_client import db

from .agents import run_scheduling, run_subdivisions
from .prompts import BREAK_EVERY_MIN, DEFAULT_DURATION_MIN
from .schemas import ScheduleResult

_DAY_NAMES = ['월요일', '화요일', '수요일', '목요일', '금요일', '토요일', '일요일']


def _to_local_date(ts):
    """Firestore Timestamp(tz-aware UTC)를 로컬 날짜로 변환한다."""
    if ts is None:
        return None
    dt = ts
    if isinstance(dt, datetime.datetime):
        if dt.tzinfo is not None:
            dt = dt.astimezone()
        return dt.date()
    return None


def _collect_target_tasks(user_id: str, target_date: datetime.date) -> list[dict]:
    """해당 날짜의 최상위 미완료 할 일과, 이미 세분화된 것들의 자식을 함께 모은다.

    tasks에 date가 없는 옛 문서는 앱과 동일하게 created_at으로 폴백한다.
    Firestore 쿼리 대신 파이썬에서 거르는 이유: date 없는 문서를 놓치지 않고,
    복합 인덱스도 필요 없기 때문. (사용자당 할 일 수가 적은 규모라 부담 없음)
    """
    docs = []
    for doc in db.collection('users').document(user_id).collection('tasks').stream():
        data = doc.to_dict() or {}
        data['_id'] = doc.id
        docs.append(data)

    def belongs_to_day(d):
        day = _to_local_date(d.get('date')) or _to_local_date(d.get('created_at'))
        return day == target_date

    children_by_parent = {}
    for d in docs:
        pid = d.get('parent_id')
        if pid:
            children_by_parent.setdefault(pid, []).append(d)

    targets = []
    for d in docs:
        if d.get('parent_id'):
            continue  # 자식은 부모를 통해서만 다룬다
        if d.get('is_completed'):
            continue
        if not belongs_to_day(d):
            continue
        targets.append({
            'task_id': d['_id'],
            'title': d.get('title', ''),
            'priority': (d.get('priority') or 1),
            'target_hours': d.get('target_hours'),
            'is_subdivided': bool(d.get('is_subdivided')),
            'children': [
                c for c in children_by_parent.get(d['_id'], [])
                if not c.get('is_completed')
            ],
        })
    return targets


def _build_items(targets: list[dict], subdivisions: dict, minute_interval: int):
    """스케줄러에 넘길 항목 리스트와, ref -> 적용 대상 매핑을 만든다."""
    items = []
    ref_map = {}

    for idx, t in enumerate(targets, start=1):
        task_id = t['task_id']

        # ① 이미 세분화된 할 일 → 기존 자식들을 배치 대상으로 (재세분화하지 않음)
        if t['is_subdivided'] and t['children']:
            for k, child in enumerate(t['children'], start=1):
                ref = f'c{idx}-{k}'
                items.append({
                    'ref': ref,
                    'title': child.get('title', ''),
                    # 자식이 세분화 당시 저장해둔 duration_min을 그대로 쓴다(없는 옛 데이터는 폴백).
                    'duration_min': child.get('duration_min') or minute_interval,
                    'priority': child.get('priority') or 1,
                    'parent': f't{idx}',
                })
                ref_map[ref] = {
                    'task_id': child['_id'],
                    'parent_task_id': task_id,
                    'title': child.get('title', ''),
                    'priority': child.get('priority') or 1,
                    'is_new': False,
                }
            continue

        # ② target_hours 있음 → 세분화 결과를 배치 대상으로
        result = subdivisions.get(task_id)
        if result and result.subtasks:
            for k, sub in enumerate(result.subtasks, start=1):
                ref = f's{idx}-{k}'
                items.append({
                    'ref': ref,
                    'title': sub.title,
                    'duration_min': sub.duration_min,
                    'priority': sub.priority,
                    'parent': f't{idx}',
                })
                ref_map[ref] = {
                    'task_id': None,
                    'parent_task_id': task_id,
                    'title': sub.title,
                    'priority': sub.priority,
                    'is_new': True,
                }
            continue

        # ③ 그 외(목표 시간 없음 / 세분화 실패) → 단일 블록
        ref = f't{idx}'
        duration = DEFAULT_DURATION_MIN
        if t.get('target_hours'):
            try:
                duration = max(int(float(t['target_hours']) * 60), minute_interval)
            except (TypeError, ValueError):
                duration = DEFAULT_DURATION_MIN
        items.append({
            'ref': ref,
            'title': t['title'],
            'duration_min': duration,
            'priority': t['priority'],
            'parent': None,
        })
        ref_map[ref] = {
            'task_id': task_id,
            'parent_task_id': None,
            'title': t['title'],
            'priority': t['priority'],
            'is_new': False,
        }

    return items, ref_map


def _apply_schedule(result: ScheduleResult, ref_map: dict) -> list[dict]:
    """스케줄러가 돌려준 ref를 실제 적용 대상으로 되돌린다.

    - 모르는 ref(환각)는 버리고 경고
    - 중복 ref는 첫 번째만 사용
    - 스케줄러가 빠뜨린 항목은 order=None으로 남겨 앱에서 "미배치"로 보이게 한다
    """
    slots = []
    seen = set()

    for slot in result.slots:
        target = ref_map.get(slot.ref)
        if target is None:
            print(f'⚠️ 알 수 없는 ref 무시: {slot.ref} ({slot.title})')
            continue
        if slot.ref in seen:
            print(f'⚠️ 중복 ref 무시: {slot.ref}')
            continue
        seen.add(slot.ref)
        slots.append({
            'ref': slot.ref,
            'task_id': target['task_id'],
            'parent_task_id': target['parent_task_id'],
            'title': target['title'],
            'order': slot.order,
            'duration_min': slot.duration_min,
            'priority': target.get('priority') or 1,
            'is_new': target['is_new'],
        })

    missing = [r for r in ref_map if r not in seen]
    if missing:
        print(f'⚠️ 스케줄러가 배치하지 않은 항목 {len(missing)}개 → 미배치로 저장: {missing}')
        for ref in missing:
            target = ref_map[ref]
            slots.append({
                'ref': ref,
                'task_id': target['task_id'],
                'parent_task_id': target['parent_task_id'],
                'title': target['title'],
                'order': None,
                'duration_min': DEFAULT_DURATION_MIN,
                'priority': target.get('priority') or 1,
                'is_new': target['is_new'],
            })

    return slots


def _resolve_order(slots: list[dict]) -> list[dict]:
    """LLM이 매긴 order가 중복되거나 건너뛸 수 있어서, 여기서 다시 정렬해
    1부터 빈틈없이 재부여한다. order가 없는(미배치) 항목은 맨 뒤로 보낸다.

    "순서가 겹치거나 비면 안 된다"는 정확한 산술 규칙이라, 이전에 시간 겹침을
    코드로 강제 보정했던 것과 같은 이유로 여기서도 LLM 출력을 그대로 믿지 않는다.
    """
    ordered = [s for s in slots if s.get('order') is not None]
    unassigned = [s for s in slots if s.get('order') is None]
    ordered.sort(key=lambda s: s['order'])

    for i, slot in enumerate(ordered, start=1):
        if slot['order'] != i:
            print(f"⚠️ 순서 보정: '{slot['title']}' {slot['order']} -> {i}")
        slot['order'] = i

    return ordered + unassigned


def _tasks_with_pending_subdivision(user_id: str) -> set:
    """수동 세분화 제안이 아직 승인 대기 중인 할 일의 id 집합.

    자동배치는 "이미 세분화됐나"를 승인이 끝난 자식 유무로만 판단하기 때문에,
    이 확인이 없으면 승인 대기 중인 제안을 못 보고 같은 할 일을 처음부터 다시
    세분화한다 → 두 벌이 각각 승인되면 자식이 중복 생성된다.
    """
    pending = set()
    try:
        for doc in db.collection('pending_subdivisions').where('uid', '==', user_id).stream():
            data = doc.to_dict() or {}
            if data.get('status') != 'pending':
                continue
            tid = data.get('original_task_id')
            if tid:
                pending.add(tid)
    except Exception as e:
        print(f'⚠️ 대기 중인 세분화 제안 조회 실패 (무시하고 진행): {e}')
    return pending


async def run_schedule_pipeline(user_id: str, target_date: datetime.date, minute_interval: int,
                                break_every_min: int = BREAK_EVERY_MIN):
    targets = _collect_target_tasks(user_id, target_date)
    if not targets:
        return None, []

    # ① 세분화가 필요한 것만 골라 병렬 세분화.
    #    - 이미 승인돼 자식이 생긴 건 제외
    #    - 수동 세분화가 승인 대기 중인 것도 제외(중복 세분화 방지) → 단일 블록으로 배치
    pending_sub = _tasks_with_pending_subdivision(user_id)
    if pending_sub:
        skipped = [t['title'] for t in targets if t['task_id'] in pending_sub]
        if skipped:
            print(f'⏭️ 세분화 승인 대기 중이라 자동 세분화 건너뜀: {skipped}')

    to_subdivide = [
        {'task_id': t['task_id'], 'title': t['title'], 'target_hours': t['target_hours']}
        for t in targets
        if t.get('target_hours')
        and not (t['is_subdivided'] and t['children'])
        and t['task_id'] not in pending_sub
    ]
    print(f'🔪 세분화 대상 {len(to_subdivide)}개 / 전체 할 일 {len(targets)}개')
    subdivisions = await run_subdivisions(to_subdivide, minute_interval)

    # ② 배치 대상 취합 후 스케줄링
    items, ref_map = _build_items(targets, subdivisions, minute_interval)
    if not items:
        return None, []

    print(f'📅 배치할 항목 {len(items)}개')
    date_str = target_date.strftime('%Y-%m-%d')
    day_name = _DAY_NAMES[target_date.weekday()]
    result = await run_scheduling(items, date_str, day_name, break_every_min)

    slots = _apply_schedule(result, ref_map)
    slots = _resolve_order(slots)
    return result, slots


def on_schedule_snapshot(col_snapshot, changes, read_time):
    for change in changes:
        if change.type.name != 'ADDED':
            continue

        doc = change.document
        user_id = None
        try:
            data = doc.to_dict() or {}
            user_id = data.get('uid')
            if not user_id:
                continue

            target_date = _to_local_date(data.get('date')) or datetime.date.today()
            minute_interval = data.get('minute_interval', 15)
            # 맞춤 설정의 휴식 간격(앱이 보냄). 이상한 값이면 기본값.
            break_every_min = data.get('break_every_min')
            if not isinstance(break_every_min, int) or not 30 <= break_every_min <= 180:
                break_every_min = BREAK_EVERY_MIN
            print(f'📩 자동 배치 요청 수신 / uid={user_id} / {target_date} / {minute_interval}분 단위')

            result, slots = run_coroutine(
                run_schedule_pipeline(user_id, target_date, minute_interval, break_every_min)
            )

            if not slots:
                print('⚠️ 배치할 할 일이 없습니다.')
                continue

            # 같은 날짜의 기존 대기 문서는 지우고 새로 만든다 (재배치 = 버튼 다시 누르기)
            existing = (
                db.collection('pending_schedules')
                .where('uid', '==', user_id)
                .stream()
            )
            for old in existing:
                old_data = old.to_dict() or {}
                if _to_local_date(old_data.get('date')) == target_date:
                    old.reference.delete()

            db.collection('pending_schedules').add({
                'uid': user_id,
                'date': datetime.datetime(
                    target_date.year, target_date.month, target_date.day),
                'status': 'pending',
                'summary': result.summary if result else '',
                'slots': slots,
                'breaks': [b.model_dump() for b in result.breaks] if result else [],
                'created_at': firestore.SERVER_TIMESTAMP,
            })
            print(f'⏳ 자동 배치 제안 저장 완료 ({len(slots)}개) - 사용자 확인 대기')

        except Exception as e:
            print(f'❌ 자동 배치 오류: {e}')
        finally:
            try:
                doc.reference.delete()
            except:
                pass
