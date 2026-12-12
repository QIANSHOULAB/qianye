#!/bin/bash
# quick388：只在临时分支上用，不进 main。跑翻译页的界面测试、拍翻译页的截图，缩小以后按 base64 打进日志（PIC 名字 第几段 内容）
SIM="$1"; ONLY="$2"
APP="$PWD/build/Build/Products/Debug-iphonesimulator/Yiye.app"
BID=lab.qianshou.yiye
OUT=/tmp/quick388; rm -rf "$OUT"; mkdir -p "$OUT"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState charged --batteryLevel 100 || true
rc=0
if [ "${QUICK_UI:-yes}" = yes ]; then
  t0=$SECONDS
  TEST_RUNNER_YIYE_UITEST_SHOTS="$OUT" xcodebuild test-without-building -project ios/Yiye.xcodeproj -scheme Yiye -configuration Debug \
    -destination "id=$SIM" -derivedDataPath build -only-testing:YiyeUITests/TransTests -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO > /tmp/ui.log 2>&1
  rc=$?
  grep -E "error:|Test [Cc]ase .*(passed|failed)|Executed" /tmp/ui.log | sort -u | head -60
  echo "QUICK ui exit $rc, $((SECONDS - t0)) s"
fi
xcrun simctl install "$SIM" "$APP"
for ap in light dark; do
  xcrun simctl ui "$SIM" appearance "$ap"
  for s in trans-paste trans-mic trans-text trans-photo trans-photo-ocr trans-photo-panel trans-wait trans-history; do
    extra=""
    [ "$s" = trans-wait ] && extra="-YiyeTransSlow YES"
    [ "$s" = trans-paste ] && { extra="-YiyeTransClip YES -YiyeRealPaste YES"; echo "hello from the shop floor" | xcrun simctl pbcopy "$SIM"; }
    nap=5; scr="$s"
    [ "$s" = trans-photo-ocr ] && { extra="-YiyeTransOCR YES"; scr=trans-photo; nap=12; }
    [ "$s" = trans-photo-panel ] && { extra="-YiyePanel YES"; scr=trans-photo; nap=12; }
    xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
    # shellcheck disable=SC2086
    SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$scr" -YiyeLang zh-Hans -YiyeAppearance "$ap" $extra \
      -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN >/dev/null
    sleep "$nap"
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
