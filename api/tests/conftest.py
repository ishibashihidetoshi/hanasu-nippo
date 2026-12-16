"""全テスト共通：ログインと DynamoDB を偽物にする。データはすべて架空。"""

import pytest

from app import push, store
from app.auth import current_uid
from app.main import app


db_devices: dict = {}  # テストから通知の記録を見るため


@pytest.fixture(autouse=True)
def fake_env(monkeypatch):
    monkeypatch.setenv("AUDIO_BUCKET", "b")
    monkeypatch.setenv("APP_CHECK_MODE", "log")
    db: dict[tuple[str, str], dict] = {}
    def put(item, expect_status=None):  # 本物と同じく、状態が違えば書かずに Conflict
        old = db.get((item["user_id"], item["report_id"]))
        if expect_status is not None and (old or {}).get("status") != expect_status:
            raise store.Conflict
        db[(item["user_id"], item["report_id"])] = item

    monkeypatch.setattr(store, "put", put)
    monkeypatch.setattr(store, "get", lambda u, r: db.get((u, r)))
    monkeypatch.setattr(store, "list_for", lambda u: [v for (uu, _), v in db.items() if uu == u])

    def delete_all(u):
        ids = [r for (uu, r) in list(db) if uu == u]
        for r in ids:
            del db[(u, r)]
        return ids

    monkeypatch.setattr(store, "delete_all", delete_all)
    monkeypatch.setattr(store, "delete", lambda u, r: db.pop((u, r), None))

    uses: dict[tuple[str, str], int] = {}

    def count_use(u, day, limit):  # 本物と同じく、上限なら増やさずに断る
        if uses.get((u, day), 0) >= limit:
            raise store.LimitReached
        uses[(u, day)] = uses.get((u, day), 0) + 1
        return uses[(u, day)]

    monkeypatch.setattr(store, "count_use", count_use)
    monkeypatch.setattr(store, "refund_use", lambda u, day: uses.__setitem__((u, day), max(0, uses.get((u, day), 0) - 1)))
    monkeypatch.setattr(store, "uses_on", lambda u, day: uses.get((u, day), 0))
    devices: dict[str, set] = {}
    sent: list[tuple] = []
    monkeypatch.setattr(push, "add_token", lambda u, t: devices.setdefault(u, set()).add(t))
    monkeypatch.setattr(push, "remove_token", lambda u, t: devices.get(u, set()).discard(t))
    monkeypatch.setattr(push, "forget", lambda u: devices.pop(u, None))
    monkeypatch.setattr(push, "notify", lambda u, title, body, rid: sent.append((u, title, body, rid)))
    db_devices.clear(), db_devices.update(devices=devices, sent=sent)
    app.dependency_overrides[current_uid] = lambda: "user-a"
    yield db
    app.dependency_overrides.clear()
