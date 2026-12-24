#!/bin/bash
# 大きなモデルを取得する。途中で切れたら続きから取り直し、最後に中身を確かめる。
# 使い方: download.sh URL SHA256 保存先
set -uo pipefail
url=$1 sha=$2 file=$3
size() { [ -f "$file" ] && wc -c < "$file" || echo 0; }
matches() { [ -f "$file" ] && echo "$sha  $file" | shasum -a 256 -c --status 2>/dev/null; }
if matches; then exit 0; fi
for wait in 0 5 15 30 60 90 120 120; do
  sleep "$wait"
  before=$(size)
  curl -fsSL --connect-timeout 30 --speed-limit 10000 --speed-time 60 -C - -o "$file" "$url" && finished=1 || finished=0
  if matches; then exit 0; fi
  # 最後まで取れたのに中身が違う時と、続きが取れない時は、初めから取り直す
  if [ "$finished" = 1 ] || [ "$(size)" = "$before" ]; then rm -f "$file"; fi
done
echo "取得できませんでした: $url" >&2
exit 1
