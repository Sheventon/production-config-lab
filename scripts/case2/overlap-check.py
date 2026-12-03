"""Require an old-policy HTTP operation to span each Pod's actual application time."""
import datetime
import json
from pathlib import Path
import sys

base = Path(sys.argv[1])
revision = int(sys.argv[2])
pods = json.loads((base / 'after-change.json').read_text())
result = []
for letter, name in zip(['a', 'b'], sys.argv[3:5]):
    applied = next(p['lastPolicyApply'] for p in pods if p['podName'] == name)
    whole, _, fraction = applied.removesuffix('Z').partition('.')
    timestamp = datetime.datetime.fromisoformat(whole).replace(tzinfo=datetime.timezone.utc).timestamp()
    timestamp += float('0.' + fraction) if fraction else 0
    overlaps = []
    for tick in range(5):
        label = f'in-flight-{letter}-{tick}'
        response = json.loads((base / f'{label}.json').read_text())
        start = json.loads((base / f'{label}-start.json').read_text())
        end = json.loads((base / f'{label}-end.json').read_text())
        if response['effectiveRevision'] == revision and start < timestamp < end:
            assert response['attempts'] == 2
            overlaps.append({'probe': label, 'start': start, 'end': end, 'response': response})
    assert overlaps, f'No old-policy operation overlapped actual apply on {name}'
    result.append({'pod': name, 'appliedAt': applied, 'overlaps': overlaps})
(base / 'in-flight-overlap.json').write_text(json.dumps(result, indent=2))
