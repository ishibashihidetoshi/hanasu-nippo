"""ダウンロード数と日報の作成数を集計し、CSV と週のまとめ（Markdown）を書き出す。

    api/.venv/bin/python tools/download_stats.py            # 昨日までの7日
    api/.venv/bin/python tools/download_stats.py --end 2026-12-20 --days 14

- ダウンロード：App Store Connect API の Sales and Trends（日ごと・SUMMARY）。日付は太平洋時間（PT）
- 日報の作成数：DynamoDB の ReportsTable の created_at（日本時間）。利用者が消した日報は数に入らない
- 全体の1日の上限に届いた日：CloudWatch の GlobalUses（その日の最大値）と、UsageTable の __all__ の行
  （UsageTable は3日で消えるので、それより前は CloudWatch だけが頼り）
- 設定：~/.appstoreconnect/hanasu-nippo.json に {"key_id", "issuer_id", "vendor_number"}。鍵は
  ~/.appstoreconnect/private_keys/AuthKey_<key_id>.p8。どれもリポジトリには入れない
- 鍵・トークンは表示しない。エラーは HTTP の番号と Apple のエラーコードだけを出す
"""

import argparse
import csv
import gzip
import io
import json
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from datetime import date, datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

APP_ID = "6848006512"
JST = ZoneInfo("Asia/Tokyo")
CONFIG = Path.home() / ".appstoreconnect" / "hanasu-nippo.json"
OUT_DIR = Path.home() / "Developer" / "_hanasu-nippo_docs" / "downloads"
STACK = "hanasu-nippo"
REGION = "ap-northeast-1"

# Product Type Identifier（Apple の一覧より）。7 系はアップデートなので数えない
NEW = {"1", "1F", "1T"}
REDOWNLOAD = {"3", "3F", "3T"}


# ---------- App Store Connect ----------

def _token(cfg: dict) -> str:
    import jwt  # firebase-admin と一緒に api/.venv に入っている

    key = (Path.home() / ".appstoreconnect" / "private_keys" / f"AuthKey_{cfg['key_id']}.p8").read_text()
    now = int(time.time())
    return jwt.encode({"iss": cfg["issuer_id"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}, key, algorithm="ES256", headers={"kid": cfg["key_id"]})


class AscError(Exception):
    pass


def fetch_sales_day(token: str, vendor: str, day: date) -> str | None:
    """その日のレポート（TSV）。レポートがない日（ダウンロード0、またはまだ出ていない）は None"""
    q = urllib.parse.urlencode({
        "filter[frequency]": "DAILY", "filter[reportDate]": day.isoformat(), "filter[reportType]": "SALES",
        "filter[reportSubType]": "SUMMARY", "filter[vendorNumber]": vendor, "filter[version]": "1_1",
    })
    req = urllib.request.Request(f"https://api.appstoreconnect.apple.com/v1/salesReports?{q}", headers={"Authorization": f"Bearer {token}", "Accept": "application/a-gzip"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return gzip.decompress(r.read()).decode("utf-8")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return None
        try:
            codes = [x.get("code") for x in json.loads(e.read()).get("errors", [])]
        except ValueError:
            codes = []
        raise AscError(f"Sales and Trends: HTTP {e.code} {codes}") from None


def parse_sales(tsv: str, app_id: str = APP_ID) -> dict[tuple[str, str], Counter]:
    """{(日付, 国): Counter(new=, redownload=)}"""
    out: dict[tuple[str, str], Counter] = defaultdict(Counter)
    for row in csv.DictReader(io.StringIO(tsv), delimiter="\t"):
        if row.get("Apple Identifier") != app_id:
            continue
        kind = "new" if row["Product Type Identifier"] in NEW else "redownload" if row["Product Type Identifier"] in REDOWNLOAD else None
        if kind:
            day = datetime.strptime(row["Begin Date"], "%m/%d/%Y").date().isoformat()
            out[(day, row["Country Code"])][kind] += int(row["Units"])
    return out


# ---------- AWS ----------

def _resource_name(logical_id: str) -> str:
    import boto3

    cf = boto3.client("cloudformation", region_name=REGION)
    return cf.describe_stack_resource(StackName=STACK, LogicalResourceId=logical_id)["StackResourceDetail"]["PhysicalResourceId"]


def count_reports(items) -> Counter:
    """created_at（日本時間の ISO 文字列）の日付ごとの件数"""
    return Counter(i["created_at"][:10] for i in items if i.get("created_at"))


def scan_reports():
    import boto3

    table = boto3.resource("dynamodb", region_name=REGION).Table(_resource_name("ReportsTable"))
    kw = {"ProjectionExpression": "created_at"}
    while True:
        page = table.scan(**kw)
        yield from page["Items"]
        if "LastEvaluatedKey" not in page:
            return
        kw["ExclusiveStartKey"] = page["LastEvaluatedKey"]


def global_uses(days: list[date]) -> dict[str, int]:
    """日本時間の日ごとの、全体の利用回数（の最大値）"""
    import boto3

    start = datetime.combine(days[0], datetime.min.time(), JST).astimezone(timezone.utc)
    cw = boto3.client("cloudwatch", region_name=REGION)
    res = cw.get_metric_statistics(
        Namespace="HanasuNippo", MetricName="GlobalUses", Dimensions=[],
        StartTime=start, EndTime=start + timedelta(days=len(days)), Period=86400, Statistics=["Maximum"],
    )
    out = {p["Timestamp"].astimezone(JST).date().isoformat(): int(p["Maximum"]) for p in res["Datapoints"]}
    usage = boto3.resource("dynamodb", region_name=REGION).Table(_resource_name("UsageTable"))
    for d in days:
        item = usage.get_item(Key={"user_id": "__all__", "day": d.isoformat()}).get("Item")
        if item:
            out[d.isoformat()] = max(out.get(d.isoformat(), 0), int(item["uses"]))
    return out


# ---------- 書き出し ----------

def summary_markdown(days: list[str], sales: dict | None, reports: Counter | None, uses: dict | None, limit: int, notes: list[str], pending: frozenset = frozenset()) -> str:
    """pending：Sales のレポートがまだ出ていない日（「未」と書き、0 と区別する）"""
    lines = [f"# 週のまとめ {days[0]} 〜 {days[-1]}", "", f"作成：{datetime.now(JST):%Y-%m-%d %H:%M}（日本時間）", ""]
    lines += ["| 日付 | 新規 DL | 再 DL | 日報の作成数 | 全体の利用回数 | 上限に届いた |", "|---|---:|---:|---:|---:|:---:|"]
    by_day = defaultdict(Counter)
    for (d, _), c in (sales or {}).items():
        by_day[d].update(c)
    na = "—"
    for d in days:
        u = (uses or {}).get(d)
        lines.append("| {} | {} | {} | {} | {} | {} |".format(
            d,
            na if sales is None else "未" if d in pending else by_day[d]["new"],
            na if sales is None else "未" if d in pending else by_day[d]["redownload"],
            reports[d] if reports is not None else na,
            u if u is not None else (0 if uses is not None else na),
            na if uses is None else ("●" if (u or 0) >= limit else ""),
        ))
    if sales is not None:
        total = sum((by_day[d] for d in days), Counter())
        lines += ["", f"合計：新規 {total['new']}・再ダウンロード {total['redownload']}"]
        countries = Counter()
        for (d, cc), c in sales.items():
            if d in days:
                countries[cc] += c["new"] + c["redownload"]
        if countries:
            lines += ["", "国別（新規＋再ダウンロード）：" + "、".join(f"{cc} {n}" for cc, n in countries.most_common())]
    if sales is None:
        lines += [""]
    if reports is not None:
        lines += [f"日報の作成数の合計：{sum(reports[d] for d in days)}"]
    if uses is not None:
        lines += [f"全体の1日の上限（{limit}回）に届いた日：{sum(1 for d in days if uses.get(d, 0) >= limit)}日"]
    lines += ["", "メモ", "- ダウンロードの日付は太平洋時間、日報と利用回数の日付は日本時間", "- 再ダウンロードには、バックアップからの復元も含まれる", "- 日報の作成数は今残っている日報の数（消された日報は入らない）"]
    lines += [f"- {n}" for n in notes]
    return "\n".join(lines) + "\n"


def write_csv(path: Path, header: list[str], rows) -> None:
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(header)
        w.writerows(rows)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--end", type=date.fromisoformat, default=datetime.now(JST).date() - timedelta(days=1))
    ap.add_argument("--days", type=int, default=7)
    ap.add_argument("--start", type=date.fromisoformat, help="この日から --end まで（--days より優先）")
    ap.add_argument("--limit", type=int, default=50, help="全体の1日の上限（審査中は150だった時期がある）")
    a = ap.parse_args()
    n = (a.end - a.start).days + 1 if a.start else a.days
    days = [a.end - timedelta(days=i) for i in reversed(range(n))]
    keys = [d.isoformat() for d in days]
    notes: list[str] = []

    sales = None
    pending: frozenset = frozenset()
    try:
        cfg = json.loads(CONFIG.read_text())
        token = _token(cfg)
        sales = {}
        found = []
        for d in days:
            tsv = fetch_sales_day(token, cfg["vendor_number"], d)
            if tsv:
                found.append(d.isoformat())
                sales.update(parse_sales(tsv))
        # 同じベンダーのどのアプリにも動きがない日もレポートは出ない（＝0）。最後に出た日より後は「まだ出ていない」
        pending = frozenset(k for k in keys if not found or k > found[-1])
        if pending:
            notes.append(f"Sales のレポートがまだ出ていない日：{min(pending)} 以降（翌日以降に出る）")
    except (OSError, KeyError, AscError) as e:
        sales = None
        why = e if isinstance(e, AscError) else f"設定（{CONFIG}）の key_id・vendor_number か、キーのファイルがない（{type(e).__name__}）"
        notes.append(f"ダウンロード数は取れなかった：{why}")

    reports = uses = None
    try:
        reports = count_reports(scan_reports())
        uses = global_uses(days)
    except Exception as e:  # 認証切れなど。中身（鍵）は出さず、種類だけ書く
        notes.append(f"AWS から取れなかった：{type(e).__name__}（aws login が切れていないか確認）")

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    stem = f"{keys[0]}_{keys[-1]}"
    if sales is not None:
        write_csv(OUT_DIR / f"{stem}_downloads.csv", ["date_pt", "country", "new", "redownload"],
                  [(d, cc, c["new"], c["redownload"]) for (d, cc), c in sorted(sales.items()) if d in keys])
    if reports is not None:
        write_csv(OUT_DIR / f"{stem}_usage.csv", ["date_jst", "reports_created", "global_uses", "global_limit_reached"],
                  [(d, reports[d], (uses or {}).get(d, 0), int((uses or {}).get(d, 0) >= a.limit)) for d in keys])
    md = OUT_DIR / f"{stem}_summary.md"
    md.write_text(summary_markdown(keys, sales, reports, uses, a.limit, notes, pending), encoding="utf-8")
    print(f"書き出しました：{md}")
    for n in notes:
        print(n)
    return 0 if sales is not None and reports is not None and uses is not None else 1


if __name__ == "__main__":
    raise SystemExit(main())
