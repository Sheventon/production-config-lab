import http from 'k6/http';
import { check } from 'k6';
import { Counter } from 'k6/metrics';
const committed = new Counter('case3_orders_committed');
const served = new Counter('lab_pod_responses');
export const options = {
  noConnectionReuse: true,
  systemTags: ['status', 'error_code'],
  scenarios: { orders: { executor: 'constant-arrival-rate', rate: Number(__ENV.RATE), timeUnit: '1s',
    duration: __ENV.DURATION, preAllocatedVUs: Number(__ENV.PRE_ALLOCATED_VUS),
    maxVUs: Number(__ENV.MAX_VUS), gracefulStop: '6s' } },
  thresholds: { http_req_failed: ['rate==0'], checks: ['rate==1'], dropped_iterations: ['count==0'] },
};
export default function () {
  const response = http.post(`${__ENV.BASE_URL}/api/orders`, JSON.stringify({
    category: ['BOOKS','ELECTRONICS','HOME'][__ITER % 3], amountMinor: 100 + __ITER % 100, quantity: 1,
  }), { headers: { 'Content-Type': 'application/json' }, timeout: __ENV.REQUEST_TIMEOUT || '6s', redirects: 0 });
  const valid = check(response, { 'order committed': (r) => {
    if (r.status !== 201) return false;
    try { const b=r.json(); return b.status==='CREATED' && typeof b.orderId==='string' && b.orderId.length===36 && typeof b.podUid==='string' && b.podUid.length>0; }
    catch (_) { return false; }
  }});
  committed.add(valid ? 1 : 0);
  if (valid) served.add(1,{podUid:response.json().podUid});
}
export function handleSummary(data) { return { stdout: '\n'+JSON.stringify({case3Summary:data})+'\n' }; }
