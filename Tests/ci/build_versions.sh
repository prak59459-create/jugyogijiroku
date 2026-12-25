#!/bin/bash
# iPad の Swift Playground 4.7 のコンパイラは、いちばん新しい Xcode より古い。古い順にコンパイルして、落ちないかを見る。
# usage: build_versions.sh 26.2 [preview]
set -uo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
ls -d /Applications/Xcode*.app | tr '\n' ' '; echo
xcode=$(ls -d /Applications/Xcode_"$1"*.app 2>/dev/null | sort -V | tail -1)
[ -n "$xcode" ] || { echo "Xcode $1 はない"; exit 0; }
export DEVELOPER_DIR=$xcode/Contents/Developer
work=$(mktemp -d)
sdk=$(xcrun --sdk iphoneos --show-sdk-path)
echo "== $(xcodebuild -version | tr '\n' ' ') $(swiftc --version 2>&1 | head -1) $(basename "$sdk")"
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$work/module.swift"
files=$(find "$root/Minutes.swiftpm/Sources" -name '*.swift' | sort)
flags="-Onone -sdk $sdk -target arm64-apple-ios26.0 -swift-version 5 -parse-as-library -enable-upcoming-feature MemberImportVisibility -module-name AppModule -module-cache-path $work/cache"
[ "${2:-}" = preview ] && flags="$flags -enable-testing -Xfrontend -enable-implicit-dynamic -Xfrontend -enable-private-imports -Xfrontend -enable-dynamic-replacement-chaining"
result=0

run() {
  local name=$1
  shift
  rm -rf "$work/out"
  mkdir "$work/out"
  cd "$work/out"
  /usr/bin/time -l swiftc "$@" $flags "$work/module.swift" $files > "$work/log" 2>&1
  local code=$?
  [ $code = 0 ] || result=1
  echo "== ${name} [exit ${code}]: $(awk '/ real / { wall = $1; cpu = $3 + $5 } /maximum resident/ { memory = $1 / 1e6 } END { printf "%.0f 秒、CPU %.0f 秒、いちばん大きいもの %.0f MB", wall, cpu, memory }' "$work/log")"
  [ $code = 0 ] || grep -vE "^ +[0-9]+ \||^ +\||\.swift +\\\\?$|^/Applications/.*swift-frontend|^[^ ]*swift-frontend -frontend" "$work/log" | cut -c1-400 | head -80
  cd "$root"
}

run "型の確認" -typecheck -enable-batch-mode -j4
run "コンパイル" -c -enable-batch-mode -j4 -gline-tables-only
exit $result
