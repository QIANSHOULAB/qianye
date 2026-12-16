#!/bin/bash
# 模拟器里把主要界面走一遍截图：SCREENS 里每个界面 × 浅色深色 × 中文英文，存成 ios/shots/<语言>-<深浅>/NN-界面.jpg
# 用法：shots.sh <模拟器 UDID> <Yiye.app> <输出目录>
set -uo pipefail
SIM="$1"; APP="$2"; OUT="$3"
BID=lab.qianshou.yiye
SCREENS="list editor markdown ocr share-note share-white settings butler voice voice-note listen listen-text toolbox batch trash folders-tall listen-loop article article-wait article-done original original-focus markdown-focus dove dove-done secret shutong shutong-quiet talk-listen shutong-confirm shutong-slip spoken call shutong-tell swipe-in swipe-out shutong-links link-note guide askok settings-bark listen-word listen-line trans trans-text trans-photo trans-history trans-dialect listen-chat"
echo "包里的语言：$(ls -d "$APP"/*.lproj 2>/dev/null | xargs -n1 basename | tr '\n' ' ')"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null
xcrun simctl status_bar "$SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100 || true

# ---- UI 测试（133）：截图之前先在这台模拟器上真点、真滑、真长按一遍（ios/YiyeUITests）。
# 不过就停在这儿：不截图、这一步失败、不发版。结果写进 $OUT/uitest/（结果.txt + 出错那一刻的截图），CI 照样提交回仓库。
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DD="${APP%%/Build/Products/*}"
UIT="$OUT/uitest"
rm -rf "$UIT" "$DD/uitest.xcresult" "$DD/uitest-att"; mkdir -p "$UIT"
UIT_ABS="$(cd "$UIT" && pwd)"
BEAUTY=cat; command -v xcbeautify >/dev/null && BEAUTY="xcbeautify --renderer github-actions"
# 279：相册里放 5 张现画的图（带 1–5 大数字），给多选的 UI 测试点
mkdir -p "$DD/album279"
swift "$ROOT/tools/make_album.swift" "$DD/album279" && xcrun simctl addmedia "$SIM" "$DD"/album279/p*.jpg || echo "::warning::相册的测试图没放进去"
# 381续（386）：机器慢的时候偶尔有一条等超时。红了当场重跑，三回都红才算红；重试才过的在结果.txt 里单列
# 顶掉一趟正在跑的也不怕：被顶掉的那趟不提交截图；末尾提交时别人先推了，以这一趟的 ios/shots 为准（ios.yml，382）
TEST_RUNNER_YIYE_UITEST_SHOTS="$UIT_ABS" xcodebuild test -project "$ROOT/Yiye.xcodeproj" -scheme Yiye \
  -destination "id=$SIM" -derivedDataPath "$DD" -resultBundlePath "$DD/uitest.xcresult" \
  -only-testing:YiyeUITests -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO \
  -retry-tests-on-failure -test-iterations 3 \
  -test-timeouts-enabled YES -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 480 2>&1 | tee "$DD/uitest.log" | $BEAUTY
urc=${PIPESTATUS[0]}
# 测试自己没存下图：从结果包里把挂的截图倒出来
if ! ls "$UIT"/*.png >/dev/null 2>&1; then
  xcrun xcresulttool export attachments --path "$DD/uitest.xcresult" --output-path "$DD/uitest-att" >/dev/null 2>&1 || true
  find "$DD/uitest-att" -name "*.png" 2>/dev/null | head -20 | while read -r p; do cp "$p" "$UIT/"; done
fi
for p in "$UIT"/*.png; do
  [ -e "$p" ] || continue
  sips --resampleWidth 600 -s format jpeg -s formatOptions 80 "$p" --out "${p%.png}.jpg" >/dev/null && rm "$p"
done
# 同一条先红后绿的：名字和第几回过的
retried=$(awk '/Test [Cc]ase .*\047 (passed|failed)/ {
    s = $0; sub(/^.*Test [Cc]ase \047/, "", s); i = index(s, "\047"); t = substr(s, 1, i - 1)
    if (!(t in n)) order[++c] = t
    n[t]++; ok[t] = (substr(s, i + 2) ~ /^passed/); if (!ok[t]) red[t] = 1
  }
  END { for (k = 1; k <= c; k++) { t = order[k]; if (red[t] && ok[t]) printf "%s 第 %d 回过\n", t, n[t] } }' "$DD/uitest.log")
{
  if [ "$urc" = 0 ]; then echo "# UI 测试：全绿"; else echo "# UI 测试：有红的（xcodebuild 退出码 ${urc}）"; fi
  echo
  echo "## 重试才过的"
  echo "${retried:-一条都没有}"
  echo
  grep -E "Test [Cc]ase .*(passed|failed)" "$DD/uitest.log" | sed -E "s/^.*Test [Cc]ase '//" || true
  echo
  grep -E "error: |: error" "$DD/uitest.log" | sed -E "s#^.*/YiyeUITests/##" | sort -u | head -40 || true
  echo
  grep -E "Executed [0-9]+ test|\*\* TEST" "$DD/uitest.log" | tail -3 || true
} > "$UIT/结果.txt"
cat "$UIT/结果.txt"
echo "::notice title=UI 测试（133）::$(awk 'BEGIN{ORS="%0A"}1' "$UIT/结果.txt")"
ls "$UIT"
if [ -n "${UITEST_ONLY:-}" ]; then echo "只跑 UI 测试（133 复现），不截图"; exit 0; fi
if [ "$urc" != 0 ]; then echo "::error::UI 测试没过（ios/shots/uitest/结果.txt），不截图、不发版"; exit 1; fi

xcrun simctl install "$SIM" "$APP"
mkdir -p "$OUT"
fail=0
# 出图样张（228）：tools/brief-samples/ 里的稿子，每张纸各出一张（手机上同一个画图的代码），存 $OUT/228/
if [ -d "$ROOT/tools/brief-samples" ]; then
  rm -rf "$OUT/228"; mkdir -p "$OUT/228"
  S228="$(cd "$OUT/228" && pwd)"
  SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen render-samples -YiyeSamplesIn "$ROOT/tools/brief-samples" -YiyeSamplesOut "$S228" -YiyeLang zh-Hans -YiyeAppearance light -AppleLanguages "(zh-Hans)" -AppleLocale zh_CN >/dev/null || true
  for i in $(seq 1 45); do [ -f "$S228/done.txt" ] && break; sleep 2; done
  echo "出图样张：$(cat "$S228/done.txt" 2>/dev/null || echo 没出完) 张"
  for p in "$S228"/*.png; do
    [ -e "$p" ] || continue
    sips -s format jpeg -s formatOptions 86 "$p" --out "${p%.png}.jpg" >/dev/null && rm "$p"
  done
  rm -f "$S228/done.txt"
  xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
fi
for lang in zh-Hans en; do
  short=$([ "$lang" = zh-Hans ] && echo zh || echo en)
  locale=$([ "$lang" = zh-Hans ] && echo zh_CN || echo en_US)
  for ap in light dark; do
    dir="$OUT/$short-$ap"
    # 279：平时只拍中文浅色一套。三套 120 张约 18 分钟，加上界面测试，慢机器上整轮顶破 75 分钟被掐（11-30 那轮差最后一张）。
    # 另外两套跑之前设 SHOTS_THEMES=1 才拍；不拍的时候仓库里留着上回的
    [ "$short-$ap" != zh-light ] && [ -z "${SHOTS_THEMES:-}" ] && continue
    rm -rf "$dir"
    # 265：英文深色那套不拍了（44 张约 5 分钟；加了打开时间的 UI 测试，整轮要压在 75 分钟里）。英文看浅色、深色看中文
    [ "$short-$ap" = en-dark ] && continue
    xcrun simctl ui "$SIM" appearance "$ap"
    mkdir -p "$dir"
    i=1
    for s in $SCREENS; do
      xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
      SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" -YiyeLang "$lang" -YiyeAppearance "$ap" \
        -AppleLanguages "($lang)" -AppleLocale "$locale" >/dev/null
      if [ "$s" = ocr ]; then sleep 14; else sleep 4; fi             # 265：5 → 4 秒，整轮压在 75 分钟里
      png="$dir/$(printf %02d $i)-$s.png"
      if xcrun simctl io "$SIM" screenshot --type=png "$png" >/dev/null 2>&1; then
        sips --resampleWidth 804 -s format jpeg -s formatOptions 84 "$png" --out "${png%.png}.jpg" >/dev/null && rm "$png"
      else
        echo "截图失败：$s $lang $ap"; fail=1
      fi
      i=$((i+1))
    done
  done
done
ls -R "$OUT" | head -60
# 外观设置：系统深色 + 选「纸」、系统浅色 + 选「深色」（109）
# 279 起这一套和下面的小屏那套平时也不重拍（24 张约 5 分钟，加了相册的 UI 测试要压在 75 分钟里）：改了外观、顶栏，跑之前设 SHOTS_THEMES=1
EXTRA=""
[ -n "${SHOTS_THEMES:-}" ] && EXTRA="zh-Hans en"
for lang in $EXTRA; do
  short=$([ "$lang" = zh-Hans ] && echo zh || echo en)
  locale=$([ "$lang" = zh-Hans ] && echo zh_CN || echo en_US)
  for combo in "dark paper" "light dark"; do
    set -- $combo; sys=$1; pref=$2
    xcrun simctl ui "$SIM" appearance "$sys"
    dir="$OUT/$short-sys$sys-$pref"
    rm -rf "$dir"; mkdir -p "$dir"
    i=1
    for s in list settings toolbox folders; do
      xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
      SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" -YiyeLang "$lang" -YiyeAppearancePref "$pref"         -AppleLanguages "($lang)" -AppleLocale "$locale" >/dev/null
      sleep 5
      png="$dir/$(printf %02d $i)-$s.png"
      if xcrun simctl io "$SIM" screenshot --type=png "$png" >/dev/null 2>&1; then
        sips --resampleWidth 804 -s format jpeg -s formatOptions 84 "$png" --out "${png%.png}.jpg" >/dev/null && rm "$png"
      else
        echo "截图失败：$s $lang $sys+$pref"; fail=1
      fi
      i=$((i+1))
    done
  done
done
# 整体配色（132）：四种新配色 × 浅深，列表、写字页、文件夹面板、设置（中文一套；素白就是默认，主套图里已有）
# 238 起平时不重拍（32 张约 5 分钟，整轮已经顶到 75 分钟上限）：仓库里留着上回那套；改了配色，跑之前设 SHOTS_THEMES=1
xcrun simctl status_bar "$SIM" override --time "9:41" >/dev/null 2>&1 || true
THEMES=""
[ -n "${SHOTS_THEMES:-}" ] && THEMES="yellow green blue pink"
for tid in $THEMES; do
  for ap in light dark; do
    xcrun simctl ui "$SIM" appearance "$ap"
    dir="$OUT/zh-theme-$tid-$ap"
    rm -rf "$dir"; mkdir -p "$dir"
    i=1
    for s in list editor folders settings-theme; do
      xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
      SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" -YiyeLang zh-Hans -YiyeAppearance "$ap" -YiyeTheme "$tid"         -AppleLanguages "(zh-Hans)" -AppleLocale "zh_CN" >/dev/null
      sleep 5
      png="$dir/$(printf %02d $i)-$s.png"
      if xcrun simctl io "$SIM" screenshot --type=png "$png" >/dev/null 2>&1; then
        sips --resampleWidth 804 -s format jpeg -s formatOptions 84 "$png" --out "${png%.png}.jpg" >/dev/null && rm "$png"
      else
        echo "截图失败：$s $tid $ap"; fail=1
      fi
      i=$((i+1))
    done
  done
done
# 小屏（157）：Xcode 26 的模拟器里已经没有 375 点宽的（SE、mini 都没了）：同一台模拟器上整个画面限宽 375（-YiyeNarrow），
# 顶栏照窄屏排（按钮左右留白收一点），看「全部便签 ▾」有没有被挤成省略号。列表、工具箱，中英 × 浅深
for lang in $EXTRA; do
  short=$([ "$lang" = zh-Hans ] && echo zh || echo en)
  locale=$([ "$lang" = zh-Hans ] && echo zh_CN || echo en_US)
  for ap in light dark; do
    xcrun simctl ui "$SIM" appearance "$ap"
    dir="$OUT/small-$short-$ap"
    rm -rf "$dir"; mkdir -p "$dir"
    i=1
    for s in list toolbox; do
      xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
      SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" -YiyeLang "$lang" -YiyeAppearance "$ap" -YiyeNarrow YES \
        -AppleLanguages "($lang)" -AppleLocale "$locale" >/dev/null || true
      sleep 5
      png="$dir/$(printf %02d $i)-$s.png"
      if xcrun simctl io "$SIM" screenshot --type=png "$png" >/dev/null 2>&1; then
        sips --resampleWidth 804 -s format jpeg -s formatOptions 84 "$png" --out "${png%.png}.jpg" >/dev/null && rm "$png"
      fi
      i=$((i+1))
    done
  done
done
# 看板（234）：「游戏」夹子里的「游戏记录」和点开它，只照中文浅色一套（构建时间卡在 75 分钟，别铺满四套）
xcrun simctl ui "$SIM" appearance light
dir="$OUT/234"
rm -rf "$dir"; mkdir -p "$dir"
i=1
for s in board board-note; do
  xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
  SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" -YiyeLang zh-Hans -YiyeAppearance light \
    -AppleLanguages "(zh-Hans)" -AppleLocale "zh_CN" >/dev/null || true
  sleep 5
  png="$dir/$(printf %02d $i)-$s.png"
  if xcrun simctl io "$SIM" screenshot --type=png "$png" >/dev/null 2>&1; then
    sips --resampleWidth 804 -s format jpeg -s formatOptions 84 "$png" --out "${png%.png}.jpg" >/dev/null && rm "$png"
  else
    echo "截图失败：$s 234"; fail=1
  fi
  i=$((i+1))
done
# 翻译（388、403）：深色三张；403 的连拍、机床程序、说一句，浅深各一张（一分半）。大脑是假的，照片现画。
# 平时不拍（0.7.75 头一趟全绿，总时长超了 3 秒被掐、没发出去）：改了翻译页的长相，跑之前设 SHOTS_TRANS=1；不拍的时候仓库里留着上回的
if [ -n "${SHOTS_TRANS:-}" ]; then
shot_trans() {                                   # 深浅 文件夹 第几张 界面 [多带的参数]
  local ap="$1" dir="$OUT/$2" png
  png="$OUT/$2/$(printf %02d "$3")-$4.png"; local s="$4"; shift 4
  mkdir -p "$dir"
  xcrun simctl ui "$SIM" appearance "$ap"
  xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1 || true
  SIMCTL_CHILD_TZ=Asia/Singapore xcrun simctl launch "$SIM" "$BID" -YiyeDemo YES -YiyeScreen "$s" "$@" -YiyeLang zh-Hans -YiyeAppearance "$ap" \
    -AppleLanguages "(zh-Hans)" -AppleLocale "zh_CN" >/dev/null || true
  sleep 6
  if xcrun simctl io "$SIM" screenshot --type=png "$png" >/dev/null 2>&1; then
    sips --resampleWidth 804 -s format jpeg -s formatOptions 84 "$png" --out "${png%.png}.jpg" >/dev/null && rm "$png"
  else
    echo "截图失败：$s $ap"; fail=1
  fi
}
rm -rf "$OUT/388-dark" "$OUT/403"
shot_trans dark 388-dark 1 trans-text
shot_trans dark 388-dark 2 trans-photo
shot_trans dark 388-dark 3 trans-history
for ap in light dark; do
  shot_trans "$ap" "403/$ap" 1 trans-queue
  shot_trans "$ap" "403/$ap" 2 trans-cnc -YiyeTransPage screen
  shot_trans "$ap" "403/$ap" 3 trans-speak
done
fi
exit $fail
