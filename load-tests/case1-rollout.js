import http from 'k6/http';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

const served = new Counter('lab_pod_responses');
export const options = {
  noConnectionReuse: true,
  systemTags: ['status', 'error_code'],
  scenarios: {
    rollout: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.RATE),
      timeUnit: '1s',
      duration: __ENV.DURATION,
      preAllocatedVUs: Number(__ENV.PRE_ALLOCATED_VUS),
      maxVUs: Number(__ENV.MAX_VUS),
      gracefulStop: '5s',
    },
  },
  thresholds: {
    http_req_failed: ['rate==0'],
    dropped_iterations: ['count==0'],
    checks: ['rate==1'],
  },
};

export default function () {
  const response = http.get(`${__ENV.BASE_URL}/api/demo/work?durationMs=100`, {
    timeout: __ENV.REQUEST_TIMEOUT,
    redirects: 0,
  });
  if (response.status===200) { try { served.add(1,{podUid:response.json().podUid}); } catch (_) {} }
  check(response, {
    'work responds 200': (r) => r.status === 200,
    'work has runtime fields': (r) => {
      if (r.status !== 200) return false;
      try {
        const body = r.json();
        return typeof body.podUid === 'string' && body.podUid.length > 0 &&
          body.maxHeapBytes > 0 && typeof body.checksum === 'number' &&
          typeof body.elapsedMs === 'number';
      } catch (_) {
        return false;
      }
    },
  });
}

export function handleSummary(data) {
  return { stdout: '\n' + JSON.stringify({ case1Summary: data }) + '\n' };
}
