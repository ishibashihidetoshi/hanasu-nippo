"""Transcribe のジョブが終わったとき（EventBridge から）呼ばれ、日報まで作って保存する。

アプリが画面を閉じていても、ここで処理が進む。
"""

import os
import re
from datetime import date, datetime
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


APPEND_JOB = re.compile(r"^(hanasu-[0-9a-f-]{36})-add\d+$")
APPEND_FAILED = "付け足せませんでした。前の日報はそのままです"


def handle(job_name: str, client=None) -> None:
    client = client or boto3.client("transcribe")
    job = client.get_transcription_job(TranscriptionJobName=job_name)["TranscriptionJob"]
    if m := APPEND_JOB.match(job_name):
        _append(_user_id(job), m[1], job_name, client)
        return
    item = store.get(_user_id(job), job_name)
    if item is None or "report" in item:  # 知らないジョブ、または処理済み（同じ通知が2回来ることがある）
        return
    status, text, seconds = transcribe.get_text(os.environ["AUDIO_BUCKET"], job_name, client=client)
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
    store.put({**item, "status": "COMPLETED", "transcript": text, "seconds": seconds, "report": report.model_dump(mode="json")})
    push.notify(item["user_id"], DONE_TITLE, DONE_BODY, job_name)


def _append(uid: str, report_id: str, job_name: str, client) -> None:
    """付け足しの文字起こしが終わったら、前の話とつなげて Claude で整理し直し、同じ日報を上書きする。
    うまくいかなければ前の日報に戻し、数えた1回を返す。"""
    item = store.get(uid, report_id)
    if item is None or item.get("appending", {}).get("job") != job_name:  # 消された、または処理済み
        return
    added = item["appending"]
    before = {k: v for k, v in item.items() if k != "appending"}
    bucket = os.environ["AUDIO_BUCKET"]

    def fail(error: str) -> None:
        store.put({**before, "status": "COMPLETED", "error": error})
        store.refund_use(uid, added["day"])
        transcribe.delete_user_files(bucket, uid, [job_name], audio_keys=[added["audio_key"]])
        push.notify(uid, "日報に付け足せませんでした", "前の日報はそのままです", report_id)

    status, text, seconds = transcribe.get_text(bucket, job_name, client=client)
    if status != "COMPLETED" or not text or not text.strip():
        return fail(APPEND_FAILED)
    total = int(item.get("seconds", 0)) + seconds
    if total > transcribe.MAX_TOTAL_SECONDS + transcribe.SECONDS_MARGIN:
        return fail(f"合わせて{transcribe.MAX_TOTAL_SECONDS}秒を超えたため、付け足せませんでした。前の日報はそのままです")
    store.put({**item, "status": "ORGANIZING"})
    transcript = f"{item['transcript']}\n{text}"
    day = date.fromisoformat(item["report"]["date"])
    try:
        body = llm.structure_report(transcript, day)
    except Exception:
        fail(APPEND_FAILED)
        raise
    report = Report(date=day, memo=item["report"].get("memo", ""), **body.model_dump())  # メモは本人のものなので残す
    store.put({
        **before, "status": "COMPLETED", "transcript": transcript, "seconds": total,
        "report": report.model_dump(mode="json"), "appended": item.get("appended", []) + [added],
    })
    push.notify(uid, DONE_TITLE, DONE_BODY, report_id)


def handler(event, context):
    handle(event["detail"]["TranscriptionJobName"])
