"""CloudWatch のメトリクスを、ログに書くだけで送る（Embedded Metric Format）。追加の権限も API 呼び出しも要らない。"""

import json
import time

NAMESPACE = "HanasuNippo"


def put(name: str, value: float, **dimensions: str) -> None:
    print(json.dumps({
        "_aws": {"Timestamp": int(time.time() * 1000), "CloudWatchMetrics": [{"Namespace": NAMESPACE, "Dimensions": [list(dimensions)], "Metrics": [{"Name": name, "Unit": "Count"}]}]},
        name: value,
        **dimensions,
    }))
