"""本物の検証関数を通して、ログインなし・不正なトークンが弾かれることを確かめる。"""

import pytest
from fastapi import HTTPException

from app import auth


def test_missing_header(monkeypatch):
    monkeypatch.setenv("FIREBASE_PROJECT_ID", "demo-project")
    with pytest.raises(HTTPException) as e:
        auth.current_uid("")
    assert e.value.status_code == 401


def test_project_not_configured_fails_closed(monkeypatch):
    monkeypatch.delenv("FIREBASE_PROJECT_ID", raising=False)
    with pytest.raises(HTTPException):
        auth.current_uid("Bearer x")


def test_wrong_issuer_is_rejected(monkeypatch):
    monkeypatch.setenv("FIREBASE_PROJECT_ID", "demo-project")
    monkeypatch.setattr(auth.id_token, "verify_firebase_token", lambda t, r, audience: {"iss": "https://evil.example", "sub": "u"})
    with pytest.raises(HTTPException):
        auth.current_uid("Bearer x")


def test_valid_token_returns_uid(monkeypatch):
    monkeypatch.setenv("FIREBASE_PROJECT_ID", "demo-project")
    claims = {"iss": "https://securetoken.google.com/demo-project", "sub": "user-a"}
    monkeypatch.setattr(auth.id_token, "verify_firebase_token", lambda t, r, audience: claims)
    assert auth.current_uid("Bearer x") == "user-a"


def test_bad_signature_is_rejected(monkeypatch):
    monkeypatch.setenv("FIREBASE_PROJECT_ID", "demo-project")

    def bad(t, r, audience):
        raise ValueError("bad signature")

    monkeypatch.setattr(auth.id_token, "verify_firebase_token", bad)
    with pytest.raises(HTTPException):
        auth.current_uid("Bearer x")
