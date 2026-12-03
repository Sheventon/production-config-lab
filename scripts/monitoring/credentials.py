#!/usr/bin/env python3
"""Create a folder-scoped annotation service account; keep credentials only in .lab."""
import base64,json,os,sys,time,urllib.request,urllib.error
from pathlib import Path
from urllib.parse import urlparse
root=Path(__file__).resolve().parents[2]; cred=root/'.lab/config-lab/credentials'
url=sys.argv[1]; parsed=urlparse(url)
assert parsed.scheme=='http' and parsed.hostname=='127.0.0.1' and parsed.port
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}))
password=(cred/'grafana-admin').read_text()
auth='Basic '+base64.b64encode(('admin:'+password).encode()).decode()
def api(path,body=None,method=None):
 req=urllib.request.Request(url+path,data=None if body is None else json.dumps(body).encode(),headers={'Authorization':auth,'Content-Type':'application/json'},method=method)
 try:
  with opener.open(req,timeout=10) as r:return json.load(r)
 except urllib.error.HTTPError as e:
  print("Grafana API",path,"HTTP",e.code,e.read().decode()[:500],file=sys.stderr);raise
for _ in range(30):
 try:
  api('/api/folders/config-lab');break
 except urllib.error.HTTPError as e:
  if e.code!=404:raise
  time.sleep(1)
else:raise RuntimeError('Provisioned folder not available')
accounts=api('/api/serviceaccounts/search?query=lab-annotations')['serviceAccounts']
account=next((a for a in accounts if a['name']=='lab-annotations'),None)
if not account:account=api('/api/serviceaccounts',{'name':'lab-annotations','role':'None','isDisabled':False})
if account.get('role')!='None':api(f'/api/serviceaccounts/{account["id"]}',{'role':'None'},method='PATCH')
# None org role plus Edit only on this folder. Annotation payloads carry dashboardUID.
api('/api/folders/config-lab/permissions',{'items':[{'role':'Admin','permission':4},{'role':'Viewer','permission':1},{'userId':account['id'],'permission':2}]})
file=cred/'grafana-annotations-curl'
# Reuse a valid host token; no token or admin password is logged.
if file.exists():
 os.chmod(file,0o600)
 import re
 token=re.search(r'Bearer ([^"\n]+)',file.read_text()).group(1)
 try:
  req=urllib.request.Request(url+'/api/user',headers={'Authorization':'Bearer '+token})
  opener.open(req,timeout=10).close()
  print('Grafana folder provisioning and existing annotation credential verified');sys.exit(0)
 except urllib.error.HTTPError as e:
  if e.code!=401:raise
result=api(f'/api/serviceaccounts/{account["id"]}/tokens',{'name':'lab-host-'+str(int(time.time())),'secondsToLive':0})
fd=os.open(file,os.O_WRONLY|os.O_CREAT|os.O_TRUNC,0o600)
with os.fdopen(fd,'w') as f:f.write('header = "Authorization: Bearer '+result['key']+'"\n')
os.chmod(file,0o600)
print('Grafana annotation credential saved privately; folder edit scope, no org role')
