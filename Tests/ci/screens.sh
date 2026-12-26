#!/bin/bash
# シミュレーターにアプリを入れ、画面を操作して確かめる。画面の写真は screens に残る。
# 時間がかかるので 5 つに分けてあり、CI では別々の Mac で同時に動かす。
#
# usage: UDID=シミュレーター Tests/ci/screens.sh ビルドしたアプリ main|look|access|keyboard|backup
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
    | tee -a screens.log | grep -E "error:|Test Case|skipped|TEST|開き直す|打ち直す|押し直す|困る所: " || { tail -80 screens.log; return 1; }
}

# api.groq.com の代わりに返事をするサーバーを、この Mac の中で動かし、シミュレーターに信用させる
groq() {
  local keys="$RUNNER_TEMP/groq"
  mkdir -p "$keys"
  printf '%s\n' '[req]' 'distinguished_name = name' 'x509_extensions = ca' 'prompt = no' '[name]' 'CN = Minutes Test' \
    '[ca]' 'basicConstraints = critical, CA:TRUE' 'keyUsage = critical, keyCertSign' > "$keys/ca.cnf"
  printf '%s\n' 'subjectAltName = DNS:api.groq.com' 'extendedKeyUsage = serverAuth' > "$keys/server.cnf"
  openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 30 -config "$keys/ca.cnf" -keyout "$keys/ca.key" -out "$keys/ca.pem"
  openssl req -newkey rsa:2048 -nodes -config "$keys/ca.cnf" -subj /CN=api.groq.com -keyout "$keys/server.key" -out "$keys/server.csr"
  openssl x509 -req -sha256 -days 30 -in "$keys/server.csr" -CA "$keys/ca.pem" -CAkey "$keys/ca.key" -CAcreateserial \
    -extfile "$keys/server.cnf" -out "$keys/server.pem"
  xcrun simctl keychain "$UDID" add-root-cert "$keys/ca.pem"
  printf '%s\n' '127.0.0.1 api.groq.com' '::1 api.groq.com' | sudo tee -a /etc/hosts
  sudo python3 Tests/ci/groq_server.py "$keys/server.pem" "$keys/server.key" > screens/groq.log 2>&1 &
  curl -sS --retry 20 --retry-delay 1 --retry-connrefused --cacert "$keys/ca.pem" https://api.groq.com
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

# キーを押し直した時は、初めに押したことがアプリまで届いていたかを残す
touches() {
  grep -Eq "打ち直す|押し直す" screens.log || return 0
  xcrun simctl spawn "$UDID" log show --last 1h --style compact --predicate \
    "process == 'Minutes' AND subsystem == 'com.apple.UIKit' AND eventMessage BEGINSWITH 'Sending UIEvent type: 0'" \
    | cut -c1-160 > screens/touches.txt
}

# 試験が失敗するかアプリが固まったら、その時にアプリが何をしていたかを screens に残す。
# 次の試験がアプリを開き直す前に調べるので、試験と並べて動かす。
watch_trouble() {
  until grep -Eqs "idle notification not received|error: -\[" screens.log; do sleep 2; done
  local pid
  pid=$(pgrep -f "/$(basename "$app")/" | head -1) || true
  { uptime; ps -axo pid,stat,%cpu,time,ucomm -r | head -30; ps -M -p "$pid"; vm_stat; sudo sample "$pid" 5 -mayDie -file "$RUNNER_TEMP/sample.txt"; cat "$RUNNER_TEMP/sample.txt"; } > screens/trouble.txt 2>&1 || true
  # カーネルの中で待っている時は、sample では分からない
  sudo spindump "$pid" 5 -noBinary -file "$PWD/screens/trouble-spindump.txt" > /dev/null 2>&1 || true
  perl -e 'alarm 90; exec @ARGV' xcrun simctl spawn "$UDID" log show --last 5m --style compact \
    --predicate "process == 'Minutes' AND subsystem != 'com.apple.dt.xctest' OR process == 'filecoordinationd'" | cut -c1-400 | tail -3000 > screens/trouble-log.txt || true
  # 試験は、固まったアプリの返事をいつまでも待つことがある
  if grep -q "idle notification not received" screens.log; then pkill -x xcodebuild; fi
}

# 試験が screens に dark か light のファイルを置いたら、iPad の昼と夜を切り替える。
# シミュレータでは、試験の中からは切り替えられない。
follow_tone() {
  while sleep 1; do
    for tone in dark light; do
      if [ -f "screens/$tone" ]; then
        xcrun simctl ui "$UDID" appearance $tone
        rm "screens/$tone"
      fi
    done
  done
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

# Mac が手一杯だと試験が時間切れになるので、始める前の忙しさを残す
{ uptime; ps -Aceo %cpu,time,comm -r | head -12; } || true

mkdir -p screens
export TEST_RUNNER_SCREENS="$PWD/screens"
watch_trouble &
watcher=$!
failed=0
case $part in
  main)
    screens test -only-testing:Screens/Screens || failed=1
    xcrun simctl ui "$UDID" appearance dark
    TEST_RUNNER_DARK=1 screens test-without-building -only-testing:Screens/Screens/testDarkMode || failed=1
    ;;
  look)
    follow_tone &
    follower=$!
    # DESIGNS に「board ink」のように書くと、そのデザインだけを確かめる
    TEST_RUNNER_DESIGNS="${DESIGNS:-}" screens test -only-testing:Screens/LookScreens || failed=1
    kill $follower
    ;;
  access)
    # 画面の動きと透け方を減らす設定にして使う人もいる。この設定でも困らないことを、あわせて確かめる。
    for key in ReduceMotionEnabled EnhancedBackgroundContrastEnabled; do
      xcrun simctl spawn "$UDID" defaults write com.apple.Accessibility $key -bool true
    done
    screens test -only-testing:Screens/AccessScreens || failed=1
    ;;
  keyboard)
    groq
    screens test -only-testing:Screens/GroqScreens -only-testing:Screens/KeyboardScreens -only-testing:Screens/SleepScreens \
      -only-testing:Screens/TabScreens || failed=1
    ;;
  backup)
    # 保存先を選んだ後に直した議事録や、勉強の記録も、写されて戻ることを確かめる
    screens test -only-testing:Screens/BackupScreens/testChoosingFolder -only-testing:Screens/Screens/testEditing \
      -only-testing:Screens/StudyScreens || failed=1

    echo "----- ここまでの変更が、アプリの外にも保存されているか -----"
    xcrun simctl launch "$UDID" "$id"
    python3 Tests/ci/check_backup.py "$(data)" "$shared/授業議事録" || failed=1

    echo "----- アプリを消して入れ直し、外に保存したものから戻るか -----"
    xcrun simctl uninstall "$UDID" "$id"
    install
    TEST_RUNNER_RESTORE=1 screens test-without-building -only-testing:Screens/BackupScreens/testRestoring || failed=1
    python3 Tests/ci/check_backup.py "$(data)" "$shared/授業議事録" || failed=1

    echo "----- 新しい版を、「ファイル」の Minutes.swiftpm に入れられるか -----"
    cp -R Minutes.swiftpm "$shared/"
    echo '{"build": 999, "date": "2027-01-01", "changes": ["お知らせの試し"]}' > "$(data)/Library/Application Support/Minutes/version.json"
    screens test-without-building -only-testing:Screens/UpdateScreens || failed=1
    ;;
esac
crashes || true
touches || true
kill $watcher 2> /dev/null || true
sudo pkill -f groq_server.py || true
if [ -f screens/trouble.txt ]; then
  echo "----- 失敗した時の、アプリの様子 -----"
  # 先に行を減らす。後ろの head が先に終わると、前の cut が失敗したことになり、試験まで失敗になる。
  head -260 screens/trouble.txt | cut -c1-220
fi
exit $failed
