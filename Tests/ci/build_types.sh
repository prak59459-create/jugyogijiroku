#!/bin/bash
# 型を調べるのに時間がかかる関数と式を並べる。LIMIT ミリ秒を超える式があれば失敗にする。
set -euo pipefail
cd "$(dirname "$0")/../../Minutes.swiftpm"
module=$(mktemp -d)/module.swift
printf 'import Foundation\nextension Bundle { static var module: Bundle { .main } }\n' > "$module"
python3 ../Tests/ci/build_time.py -enable-batch-mode -j4 -sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -target arm64-apple-ios26.0 -swift-version 5 -parse-as-library \
  -enable-upcoming-feature MemberImportVisibility -module-name AppModule "$module" $(find "$PWD/Sources" -name '*.swift' | sort)
