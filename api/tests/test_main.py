"""AI の部分はモック（偽物）に差し替えて、API と再試行の動きだけを確かめる。"""

from datetime import date
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient
from pydantic import ValidationError

from app import llm
from app.main import app
from app.schemas import ReportBody, Sales

client = TestClient(app)

BODY = ReportBody(
    title="施術3件と備品の発注",
    done=["山田様（架空）の施術", "備品の発注"],
    sales=Sales(amount_yen=24000, count=3),
    next_plans=[{"when": "2026-12-15 10:00", "content": "新規の予約"}],
    insights=["午後の予約が少ない"],
    corrections=[{"heard": "手術", "corrected": "施術"}],
)


def test_structure_returns_report(monkeypatch):
    monkeypatch.setattr(llm, "structure_report", lambda text, today: BODY)
    res = client.post("/reports/structure", json={"text": "今日は3件で2万4千円", "date": "2026-12-14"})
    assert res.status_code == 200
    assert res.json()["date"] == "2026-12-14"
    assert res.json()["sales"] == {"amount_yen": 24000, "count": 3}


def test_empty_text_is_rejected():
    assert client.post("/reports/structure", json={"text": ""}).status_code == 422


def test_llm_failure_returns_502(monkeypatch):
    def boom(text, today):
        raise RuntimeError("down")

    monkeypatch.setattr(llm, "structure_report", boom)
    assert client.post("/reports/structure", json={"text": "テスト"}).status_code == 502


class FakeClient:
    """messages.parse の結果を順番に返す偽の Anthropic クライアント。"""

    def __init__(self, results):
        self.results = list(results)
        self.calls = 0
        self.beta = SimpleNamespace(messages=SimpleNamespace(parse=self._parse))

    def _parse(self, **kwargs):
        self.calls += 1
        self.kwargs = kwargs
        r = self.results.pop(0)
        if isinstance(r, Exception):
            raise r
        return r


def _validation_error():
    try:
        ReportBody.model_validate({})
    except ValidationError as e:
        return e


def test_retries_once_when_output_breaks_schema():
    fake = FakeClient([_validation_error(), SimpleNamespace(stop_reason="end_turn", parsed_output=BODY)])
    assert llm.structure_report("x", date(2026, 12, 14), client=fake) == BODY
    assert fake.calls == 2


def test_gives_up_after_max_attempts():
    fake = FakeClient([SimpleNamespace(stop_reason="refusal", parsed_output=None)] * llm.MAX_ATTEMPTS)
    with pytest.raises(RuntimeError):
        llm.structure_report("x", date(2026, 12, 14), client=fake)
    assert fake.calls == llm.MAX_ATTEMPTS


def test_model_comes_from_setting_and_haiku_gets_no_fallback(monkeypatch):
    ok = SimpleNamespace(stop_reason="end_turn", parsed_output=BODY)
    monkeypatch.setenv("CLAUDE_MODEL", "claude-haiku-5-5")
    fake = FakeClient([ok])
    llm.structure_report("x", date(2026, 12, 14), client=fake)
    assert fake.kwargs["model"] == "claude-haiku-5-5" and "fallbacks" not in fake.kwargs  # Haiku は fallback 非対応

    monkeypatch.setenv("CLAUDE_MODEL", "claude-sonnet-5-5")
    fake = FakeClient([ok])
    llm.structure_report("x", date(2026, 12, 14), client=fake)
    assert fake.kwargs["model"] == "claude-sonnet-5-5" and fake.kwargs["fallbacks"] == "default"
