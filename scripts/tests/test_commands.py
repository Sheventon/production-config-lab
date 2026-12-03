import json,os,subprocess,tempfile,time,unittest,shutil,socket,signal,urllib.request
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
def run(*args,env=None):return subprocess.run(args,cwd=ROOT,env=dict(os.environ,**(env or {})),capture_output=True,text=True,timeout=12)
class CommandsTest(unittest.TestCase):
 def test_live_but_broken_forward_reconnects_before_operator_request(self):
  with tempfile.TemporaryDirectory() as d:
   p=Path(d);(p/'ports').mkdir();(p/'bin').mkdir()
   with socket.socket() as listener:
    listener.bind(('127.0.0.1',0));port=listener.getsockname()[1]
   fake=p/'bin/kubectl'
   fake.write_text('''#!/usr/bin/env python3
import http.server,json,os,sys
from pathlib import Path
p=Path(os.environ['FORWARD_FIXTURE']);counter=p/'starts'
generation=int(counter.read_text())+1 if counter.exists() else 1
counter.write_text(str(generation))
class Handler(http.server.BaseHTTPRequestHandler):
 def do_GET(self):
  if generation==1 and (p/'broken').exists():
   self.close_connection=True;return
  if self.headers.get('User-Agent','').startswith('curl/'):(p/'probed').touch()
  self.send_response(200);self.end_headers();self.wfile.write(json.dumps({'generation':generation}).encode())
 def log_message(self,*args):pass
class Server(http.server.HTTPServer):allow_reuse_address=True
Server(('127.0.0.1',int(sys.argv[-1].split(':')[0])),Handler).serve_forever()
''');fake.chmod(0o755)
   command=f'source scripts/ports.sh; PATH="{p}/bin:$PATH"; STATE="{p}"; assert_lab() {{ :; }}; keep_forward demo fixture 8080 {port} http /health'
   child=subprocess.Popen(['bash','-c',command],cwd=ROOT,env=dict(os.environ,PATH=str(p/'bin')+':'+os.environ['PATH'],FORWARD_FIXTURE=str(p)),stdout=subprocess.DEVNULL,stderr=subprocess.PIPE,text=True,start_new_session=True)
   opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
   def generation():
    try:
     with opener.open(f'http://127.0.0.1:{port}/health',timeout=.3) as response:return json.load(response)['generation']
    except (OSError,ValueError):return None
   try:
    deadline=time.monotonic()+8
    while time.monotonic()<deadline and not (p/'probed').exists():time.sleep(.1)
    self.assertTrue((p/'probed').exists(),'Initial health probe must reach the actual listener')
    self.assertEqual(generation(),1)
    (p/'broken').touch() # Process/listener stays alive but its Pod tunnel no longer works.
    deadline=time.monotonic()+12
    while time.monotonic()<deadline and generation()!=2:time.sleep(.1)
    self.assertEqual(generation(),2,'A safe periodic GET must replace a live broken tunnel')
   finally:
    child.terminate()
    try:child.communicate(timeout=5)
    except subprocess.TimeoutExpired:os.killpg(child.pid,signal.SIGKILL);child.communicate()
 def test_wrong_teardown_confirmation_rejects_before_any_cluster_call(self):
  r=run('bash','scripts/teardown.sh',env={'CONFIRM':'other'});self.assertNotEqual(r.returncode,0);self.assertIn('CONFIRM=config-lab',r.stderr)
 def test_unknown_case_rejects_before_docker(self):
  for cmd in ['scripts/load.sh','scripts/manual.sh']:
   r=run('bash',cmd,'start',env={'CASE':'4'});self.assertNotEqual(r.returncode,0);self.assertIn('CASE=1,2,3',r.stderr)
 def test_duration_minutes_seconds_and_invalid_input(self):
  for value,expected in [('6m','360'),('180s','180')]:
   r=run('bash','-c',f'source scripts/lib/lab.sh; source scripts/lib/load.sh; load_duration {value}; echo "$LOAD_SECONDS"');self.assertEqual(r.stdout.strip(),expected)
  self.assertNotEqual(run('bash','-c','source scripts/lib/lab.sh; source scripts/lib/load.sh; load_duration 0s').returncode,0)
 def test_deadline_preserves_success_and_bounds_children(self):
  self.assertEqual(run('python3','scripts/deadline.py','2','true').returncode,0)
  start=time.monotonic();r=run('python3','scripts/deadline.py','1','bash','-c','sleep 30 & wait');self.assertNotEqual(r.returncode,0);self.assertLess(time.monotonic()-start,7)
 def test_wrong_context_and_ca_refuse_mutation(self):
  for mode in ['foreign-context','foreign-ca','valid']:
   with tempfile.TemporaryDirectory() as d:
    p=Path(d);(p/'scripts/lib').mkdir(parents=True);shutil.copy(ROOT/'scripts/lib/lab.sh',p/'scripts/lib/lab.sh');shutil.copy(ROOT/'versions.env',p/'versions.env')
    (p/'.lab/config-lab').mkdir(parents=True);(p/'bin').mkdir()
    cfg=lambda context,ca:dict(**{'current-context':context},contexts=[{'name':context,'context':{'cluster':'config-lab'}}],clusters=[{'name':'config-lab','cluster':{'server':'https://127.0.0.1:1234','certificate-authority-data':ca}}])
    (p/'.lab/config-lab/kubeconfig').write_text(json.dumps(cfg('other' if mode=='foreign-context' else 'kind-config-lab','different' if mode=='foreign-ca' else 'trusted')))
    (p/'generated').write_text(json.dumps(cfg('kind-config-lab','trusted')))
    for tool,script in {'kind':'cat "$MOCK_ROOT/generated"','kubectl':'''if [[ "$*" == *"config view"* ]]; then if [[ "$2" == /dev/stdin ]]; then cat; else cat "$MOCK_ROOT/.lab/config-lab/kubeconfig"; fi; else echo called >"$MOCK_ROOT/called"; fi'''} .items():
     f=p/'bin'/tool;f.write_text('#!/bin/bash\n'+script+'\n');f.chmod(0o755)
    r=run('bash','-c',f'source "{p}/scripts/lib/lab.sh"; bind_lab; kube get pods',env={'PATH':str(p/'bin')+':'+os.environ['PATH'],'MOCK_ROOT':str(p)})
    self.assertEqual(r.returncode==0,mode=='valid',r.stderr);self.assertEqual((p/'called').exists(),mode=='valid')
 def test_replaced_hot_pod_is_rejected_without_reducing_expected_set(self):
  for case in [2,3]:
   with tempfile.TemporaryDirectory() as d:
    p=Path(d);expected=[{'name':x,'uid':x,'imageID':'same','ready':True} for x in ['a','b']]
    (p/('pod-list.json' if case==2 else 'pods.json')).write_text(json.dumps(expected))
    current={'items':[{'metadata':{'uid':x,'name':x},'status':{'conditions':[{'type':'Ready','status':'True'}],'containerStatuses':[{'name':'app','imageID':'same'}]}} for x in ['a','replacement']]}
    (p/'current.json').write_text(json.dumps(current))
    script=f'source scripts/case{case}/common.sh; WORK="{p}"; E="{p}"; kube() {{ cat "{p}/current.json"; }}; capture "{p}/after.json"'
    r=run('bash','-c',script,env={'RUN_ID':'unit-hot-identity'});self.assertNotEqual(r.returncode,0);self.assertRegex(r.stderr,'[Pp]od|replacement')
 def test_concurrent_operator_processes_keep_separate_forward_urls(self):
  for case in [2,3]:
   with tempfile.TemporaryDirectory() as d:
    p=Path(d);(p/'credentials').mkdir();(p/'credentials/operator-api').write_text('unit-only-token')
    current={'items':[{'metadata':{'uid':x,'name':x},'status':{'conditions':[{'type':'Ready','status':'True'}],'containerStatuses':[{'name':'app','imageID':'same'}]}} for x in ['a','b']]}
    (p/'current.json').write_text(json.dumps(current))
    script=f'source scripts/case{case}/common.sh; STATE="{p}"; credentials="$STATE/credentials"; WORK="{p}"; E="{p}"; bind_lab() {{ :; }}; kube() {{ cat "{p}/current.json"; }}; forward() {{ FORWARD_URL=http://127.0.0.1:1234; }}; open_lab; sleep 1'
    env=dict(os.environ,RUN_ID='unit-concurrent-urls')
    children=[subprocess.Popen(['bash','-c',script],cwd=ROOT,env=env,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True) for _ in range(2)]
    for child in children:
     _,error=child.communicate(timeout=10);self.assertEqual(child.returncode,0,error)
    self.assertEqual(len(list(p.glob('*.url'))),4,'Processes must not overwrite each other’s Pod URLs')
 def test_load_lock_allows_only_one_concurrent_starter(self):
  with tempfile.TemporaryDirectory() as d:
   first=run('bash','-c',f'source scripts/lib/lab.sh; source scripts/lib/load.sh; STATE="{d}"; load_lock; load_lock')
   self.assertNotEqual(first.returncode,0);self.assertIn('Another load command',first.stderr)
 def test_summary_rejects_errors_and_missing_expected_replica(self):
  for bad in ['none','missing-pod','errors','drops']:
   with tempfile.TemporaryDirectory() as d:
    p=Path(d);(p/'k6-profile.json').write_text(json.dumps({'rate':2,'durationSeconds':60}));(p/'before.json').write_text(json.dumps([{'podUid':'a'},{'podUid':'b'}]))
    m={k:{'values':v} for k,v in {'http_reqs':{'count':120},'checks':{'rate':1},'dropped_iterations':{'count':1 if bad=='drops' else 0},'http_req_failed':{'rate':.1 if bad=='errors' else 0},'case3_orders_committed':{'count':120}}.items()}
    lines=[{'case3Summary':{'state':{'testRunDurationMs':60000},'metrics':m}}]+[{'type':'Point','metric':'lab_pod_responses','data':{'tags':{'podUid':uid},'value':60}} for uid in (['a'] if bad=='missing-pod' else ['a','b'])]
    (p/'k6.log').write_text('\n'.join(map(json.dumps,lines)))
    r=run('python3','scripts/load-report.py',str(p),'3',str(p/'k6.log'));self.assertEqual(r.returncode==0,bad=='none',r.stderr);self.assertEqual(json.loads((p/'load-report.json').read_text())['status'],'PASS' if bad=='none' else 'FAIL')
if __name__=='__main__':unittest.main()
