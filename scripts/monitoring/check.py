#!/usr/bin/env python3
"""Validate provisioned dashboards and execute their real PromQL/Grafana queries."""
import json,math,os,re,sys,time,urllib.request,urllib.parse
from pathlib import Path
from urllib.error import HTTPError
root=Path(__file__).resolve().parents[2]
assert len(sys.argv) in (2,3) and re.fullmatch(r'[a-z0-9-]{1,40}',sys.argv[1]), 'Set a bounded RUN_ID'
out=root/'artifacts'/sys.argv[1]/'monitoring';out.mkdir(parents=True,exist_ok=True)
(out/'verification.json').write_text(json.dumps({'status':'NOT RUN','reason':'verification started'}))
def failed(kind,error,tb):
 (out/'verification.json').write_text(json.dumps({'status':'FAIL','error':str(error)}))
 sys.__excepthook__(kind,error,tb)
sys.excepthook=failed
sample_at=float(sys.argv[2]) if len(sys.argv)>2 else time.time()
assert math.isfinite(sample_at) and time.time()-86400 <= sample_at <= time.time()+5, 'Use actual traffic time within retention'
prom='http://127.0.0.1:19090';grafana='http://127.0.0.1:13000'
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
def get(url):
 with opener.open(url,timeout=20) as r:return json.load(r)
def query(q):return get(prom+'/api/v1/query?'+urllib.parse.urlencode({'query':q,'time':sample_at}))

targets=get(prom+'/api/v1/targets');(out/'targets.json').write_text(json.dumps(targets,indent=2))
active=targets['data']['activeTargets'];demo=[t for t in active if t['labels']['job']=='demo-app']
assert len(demo)==2 and all(t['health']=='up' for t in demo), 'Both business targets must be up'
# Range checks may target a previous rollout whose Pod names differ from today's targets.
sample_pods=query('up{job="demo-app",namespace="demo"} == 1')['data']['result']
expected_pods={sample['metric']['pod'] for sample in sample_pods}
assert len(expected_pods)==2,'Use a sample time at which exactly two business Pods were up'
for job in ['kube-state-metrics','config-server','rabbitmq','alertmanager','grafana','prometheus']:
 assert any(t['labels']['job']==job and t['health']=='up' for t in active),job
source=get(grafana+'/api/datasources/uid/prometheus');assert source['url']=='http://prometheus.monitoring.svc:9090'
(out/'datasource.json').write_text(json.dumps(source,indent=2))
results=[];errors=[]
selected=os.environ.get('CASE','')
assert selected in ('','1','2','3'),'CASE must be 1, 2, 3 or unset'
case_uid={'1':'lab-gitops','2':'lab-config','3':'lab-flags'}.get(selected)
# Idle traffic-dependent panels may legitimately have no samples.
# Require real data on the selected case, and always on non-traffic gauges.
static_panels={'Available / desired replicas','Used JVM heap by Pod','Actual maximum JVM heap','Container memory limit','Rollout: available / desired / updated','JVM uptime by Pod','Effective read timeout','Max attempts','Effective revision','Effective flag by Pod','Pending orders (global backlog)'}
try:
 get(grafana+'/api/dashboards/uid/lab-watcher')
except HTTPError as exc:
 assert exc.code==404,exc
else:raise AssertionError('Obsolete watcher dashboard still provisioned')
files=sorted((root/'infra/charts/monitoring/files/dashboards').glob('*.json'))
assert {p.stem for p in files}=={'lab-overview','lab-gitops','lab-config','lab-flags'}
for file in files:
 expected=json.loads(file.read_text());uid=expected['uid'];actual=get(grafana+'/api/dashboards/uid/'+uid)
 (out/(uid+'-api.json')).write_text(json.dumps(actual,indent=2))
 assert actual['meta']['provisioned'] and actual['meta']['folderUid']=='config-lab'
 d=actual['dashboard'];assert d['uid']==uid
 top=d['panels']
 def signature(p):
  return (p['id'],p['title'],p['type'],[(t['refId'],t['expr'],t.get('legendFormat')) for t in p['targets']])
 assert sorted(map(signature,top))==sorted(map(signature,expected['panels'])),(uid,'provisioning mismatch')
 assert all(p['type'] in ('stat','timeseries') for p in top),uid
 def walk(panels):
  for p in panels:
   yield p
   yield from walk(p.get('panels',[]))
 for p in walk(top):
  for target in p.get('targets',[]):
   expr=target['expr'].replace('$namespace','demo').replace('$pod','.*')
   assert 'vector(0)' not in expr
   data=query(expr)
   assert data['status']=='success',(uid,p['title'],data)
   values=data['data']['result'];finite=[v for v in values if 'value' in v and math.isfinite(float(v['value'][1]))]
   required=uid==case_uid or p['title'] in static_panels
   if required and '{{pod}}' in target.get('legendFormat',''):
    assert expected_pods <= {v['metric'].get('pod') for v in finite},(uid,p['title'],'missing expected Pod')
   row={'dashboard':uid,'panel':p['title'],'expr':expr,'series':len(values),'finite':len(finite),'sample':values}
   results.append(row)
   row['dataStatus']='PASS' if finite else ('FAIL' if required else 'NOT RUN (no active samples)')
   if required and not finite:errors.append(uid+': '+p['title']+' has no finite current samples')
   # Execute Grafana datasource API as well, including real data frames (no renderer mock).
   req=urllib.request.Request(grafana+'/api/ds/query',data=json.dumps({'from':str(int((sample_at-180)*1000)),'to':str(int(sample_at*1000)),'queries':[dict(target,expr=expr,intervalMs=5000,maxDataPoints=120)]}).encode(),headers={'Content-Type':'application/json'})
   with opener.open(req,timeout=20) as r:frames=json.load(r)
   assert not any(v.get('error') for v in frames['results'].values()),(uid,p['title'],frames)
   row['grafanaFrames']=sum(len(v.get('frames',[])) for v in frames['results'].values())
   row['grafanaFiniteSamples']=sum(
    1 for result in frames['results'].values() for frame in result.get('frames',[])
    for field, samples in zip(frame['schema']['fields'],frame['data']['values'])
    if field['type']=='number' for value in samples
    if isinstance(value,(int,float)) and math.isfinite(value))
   if required:
    assert row['grafanaFiniteSamples']>0,(uid,p['title'],'Grafana has no finite data')
 (out/'panels.json').write_text(json.dumps(results,indent=2))
(out/'verification.json').write_text(json.dumps({'status':'FAIL' if errors else 'PASS','errors':errors,'dashboardCount':4,'coreDashboards':4,'businessTargets':2,'visualReview':'NOT RUN','sampleAtEpoch':sample_at,'selectedCase':selected or None,'allTrafficPanelsVerified':all(r['finite']>0 and r['grafanaFiniteSamples']>0 for r in results)},indent=2))
assert not errors,errors
print('PASS: provisioning, queries, required real samples and targets; inspect NOT RUN rows for inactive traffic panels')
