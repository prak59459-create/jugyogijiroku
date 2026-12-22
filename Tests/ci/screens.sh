#!/bin/bash
# シミュレーターにアプリを入れ、画面を操作して確かめる。画面の写真は screens に残る。
#
# usage: UDID=シミュレーター Tests/ci/screens.sh ビルドしたアプリ
set -euo pipefail
app=$1
plutil -p "$app/Info.plist"
id=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")

install() {
  xcrun simctl install "$UDID" "$app"
  xcrun simctl privacy "$UDID" grant microphone "$id"
}
data() { xcrun simctl get_app_container "$UDID" "$id" data; }

# 「ファイル」の「このiPad内」の場所
files() {
  for info in ~/Library/Developer/CoreSimulator/Devices/"$UDID"/data/Containers/Shared/AppGroup/*/.com.apple.mobile_container_manager.metadata.plist; do
    if [ "$(plutil -extract MCMMetadataIdentifier raw "$info")" = group.com.apple.FileProvider.LocalStorage ]; then echo "$(dirname "$info")/File Provider Storage"; fi
  done
}

screens() {
  xcodebuild "$@" -project Tests/Screens.xcodeproj -scheme Screens -destination "id=$UDID" -derivedDataPath build/screens \
    | tee -a screens.log | grep -E "error:|Test Case|skipped|TEST|開き直す" || { tail -80 screens.log; return 1; }
}

xcrun simctl bootstatus "$UDID"
install
python3 Tests/demo.py "$(data)"

shared=$(files)
if [ -z "$shared" ]; then
  # 「ファイル」を一度開くと、置き場所ができる
  xcrun simctl launch "$UDID" com.apple.DocumentsApp
  sleep 20
  shared=$(files)
fi
mkdir -p "$shared"
# 取り込む音声
say -o "$RUNNER_TEMP/memo.aiff" "This is a recording of a lesson."
afconvert -f m4af -d aac "$RUNNER_TEMP/memo.aiff" "$shared/memo-recording.m4a"

mkdir -p screens
export TEST_RUNNER_SCREENS="$PWD/screens"
failed=0
screens test || failed=1
xcrun simctl ui "$UDID" appearance dark
TEST_RUNNER_DARK=1 screens test-without-building -only-testing:Screens/Screens/testDarkMode || failed=1
xcrun simctl ui "$UDID" appearance light

echo "----- ここまでの変更が、アプリの外にも保存されているか -----"
xcrun simctl launch "$UDID" "$id"
python3 Tests/ci/check_backup.py "$(data)" "$shared/授業議事録" || failed=1

echo "----- アプリを消して入れ直し、外に保存したものから戻るか -----"
xcrun simctl uninstall "$UDID" "$id"
install
TEST_RUNNER_RESTORE=1 screens test-without-building -only-testing:Screens/BackupScreens/testRestoring || failed=1
python3 Tests/ci/check_backup.py "$(data)" "$shared/授業議事録" || failed=1
exit $failed
