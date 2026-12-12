#!/bin/bash
# quick388 第五轮：只在临时分支上用，不进 main。刚开机就照正式流程按五回，带时间戳；再跑一遍正式的三条
SIM="$1"
OUT=/tmp/quick388; rm -rf "$OUT"; mkdir -p "$OUT"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100 || true
rc=0
go() {
  local name="$1"; shift
  local t0=$SECONDS d="$OUT/$name"; mkdir -p "$d"
  TEST_RUNNER_YIYE_UITEST_SHOTS="$d" xcodebuild test-without-building -project ios/Yiye.xcodeproj -scheme Yiye -configuration Debug \
    -destination "id=$SIM" -derivedDataPath build "$@" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO > "/tmp/ui-$name.log" 2>&1
  local r=$?
  grep -E "error:|Test [Cc]ase .*(passed|failed)|Executed" "/tmp/ui-$name.log" | sort -u | head -40
  [ -f "$d/probe.txt" ] && sed "s/^/PROBE $name | /" "$d/probe.txt"
  for e in "$d"/ev-*.txt; do [ -e "$e" ] && sed "s/^/EV $(basename "$e" .txt) | /" "$e" | tail -90; done
  echo "QUICK $name exit $r, $((SECONDS - t0)) s"
  return $r
}
go flow -only-testing:YiyeUITests/ProbeTests || rc=1
grep -E "t = .*(Press|Tap|Wait for|Find the|idle)" /tmp/ui-flow.log | sed 's/^ */ACT /' | head -220
go real -only-testing:YiyeUITests/TransTests || rc=1
for p in "$OUT"/*/*.png; do
  [ -e "$p" ] || continue
  j="${p%.png}.jpg"
  sips --resampleWidth 560 -s format jpeg -s formatOptions 70 "$p" --out "$j" >/dev/null
  n="$(basename "$(dirname "$p")")-$(basename "$j" .jpg)"; k=0
  base64 < "$j" | tr -d '\n' | fold -w 6000 | while IFS= read -r line || [ -n "$line" ]; do echo "PIC $n $k $line"; k=$((k+1)); done
done
exit $rc
