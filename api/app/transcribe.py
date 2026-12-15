"""S3 の音声を Amazon Transcribe で文字起こしする。

Transcribe は非同期：start_job() はすぐ返り、結果は get_text() で後から取りに行く。
"""

import json
import uuid

import boto3

LANGUAGE = "ja-JP"
# 1つの日報に話せる長さの合計（最初の録音＋付け足し）。文字起こしの最後の発言の時刻で確かめる
MAX_TOTAL_SECONDS = 120
SECONDS_MARGIN = 15  # 録音の前後の無音や、時刻のずれの分


def start_job(bucket: str, audio_key: str, client=None, job_name: str | None = None) -> str:
    """文字起こしジョブを開始し、ジョブ名を返す。結果は同じバケットの transcripts/ に保存させる。"""
    client = client or boto3.client("transcribe")
    job_name = job_name or f"hanasu-{uuid.uuid4()}"
    client.start_transcription_job(
        TranscriptionJobName=job_name,
        LanguageCode=LANGUAGE,
        Media={"MediaFileUri": f"s3://{bucket}/{audio_key}"},
        OutputBucketName=bucket,
        OutputKey=f"transcripts/{job_name}.json",
    )
    return job_name


def get_text(bucket: str, job_name: str, client=None, s3=None) -> tuple[str, str | None, int]:
    """(状態, 文字, 話した秒数) を返す。状態は QUEUED / IN_PROGRESS / COMPLETED / FAILED。文字は完了時だけ。
    秒数は最後の発言が終わった時刻（アプリが送る長さを信じきらないため）。"""
    client = client or boto3.client("transcribe")
    job = client.get_transcription_job(TranscriptionJobName=job_name)["TranscriptionJob"]
    status = job["TranscriptionJobStatus"]
    if status != "COMPLETED":
        return status, None, 0
    s3 = s3 or boto3.client("s3")
    obj = s3.get_object(Bucket=bucket, Key=f"transcripts/{job_name}.json")
    result = json.loads(obj["Body"].read())
    ends = [float(i["end_time"]) for i in result["results"].get("items", []) if "end_time" in i]
    return status, result["results"]["transcripts"][0]["transcript"], round(max(ends, default=0))


def delete_user_files(bucket: str, user_id: str, job_names: list[str], client=None, s3=None, audio_keys: list[str] | None = None) -> None:
    """本人の音声・文字起こし・Transcribe のジョブ記録を消す。audio_keys を渡さなければ本人の音声をすべて消す。"""
    s3 = s3 or boto3.client("s3")
    client = client or boto3.client("transcribe")
    if audio_keys is None:
        audio_keys = [o["Key"] for page in s3.get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=f"audio/{user_id}/") for o in page.get("Contents", [])]
    keys = audio_keys + [f"transcripts/{j}.json" for j in job_names]
    for i in range(0, len(keys), 1000):  # 1回に消せるのは1000件まで
        s3.delete_objects(Bucket=bucket, Delete={"Objects": [{"Key": k} for k in keys[i : i + 1000]], "Quiet": True})
    for j in job_names:
        try:
            client.delete_transcription_job(TranscriptionJobName=j)
        except client.exceptions.NotFoundException:
            pass  # 期限切れなどで既にない
