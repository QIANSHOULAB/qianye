#!/bin/bash
# 快速通道：只在临时分支上用，不进 main。跑几条界面测试、拍几个画面，缩小以后按 base64 打进日志（PIC 名字 第几段 内容），本机用 pics.py 拼回来
TESTS="-only-testing:YiyeUITests/Probe485Tests/testTapMode"          # 要跑哪几条，空格隔开
SCREENS=""        # 要拍哪几个 -YiyeScreen，浅深各一张
SIM="$1"
APP="$PWD/build/Build/Products/Debug-iphonesimulator/Yiye.app"
BID=lab.qianshou.yiye
OUT=/tmp/quick; rm -rf "$OUT"; mkdir -p "$OUT"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100 || true
rc=0
if [ -n "$TESTS" ]; then
  t0=$SECONDS
  # shellcheck disable=SC2086
  TEST_RUNNER_YIYE_UITEST_SHOTS="$OUT" perl -e 'alarm shift; exec @ARGV' "${LIMIT:-1150}" xcodebuild test-without-building -project ios/Yiye.xcodeproj -scheme Yiye -configuration Debug \
    -destination "id=$SIM" -derivedDataPath build $TESTS -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO > /tmp/ui.log 2>&1
  rc=$?
  grep -E "error:|Test [Cc]ase .*(passed|failed)|Executed" /tmp/ui.log | sort -u | head -60
  echo "QUICK ui exit $rc, $((SECONDS - t0)) s"
fi
xcrun simctl install "$SIM" "$APP"
for ap in light dark; do
  xcrun simctl ui "$SIM" appearance "$ap"
  for s in $SCREENS; do
    xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
    SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" -YiyeLang zh-Hans -YiyeAppearance "$ap" \
      -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN >/dev/null
    sleep 5
    xcrun simctl io "$SIM" screenshot --type=png "$OUT/z-$ap-$s.png" >/dev/null 2>&1 || echo "QUICK no picture $s $ap"
  done
done
for p in "$OUT"/*.png; do
  [ -e "$p" ] || continue
  j="${p%.png}.jpg"
  sips --resampleWidth 560 -s format jpeg -s formatOptions 70 "$p" --out "$j" >/dev/null
  n=$(basename "$j" .jpg); k=0
  base64 < "$j" | tr -d '\n' | fold -w 6000 | while IFS= read -r line || [ -n "$line" ]; do echo "PIC $n $k $line"; k=$((k+1)); done
done
exit $rc
