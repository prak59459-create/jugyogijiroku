#!/bin/bash
# 前の版（引数のコミット）を組み立てた後に、変わったファイルだけを入れかえて、もう一度組み立てる時間を測る
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
git worktree add -q --detach "$work/before" "$1"
cp -R "$work/before/Minutes.swiftpm" "$work/Minutes.swiftpm"

build() {
  local start end
  start=$(date +%s)
  (cd "$work/Minutes.swiftpm" && xcodebuild build -scheme Minutes -destination 'generic/platform=iOS' -derivedDataPath "$work/build" CODE_SIGNING_ALLOWED=NO -showBuildTimingSummary) > "$work/log" 2>&1 || { grep -m5 "error:" "$work/log"; exit 1; }
  end=$(date +%s)
  echo "$1: $((end - start)) 秒"
  sed -n '/Build Timing Summary/,$p' "$work/log" | grep -v "^$" | head -8
}

build "初めて"
rsync -rc --delete --itemize-changes Minutes.swiftpm/ "$work/Minutes.swiftpm/" | grep -c "^>f" | sed 's/$/ 個のファイルを入れかえた/'
build "今の版に入れかえた後"
for file in Views/HomeworkView Core/QuickAnswer App/Sharing; do echo "// 変わった" >> "$work/Minutes.swiftpm/Sources/$file.swift"; done
build "3 個だけ変えた後"
rm -rf "$work/build"
build "全部を組み立て直す"
