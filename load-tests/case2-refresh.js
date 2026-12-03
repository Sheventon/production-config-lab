import http from 'k6/http';
import exec from 'k6/execution';
import { check } from 'k6';
import { Counter } from 'k6/metrics';

const known = new Counter('case2_known');
const unknown = new Counter('case2_unknown');
export const options = {
  noConnectionReuse: true,
  systemTags: ['status', 'error_code'],
  scenarios: {
    status: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.RATE),
      timeUnit: '1s',
      duration: __ENV.DURATION,
      preAllocatedVUs: Number(__ENV.PRE_ALLOCATED_VUS),
      maxVUs: Number(__ENV.MAX_VUS),
      gracefulStop: '12s',
    },
  },
  thresholds: {
    http_req_failed: ['rate==0'],
    checks: ['rate==1'],
    dropped_iterations: ['count==0'],
  },
};

export default function () {
  const id = `${__ENV.RUN_ID}-${exec.scenario.iterationInTest}`;
  const response = http.get(`${__ENV.BASE_URL}/api/demo/payment-status/${id}`, { timeout: __ENV.REQUEST_TIMEOUT || '12s', redirects: 0 });
  const valid = check(response, {
    'status contract': (r) => {
      if (r.status !== 200 && r.status !== 202) return false;
      try {
        const body = r.json();
        return body.status === (r.status === 200 ? 'KNOWN' : 'UNKNOWN') &&
          Number.isInteger(body.attempts) && body.attempts > 0 && body.attempts <= 3 &&
          Number.isInteger(body.effectiveRevision) && body.effectiveRevision > 0 &&
          typeof body.elapsedMs === 'number';
      } catch (_) {
        return false;
      }
    },
  });
  if (valid) {
    known.add(response.status === 200 ? 1 : 0);
    unknown.add(response.status === 202 ? 1 : 0);
  }
}

export function handleSummary(data) {
  return { stdout: '\n' + JSON.stringify({ case2Summary: data }) + '\n' };
}
