import os
from datetime import datetime
from zoneinfo import ZoneInfo

from fastapi import FastAPI, HTTPException, Path
from pydantic import BaseModel, Field

from app import llm, transcribe
from app.schemas import Report, StructureRequest

app = FastAPI(title="話すだけ日報 API")

JOB_NAME = r"^hanasu-[0-9a-f-]{36}$"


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
def structure(req: StructureRequest) -> Report:
    return _structure(req.text, req.date or _today())


class TranscriptionRequest(BaseModel):
    audio_key: str = Field(pattern=r"^audio/[\w\-/]+\.(m4a|mp4|wav|mp3|flac|ogg|webm)$")


class TranscriptionStatus(BaseModel):
    job_name: str
    status: str
    transcript: str | None = None
    report: Report | None = None


@app.post("/transcriptions", response_model=TranscriptionStatus, status_code=202)
def start_transcription(req: TranscriptionRequest) -> TranscriptionStatus:
    job_name = transcribe.start_job(_bucket(), req.audio_key)
    return TranscriptionStatus(job_name=job_name, status="IN_PROGRESS")


@app.get("/transcriptions/{job_name}", response_model=TranscriptionStatus)
def get_transcription(job_name: str = Path(pattern=JOB_NAME)) -> TranscriptionStatus:
    # ponytail: 完了後に何度呼ばれても毎回 Claude を呼ぶ。段階3で DynamoDB に保存して2回目以降はそれを返す
    status, text = transcribe.get_text(_bucket(), job_name)
    if status == "FAILED":
        raise HTTPException(status_code=502, detail="文字起こしに失敗しました")
    if text is None:
        return TranscriptionStatus(job_name=job_name, status=status)
    if not text.strip():
        raise HTTPException(status_code=422, detail="音声から言葉を聞き取れませんでした")
    return TranscriptionStatus(job_name=job_name, status=status, transcript=text, report=_structure(text, _today()))
