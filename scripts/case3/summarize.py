"""Summarize measured order HTTP windows, DB reconciliation and per-Pod progress."""
import datetime
import json
import math
import re
from pathlib import Path
import sys

base=Path(sys.argv[1])
interactive="--interactive" in sys.argv[2:]
read=lambda name: json.loads((base/name).read_text())
points=[]
for line in (base/('k6-stopped.log' if interactive else 'k6-points.ndjson')).read_text().splitlines():
    try: p=json.loads(line)
    except json.JSONDecodeError: continue
    if p.get('metric')!='http_req_duration' or p.get('type')!='Point': continue
    d=p['data']
    whole,_,fraction=d['time'].removesuffix('Z').partition('.')
    end=datetime.datetime.fromisoformat(whole).replace(tzinfo=datetime.timezone.utc).timestamp()
    end+=float('0.'+fraction) if fraction else 0
    points.append({'start':end-d['value']/1000,'end':end,'duration':d['value'],'status':d['tags'].get('status')})

def percentile(values, quantile=.95):
    values=sorted(values)
    rank=(len(values)-1)*quantile
    lo=int(rank);hi=min(lo+1,len(values)-1)
    return values[lo]+(values[hi]-values[lo])*(rank-lo)

windows={}
for label in ['on-before','off','on-after']:
    w=read(f'window-{label}.json')
    selected=[p for p in points if w['begin']<=p['start']<w['end'] and (not interactive or p['end']<=w['end'])]
    assert selected,'Missing HTTP samples'
    assert all(p['status']=='201' for p in selected),'Uncommitted order in measured window'
    observations=[json.loads(line) for line in (base/'windows.ndjson').read_text().splitlines() if json.loads(line)['phase']==label]
    assert observations
    if label=='off':
        start=observations[0]['pods']
        for sample in observations:
            for p,before in zip(sample['pods'],start):
                assert not p['flag']['effectiveEnabled'] and p['flag']['reason']=='disabled'
                assert p['reportJob']['started']==before['reportJob']['started']
                assert p['reportJob']['rowsProcessed']==before['reportJob']['rowsProcessed']
                assert p['reportJob']['inFlight']==0
    else:
        for a,b in zip(observations[0]['pods'],observations[-1]['pods']):
            assert a['flag']['effectiveEnabled'] and b['flag']['effectiveEnabled']
            assert b['reportJob']['rowsProcessed']>a['reportJob']['rowsProcessed']
        assert read(f'database-{label}.json')['pending']>0,'Exhausted backlog in comparison'
    orders=read(f'{label}-orders-query.json')['data']['result']
    assert len(orders)==2 and all(float(s['value'][1])>0 for s in orders), 'Missing actual HTTP commits from one Pod'
    pending=read(f'{label}-pending-query.json')['data']['result']
    acquire=read(f'{label}-acquire-query.json')['data']['result']
    assert len(pending)==2 and len(acquire)==2,'Missing per-Pod pool samples'
    assert all(math.isfinite(float(s['value'][1])) for s in pending+acquire), 'Non-finite pool data'
    duration=observations[-1]['epoch']-observations[0]['epoch']
    rows={b['podName']:(b['reportJob']['rowsProcessed']-a['reportJob']['rowsProcessed'])/duration
          for a,b in zip(observations[0]['pods'],observations[-1]['pods'])}
    errors={}
    for file in base.glob(f'{label}-*.prom'):
        match=re.search(r'^demo_report_batches_completed_total\{outcome="ERROR"\} ([0-9.eE+-]+)$',file.read_text(),re.M)
        assert match, 'Missing initialized batch ERROR counter'
        errors[file.stem]=float(match[1])
    cpu0=read(f'{label}-db-cpu-before.json');cpu1=read(f'{label}-db-cpu-after.json')
    assert cpu0['containerId']==cpu1['containerId'],'PostgreSQL container restarted'
    elapsed=int(cpu1['timestampNs'])-int(cpu0['timestampNs'])
    assert elapsed>0,'Stale PostgreSQL runtime CPU samples'
    cpu=(int(cpu1['cpuNs'])-int(cpu0['cpuNs']))/elapsed
    windows[label]={**w,'postgresCpuCores':cpu,'postgresWorkingSetBytes':int(cpu1['memoryBytes']),'requests':len(selected),'p95Ms':percentile([p['duration'] for p in selected]),
      'committedRowsPerSecondByPod':rows,'batchErrorCounters':errors,
      'maxObservedInflight':max(p['reportJob']['inFlight'] for s in observations for p in s['pods']),
      'achievedRps':len(selected)/(w['end']-w['begin']),
      'orderCommitIncreaseByPod':{s['metric']['pod']:float(s['value'][1]) for s in orders},
      'maxPoolPending':{s['metric']['pod']:float(s['value'][1]) for s in pending},
      'meanPoolAcquireSeconds':{s['metric']['pod']:float(s['value'][1]) for s in acquire},
      'maxCacheAgeSeconds':max(p['flag']['ageSeconds'] for s in observations for p in s['pods'])}
summary=read('k6-summary.json')
assert summary['metrics']['http_req_failed']['values']['rate']==0
assert summary['metrics']['checks']['values']['rate']==1
assert summary['metrics'].get('dropped_iterations',{'values':{'count':0}})['values']['count']==0
final_database=read('demo-database-final.json' if interactive else 'database-final.json')
assert final_database['driftGroups']==0
seed_events=[json.loads(line) for line in (base/'seed-events.ndjson').read_text().splitlines()] if (base/'seed-events.ndjson').exists() else []
prepared_seed_count=read('prepared-seed-row-count.json') if (base/'prepared-seed-row-count.json').exists() else 0
additional_seed_rows=sum(e['seedRows'] for e in seed_events)-prepared_seed_count
assert additional_seed_rows>=0
if not interactive:
    assert final_database['orders']-read('database-prepared.json')['orders']==summary['metrics']['case3_orders_committed']['values']['count']+additional_seed_rows, 'Committed HTTP orders differ from actual added DB rows after explicitly counted seeds'
assert read('database-off.json')['pending']>read('database-off-drained.json')['pending'],'Backlog must grow after OFF drain'
assert read('database-off.json')['orders']>read('database-on-before.json')['orders'],'Orders must continue committing'
visible=windows['off']['p95Ms']<.85*min(windows['on-before']['p95Ms'],windows['on-after']['p95Ms'])
result={'status':'PASS','scope':'case3 functional ON/OFF/ON with real HTTP/SQL',
        'measuredEffectStatus':'PASS' if visible else 'FAIL','grafanaVisualStatus':'NOT RUN',
        'visibilityCriterion':'OFF p95 at least 15% below both ON windows, a lab calibration target rather than a production SLO',
        'windows':windows,'requests':summary['metrics']['http_reqs']['values']['count'],
        'additionalSeedRowsAfterPrepare':additional_seed_rows,'droppedIterations':0,'flagTiming':{'off':read('off-timing.json'),'on':read('on-timing.json')},
        'finalDatabase':final_database,'fullE2E':'NOT RUN' if interactive else 'case3',
        'exactFinalOrderReconciliation':'NOT RUN (snapshot before load stop)' if interactive else 'PASS'}
(base/('demo-measurement.json' if interactive else 'verification.json')).write_text(json.dumps(result,indent=2))
print(json.dumps(result,indent=2))

if not visible and not interactive:
    raise SystemExit('Functional checks passed, but contention effect is insufficient; calibration required')
