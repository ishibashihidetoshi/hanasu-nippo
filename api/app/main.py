import os
import uuid
from datetime import datetime
from zoneinfo import ZoneInfo

import boto3
from fastapi import Depends, FastAPI, HTTPException, Path
from mangum import Mangum
from pydantic import BaseModel, Field

from app import llm, store, transcribe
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


def _structure(text: str, today) -> Report:
    try:
        body = llm.structure_report(text, today)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"日報への整理に失敗しました: {e}") from e
    return Report(date=today, **body.model_dump())


@app.post("/reports/structure", response_model=Report)
def structure(req: StructureRequest, uid: str = Depends(current_uid)) -> Report:
    return _structure(req.text, req.date or _today())


class Upload(BaseModel):
    upload_url: str
    audio_key: str


@app.post("/uploads", response_model=Upload)
def create_upload(uid: str = Depends(current_uid)) -> Upload:
    """アプリが S3 に直接 PUT するための署名付きURL。置ける場所は本人のフォルダの1ファイルだけ。"""
    key = f"audio/{uid}/{uuid.uuid4()}.m4a"
    url = boto3.client("s3").generate_presigned_url(
        "put_object",
        Params={"Bucket": _bucket(), "Key": key, "ContentType": "audio/mp4"},
        ExpiresIn=UPLOAD_SECONDS,
    )
    return Upload(upload_url=url, audio_key=key)


class TranscriptionRequest(BaseModel):
    audio_key: str = Field(pattern=r"^audio/[\w\-]+/[0-9a-f-]{36}\.m4a$")


class TranscriptionStatus(BaseModel):
    report_id: str
    status: str
    transcript: str | None = None
    report: Report | None = None


@app.post("/transcriptions", response_model=TranscriptionStatus, status_code=202)
def start_transcription(req: TranscriptionRequest, uid: str = Depends(current_uid)) -> TranscriptionStatus:
    if not req.audio_key.startswith(f"audio/{uid}/"):
        raise HTTPException(status_code=403, detail="自分の音声だけを文字起こしできます")
    report_id = transcribe.start_job(_bucket(), req.audio_key)
    store.put({"user_id": uid, "report_id": report_id, "status": "IN_PROGRESS", "created_at": datetime.now(ZoneInfo("Asia/Tokyo")).isoformat()})
    return TranscriptionStatus(report_id=report_id, status="IN_PROGRESS")


def _owned(uid: str, report_id: str) -> dict:
    item = store.get(uid, report_id)
    if item is None:  # 他人の日報も「ない」と同じ扱いにして、存在を漏らさない
        raise HTTPException(status_code=404, detail="日報が見つかりません")
    return item


@app.get("/transcriptions/{report_id}", response_model=TranscriptionStatus)
def get_transcription(report_id: str = Path(pattern=REPORT_ID), uid: str = Depends(current_uid)) -> TranscriptionStatus:
    item = _owned(uid, report_id)
    if "report" in item:  # 保存済みなら Claude を呼ばずにそのまま返す
        return TranscriptionStatus(report_id=report_id, status="COMPLETED", transcript=item.get("transcript"), report=item["report"])
    status, text = transcribe.get_text(_bucket(), report_id)
    if status == "FAILED":
        raise HTTPException(status_code=502, detail="文字起こしに失敗しました")
    if text is None:
        return TranscriptionStatus(report_id=report_id, status=status)
    if not text.strip():
        raise HTTPException(status_code=422, detail="音声から言葉を聞き取れませんでした")
    report = _structure(text, _today())
    store.put({**item, "status": "COMPLETED", "transcript": text, "report": report.model_dump(mode="json")})
    return TranscriptionStatus(report_id=report_id, status="COMPLETED", transcript=text, report=report)


class SavedReport(BaseModel):
    report_id: str
    created_at: str
    report: Report
    transcript: str | None = None


@app.get("/reports", response_model=list[SavedReport])
def list_reports(uid: str = Depends(current_uid)) -> list[SavedReport]:
    items = [i for i in store.list_for(uid) if "report" in i]
    items.sort(key=lambda i: i["created_at"], reverse=True)
    return [SavedReport(report_id=i["report_id"], created_at=i["created_at"], report=i["report"], transcript=i.get("transcript")) for i in items]


@app.put("/reports/{report_id}", response_model=SavedReport)
def update_report(body: ReportEdit, report_id: str = Path(pattern=REPORT_ID), uid: str = Depends(current_uid)) -> SavedReport:
    """手で直した日報を保存する。日付は最初に作ったときのまま。"""
    item = _owned(uid, report_id)
    if "report" not in item:
        raise HTTPException(status_code=409, detail="まだ日報ができていません")
    report = Report(date=item["report"]["date"], **body.model_dump())
    store.put({**item, "report": report.model_dump(mode="json")})
    return SavedReport(report_id=report_id, created_at=item["created_at"], report=report, transcript=item.get("transcript"))


@app.delete("/me", status_code=204)
def delete_my_data(uid: str = Depends(current_uid)) -> None:
    """本人の日報・音声・文字起こしをすべて消す（ログインアカウント自体はアプリ側で消す）。"""
    ids = store.delete_all(uid)
    transcribe.delete_user_files(_bucket(), uid, ids)


handler = Mangum(app)  # Lambda から呼ばれる入口
