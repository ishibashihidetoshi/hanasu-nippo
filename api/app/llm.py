"""話した文章を Claude API で日報（ReportBody）に整理する。"""

import os
from datetime import date
from functools import cache

import anthropic
import boto3
from pydantic import ValidationError

from app.schemas import ReportBody

# モデル名は変わるので、実装時点の公式ドキュメントで確認した名前を使う（2026-12 時点）
MODEL = "claude-opus-5-5"
MAX_ATTEMPTS = 2

SYSTEM = """あなたは一人で働く事業者の日報係です。
話し言葉の文章から、今日やったこと・売上・次の予定・気づきを取り出して整理します。
- 話に出てこない内容は作らない。売上が出てこなければ金額も件数も null にする。
- 「明日」「来週月曜」などは、与えられた今日の日付から具体的な日付にする。
- 箇条書きは短く、話した人の言葉をなるべく残す。
- タイトルはその日の内容が分かる20文字以内の短い言葉にする。
- 文章は音声の文字起こしなので、聞き間違いがある。文脈から明らかな聞き間違い（例：整体院の話で「手術」→「施術」）は直して使い、corrections に元の言葉と直した言葉を入れる。確信がなければ直さない。"""


@cache
def _default_client() -> anthropic.Anthropic:
    """Lambda では SSM（SecureString）からキーを読む。ローカルでは環境変数 ANTHROPIC_API_KEY を使う。"""
    param = os.environ.get("CLAUDE_API_KEY_PARAM")
    if param and not os.environ.get("ANTHROPIC_API_KEY"):
        key = boto3.client("ssm").get_parameter(Name=param, WithDecryption=True)["Parameter"]["Value"].strip()  # 末尾の改行が入っていても通るように
        # API の Lambda は API Gateway の30秒に収めるため短く。イベントの Lambda は長めに待って再試行もする
        timeout = float(os.environ.get("CLAUDE_TIMEOUT", "25"))
        return anthropic.Anthropic(api_key=key, timeout=timeout, max_retries=int(os.environ.get("CLAUDE_MAX_RETRIES", "0")))
    return anthropic.Anthropic()


def structure_report(text: str, today: date, client: anthropic.Anthropic | None = None) -> ReportBody:
    client = client or _default_client()
    last_error: Exception | None = None
    for _ in range(MAX_ATTEMPTS):
        try:
            response = client.beta.messages.parse(
                model=MODEL,
                max_tokens=16000,
                system=SYSTEM,
                messages=[{"role": "user", "content": f"今日の日付: {today.isoformat()}\n\n話した内容:\n{text}"}],
                output_format=ReportBody,
                output_config={"effort": "low"},  # 単純な整理なので low で十分
                betas=["server-side-fallback-2026-07-01"],
                fallbacks="default",  # 安全判定で断られたとき、別モデルで自動再実行
            )
        except ValidationError as e:  # スキーマに合わない出力 → もう一度頼む
            last_error = e
            continue
        if response.stop_reason == "refusal" or response.parsed_output is None:
            last_error = RuntimeError(f"Claude から日報を得られませんでした（stop_reason={response.stop_reason}）")
            continue
        return response.parsed_output
    raise last_error  # type: ignore[misc]
