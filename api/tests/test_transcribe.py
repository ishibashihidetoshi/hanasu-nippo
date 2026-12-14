"""Transcribe / S3 は偽物に差し替えて、こちらのコードの動きだけ確かめる。"""

import io
import json
import re

from fastapi.testclient import TestClient

from app import llm, transcribe
from app.main import JOB_NAME, app
from tests.test_main import BODY

JOB = "hanasu-12345678-1234-1234-1234-123456789abc"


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
    assert re.match(JOB_NAME, name)
    assert fake.started["LanguageCode"] == "ja-JP"
    assert fake.started["Media"]["MediaFileUri"] == "s3://my-bucket/audio/a.m4a"
    assert fake.started["OutputBucketName"] == "my-bucket"
    assert fake.started["OutputKey"] == f"transcripts/{name}.json"


def test_get_text_in_progress_does_not_read_s3():
    assert transcribe.get_text("b", JOB, client=FakeTranscribe("IN_PROGRESS"), s3=None) == ("IN_PROGRESS", None)


def test_get_text_completed():
    assert transcribe.get_text("b", JOB, client=FakeTranscribe(), s3=FakeS3()) == ("COMPLETED", "今日は3件でした")


client = TestClient(app)


def test_api_rejects_bad_audio_key(monkeypatch):
    monkeypatch.setenv("AUDIO_BUCKET", "b")
    assert client.post("/transcriptions", json={"audio_key": "../secret.txt"}).status_code == 422


def test_api_rejects_bad_job_name():
    assert client.get("/transcriptions/not-a-job").status_code == 422


def test_api_completed_returns_report(monkeypatch):
    monkeypatch.setenv("AUDIO_BUCKET", "b")
    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job: ("COMPLETED", "今日は3件でした"))
    monkeypatch.setattr(llm, "structure_report", lambda text, today: BODY)
    data = client.get(f"/transcriptions/{JOB}").json()
    assert data["status"] == "COMPLETED"
    assert data["report"]["sales"]["count"] == 3


def test_api_in_progress_has_no_report(monkeypatch):
    monkeypatch.setenv("AUDIO_BUCKET", "b")
    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job: ("IN_PROGRESS", None))
    assert client.get(f"/transcriptions/{JOB}").json()["report"] is None


def test_api_silent_audio_is_422(monkeypatch):
    monkeypatch.setenv("AUDIO_BUCKET", "b")
    monkeypatch.setattr(transcribe, "get_text", lambda bucket, job: ("COMPLETED", " "))
    assert client.get(f"/transcriptions/{JOB}").status_code == 422
