"""日報の整理を、モデルごとに同じ架空の文章で比べる（品質・時間・費用）。

使い方（api/ で）: CLAUDE_API_KEY_PARAM=/hanasu-nippo/claude-api-key python -m scripts.compare_models
実際に Claude API を呼ぶので、少額の費用がかかる（数十円以下）。文章はすべて架空。
"""

import json
import time
from datetime import date
from types import SimpleNamespace

from app import llm

# 100万トークンあたりのドル（2026-12 時点、入力100K以下の料金）
PRICES = {"claude-opus-5-5": (4.0, 20.0), "claude-sonnet-5-5": (2.0, 10.0), "claude-haiku-5-5": (0.10, 0.50)}
TODAY = date(2026, 12, 14)  # 月曜日

SAMPLES = {
    "整体院・聞き間違いあり": "えーと今日は手術を3件やりました。腰痛の方が2人と肩こりの方が1人。売上は合わせて2万1000円です。"
    "あと新規のお問い合わせにメールで返信して、テーピングの備品を発注しました。明日は10時から新規の方の初回が入ってます。"
    "雨の日はやっぱりキャンセルが増えるので、前日に確認の連絡を入れようと思います。",
    "デザイナー・売上なし": "今日は終日、来週納品のロゴの修正をしてました。3案のうちB案で進めることになって、色の調整を2回。"
    "請求はまだなので売上はなしです。来週の水曜に先方とオンラインで打ち合わせ。フォントのライセンスを確認しないといけない。",
    "キッチンカー・数字が多い": "今日は駅前で出店。からあげ弁当が42個、ポテトが18個出て、売上は全部で3万8600円でした。"
    "お昼のピークに油が足りなくなりかけたので、次から2缶持っていく。明後日は公園のイベント、朝7時に搬入です。",
    "家事代行・休み": "今日はお休みにしました。売上はゼロです。明日は午前に1件、午後に1件。最近、移動時間が長いので、"
    "同じ地域の予約をまとめられないか考えてる。",
    "塾講師・言い直しが多い": "今日は、あ、違う、昨日じゃなくて今日ですね、中学生の数学を2コマ、英語を1コマ。"
    "えーと、売上は、授業料は月謝なので今日の分は特になし、かな。来週の月曜に保護者面談が1件。"
    "期末テストの範囲表を、あ、金曜までに作る。",
}


class Recorder:
    """Claude の応答から使用トークンを記録するための薄い包み。"""

    def __init__(self, client):
        self.usage = None
        self.beta = SimpleNamespace(messages=SimpleNamespace(parse=self._parse))
        self._client = client

    def _parse(self, **kwargs):
        r = self._client.beta.messages.parse(**kwargs)
        self.usage = r.usage
        return r


def main() -> None:
    results = []
    import sys
    for model in sys.argv[1:] or PRICES:
        for name, text in SAMPLES.items():
            rec = Recorder(llm._default_client())
            t = time.monotonic()
            try:
                body = llm.structure_report(text, TODAY, client=rec, model_name=model)
                out = body.model_dump(mode="json")
            except Exception as e:  # 失敗も結果として残す
                out = {"error": str(e)}
            sec = time.monotonic() - t
            u = rec.usage
            pin, pout = PRICES[model]
            usd = (u.input_tokens * pin + u.output_tokens * pout) / 1e6 if u else None
            results.append({"model": model, "sample": name, "seconds": round(sec, 1), "usd": usd,
                            "input_tokens": u and u.input_tokens, "output_tokens": u and u.output_tokens, "report": out})
            print(f"{model:18} {name:16} {sec:5.1f}s  ${usd or 0:.5f}", flush=True)
    with open("compare_results.json", "w") as f:
        json.dump(results, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
