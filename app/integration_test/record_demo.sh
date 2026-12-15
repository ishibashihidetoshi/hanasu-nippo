#!/bin/bash
# デモ動画（docs/demo.mp4）をシミュレータで撮る。AWS・Claude・Firebase は呼ばない（偽物のデータ）。
#   cd app && bash integration_test/record_demo.sh <シミュレータの UDID>
# 始まるとすぐ通知の許可ダイアログが出るので「許可」を押す（入れ直すたびに聞かれる）。
set -euo pipefail
cd "$(dirname "$0")/.."
SIM=$1
TMP=$(mktemp -d)
xcrun simctl status_bar "$SIM" override --time 18:30 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 --operatorName ""

flutter drive --driver=test_driver/integration_test.dart --target=integration_test/demo_test.dart -d "$SIM" 2>&1 |
  while IFS= read -r line; do
    echo "$line"
    case "$line" in
      *DEMO:START*) xcrun simctl io "$SIM" recordVideo --codec=h264 --force "$TMP/raw.mov" 2>/dev/null & echo $! >"$TMP/pid" ;;
      *DEMO:PUSH*) xcrun simctl push "$SIM" com.bassy.hanasunippo integration_test/demo_push.apns ;;
      *DEMO:END*) kill -INT "$(cat "$TMP/pid")" ;;
    esac
  done
while kill -0 "$(cat "$TMP/pid")" 2>/dev/null; do sleep 1; done # 録画ファイルの書き終わりを待つ

# そのままだと 10MB を超えるので、解像度と画質を下げる
swift -suppress-warnings integration_test/shrink_video.swift "$TMP/raw.mov" ../docs/demo.mp4
ls -l ../docs/demo.mp4
