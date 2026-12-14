from datetime import datetime
from zoneinfo import ZoneInfo

from fastapi import FastAPI, HTTPException

from app import llm
from app.schemas import Report, StructureRequest

app = FastAPI(title="話すだけ日報 API")


@app.post("/reports/structure", response_model=Report)
def structure(req: StructureRequest) -> Report:
    today = req.date or datetime.now(ZoneInfo("Asia/Tokyo")).date()
    try:
        body = llm.structure_report(req.text, today)
    except Exception as e:
        raise HTTPException(status_code=502, detail=f"日報への整理に失敗しました: {e}") from e
    return Report(date=today, **body.model_dump())
