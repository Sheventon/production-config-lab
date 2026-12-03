#!/usr/bin/env bash
source "$(dirname "$0")/lib/lab.sh"
bind_lab
[[ "${RUN_ID:-}" =~ ^[a-z0-9-]{1,25}$ ]] || fail 'Set fresh RUN_ID (1..25 lowercase characters)'
base=$RUN_ID
E="$ROOT/artifacts/$base/core"
mkdir -p "$(dirname "$E")"; mkdir "$E" || fail 'Use fresh RUN_ID'
mkdir "$STATE/e2e.lock" || fail 'Another core E2E is active'
trap 'rmdir "$STATE/e2e.lock"' EXIT
inventory() { kube -n demo get pods -l app.kubernetes.io/name=production-config-demo -o json >"$E/$1.json"; }
# No bootstrap, build, charts or profile changes between these cases.
RUN_ID="$base-pre" "$ROOT/scripts/reset.sh" >"$E/reset-before.log" 2>&1
inventory before
RUN_ID="$base-c1" "$ROOT/scripts/case1/rollout.sh" prepare >"$E/case1.log" 2>&1
RUN_ID="$base-c1" CASE=1 RATE=8 DURATION=240s "$ROOT/scripts/load.sh" start >>"$E/case1.log" 2>&1
for action in change verify rollback; do RUN_ID="$base-c1" "$ROOT/scripts/case1/rollout.sh" "$action" >>"$E/case1.log" 2>&1; done
RUN_ID="$base-c1" CASE=1 "$ROOT/scripts/load.sh" wait >>"$E/case1.log" 2>&1
inventory after-case1
RUN_ID="$base-c2" RATE=4 DURATION=240s "$ROOT/scripts/case2/run.sh" e2e >"$E/case2.log" 2>&1
inventory after-case2
RUN_ID="$base-c3" RATE=80 DURATION=180s SEED_ROWS=1500000 "$ROOT/scripts/case3/run.sh" e2e >"$E/case3.log" 2>&1
inventory after-case3
RUN_ID="$base-post" "$ROOT/scripts/reset.sh" >"$E/reset-after.log" 2>&1
inventory after-reset
python3 - "$E" <<'PY'
import json,sys
from pathlib import Path
p=Path(sys.argv[1]);inventory={f.stem:json.loads(f.read_text()) for f in p.glob('*.json') if f.stem in ['before','after-case1','after-case2','after-case3','after-reset']}
def ids(j):return sorted((x['metadata']['uid'],x['status']['containerStatuses'][0]['imageID'],x['status']['containerStatuses'][0]['restartCount']) for x in j['items'])
assert len({c['imageID'] for j in inventory.values() for x in j['items'] for c in x['status']['containerStatuses']})==1
assert ids(inventory['after-case1'])==ids(inventory['after-case2'])==ids(inventory['after-case3'])==ids(inventory['after-reset'])
(p/'verification.json').write_text(json.dumps({'status':'PASS','cases':[1,2,3],'sameBusinessImage':True,'noHotIntervalReplacement':True,'reset':'PASS','noInstallOrRebuild':True},indent=2))
PY
printf 'Core E2E PASS: %s\n' "$E"
