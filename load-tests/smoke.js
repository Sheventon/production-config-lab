import http from 'k6/http';
import { check } from 'k6';

export const options = {
  scenarios: {
    smoke: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.RATE || 4),
      timeUnit: '1s',
      duration: __ENV.DURATION || '8s',
      preAllocatedVUs: Number(__ENV.PRE_ALLOCATED_VUS || 4),
      maxVUs: Number(__ENV.MAX_VUS || 12),
    },
  },
  noConnectionReuse: true,
  thresholds: {
    checks: ['rate==1'],
    dropped_iterations: ['count==0'],
    http_req_failed: ['rate==0'],
    http_reqs: ['count>=20'],
  },
};

export default function () {
  const response = http.get(`${__ENV.BASE_URL}/api/demo/work?durationMs=25`, { timeout: __ENV.REQUEST_TIMEOUT || '3s' });
  check(response, {
    'work responds 200': (r) => r.status === 200,
    'work reports actual pod UID, heap and checksum': (r) => {
      if (r.status !== 200) return false;
      const data = r.json();
      return typeof data.podUid === 'string' && data.podUid.length > 0 &&
        data.maxHeapBytes > 0 && typeof data.checksum === 'number';
    },
  });
}

export function handleSummary(data) {
  return { stdout: JSON.stringify({...data,labRunId:__ENV.RUN_ID}) + '\n' };
}
