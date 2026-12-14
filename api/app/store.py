"""DynamoDB に日報を保存する。キーは (user_id, report_id)。report_id は Transcribe のジョブ名。"""

import os
import time

import boto3
from boto3.dynamodb.conditions import Key


def _table():
    return boto3.resource("dynamodb").Table(os.environ["REPORTS_TABLE"])


def put(item: dict) -> None:
    _table().put_item(Item=item)


def get(user_id: str, report_id: str) -> dict | None:
    return _table().get_item(Key={"user_id": user_id, "report_id": report_id}).get("Item")


def list_for(user_id: str) -> list[dict]:
    # ponytail: 1回の Query は最大1MB。日報が数千件を超えたらページングを足す
    return _table().query(KeyConditionExpression=Key("user_id").eq(user_id))["Items"]


def delete_all(user_id: str) -> list[str]:
    """本人の日報をすべて消し、消した report_id を返す。"""
    ids = [i["report_id"] for i in list_for(user_id)]
    with _table().batch_writer() as batch:
        for rid in ids:
            batch.delete_item(Key={"user_id": user_id, "report_id": rid})
    return ids


def delete(user_id: str, report_id: str) -> None:
    _table().delete_item(Key={"user_id": user_id, "report_id": report_id})


class LimitReached(Exception):
    pass


def count_use(user_id: str, day: str, limit: int) -> None:
    """その日の利用回数を1つ増やす。上限に達していたら増やさずに LimitReached。
    条件つき更新なので、同時に何回呼ばれても上限を超えない。"""
    table = boto3.resource("dynamodb").Table(os.environ["USAGE_TABLE"])
    try:
        table.update_item(
            Key={"user_id": user_id, "day": day},
            UpdateExpression="ADD uses :one SET expires_at = if_not_exists(expires_at, :exp)",
            ConditionExpression="attribute_not_exists(uses) OR uses < :limit",
            ExpressionAttributeValues={":one": 1, ":limit": limit, ":exp": int(time.time()) + 3 * 86400},  # 3日後に自動で消える（TTL）
        )
    except table.meta.client.exceptions.ConditionalCheckFailedException as e:
        raise LimitReached from e


def uses_on(user_id: str, day: str) -> int:
    item = boto3.resource("dynamodb").Table(os.environ["USAGE_TABLE"]).get_item(Key={"user_id": user_id, "day": day}).get("Item")
    return int(item["uses"]) if item else 0
