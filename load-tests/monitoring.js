import http from 'k6/http';
import {check} from 'k6';
export const options = {
  noConnectionReuse: true,
  scenarios: { samples: {executor:'constant-arrival-rate',rate:2,timeUnit:'1s',duration:__ENV.DURATION || '8m',preAllocatedVUs:32,maxVUs:48} },
  thresholds: { checks:['rate==1'],http_req_failed:['rate==0'],dropped_iterations:['count==0'] },
};
export default function () {
  const url=__ENV.BASE_URL;
  let r=http.get(`${url}/api/demo/work?durationMs=25`,{timeout:'3s'});
  check(r,{'work 200':r=>r.status===200});
  r=http.post(`${url}/api/orders`,JSON.stringify({category:'BOOKS',quantity:1,amountMinor:123}),{headers:{'Content-Type':'application/json'},timeout:'6s'});
  check(r,{'committed order':r=>r.status===201 && r.json().status==='CREATED'});
  r=http.get(`${url}/api/demo/payment-status/monitoring-${__VU}-${__ITER}`,{timeout:'12s'});
  check(r,{'status known or explicitly unknown':r=>(r.status===200 && r.json().status==='KNOWN') || (r.status===202 && r.json().status==='UNKNOWN')});
}
export function handleSummary(data){return {stdout:'\n'+JSON.stringify({monitoringSummary:data})+'\n'};}
