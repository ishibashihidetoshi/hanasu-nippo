"""S3 の音声を Amazon Transcribe で文字起こしする。

Transcribe は非同期：start_job() はすぐ返り、結果は get_text() で後から取りに行く。
"""

import json
import uuid

import boto3

LANGUAGE = "ja-JP"


def start_job(bucket: str, audio_key: str, client=None) -> str:
    """文字起こしジョブを開始し、ジョブ名を返す。結果は同じバケットの transcripts/ に保存させる。"""
    client = client or boto3.client("transcribe")
    job_name = f"hanasu-{uuid.uuid4()}"
    client.start_transcription_job(
        TranscriptionJobName=job_name,
        LanguageCode=LANGUAGE,
        Media={"MediaFileUri": f"s3://{bucket}/{audio_key}"},
        OutputBucketName=bucket,
        OutputKey=f"transcripts/{job_name}.json",
    )
    return job_name


def get_text(bucket: str, job_name: str, client=None, s3=None) -> tuple[str, str | None]:
    """(状態, 文字) を返す。状態は QUEUED / IN_PROGRESS / COMPLETED / FAILED。文字は完了時だけ。"""
    client = client or boto3.client("transcribe")
    job = client.get_transcription_job(TranscriptionJobName=job_name)["TranscriptionJob"]
    status = job["TranscriptionJobStatus"]
    if status != "COMPLETED":
        return status, None
    s3 = s3 or boto3.client("s3")
    obj = s3.get_object(Bucket=bucket, Key=f"transcripts/{job_name}.json")
    result = json.loads(obj["Body"].read())
    return status, result["results"]["transcripts"][0]["transcript"]
