"""日報のデータの形（スキーマ）。Claude の出力もこの形で検証する。"""

import datetime as dt

from pydantic import BaseModel, Field


class Sales(BaseModel):
    amount_yen: int | None = Field(None, description="売上金額（円）。話に出なければ null")
    count: int | None = Field(None, description="件数。話に出なければ null")


class NextPlan(BaseModel):
    when: str | None = Field(None, description="日時。例 2026-12-15 10:00。不明なら null")
    content: str = Field(description="予定の内容")


class ReportBody(BaseModel):
    """Claude に作らせる部分。日付はサーバーが決めるので含めない。"""

    done: list[str] = Field(description="今日やったこと（箇条書き）")
    sales: Sales = Field(description="売上メモ")
    next_plans: list[NextPlan] = Field(description="次の予定")
    insights: list[str] = Field(description="気づき・課題")


class Report(ReportBody):
    date: dt.date


class StructureRequest(BaseModel):
    text: str = Field(min_length=1, max_length=5000)
    date: dt.date | None = None
