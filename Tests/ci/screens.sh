#!/bin/bash
# シミュレーターにアプリを入れ、画面を操作して確かめる。画面の写真は screens に残る。
# 時間がかかるので 3 つに分けてあり、CI では別々の Mac で同時に動かす。
#
# usage: UDID=シミュレーター Tests/ci/screens.sh ビルドしたアプリ main|keyboard|backup
set -euo pipefail
app=$1
part=$2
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

# アプリが落ちていたら、その理由と場所を出す
crashes() {
  grep -q "unexpected termination" screens.log || return 0
  echo "----- アプリが落ちた -----"
  # 記録ができるまでに、少し時間がかかる
  sleep 20
  local found="$RUNNER_TEMP/diagnostics"
  mkdir -p "$found"
  for result in build/screens/Logs/Test/*.xcresult; do
    xcrun xcresulttool export diagnostics --path "$result" --output-path "$found/$(basename "$result" .xcresult)" > /dev/null
  done
  # アプリが最後に書き出した文
  find "$found" -type f -name '*minutes*' | while read -r file; do
    echo "== $file"
    tail -c 6000 "$file"
  done
  find ~/Library/Logs/DiagnosticReports "$found" -name 'Minutes*.ips' -exec cp {} screens/ \;
  if ls screens/*.ips; then python3 Tests/ci/crashes.py screens/*.ips; fi
  xcrun simctl spawn "$UDID" log show --last 1h --style compact --predicate \
    "process == 'Minutes' AND (eventMessage CONTAINS 'Terminating app' OR eventMessage CONTAINS 'Fatal error' OR eventMessage CONTAINS 'Simultaneous accesses' OR eventMessage CONTAINS 'required condition' OR eventMessage CONTAINS 'Aborting now')" \
    | cut -c1-1500 | tail -20
}

# アプリが固まったら、その間に何をしているかを screens に残す。固まった後では止められないことがあるので、試験と並べて動かす。
watch_hangs() {
  until grep -Eqs "idle notification not received|開き直す" screens.log; do sleep 5; done
  local pid
  pid=$(pgrep -f "/$(basename "$app")/" | head -1)
  { uptime; ps -axo pid,stat,%cpu,time,ucomm -r | head -40; ps -p "$pid" -o pid,stat,%cpu,time,wchan,ucomm; vm_stat; iostat -d -w 1 -c 3; sudo sample "$pid" 5 -mayDie; } > screens/hang.txt 2>&1 || true
  # カーネルの中で待っている時は、sample では分からない
  sudo spindump "$pid" 5 -noBinary -file "$PWD/screens/hang-spindump.txt" > /dev/null 2>&1 || true
  perl -e 'alarm 90; exec @ARGV' xcrun simctl spawn "$UDID" log show --last 3m --style compact --predicate "process == 'Minutes'" \
    | cut -c1-400 | tail -400 > screens/hang-log.txt || true
  # 試験は、固まったアプリの返事をいつまでも待つことがある
  if grep -q "idle notification not received" screens.log; then pkill -x xcodebuild; fi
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
watch_hangs &
watcher=$!
failed=0
case $part in
  main)
    screens test -only-testing:Screens/Screens || failed=1
    xcrun simctl ui "$UDID" appearance dark
    TEST_RUNNER_DARK=1 screens test-without-building -only-testing:Screens/Screens/testDarkMode || failed=1
    ;;
  keyboard)
    screens test -only-testing:Screens/KeyboardScreens -only-testing:Screens/SleepScreens -only-testing:Screens/TabScreens || failed=1
    ;;
  backup)
    # 保存先を選んだ後に直した議事録も、写されて戻ることを確かめる
    screens test -only-testing:Screens/BackupScreens -only-testing:Screens/Screens/testEditing -only-testing:Screens/TabScreens || failed=1

    echo "----- ここまでの変更が、アプリの外にも保存されているか -----"
    xcrun simctl launch "$UDID" "$id"
    python3 Tests/ci/check_backup.py "$(data)" "$shared/授業議事録" || failed=1

    echo "----- アプリを消して入れ直し、外に保存したものから戻るか -----"
    xcrun simctl uninstall "$UDID" "$id"
    install
    TEST_RUNNER_RESTORE=1 screens test-without-building -only-testing:Screens/BackupScreens/testRestoring || failed=1
    python3 Tests/ci/check_backup.py "$(data)" "$shared/授業議事録" || failed=1
    ;;
esac
crashes || true
kill $watcher 2> /dev/null || true
if [ -f screens/hang.txt ]; then
  echo "----- アプリが固まった -----"
  cut -c1-220 screens/hang.txt | head -260
fi
exit $failed
