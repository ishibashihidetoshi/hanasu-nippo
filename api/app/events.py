"""Transcribe のジョブが終わったとき（EventBridge から）呼ばれ、日報まで作って保存する。

アプリが画面を閉じていても、ここで処理が進む。
"""

import os
from datetime import datetime
from zoneinfo import ZoneInfo

import boto3

from app import llm, push, store, transcribe
from app.schemas import Report


def _user_id(job: dict) -> str:
    # 音声の場所は audio/{user_id}/xxx.m4a。API がそこにしか置かせないので、持ち主が分かる
    return job["Media"]["MediaFileUri"].split("/")[4]


# 通知はロック画面に出るので、日報の中身（タイトルなど）は入れない。失敗の文も決まった文だけ
DONE_TITLE, DONE_BODY = "日報ができました", "タップして確認しましょう"


def _failed(item: dict, error: str, **extra) -> None:
    store.put({**item, **extra, "status": "FAILED", "error": error})
    push.notify(item["user_id"], "日報を作れませんでした", error, item["report_id"])


def handle(job_name: str, client=None) -> None:
    client = client or boto3.client("transcribe")
    job = client.get_transcription_job(TranscriptionJobName=job_name)["TranscriptionJob"]
    item = store.get(_user_id(job), job_name)
    if item is None or "report" in item:  # 知らないジョブ、または処理済み（同じ通知が2回来ることがある）
        return
    status, text = transcribe.get_text(os.environ["AUDIO_BUCKET"], job_name, client=client)
    if status != "COMPLETED":
        _failed(item, "文字起こしに失敗しました")
        return
    if not text or not text.strip():
        _failed(item, "音声から言葉を聞き取れませんでした")
        return
    store.put({**item, "status": "ORGANIZING", "transcript": text})
    today = datetime.fromisoformat(item["created_at"]).astimezone(ZoneInfo("Asia/Tokyo")).date()
    try:
        body = llm.structure_report(text, today)
    except Exception:
        _failed(item, "日報への整理に失敗しました", transcript=text)
        raise  # Lambda の失敗として記録し、ログで原因を追えるようにする
    report = Report(date=today, **body.model_dump())
    store.put({**item, "status": "COMPLETED", "transcript": text, "report": report.model_dump(mode="json")})
    push.notify(item["user_id"], DONE_TITLE, DONE_BODY, job_name)


def handler(event, context):
    handle(event["detail"]["TranscriptionJobName"])
