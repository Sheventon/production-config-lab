#!/usr/bin/env python3
"""Validate provisioned dashboards and execute their real PromQL/Grafana queries."""
import json,math,re,sys,time,urllib.request,urllib.parse
from pathlib import Path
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
expected_pods={t['labels']['pod'] for t in demo}
assert len(expected_pods)==2
for job in ['kube-state-metrics','config-server','rabbitmq','alertmanager','grafana','prometheus']:
 assert any(t['labels']['job']==job and t['health']=='up' for t in active),job
source=get(grafana+'/api/datasources/uid/prometheus');assert source['url']=='http://prometheus.monitoring.svc:9090'
(out/'datasource.json').write_text(json.dumps(source,indent=2))
results=[];errors=[]
for file in sorted((root/'infra/charts/monitoring/files/dashboards').glob('*.json')):
 expected=json.loads(file.read_text());uid=expected['uid'];actual=get(grafana+'/api/dashboards/uid/'+uid)
 (out/(uid+'-api.json')).write_text(json.dumps(actual,indent=2))
 assert actual['meta']['provisioned'] and actual['meta']['folderUid']=='config-lab'
 d=actual['dashboard'];assert d['uid']==uid
 top=d['panels'];core=uid!='lab-watcher'
 if core:assert len([p for p in top if p['type']=='stat'])==4 and len([p for p in top if p['type']=='timeseries'])==3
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
   if core and p in top and '{{pod}}' in target.get('legendFormat',''):
    assert expected_pods <= {v['metric'].get('pod') for v in finite},(uid,p['title'],'missing expected Pod')
   row={'dashboard':uid,'panel':p['title'],'expr':expr,'series':len(values),'finite':len(finite),'sample':values}
   results.append(row)
   if core and p in top and not finite:errors.append(uid+': '+p['title']+' has no finite current samples')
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
   if core and p in top:
    assert row['grafanaFiniteSamples']>0,(uid,p['title'],'Grafana has no finite data')
 (out/'panels.json').write_text(json.dumps(results,indent=2))
 if not core:
  assert all(r['series']==0 for r in results if r['dashboard']==uid),'Inactive watcher must have no samples'
(out/'verification.json').write_text(json.dumps({'status':'FAIL' if errors else 'PASS','errors':errors,'dashboardCount':5,'coreDashboards':4,'businessTargets':2,'visualReview':'NOT RUN','sampleAtEpoch':sample_at},indent=2))
assert not errors,errors
print('PASS: 5 provisioned dashboards; 4 core dashboards query real samples, both JVM targets and infra up')
