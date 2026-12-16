#!/bin/bash
# デモ動画（docs/demo.mp4）をシミュレータで撮る。AWS・Claude・Firebase は呼ばない（偽物のデータ）。
#   cd app && bash integration_test/record_demo.sh <シミュレータの UDID>
# 始まるとすぐ通知の許可ダイアログが出るので「許可」を押す（入れ直すたびに聞かれる）。
# 「LINE・メールで送る」で共有シートが出たら、45秒以内にシートの外を押して閉じる。待った分は動画から切る。
set -euo pipefail
cd "$(dirname "$0")/.."
SIM=$1
TMP=$(mktemp -d)
trap 'kill -INT "$(cat "$TMP/pid" 2>/dev/null)" 2>/dev/null || true' EXIT # 途中で失敗しても録画を残さない
now() { python3 -c 'import time; print(time.time())'; }
xcrun simctl status_bar "$SIM" override --time 18:30 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 --operatorName ""

flutter drive --driver=test_driver/integration_test.dart --target=integration_test/demo_test.dart -d "$SIM" 2>&1 |
  while IFS= read -r line; do
    echo "$line"
    case "$line" in *DEMO:*) echo "$(now) ${line##*DEMO:}" >>"$TMP/marks" ;; esac # 場面ごとの時刻（報告用）
    case "$line" in
      *DEMO:START*) now >"$TMP/start"; xcrun simctl io "$SIM" recordVideo --codec=h264 --force "$TMP/raw.mov" 2>/dev/null & echo $! >"$TMP/pid" ;;
      *DEMO:SHARE_END*) now >"$TMP/share_end" ;;
      *DEMO:SHARE*) now >"$TMP/share" ;;
      *DEMO:PUSH*) xcrun simctl push "$SIM" com.bassy.hanasunippo integration_test/demo_push.apns ;;
      *DEMO:END*) kill -INT "$(cat "$TMP/pid")" ;;
    esac
  done
while kill -0 "$(cat "$TMP/pid")" 2>/dev/null; do sleep 1; done # 録画ファイルの書き終わりを待つ

# 共有シートを閉じるのを待った分を切り、10MB を超えないように解像度と画質を下げる
CUT=$(python3 -c "s,a,b=(float(open('$TMP/'+f).read()) for f in ('start','share','share_end')); print(f'{a-s:.2f} {b-s:.2f}')")
swift -suppress-warnings integration_test/shrink_video.swift "$TMP/raw.mov" ../docs/demo.mp4 $CUT
ls -l ../docs/demo.mp4
cat "$TMP/marks"
