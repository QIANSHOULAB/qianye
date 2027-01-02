#!/bin/bash
# 快速通道：只在临时分支上用，不进 main。QUICK 文件第一行写跑哪样：kit = 只跑 YiyeKit 单测；app = 编 app、跑几条界面测试、把截图打进日志；both = 都跑。第二行是单测过滤，空 = 全跑
set -u
cd "$(git rev-parse --show-toplevel)"
WHAT=$(head -1 ios/tools/relay/QUICK)
ONLY=$(sed -n 2p ios/tools/relay/QUICK)
echo "QUICK what=$WHAT only=$ONLY"

kit() {
  cd ios/YiyeKit
  swift build --build-tests > /tmp/kit-build.log 2>&1
  local r=$?
  grep -E "error:|warning: .*(ListenFold520|ListenBookViews)" /tmp/kit-build.log | sort -u | head -80
  if [ $r -ne 0 ]; then echo "QUICK kit build FAILED"; tail -40 /tmp/kit-build.log; return 1; fi
  if [ -n "$ONLY" ]; then swift test --skip-build --filter "$ONLY" > /tmp/kit-test.log 2>&1; else swift test --skip-build > /tmp/kit-test.log 2>&1; fi
  r=$?
  grep -E "error:|failed|Executed" /tmp/kit-test.log | head -80
  echo "QUICK kit test exit $r"
  cd ../..
  return $r
}

app() {
  brew install xcodegen > /dev/null 2>&1
  (cd ios && xcodegen generate > /dev/null && bash tools/fix_regions.sh Yiye.xcodeproj/project.pbxproj)
  python3 ios/tools/pick_sim.py > /tmp/sim.env
  # shellcheck disable=SC1091
  set -a; . /tmp/sim.env; set +a
  local t0=$SECONDS
  xcodebuild -project ios/Yiye.xcodeproj -scheme Yiye -configuration Debug -destination "id=$SIM_UDID" -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO build-for-testing > /tmp/app-build.log 2>&1
  local r=$?
  grep -E "error:" /tmp/app-build.log | sort -u | head -80
  grep -E "warning:" /tmp/app-build.log | grep -E "ListenFold520|ListenBookViews" | sort -u | head -30
  echo "QUICK app build exit $r, $((SECONDS - t0)) s"
  [ $r -eq 0 ] || { tail -30 /tmp/app-build.log; return 1; }
  ls build/Build/Products/Debug-iphonesimulator/Yiye.app | grep -iE "md$|fanyi" | head
  bash ios/tools/relay/quick_shots.sh "$SIM_UDID" "$ONLY"
}

case "$WHAT" in
  kit) kit; exit $? ;;
  app) app; exit $? ;;
  both) kit; k=$?; (app); a=$?; [ $k -eq 0 ] && [ $a -eq 0 ]; exit $? ;;
esac
echo "QUICK 没认出来：$WHAT"; exit 1
