#!/bin/bash
# quick388 第四轮：只在临时分支上用，不进 main。探针 + 翻译页的界面测试，闲着跑一遍，压满 CPU（装慢机器）再跑一遍
SIM="$1"
OUT=/tmp/quick388; rm -rf "$OUT"; mkdir -p "$OUT"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100 || true
sysctl -n hw.ncpu machdep.cpu.brand_string
rc=0
go() {   # 名字 哪些
  local name="$1"; shift
  local t0=$SECONDS d="$OUT/$name"; mkdir -p "$d"
  TEST_RUNNER_YIYE_UITEST_SHOTS="$d" xcodebuild test-without-building -project ios/Yiye.xcodeproj -scheme Yiye -configuration Debug \
    -destination "id=$SIM" -derivedDataPath build "$@" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO > "/tmp/ui-$name.log" 2>&1
  local r=$?
  grep -E "error:|Test [Cc]ase .*(passed|failed)|Executed" "/tmp/ui-$name.log" | sort -u | head -40
  [ -f "$d/probe.txt" ] && sed "s/^/PROBE $name | /" "$d/probe.txt"
  echo "QUICK $name exit $r, $((SECONDS - t0)) s"
  return $r
}
go idle -only-testing:YiyeUITests/ProbeTests -only-testing:YiyeUITests/TransTests || rc=1
pids=""
for _ in 1 2 3 4 5; do ( while :; do :; done ) & pids="$pids $!"; done
go busy -only-testing:YiyeUITests/ProbeTests -only-testing:YiyeUITests/TransTests || rc=1
# shellcheck disable=SC2086
kill $pids 2>/dev/null
for p in "$OUT"/*/*.png; do
  [ -e "$p" ] || continue
  j="${p%.png}.jpg"
  sips --resampleWidth 560 -s format jpeg -s formatOptions 70 "$p" --out "$j" >/dev/null
  n="$(basename "$(dirname "$p")")-$(basename "$j" .jpg)"; k=0
  base64 < "$j" | tr -d '\n' | fold -w 6000 | while IFS= read -r line || [ -n "$line" ]; do echo "PIC $n $k $line"; k=$((k+1)); done
done
exit $rc
