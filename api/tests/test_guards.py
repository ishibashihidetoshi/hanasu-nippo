"""費用を守る仕組み：App Check と、全ユーザー合計の1日の上限。データはすべて架空。"""

import json

from fastapi.testclient import TestClient

from app import appcheck, main, store, transcribe
from app.auth import current_uid
from app.main import app
from tests.test_transcribe import JOB, KEY_A

client = TestClient(app)


def _valid_only(token):
    if token != "good-token":
        raise ValueError("bad token")
    return {"app_id": "1:demo:ios:demo"}


def test_enforce_rejects_missing_and_invalid_app_check(monkeypatch):
    monkeypatch.setenv("APP_CHECK_MODE", "enforce")
    monkeypatch.setattr(appcheck, "verify", _valid_only)
    assert client.get("/usage").status_code == 401
    assert client.get("/usage", headers={"X-Firebase-AppCheck": "forged"}).status_code == 401
    assert client.get("/usage", headers={"X-Firebase-AppCheck": "good-token"}).status_code == 200


def test_log_mode_only_records_and_lets_requests_through(monkeypatch, capsys):
    monkeypatch.setattr(appcheck, "verify", _valid_only)
    assert client.get("/usage").status_code == 200
    assert client.get("/usage", headers={"X-Firebase-AppCheck": "forged"}).status_code == 200
    logged = [json.loads(line) for line in capsys.readouterr().out.splitlines() if line.startswith("{")]
    assert [m["Result"] for m in logged if "AppCheck" in m] == ["missing", "invalid"]


def test_off_mode_does_not_verify(monkeypatch):
    monkeypatch.setenv("APP_CHECK_MODE", "off")
    monkeypatch.setattr(appcheck, "verify", lambda t: (_ for _ in ()).throw(AssertionError("呼ばれないはず")))
    assert client.get("/usage", headers={"X-Firebase-AppCheck": "x"}).status_code == 200


def test_global_limit_closes_for_everyone_without_using_their_count(monkeypatch):
    monkeypatch.setattr(main, "GLOBAL_DAILY_LIMIT", 3)
    started = []
    monkeypatch.setattr(transcribe, "start_job", lambda bucket, key: started.append(key) or JOB)
    codes = []
    for uid in ["user-a", "user-b", "user-c", "user-d"]:
        app.dependency_overrides[current_uid] = lambda uid=uid: uid
        codes.append(client.post("/transcriptions", json={"audio_key": KEY_A.replace("user-a", uid)}).status_code)
    assert codes == [202, 202, 202, 429]
    r = client.post("/transcriptions", json={"audio_key": KEY_A.replace("user-a", "user-d")})
    assert r.json()["detail"] == "本日の受付は終了しました。明日またお試しください"
    assert client.get("/usage").json()["used"] == 0  # 断られた人の回数は減らない
    assert len(started) == 3


def test_user_limit_does_not_eat_the_global_count(monkeypatch):
    monkeypatch.setattr(main, "DAILY_LIMIT", 1)
    monkeypatch.setattr(transcribe, "start_job", lambda bucket, key: JOB)
    assert client.post("/transcriptions", json={"audio_key": KEY_A}).status_code == 202
    assert client.post("/transcriptions", json={"audio_key": KEY_A}).status_code == 429
    assert store.uses_on(store.ALL_USERS, main._today().isoformat()) == 1  # 本人の上限で断った分は合計に入れない


def test_global_count_is_published_for_the_alarm(monkeypatch, capsys):
    monkeypatch.setattr(transcribe, "start_job", lambda bucket, key: JOB)
    client.post("/transcriptions", json={"audio_key": KEY_A})
    logged = [json.loads(line) for line in capsys.readouterr().out.splitlines() if line.startswith("{")]
    assert {"GlobalUses": 1} .items() <= next(m for m in logged if "GlobalUses" in m).items()


def test_verify_needs_no_google_credentials(monkeypatch):
    # Lambda には Google の認証情報がない。鍵なしで初期化でき、トークンの中身で失敗すること
    from google.auth.exceptions import DefaultCredentialsError

    from app import appcheck

    monkeypatch.delenv("GOOGLE_APPLICATION_CREDENTIALS", raising=False)
    try:
        appcheck.verify("a.b.c")
    except DefaultCredentialsError:
        raise AssertionError("認証情報を探しに行っている")
    except ValueError:
        pass
