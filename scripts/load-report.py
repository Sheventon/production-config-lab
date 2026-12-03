#!/usr/bin/env python3
"""Summarize real k6 output, preserving stopped runs and actual threshold outcomes."""
import json,sys
from pathlib import Path
base=Path(sys.argv[1]);case=sys.argv[2];log=Path(sys.argv[3])
def failed(kind,error,tb):
 (base/'load-report.json').write_text(json.dumps({'status':'FAIL','error':str(error)},indent=2))
 sys.__excepthook__(kind,error,tb)
sys.excepthook=failed
records=[]
for line in log.read_text().splitlines():
 try:records.append(json.loads(line))
 except json.JSONDecodeError:pass
summary=next((r if case=='0' else r[f'case{case}Summary'] for r in reversed(records) if ('metrics' in r if case=='0' else f'case{case}Summary' in r)),None)
assert summary,'No real k6 summary; output retained'
profile=json.loads((base/'k6-profile.json').read_text());m=summary['metrics'];duration=summary['state']['testRunDurationMs']/1000
result={'status':'PASS','scope':'load transport/body checks; comparative evidence checked separately','loadCompleted':not (base/'load-stop.json').exists(),'comparisonComplete':False,'offeredRate':profile['rate'],'plannedSeconds':profile['durationSeconds'],
 'measuredSeconds':duration,'achievedRate':m['http_reqs']['values']['count']/duration,'requests':m['http_reqs']['values']['count'],
 'droppedIterations':m['dropped_iterations']['values']['count'],'checks':m['checks']['values']['rate'],'technicalErrorRate':m['http_req_failed']['values']['rate']}
if case=='2':result.update(known=m['case2_known']['values']['count'],unknown=m['case2_unknown']['values']['count'])
if case=='3':result['committedOrders']=m['case3_orders_committed']['values']['count']
if result['droppedIterations'] or result['technicalErrorRate'] or result['checks']!=1:result['status']='FAIL'
(base/'load-report.json').write_text(json.dumps(result,indent=2));(base/'k6-summary.json').write_text(json.dumps(summary,indent=2))
points=[]
for line in log.read_text().splitlines():
 try:
  record=json.loads(line)
  if record.get('type')=='Point' and record.get('metric')=='lab_pod_responses':points.append(record)
 except json.JSONDecodeError:pass
if case in ('1','3'):
 counts={}
 for point in points:
  uid=point['data']['tags']['podUid'];counts[uid]=counts.get(uid,0)+point['data']['value']
 result['responsesByPodUid']=counts
 if points:
  before=json.loads((base/'before.json').read_text());expected={p.get('uid',p.get('podUid')) for p in before}
  if case=='1' and (base/'rollback/after.json').exists():
   expected|={p['uid'] for p in json.loads((base/'change/after.json').read_text())};expected|={p['uid'] for p in json.loads((base/'rollback/after.json').read_text())}
  assert sum(counts.values())==result['requests'],'Local k6 points are incomplete or invalid; possible log truncation'
  assert expected<=set(counts),'k6 did not reach every expected Pod'
  result['podCoverage']='PASS'
 else:result['podCoverage']='NOT RUN' # old retained evidence has no per-response points
if result['loadCompleted']:
 if case=='1' and (base/'load-results.json').exists():
  result['comparisonComplete']=json.loads((base/'load-results.json').read_text()).get('pass') is True and result.get('podCoverage')=='PASS'
 if case=='2':result['comparisonComplete']=all((base/name).exists() for name in ['windows.json','k6-pod-coverage.json','change-timing.json','rollback-timing.json'])
 if case=='3' and (base/'verification.json').exists():
  verification=json.loads((base/'verification.json').read_text());result['comparisonComplete']=verification.get('status')=='PASS' and verification.get('measuredEffectStatus')=='PASS' and result.get('podCoverage')=='PASS'
(base/'load-report.json').write_text(json.dumps(result,indent=2))
assert result['status']=='PASS',result
