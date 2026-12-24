#!/bin/bash
# 試験が固まったら、どこで止まっているかを書き出して、失敗で終わる。
# 何もしなければ、CI の時間切れまで待った後に、何も分からないまま取り消される。
#
# usage: Tests/ci/watch.sh 待つ秒数 コマンド…
set -uo pipefail
limit=$1
shift

"$@" &
command=$!
(
  for _ in $(seq "$limit"); do
    sleep 1
    kill -0 "$command" 2> /dev/null || exit 0
  done
  echo "::error::$limit 秒たっても終わらないので、止まっている所を書き出して終わる"
  # 試験は、swift test が別のプロセスで動かす
  for process in $(pgrep -f 'swiftpm-testing-helper|swiftpm-xctest-helper|\.xctest'); do
    echo "----- $(ps -o pid=,etime=,time=,command= -p "$process" | cut -c1-200)"
    sample "$process" 2 -mayDie -file "${RUNNER_TEMP:-/tmp}/sample-$process.txt" > /dev/null 2>&1
    # 呼び出しの木だけ。何もしていないスレッドは短いので、そのまま出す
    sed -n '/^Call graph:/,/^Total number in stack/p' "${RUNNER_TEMP:-/tmp}/sample-$process.txt" | cut -c1-240 | head -900
  done
  pkill -9 -f 'swiftpm-testing-helper|swiftpm-xctest-helper|\.xctest'
  sleep 2
  kill -9 "$command" 2> /dev/null
) &
wait "$command"
