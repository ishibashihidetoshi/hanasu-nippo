"""日報ができたことを、Firebase Cloud Messaging（FCM）でスマホに知らせる。

送り先（端末の Firebase Installation ID。FCM の宛先として使う）は DevicesTable に、本人の ID ごとに持つ。
FCM を呼ぶための鍵（Firebase のサービスアカウント）は SSM の SecureString に置き、コードには書かない。
"""

import json
import logging
import os
from functools import cache

import boto3

log = logging.getLogger(__name__)
SCOPE = "https://www.googleapis.com/auth/firebase.messaging"


def _table():
    return boto3.resource("dynamodb").Table(os.environ["DEVICES_TABLE"])


def add_token(user_id: str, token: str) -> None:
    _table().update_item(Key={"user_id": user_id}, UpdateExpression="ADD tokens :t", ExpressionAttributeValues={":t": {token}})


def remove_token(user_id: str, token: str) -> None:
    _table().update_item(Key={"user_id": user_id}, UpdateExpression="DELETE tokens :t", ExpressionAttributeValues={":t": {token}})


def forget(user_id: str) -> None:
    _table().delete_item(Key={"user_id": user_id})


def tokens(user_id: str) -> set[str]:
    item = _table().get_item(Key={"user_id": user_id}).get("Item")
    return set(item.get("tokens", ())) if item else set()


@cache
def _session():
    from google.auth.transport.requests import AuthorizedSession
    from google.oauth2 import service_account

    raw = boto3.client("ssm").get_parameter(Name=os.environ["FCM_KEY_PARAM"], WithDecryption=True)["Parameter"]["Value"]
    info = json.loads(raw)
    return AuthorizedSession(service_account.Credentials.from_service_account_info(info, scopes=[SCOPE])), info["project_id"]


def notify(user_id: str, title: str, body: str, report_id: str, session=None) -> None:
    """失敗しても日報づくりは止めない（通知はおまけ）。使えなくなったトークンは消す。"""
    try:
        targets = tokens(user_id)
        if not targets:
            return
        http, project = session or _session()
        for token in targets:
            r = http.post(
                f"https://fcm.googleapis.com/v1/projects/{project}/messages:send",
                json={"message": {"fid": token, "notification": {"title": title, "body": body}, "data": {"report_id": report_id}}},
                timeout=10,
            )
            if r.status_code == 404 or (r.status_code == 400 and "UNREGISTERED" in r.text):
                remove_token(user_id, token)  # アプリを消した端末など
            elif r.status_code >= 400:
                log.warning("FCM への送信に失敗しました: %s", r.status_code)
    except Exception:
        log.exception("通知を送れませんでした")
