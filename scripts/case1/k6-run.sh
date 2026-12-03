#!/bin/sh
set -eu
# Retain every HTTP duration/drop point and the summary below the container-log rotation limit.
fifo=/tmp/case1-k6
mkfifo "$fifo"
awk '/"metric":"(http_req_duration|dropped_iterations|lab_pod_responses)"/ || /"case1Summary":/ || substr($0,1,1) != "{"' <"$fifo" &
reader=$!
k6 run --quiet --out json=/dev/stdout /scripts/case1-rollout.js >"$fifo" &
runner=$!
trap 'kill -INT "$runner" 2>/dev/null || true' INT TERM
status=0
wait "$runner" || status=$?
if kill -0 "$runner" 2>/dev/null; then
  wait "$runner" || status=$?
fi
wait "$reader"
exit "$status"
