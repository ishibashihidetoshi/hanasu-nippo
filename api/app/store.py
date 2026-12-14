"""DynamoDB に日報を保存する。キーは (user_id, report_id)。report_id は Transcribe のジョブ名。"""

import os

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
