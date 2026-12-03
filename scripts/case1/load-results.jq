def epoch:
  capture("^(?<whole>[0-9T:-]+)(?<fraction>\\.[0-9]+)?Z$")
  | (.whole+"Z"|fromdateiso8601) + ((.fraction // "0")|tonumber);
def count($values; $begin; $end):
  [$values[] | select(.time >= $begin and .time <= $end)] as $window
  | {requests:([$window[]|select(.metric=="http_req_duration")]|length),
     httpErrors:([$window[]|select(.metric=="http_req_duration" and .status != 0 and .status != 200)]|length),
     networkErrors:([$window[]|select(.metric=="http_req_duration" and .status == 0)]|length),
     droppedIterations:([$window[]|select(.metric=="dropped_iterations")|.value]|add // 0)};
def summarize:
  [$points[] | {metric,time:(.data.time|epoch),status:(.data.tags.status // "0"|tonumber),value:.data.value}] as $values
  | [$values[]|select(.metric=="http_req_duration")|.time] as $times
  | ($times|min) as $first | ($times|max) as $last
  | $change[0] as $c | $rollback[0] as $r
  | count($values;0;1e20) as $all
  | {firstRequestEpoch:$first,lastRequestEpoch:$last,total:$all,
     change:count($values;$c.t0;$c.t3),rollback:count($values;$r.t0;$r.t3),
     offeredRps:$profile[0].rate,
     measuredDurationSeconds:($summary[0].state.testRunDurationMs/1000),
     achievedRps:($all.requests/($summary[0].state.testRunDurationMs/1000)),
     p95Ms:$summary[0].metrics.http_req_duration.values["p(95)"],
     pass:($c.withinTarget and $r.withinTarget and $first != null and $last != null and $first < $c.t0 and $last > $r.t3 and
       count($values;$c.t0;$c.t3).requests>0 and count($values;$r.t0;$r.t3).requests>0 and
       $all.requests == $summary[0].metrics.http_reqs.values.count and
       $all.httpErrors == 0 and $all.networkErrors == 0 and $all.droppedIterations == 0 and
       $summary[0].metrics.checks.values.rate == 1)};
