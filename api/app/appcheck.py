"""Firebase App Check：正規のアプリからの呼び出しかを、X-Firebase-AppCheck ヘッダーのトークンで確かめる。

APP_CHECK_MODE（SAM のパラメータ AppCheckMode）で動きを切り替える。
  off     … 確かめない
  log     … 確かめて結果をログとメトリクスに残すだけ（断らない）。実機で問題がないかを見る段階
  enforce … トークンがない・正しくないときは 401 で断る
"""

import os

import firebase_admin
from fastapi import Header, HTTPException, Request
from firebase_admin import app_check
from google.auth.credentials import AnonymousCredentials

from app import metrics


def _firebase():
    try:
        return firebase_admin.get_app()
    except ValueError:  # 確かめるのは公開鍵だけで済むので、鍵なし（匿名）とプロジェクトIDで初期化する
        return firebase_admin.initialize_app(
            AnonymousCredentials(), options={"projectId": os.environ.get("FIREBASE_PROJECT_ID", "")}
        )


def verify(token: str) -> dict:
    return app_check.verify_token(token, app=_firebase())


def check_app(request: Request, x_firebase_appcheck: str = Header(default="")) -> None:
    mode = os.environ.get("APP_CHECK_MODE", "log")
    if mode == "off":
        return
    result = "missing"
    if x_firebase_appcheck:
        try:
            verify(x_firebase_appcheck)
            result = "ok"
        except Exception as e:  # 署名・期限・プロジェクトのどれかが違う
            result = "invalid"
            print(f"App Check verify failed: {type(e).__name__}: {str(e)[:200]}")
    metrics.put("AppCheck", 1, Result=result, Mode=mode)  # CloudWatch で ok / missing / invalid の数を見る
    if result != "ok":
        print(f"App Check {result}: {request.method} {request.url.path}")
        if mode == "enforce":
            raise HTTPException(status_code=401, detail="正規のアプリから使ってください。アプリを最新にしてお試しください")
