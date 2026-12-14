"""Transcribe / S3 は偽物に差し替えて、こちらのコードの動きだけ確かめる。"""

import io
import json
import re

from fastapi.testclient import TestClient

from app import llm, transcribe
from app.auth import current_uid
from app.main import REPORT_ID, app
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


def test_full_flow_calls_claude_only_once_then_list_and_edit(monkeypatch):
    assert _start(monkeypatch).status_code == 202

    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job: ("IN_PROGRESS", None))
    assert client.get(f"/transcriptions/{JOB}").json()["status"] == "IN_PROGRESS"

    calls = []
    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job: ("COMPLETED", "今日は3件でした"))
    monkeypatch.setattr(llm, "structure_report", lambda text, today: calls.append(1) or BODY)
    first = client.get(f"/transcriptions/{JOB}").json()
    second = client.get(f"/transcriptions/{JOB}").json()
    assert first["report"]["sales"]["count"] == 3
    assert second == first
    assert len(calls) == 1  # 2回目は DynamoDB の保存結果を返す

    edited = BODY.model_dump() | {"insights": ["手で直した気づき"]}
    assert client.put(f"/reports/{JOB}", json=edited).status_code == 200
    listed = client.get("/reports").json()
    assert [r["report"]["insights"] for r in listed] == [["手で直した気づき"]]


def test_other_user_cannot_see_report(monkeypatch):
    _start(monkeypatch)
    app.dependency_overrides[current_uid] = lambda: "user-b"
    assert client.get(f"/transcriptions/{JOB}").status_code == 404
    assert client.put(f"/reports/{JOB}", json=BODY.model_dump()).status_code == 404
    assert client.get("/reports").json() == []


def test_silent_audio_is_422(monkeypatch):
    _start(monkeypatch)
    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job: ("COMPLETED", " "))
    assert client.get(f"/transcriptions/{JOB}").status_code == 422
