"""Firebase の IDトークンを検証して、ログインしている本人のユーザーIDを返す。"""

import os

import google.auth.transport.requests
from fastapi import Header, HTTPException
from google.oauth2 import id_token

_request = google.auth.transport.requests.Request()  # Google の公開鍵はこの中でキャッシュされる


def current_uid(authorization: str = Header(default="")) -> str:
    project = os.environ.get("FIREBASE_PROJECT_ID", "")
    scheme, _, token = authorization.partition(" ")
    if not project or scheme != "Bearer" or not token:
        raise HTTPException(status_code=401, detail="ログインが必要です")
    try:
        claims = id_token.verify_firebase_token(token, _request, audience=project)
    except Exception as e:  # 署名・期限・宛先のどれかが不正
        raise HTTPException(status_code=401, detail="ログイン情報を確認できませんでした") from e
    if claims.get("iss") != f"https://securetoken.google.com/{project}" or not claims.get("sub"):
        raise HTTPException(status_code=401, detail="ログイン情報を確認できませんでした")
    return claims["sub"]
