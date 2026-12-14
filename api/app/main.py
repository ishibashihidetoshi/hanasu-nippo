import os
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo

import boto3
from botocore.config import Config
from fastapi import Depends, FastAPI, HTTPException, Path
from mangum import Mangum
from pydantic import BaseModel, Field

from app import llm, push, store, transcribe
from app.auth import current_uid
from app.schemas import Report, ReportEdit, StructureRequest

_on_lambda = "AWS_LAMBDA_FUNCTION_NAME" in os.environ
# 本番（Lambda）では API の説明ページを公開しない
app = FastAPI(title="話すだけ日報 API", docs_url=None if _on_lambda else "/docs", redoc_url=None, openapi_url=None if _on_lambda else "/openapi.json")  # gitleaks:allow（"openapi_url" をキーと誤検知するため。秘密情報ではない）

REPORT_ID = r"^hanasu-[0-9a-f-]{36}$"
UPLOAD_SECONDS = 300


def _today():
    return datetime.now(ZoneInfo("Asia/Tokyo")).date()


def _bucket() -> str:
    return os.environ["AUDIO_BUCKET"]


DAILY_LIMIT = int(os.environ.get("DAILY_LIMIT", "10"))
LIMIT_MESSAGE = "今日の上限に達しました"


def _count_use(uid: str) -> None:
    """Claude や Transcribe を呼ぶ前に1回数える。費用を守るため、上限はサーバー側で数える。"""
    try:
        store.count_use(uid, _today().isoformat(), DAILY_LIMIT)
    except store.LimitReached as e:
        raise HTTPException(status_code=429, detail=LIMIT_MESSAGE) from e


class Usage(BaseModel):
    used: int
    limit: int


@app.get("/usage", response_model=Usage)
def usage(uid: str = Depends(current_uid)) -> Usage:
    """今日あと何回作れるかを、録音を始める前に画面で知らせるため。"""
    return Usage(used=store.uses_on(uid, _today().isoformat()), limit=DAILY_LIMIT)


def _structure(text: str, today) -> Report:
    try:
        body = llm.structure_report(text, today)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"日報への整理に失敗しました: {e}") from e
    return Report(date=today, **body.model_dump())


@app.post("/reports/structure", response_model=Report)
def structure(req: StructureRequest, uid: str = Depends(current_uid)) -> Report:
    _count_use(uid)
    return _structure(req.text, req.date or _today())


class Upload(BaseModel):
    upload_url: str
    audio_key: str


@app.post("/uploads", response_model=Upload)
def create_upload(uid: str = Depends(current_uid)) -> Upload:
    """アプリが S3 に直接 PUT するための署名付きURL。置ける場所は本人のフォルダの1ファイルだけ。"""
    key = f"audio/{uid}/{uuid.uuid4()}.m4a"
    # 地域つきの宛先＋SigV4 で署名する。無いと s3.amazonaws.com 宛てになり、新しいバケットでは 307 で弾かれる
    s3 = boto3.client("s3", config=Config(signature_version="s3v4", s3={"addressing_style": "virtual"}))
    url = s3.generate_presigned_url(
        "put_object",
        Params={"Bucket": _bucket(), "Key": key, "ContentType": "audio/mp4"},
        ExpiresIn=UPLOAD_SECONDS,
    )
    return Upload(upload_url=url, audio_key=key)


class TranscriptionRequest(BaseModel):
    audio_key: str = Field(pattern=r"^audio/[\w\-]+/[0-9a-f-]{36}\.m4a$")


class TranscriptionStatus(BaseModel):
    report_id: str
    status: str  # IN_PROGRESS（文字起こし中）→ ORGANIZING（日報に整理中）→ COMPLETED / FAILED
    transcript: str | None = None
    report: Report | None = None
    error: str | None = None


@app.post("/transcriptions", response_model=TranscriptionStatus, status_code=202)
def start_transcription(req: TranscriptionRequest, uid: str = Depends(current_uid)) -> TranscriptionStatus:
    if not req.audio_key.startswith(f"audio/{uid}/"):
        raise HTTPException(status_code=403, detail="自分の音声だけを文字起こしできます")
    _count_use(uid)
    report_id = transcribe.start_job(_bucket(), req.audio_key)
    store.put({"user_id": uid, "report_id": report_id, "status": "IN_PROGRESS", "audio_key": req.audio_key, "created_at": datetime.now(ZoneInfo("Asia/Tokyo")).isoformat()})
    return TranscriptionStatus(report_id=report_id, status="IN_PROGRESS")


def _owned(uid: str, report_id: str) -> dict:
    item = store.get(uid, report_id)
    if item is None:  # 他人の日報も「ない」と同じ扱いにして、存在を漏らさない
        raise HTTPException(status_code=404, detail="日報が見つかりません")
    return item


@app.get("/transcriptions/{report_id}", response_model=TranscriptionStatus)
def get_transcription(report_id: str = Path(pattern=REPORT_ID), uid: str = Depends(current_uid)) -> TranscriptionStatus:
    """進み具合を返すだけ。文字起こし完了後の日報づくりは events.py が AWS 側で行う。"""
    item = _owned(uid, report_id)
    return TranscriptionStatus(
        report_id=report_id, status=item["status"], transcript=item.get("transcript"), report=item.get("report"), error=item.get("error")
    )


class SavedReport(BaseModel):
    report_id: str
    created_at: str
    status: str
    report: Report | None = None  # 処理中・失敗のときは None
    transcript: str | None = None
    error: str | None = None


def _saved(i: dict) -> SavedReport:
    return SavedReport(
        report_id=i["report_id"], created_at=i["created_at"], status=i["status"],
        report=i.get("report"), transcript=i.get("transcript"), error=i.get("error"),
    )


@app.get("/reports", response_model=list[SavedReport])
def list_reports(uid: str = Depends(current_uid)) -> list[SavedReport]:
    """処理中・失敗も含めて新しい順に返す（画面を閉じても、戻ってきたとき一覧で分かる）。"""
    items = sorted(store.list_for(uid), key=lambda i: i["created_at"], reverse=True)
    return [_saved(i) for i in items]


@app.put("/reports/{report_id}", response_model=SavedReport)
def update_report(body: ReportEdit, report_id: str = Path(pattern=REPORT_ID), uid: str = Depends(current_uid)) -> SavedReport:
    """手で直した日報を保存する。日付は最初に作ったときのまま。"""
    item = _owned(uid, report_id)
    if "report" not in item:
        raise HTTPException(status_code=409, detail="まだ日報ができていません")
    report = Report(date=item["report"]["date"], **body.model_dump())
    item = {**item, "report": report.model_dump(mode="json")}
    store.put(item)
    return _saved(item)


@app.delete("/reports/{report_id}", status_code=204)
def delete_report(report_id: str = Path(pattern=REPORT_ID), uid: str = Depends(current_uid)) -> None:
    """1件の日報と、その音声・文字起こしを消す（「話し直す」とき）。"""
    item = _owned(uid, report_id)
    store.delete(uid, report_id)
    transcribe.delete_user_files(_bucket(), uid, [report_id], audio_keys=[item["audio_key"]] if "audio_key" in item else [])


@app.delete("/me", status_code=204)
def delete_my_data(uid: str = Depends(current_uid)) -> None:
    """本人の日報・音声・文字起こしをすべて消す（ログインアカウント自体はアプリ側で消す）。"""
    ids = store.delete_all(uid)
    transcribe.delete_user_files(_bucket(), uid, ids)
    push.forget(uid)


class PushSetting(BaseModel):
    token: str = Field(min_length=10, max_length=4096)  # 端末の FCM トークン
    enabled: bool


@app.put("/me/push", status_code=204)
def set_push(body: PushSetting, uid: str = Depends(current_uid)) -> None:
    """「日報ができたら通知」のオン・オフ。オンの端末のトークンだけを持つ。"""
    (push.add_token if body.enabled else push.remove_token)(uid, body.token)


handler = Mangum(app)  # Lambda から呼ばれる入口
