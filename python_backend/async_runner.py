"""여러 에이전트 도메인이 공유하는 단일 영속 이벤트 루프.

gemini_client._gemini_client는 모듈 임포트 시 한 번만 만들어지는 싱글턴이고,
그 내부의 비동기 httpx 커넥션은 "처음 요청을 보낼 때" 그 순간의 이벤트 루프에 바인딩된다.
Firestore on_snapshot 콜백마다 asyncio.run()으로 새 루프를 만들면, 이전 루프가 닫힌 뒤
두 번째 요청부터 그 커넥션을 재사용하려다 "Event loop is closed"가 난다.

그래서 백그라운드 스레드에 루프 하나를 프로세스 수명 내내 띄워두고,
동기 콜백에서는 run_coroutine() 으로 그 루프에 작업만 넘긴다.
사기방지/일정배치 등 모든 도메인이 이 루프 하나를 공유한다.
"""

import asyncio
import threading

_loop = asyncio.new_event_loop()
threading.Thread(target=_loop.run_forever, daemon=True, name='agent-async-loop').start()


def run_coroutine(coro):
    """동기 컨텍스트(Firestore on_snapshot 콜백 등)에서 코루틴을 실행하고 결과를 기다린다.

    코루틴 안에서 발생한 예외는 그대로 다시 raise되므로, 호출부의 try/except가 그대로 동작한다.
    """
    return asyncio.run_coroutine_threadsafe(coro, _loop).result()
