"""集計の部分だけを試す。Apple・AWS は呼ばない。"""

import sys
from collections import Counter
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import download_stats as ds  # noqa: E402

HEADER = "Provider\tSKU\tProduct Type Identifier\tUnits\tBegin Date\tCountry Code\tApple Identifier"
TSV = "\n".join([
    HEADER,
    "APPLE\tx\t1F\t3\t12/20/2026\tJP\t6848006512",   # 新規
    "APPLE\tx\t3F\t1\t12/20/2026\tJP\t6848006512",   # 再ダウンロード
    "APPLE\tx\t7F\t9\t12/20/2026\tJP\t6848006512",   # アップデートは数えない
    "APPLE\tx\t1F\t2\t12/20/2026\tUS\t6848006512",
    "APPLE\tx\t1F\t5\t12/20/2026\tJP\t1111111111",   # 別のアプリ
])


def test_parse_sales():
    got = ds.parse_sales(TSV)
    assert got == {("2026-12-20", "JP"): Counter(new=3, redownload=1), ("2026-12-20", "US"): Counter(new=2)}


def test_count_reports_by_jst_day():
    items = [{"created_at": "2026-12-20T23:59:00+09:00"}, {"created_at": "2026-12-20T08:00:00+09:00"}, {"created_at": "2026-12-21T00:01:00+09:00"}, {}]
    assert ds.count_reports(items) == Counter({"2026-12-20": 2, "2026-12-21": 1})


def test_summary_marks_limit_and_missing_sources():
    days = ["2026-12-20", "2026-12-21"]
    md = ds.summary_markdown(days, ds.parse_sales(TSV), Counter({"2026-12-20": 4}), {"2026-12-20": 50, "2026-12-21": 12}, 50, [])
    assert "| 2026-12-20 | 5 | 1 | 4 | 50 | ● |" in md
    assert "| 2026-12-21 | 0 | 0 | 0 | 12 |  |" in md
    assert "上限（50回）に届いた日：1日" in md
    assert "JP 4、US 2" in md
    # 取れなかったものは「—」にして、0 と区別する
    md = ds.summary_markdown(days, None, None, None, 50, ["AWS から取れなかった"])
    assert "| 2026-12-20 | — | — | — | — | — |" in md


def test_other_apps_only_counts_zero_and_pending_is_not_zero():
    other = HEADER + "\nAPPLE\tx\t1F\t3\t12/20/2026\tJP\t6813394036"  # 同じベンダーの別アプリだけの日
    assert ds.parse_sales(other) == {}
    md = ds.summary_markdown(["2026-12-20", "2026-12-21"], {}, Counter(), {}, 50, [], frozenset({"2026-12-21"}))
    assert "| 2026-12-20 | 0 | 0 |" in md
    assert "| 2026-12-21 | 未 | 未 |" in md
