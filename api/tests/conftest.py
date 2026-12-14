"""全テスト共通：ログインと DynamoDB を偽物にする。データはすべて架空。"""

import pytest

from app import store
from app.auth import current_uid
from app.main import app


@pytest.fixture(autouse=True)
def fake_env(monkeypatch):
    monkeypatch.setenv("AUDIO_BUCKET", "b")
    db: dict[tuple[str, str], dict] = {}
    monkeypatch.setattr(store, "put", lambda item: db.__setitem__((item["user_id"], item["report_id"]), item))
    monkeypatch.setattr(store, "get", lambda u, r: db.get((u, r)))
    monkeypatch.setattr(store, "list_for", lambda u: [v for (uu, _), v in db.items() if uu == u])
    app.dependency_overrides[current_uid] = lambda: "user-a"
    yield db
    app.dependency_overrides.clear()
