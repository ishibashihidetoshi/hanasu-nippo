"""Transcribe / S3 は偽物に差し替えて、こちらのコードの動きだけ確かめる。"""

import io
import json
import re
from types import SimpleNamespace

from fastapi.testclient import TestClient

from app import events, llm, push, transcribe

real_notify = push.notify  # conftest が偽物に差し替える前の本物
from app.auth import current_uid
from app.main import REPORT_ID, app
from tests.conftest import db_devices
from tests.test_main import BODY

JOB = "hanasu-12345678-1234-1234-1234-123456789abc"
KEY_A = "audio/user-a/12345678-1234-1234-1234-123456789abc.m4a"


class FakeTranscribe:
    def __init__(self, status="COMPLETED"):
        self.status = status
        self.started = None

    def start_transcription_job(self, **kwargs):
        self.started = kwargs

    def get_transcription_job(self, TranscriptionJobName):
        return {"TranscriptionJob": {"TranscriptionJobStatus": self.status}}


class FakeS3:
    def get_object(self, Bucket, Key):
        assert Key == f"transcripts/{JOB}.json"
        body = {"results": {"transcripts": [{"transcript": "今日は3件でした"}]}}
        return {"Body": io.BytesIO(json.dumps(body).encode())}


def test_start_job_uses_japanese_and_own_bucket():
    fake = FakeTranscribe()
    name = transcribe.start_job("my-bucket", "audio/a.m4a", client=fake)
    assert re.match(REPORT_ID, name)
    assert fake.started["LanguageCode"] == "ja-JP"
    assert fake.started["Media"]["MediaFileUri"] == "s3://my-bucket/audio/a.m4a"
    assert fake.started["OutputKey"] == f"transcripts/{name}.json"


def test_get_text_in_progress_does_not_read_s3():
    assert transcribe.get_text("b", JOB, client=FakeTranscribe("IN_PROGRESS"), s3=None) == ("IN_PROGRESS", None)


def test_get_text_completed():
    assert transcribe.get_text("b", JOB, client=FakeTranscribe(), s3=FakeS3()) == ("COMPLETED", "今日は3件でした")


client = TestClient(app)


def _start(monkeypatch):
    monkeypatch.setattr(transcribe, "start_job", lambda bucket, key: JOB)
    return client.post("/transcriptions", json={"audio_key": KEY_A})


def test_cannot_transcribe_someone_elses_audio(monkeypatch):
    monkeypatch.setattr(transcribe, "start_job", lambda bucket, key: JOB)
    other = "audio/user-b/12345678-1234-1234-1234-123456789abc.m4a"
    assert client.post("/transcriptions", json={"audio_key": other}).status_code == 403


def test_rejects_bad_audio_key_and_job_name():
    assert client.post("/transcriptions", json={"audio_key": "../secret.txt"}).status_code == 422
    assert client.get("/transcriptions/not-a-job").status_code == 422


class FakeJob:
    """EventBridge から呼ばれたときに events.py が見る Transcribe のジョブ。"""

    def get_transcription_job(self, TranscriptionJobName):
        return {"TranscriptionJob": {"Media": {"MediaFileUri": f"s3://b/{KEY_A}"}, "TranscriptionJobStatus": "COMPLETED"}}


def _finish_job(monkeypatch, text="今日は3件でした", status="COMPLETED"):
    calls = []
    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job, client=None: (status, text))
    monkeypatch.setattr(llm, "structure_report", lambda text, today: calls.append(1) or BODY)
    events.handle(JOB, client=FakeJob())
    return calls


def test_full_flow_then_list_and_edit(monkeypatch):
    assert _start(monkeypatch).status_code == 202
    assert client.get(f"/transcriptions/{JOB}").json()["status"] == "IN_PROGRESS"
    assert client.get("/reports").json()[0]["status"] == "IN_PROGRESS"  # 処理中も一覧に出る

    calls = _finish_job(monkeypatch)
    assert len(calls) == 1
    first = client.get(f"/transcriptions/{JOB}").json()
    assert first["status"] == "COMPLETED"
    assert first["report"]["sales"]["count"] == 3
    assert first["report"]["memo"] == ""  # メモは AI が書かない
    assert first["report"]["corrections"] == [{"heard": "手術", "corrected": "施術"}]

    assert _finish_job(monkeypatch) == []  # 同じ通知が2回来ても Claude は1回だけ
    # スマホへの通知も1回だけ。ロック画面に出るので、日報の中身は入れない
    assert db_devices["sent"] == [("user-a", "日報ができました", "タップして確認しましょう", JOB)]
    assert all(BODY.title not in str(x) for x in db_devices["sent"][0])

    edited = BODY.model_dump() | {"title": "直したタイトル", "memo": "自分だけのメモ"}
    assert client.put(f"/reports/{JOB}", json=edited).status_code == 200
    listed = client.get("/reports").json()
    assert [(r["report"]["title"], r["report"]["memo"]) for r in listed] == [("直したタイトル", "自分だけのメモ")]
    assert listed[0]["transcript"] == "今日は3件でした"
    assert listed[0]["report"]["date"] == first["report"]["date"]


def test_failed_transcription_is_recorded(monkeypatch):
    _start(monkeypatch)
    assert _finish_job(monkeypatch, text=None, status="FAILED") == []
    d = client.get(f"/transcriptions/{JOB}").json()
    assert (d["status"], d["error"]) == ("FAILED", "文字起こしに失敗しました")


def test_silent_audio_is_failed_without_calling_claude(monkeypatch):
    _start(monkeypatch)
    assert _finish_job(monkeypatch, text="  ") == []
    assert client.get(f"/transcriptions/{JOB}").json()["error"] == "音声から言葉を聞き取れませんでした"


def test_edit_before_done_is_409(monkeypatch):
    _start(monkeypatch)
    assert client.put(f"/reports/{JOB}", json=BODY.model_dump()).status_code == 409


def test_other_user_cannot_see_report(monkeypatch):
    _start(monkeypatch)
    app.dependency_overrides[current_uid] = lambda: "user-b"
    assert client.get(f"/transcriptions/{JOB}").status_code == 404
    assert client.put(f"/reports/{JOB}", json=BODY.model_dump()).status_code == 404
    assert client.get("/reports").json() == []


class FakeS3ForDelete:
    def __init__(self):
        self.deleted = []

    def get_paginator(self, name):
        class P:
            def paginate(self, Bucket, Prefix):
                assert Prefix == "audio/user-a/"
                return [{"Contents": [{"Key": KEY_A}]}]

        return P()

    def delete_objects(self, Bucket, Delete):
        self.deleted += [o["Key"] for o in Delete["Objects"]]


class FakeTranscribeForDelete:
    class exceptions:
        NotFoundException = KeyError

    def __init__(self):
        self.deleted = []

    def delete_transcription_job(self, TranscriptionJobName):
        self.deleted.append(TranscriptionJobName)


def test_delete_user_files_removes_audio_transcripts_and_jobs():
    s3, tr = FakeS3ForDelete(), FakeTranscribeForDelete()
    transcribe.delete_user_files("b", "user-a", [JOB], client=tr, s3=s3)
    assert s3.deleted == [KEY_A, f"transcripts/{JOB}.json"]
    assert tr.deleted == [JOB]


def test_delete_me_removes_only_my_reports(monkeypatch, fake_env):
    _start(monkeypatch)
    fake_env[("user-b", "hanasu-other")] = {"user_id": "user-b", "report_id": "hanasu-other"}
    seen = {}
    monkeypatch.setattr(transcribe, "delete_user_files", lambda bucket, uid, ids, **kw: seen.update(uid=uid, ids=ids))
    assert client.delete("/me").status_code == 204
    assert seen == {"uid": "user-a", "ids": [JOB]}
    assert list(fake_env) == [("user-b", "hanasu-other")]


def test_delete_one_report_removes_its_audio(monkeypatch, fake_env):
    _start(monkeypatch)
    seen = {}
    monkeypatch.setattr(transcribe, "delete_user_files", lambda bucket, uid, ids, audio_keys: seen.update(ids=ids, audio=audio_keys))
    app.dependency_overrides[current_uid] = lambda: "user-b"
    assert client.delete(f"/reports/{JOB}").status_code == 404  # 他人は消せない
    app.dependency_overrides[current_uid] = lambda: "user-a"
    assert client.delete(f"/reports/{JOB}").status_code == 204
    assert seen == {"ids": [JOB], "audio": [KEY_A]}
    assert fake_env == {}


def test_daily_limit_blocks_the_11th_without_starting_a_job(monkeypatch):
    started = []
    monkeypatch.setattr(transcribe, "start_job", lambda bucket, key: started.append(key) or JOB)
    codes = [client.post("/transcriptions", json={"audio_key": KEY_A}).status_code for _ in range(11)]
    assert codes == [202] * 10 + [429]
    assert client.get("/usage").json() == {"used": 10, "limit": 10}
    assert len(started) == 10  # 11回目は Transcribe も呼ばない（費用がかからない）
    assert client.post("/transcriptions", json={"audio_key": KEY_A}).json()["detail"] == "今日の上限に達しました"


def test_push_setting_on_off_and_forgotten_on_delete(monkeypatch):
    monkeypatch.setattr(transcribe, "delete_user_files", lambda *a, **k: None)
    assert client.put("/me/push", json={"token": "token-aaaaaaaa", "enabled": True}).status_code == 204
    assert db_devices["devices"]["user-a"] == {"token-aaaaaaaa"}
    client.put("/me/push", json={"token": "token-aaaaaaaa", "enabled": False})
    assert db_devices["devices"]["user-a"] == set()
    client.put("/me/push", json={"token": "token-aaaaaaaa", "enabled": True})
    client.delete("/me")
    assert "user-a" not in db_devices["devices"]


class FakeFcm:
    def __init__(self, codes):
        self.codes, self.posted = codes, []

    def post(self, url, json, timeout):
        self.posted.append((url, json))
        code = self.codes[json["message"]["fid"]]
        return SimpleNamespace(status_code=code, text="UNREGISTERED" if code == 404 else "")


def test_notify_sends_to_each_device_and_drops_dead_tokens(monkeypatch):
    removed = []
    monkeypatch.setattr(push, "tokens", lambda u: {"alive", "gone"})
    monkeypatch.setattr(push, "remove_token", lambda u, t: removed.append(t))
    fcm = FakeFcm({"alive": 200, "gone": 404})
    real_notify("user-a", "日報ができました", "施術3件", JOB, session=(fcm, "hanasu-nippo"))
    assert {j["message"]["fid"] for _, j in fcm.posted} == {"alive", "gone"}
    assert fcm.posted[0][0] == "https://fcm.googleapis.com/v1/projects/hanasu-nippo/messages:send"
    assert removed == ["gone"]


def test_notify_never_breaks_report_making(monkeypatch):
    monkeypatch.setattr(push, "tokens", lambda u: (_ for _ in ()).throw(RuntimeError("DynamoDB down")))
    real_notify("user-a", "t", "b", JOB)  # 例外を外に出さない
